import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:no_tide_back/core/i18n/app_localizations.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/phone_os.dart';
import 'package:no_tide_back/models/player_note.dart';
import 'package:no_tide_back/models/player_profile.dart';
import 'package:no_tide_back/models/signal_tuner_math.dart';
import 'package:no_tide_back/providers/phone_os_provider.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:no_tide_back/ui/screens/blue_lab_screen.dart';
import 'package:no_tide_back/ui/screens/notes_screen.dart';
import 'package:no_tide_back/ui/screens/terminal_screen.dart';
import 'package:no_tide_back/ui/widgets/chat_room_screen_route.dart';
import 'package:no_tide_back/ui/widgets/edge_swipe_back.dart';
import 'package:no_tide_back/ui/widgets/phone_navigator.dart';

/// Episode 2 "Phone OS" (spec §§1–9): the pure rules behind the new screens,
/// the three new interpreter commands, and mount checks for the Tuner, Notes
/// and Blue. Widget behaviour that walks or pours is covered by the pure
/// maths here plus the smoke suite, because Stopwatch-driven pours and
/// stick-dragging are poor citizens under fake async.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
  });

  group('accent colour (§4)', () {
    test('the default accent converts without throwing', () {
      // Regression: fromAHSV takes 0..1 saturation/value; scaling by 100 made
      // every screen that read accentColor throw in debug/test builds.
      expect(HsvAccent.tideDefault.toColor(), isA<Color>());
      expect(
        HsvAccent(hue: 120, saturation: 1, value: 1).toColor(),
        const Color(0xFF00FF00),
      );
    });

    test('out-of-range stored values clamp instead of throwing', () {
      final HsvAccent accent = HsvAccent.fromJson(<String, dynamic>{
        'h': 720,
        's': 92,
        'v': 76,
      });
      expect(accent.hue, 360);
      expect(accent.saturation, 1.0);
      expect(accent.value, 1.0);
      expect(accent.toColor(), isA<Color>());
    });
  });

  group('trust bands (§2/§4)', () {
    test('null trust is neutral ground', () {
      expect(TrustBand.forTrust(null), TrustBand.neutral);
    });

    test('low trust is red, high trust is green, the middle is yellow', () {
      expect(TrustBand.forTrust(2), TrustBand.low);
      expect(TrustBand.forTrust(-3), TrustBand.low);
      expect(TrustBand.forTrust(3), TrustBand.neutral);
      expect(TrustBand.forTrust(6), TrustBand.neutral);
      expect(TrustBand.forTrust(7), TrustBand.high);
      expect(TrustBand.forTrust(12), TrustBand.high);
      expect(TrustBand.low.color, const Color(0xFFE5484D));
      expect(TrustBand.neutral.color, const Color(0xFFE8B93E));
      expect(TrustBand.high.color, const Color(0xFF3FB96B));
    });
  });

  group('wallpaper catalogue (§1)', () {
    test('three free stills and two paid animated defaults at 25 coins', () {
      final List<WallpaperDef> free = WallpaperDef.catalogue
          .where((WallpaperDef w) => !w.isPaid)
          .toList();
      final List<WallpaperDef> paid = WallpaperDef.catalogue
          .where((WallpaperDef w) => w.isPaid)
          .toList();
      expect(free.map((WallpaperDef w) => w.id), <String>[
        'cliff',
        'boat',
        'window',
        'far_light',
        'rain_harbor',
        'deep_chart',
      ]);
      expect(free.every((WallpaperDef w) => w.asset != null && !w.isAnimated), isTrue);
      expect(paid.map((WallpaperDef w) => w.id), <String>['fog', 'neon']);
      expect(paid.every((WallpaperDef w) => w.coinCost == 25 && w.isAnimated), isTrue);
      expect(
        paid.every((WallpaperDef w) => w.asset != null && w.asset!.endsWith('.gif')),
        isTrue,
      );
    });

    test('an unknown id falls back to the cliff', () {
      expect(WallpaperDef.byId('nope').id, 'cliff');
      expect(WallpaperDef.byId(null).id, 'cliff');
    });
  });

  group('battery fiction (§1)', () {
    test('100% drains 1% per whole 4 real minutes', () {
      expect(HsvAccent.batteryAfter(100, const Duration(minutes: 3)), 100);
      expect(HsvAccent.batteryAfter(100, const Duration(minutes: 4)), 99);
      expect(HsvAccent.batteryAfter(100, const Duration(minutes: 23)), 95);
      expect(HsvAccent.batteryAfter(100, const Duration(hours: 2)), 70);
    });

    test('the drain clamps at empty', () {
      expect(HsvAccent.batteryAfter(5, const Duration(hours: 3)), 0);
    });
  });

  group('presence (§4)', () {
    test('last seen joins location and time, and tolerates gaps', () {
      expect(
        const CharacterPresence(online: false, location: 'Sub-Level B', time: '01:15 AM')
            .lastSeenLabel,
        'Sub-Level B, 01:15 AM',
      );
      expect(
        const CharacterPresence(online: false, location: 'the Lab').lastSeenLabel,
        'the Lab',
      );
      expect(
        const CharacterPresence(online: false, time: '9 PM').lastSeenLabel,
        '9 PM',
      );
      expect(const CharacterPresence(online: true).lastSeenLabel, '');
    });
  });

  group('signal tuner maths (§5)', () {
    test('sticks map to their full ranges', () {
      expect(SignalTunerMath.frequencyForStickX(-1), SignalTunerMath.minFrequency);
      expect(SignalTunerMath.frequencyForStickX(1), SignalTunerMath.maxFrequency);
      expect(SignalTunerMath.frequencyForStickX(0),
          closeTo((SignalTunerMath.minFrequency + SignalTunerMath.maxFrequency) / 2, 0.001));
      // Right stick up (negative Y) is the loudest setting.
      expect(SignalTunerMath.amplitudeForStickY(-1), SignalTunerMath.maxAmplitude);
      expect(SignalTunerMath.amplitudeForStickY(1), SignalTunerMath.minAmplitude);
    });

    test('phase error wraps to the short way round', () {
      expect(SignalTunerMath.phaseError(0, 0), 0);
      expect(SignalTunerMath.phaseError(0, 3.141592653589793), closeTo(3.141592653589793, 0.0001));
      expect(
        SignalTunerMath.phaseError(0, 4.71238898038469).abs(),
        closeTo(1.5707963267948966, 0.0001),
      );
    });

    test('a perfect match scores zero and a flipped phase scores high', () {
      final double perfect = SignalTunerMath.error(
        targetFrequency: 2.5,
        playerFrequency: 2.5,
        targetAmplitude: 0.6,
        playerAmplitude: 0.6,
        targetPhase: 1.0,
        playerPhase: 1.0,
      );
      expect(perfect, 0);
      final double flipped = SignalTunerMath.error(
        targetFrequency: 2.5,
        playerFrequency: 2.5,
        targetAmplitude: 0.6,
        playerAmplitude: 0.6,
        targetPhase: 1.0,
        playerPhase: 1.0 + 3.141592653589793,
      );
      expect(flipped, closeTo(0.4, 0.001), reason: 'phase alone carries 40% of the error');
    });

    test('difficulty rules tighten tolerance and lengthen the run rules', () {
      expect(SignalTunerMath.toleranceFor('hard'),
          lessThan(SignalTunerMath.toleranceFor('medium')));
      expect(SignalTunerMath.toleranceFor('medium'),
          lessThan(SignalTunerMath.toleranceFor('easy')));
      expect(SignalTunerMath.holdSecondsToWin, 3.0);
      expect(SignalTunerMath.failsBeforeLockout, 3);
      expect(SignalTunerMath.lockoutSeconds, 10);
      expect(SignalTunerMath.clarity(0, 0.05), 1);
      expect(SignalTunerMath.clarity(10, 0.05), 0);
    });
  });

  group('blue judging and blending (§8)', () {
    test('an empty beaker blends to nothing', () {
      expect(blendMix(const <String, double>{}).a, 0);
      final verdict = judgeMix(const <String, double>{});
      expect(verdict.unstable, isFalse);
      expect(verdict.harmonious, isFalse);
      expect(verdict.hiddenAnomaly, isFalse);
    });

    test('one bottle blends to itself; two bottles meet halfway', () {
      final Color azure = bottleById('azure').color;
      expect(blendMix(const <String, double>{'azure': 0.5}), azure);
      final Color mixed = blendMix(const <String, double>{'azure': 0.5, 'amber': 0.5});
      expect(mixed.r * 255, closeTo(((azure.r + bottleById('amber').color.r) / 2) * 255, 1.5));
      expect(mixed.g * 255, closeTo(((azure.g + bottleById('amber').color.g) / 2) * 255, 1.5));
    });

    test('red on blue buzzes; gel on amber settles harmonious', () {
      expect(
        judgeMix(const <String, double>{'crimson': 0.4, 'azure': 0.4}).unstable,
        isTrue,
      );
      final verdict = judgeMix(const <String, double>{'verdant': 0.4, 'amber': 0.4});
      expect(verdict.harmonious, isTrue);
      expect(verdict.unstable, isFalse);
    });

    test('the hidden echo: crimson muddying into verdant glitches silently', () {
      final verdict = judgeMix(const <String, double>{'crimson': 0.4, 'verdant': 0.4});
      expect(verdict.hiddenAnomaly, isTrue);
      expect(verdict.unstable, isFalse,
          reason: 'the anomaly must never announce itself as a buzz');
    });

    test('the reaction genome matches exact reagent sets', () {
      String? id(Map<String, double> mix) => reactionForMix(mix)?.id;
      expect(id(const <String, double>{'azure': 0.34, 'verdant': 0.34}), 'SEQ-01');
      expect(id(const <String, double>{'azure': 0.34, 'crimson': 0.34}), 'SEQ-02');
      expect(id(const <String, double>{'amber': 0.34, 'crimson': 0.34}), 'SEQ-03');
      expect(id(const <String, double>{'azure': 0.3, 'amber': 0.3, 'verdant': 0.3}), 'SEQ-04');
      expect(id(const <String, double>{'amber': 0.34, 'verdant': 0.34}), 'SEQ-05');
      expect(id(const <String, double>{'crimson': 0.34, 'verdant': 0.34}), 'SEQ-06');
      expect(id(const <String, double>{'azure': 0.34, 'amber': 0.34}), 'SEQ-07');
      expect(
        id(const <String, double>{
          'azure': 0.25, 'amber': 0.25, 'verdant': 0.25, 'crimson': 0.25,
        }),
        'SEQ-08',
      );
      expect(id(const <String, double>{'azure': 0.5}), isNull,
          reason: 'a single reagent is not a compound');
      expect(id(const <String, double>{}), isNull);
      expect(id(const <String, double>{'azure': 0.34, 'verdant': 0.01}), isNull,
          reason: 'below the presence whisper does not count');
      expect(reactionTable.length, 8);
    });
  });

  group('note conventions (§6)', () {
    final DateTime now = DateTime(2026, 1, 1, 9, 30);

    PlayerNote note(String body) => PlayerNote(
          id: 'n1',
          title: 'Tide times',
          body: body,
          createdAt: now,
          updatedAt: now,
        );

    test('tags cycle grey → red → blue → yellow and resolve by name', () {
      expect(NoteTag.grey.next, NoteTag.red);
      expect(NoteTag.yellow.next, NoteTag.grey);
      expect(NoteTag.fromId('BLUE'), NoteTag.blue);
      expect(NoteTag.fromId(null), NoteTag.grey);
      expect(NoteTag.fromId('beige'), NoteTag.grey);
    });

    test('checklist lines parse and toggle in place', () {
      expect(NoteCheckItem.parseLine('- [ ] lock the boathouse')!.done, isFalse);
      expect(NoteCheckItem.parseLine('  - [x] call Maya')!.done, isTrue);
      expect(NoteCheckItem.parseLine('not a task'), isNull);
      final List<String> lines = NoteCheckItem.toggleIn(
        <String>['intro', '- [ ] task'],
        1,
      );
      expect(lines, <String>['intro', '- [x] task']);
      expect(NoteCheckItem.toggleIn(lines, 9), lines, reason: 'out of range is untouched');
    });

    test('the card preview strips markers and takes two lines', () {
      final String preview =
          note('**bold** line\n- [x] done thing\nsecond line').preview;
      expect(preview, contains('bold line'));
      expect(preview, contains('done thing'));
      expect(preview, isNot(contains('second line')));
      expect(PlayerNote.stripMarkers('**a** *b* ~~c~~'), 'a b c');
    });

    test('toolbar wrapping surrounds a selection or seeds an empty pair', () {
      final wrapped = PlayerNote.wrapSelection('hello world', 6, 11, '**');
      expect(wrapped.text, 'hello **world**');
      expect(wrapped.cursor, 15);
      // Cursor sits between the pair once the pair is complete.
      final pair = PlayerNote.wrapSelection('', 0, 0, '**');
      expect(pair.text, '****');
      expect(pair.cursor, 2);
    });

    test('the .txt export is title, rule, body', () {
      final String text = note('low at six').toExportText();
      expect(text, startsWith('Tide times\n----------\n\nlow at six\n'));
    });

    test('json round-trips a note', () {
      final PlayerNote original = PlayerNote(
        id: 'n9',
        title: 'Who lied',
        body: '- [ ] recheck',
        tag: NoteTag.red,
        pinned: true,
        createdAt: now,
        updatedAt: now,
      );
      final PlayerNote restored = PlayerNote.fromJson(original.toJson());
      expect(restored.id, original.id);
      expect(restored.title, original.title);
      expect(restored.body, original.body);
      expect(restored.tag, original.tag);
      expect(restored.pinned, original.pinned);
      expect(restored.createdAt, original.createdAt);
    });
  });

  group('phone OS persistence (§10.3)', () {
    test('accent, notes and blue mixes live in provider state', () async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final PhoneOsNotifier notifier = container.read(phoneOsProvider.notifier);

      notifier.setAccent(const HsvAccent(hue: 280, saturation: 0.7, value: 0.8));
      expect(container.read(phoneOsProvider).accent.hue, 280);

      final PlayerNote first = notifier.createNote().copyWith(title: 'first');
      notifier.saveNote(first);
      final PlayerNote second = notifier.createNote().copyWith(title: 'second');
      notifier.saveNote(second);
      expect(container.read(phoneOsProvider).notes.length, 2);
      notifier.saveNote(second.copyWith(pinned: true));
      expect(notifier.sortedNotes.first.id, second.id,
          reason: 'pinned notes lead the grid');
      notifier.deleteNote(first.id);
      expect(container.read(phoneOsProvider).notes.length, 1);

      final int poursBefore = container.read(phoneOsProvider).bluePours;
      notifier.setBlueMix(const <String, double>{'azure': 0.34});
      expect(container.read(phoneOsProvider).blueMix['azure'], 0.34);
      expect(container.read(phoneOsProvider).bluePours, poursBefore + 1);
      notifier.setBlueMix(const <String, double>{}, countPour: false);
      expect(container.read(phoneOsProvider).bluePours, poursBefore + 1,
          reason: 'rinsing is not a pour');

      // Leave the shared LocalStore the way the mount tests expect to find
      // it: writes are serialised but fire-and-forget, so give them a beat
      // to land, then remove the note this test created.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final List<String> leftovers = container
          .read(phoneOsProvider)
          .notes
          .map((PlayerNote n) => n.id)
          .toList();
      for (final String id in leftovers) {
        notifier.deleteNote(id);
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
  });

  group('new interpreter commands (§7/§9/§4)', () {
    test('@hallucination, @location and floating @thought reach the runtime', () async {
      const String source = '''
@hallucination character="abigail" duration="5"
@location character="abigail" location="Sub-Level B" time="01:15 AM"
@location character="maya" place="the Lab" time="9 PM"
@thought floating="true" text="the tide is coming in"
@hallucination character="kai"
@hallucination character="abigail" clear="true"
''';
      final _Ep2Runtime runtime = _Ep2Runtime();
      final NtbInterpreter interpreter = NtbInterpreter(
        program: NtbParser().parseSource(source),
        runtime: runtime,
        paceMultiplier: 10000,
      );

      await interpreter.run();

      expect(runtime.hallucinations, <({String character, double seconds})>[
        (character: 'abigail', seconds: 5.0),
        (character: 'kai', seconds: 5.0), // default duration
      ]);
      expect(runtime.hallucinationClears, 1,
          reason: 'clear="true" ends the beat, it must not re-trigger it');
      expect(runtime.locations, <({String character, String location, String time})>[
        (character: 'abigail', location: 'Sub-Level B', time: '01:15 AM'),
        (character: 'maya', location: 'the Lab', time: '9 PM'), // place= alias
      ]);
      expect(runtime.floatingThoughts, <String>['the tide is coming in']);
      expect(runtime.messages, isEmpty,
          reason: 'a floating thought must never enter a thread');
    });

    test('lifecycle pause holds the stream until resumed', () async {
      const String source = '''
@typing character="abigail" duration="0.3"
@message id="pause1" chat="group_island" sender="abigail" text="hello after pause"
''';
      final _Ep2Runtime runtime = _Ep2Runtime();
      final NtbInterpreter interpreter = NtbInterpreter(
        program: NtbParser().parseSource(source),
        runtime: runtime,
      );
      interpreter.setPaused(true);
      final Future<void> run = interpreter.run();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(runtime.messages, isEmpty,
          reason: 'a paused interpreter must not deliver lines');
      interpreter.setPaused(false);
      await run.timeout(const Duration(seconds: 5));
      expect(runtime.messages, hasLength(1));
      expect(runtime.messages.single.bodyText, 'hello after pause');
    });

    test('requestStop wakes a pause-gated wait so the run exits', () async {
      const String source = '''
@typing character="abigail" duration="0.3"
@message id="stop1" chat="group_island" sender="abigail" text="never delivered"
''';
      final _Ep2Runtime runtime = _Ep2Runtime();
      final NtbInterpreter interpreter = NtbInterpreter(
        program: NtbParser().parseSource(source),
        runtime: runtime,
      );
      interpreter.setPaused(true);
      final Future<void> run = interpreter.run();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // Stopping a backgrounded run (account switch / language swap) must
      // release the pause gate, or the run suspends on it forever.
      interpreter.requestStop();
      await run.timeout(const Duration(seconds: 5));
      expect(runtime.messages, isEmpty,
          reason: 'a stopped run must exit without delivering');
    });

    test('messageTypingDelay scales with length, jittered, clamped', () {
      // 100 chars -> 500 + 100*30 = 3500ms ±10%, seed-independent bounds.
      for (int i = 0; i < 12; i++) {
        final int ms = messageTypingDelay('a' * 100).inMilliseconds;
        expect(ms, inInclusiveRange(3150, 3850));
      }
      // Monotonic in length even at jitter extremes (200 chars >= 5850ms).
      expect(messageTypingDelay('a' * 200).inMilliseconds,
          greaterThan(3850));
      // Floor for empty text, ceiling for walls of text.
      expect(messageTypingDelay('').inMilliseconds, 600);
      expect(messageTypingDelay('a' * 1000).inMilliseconds, 9000);
    });
  });

  group('app mounts', () {
    Widget host(Widget child) => ProviderScope(
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: child,
          ),
        );

    /// Pumps [child] while recording every framework error, so a failure
    /// names the rendering exception instead of just "not found".
    Future<List<String>> pumpCapturingErrors(
      WidgetTester tester,
      Widget child,
    ) async {
      final List<String> errors = <String>[];
      final void Function(FlutterErrorDetails)? previous = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        errors.add('${details.exception}\n${details.stack}');
      };
      addTearDown(() => FlutterError.onError = previous);
      await tester.pumpWidget(child);
      await tester.pump(const Duration(milliseconds: 350));
      FlutterError.onError = previous;
      return errors;
    }

    testWidgets('the signal tuner mounts with both sticks and TRANSMIT',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(host(
        const TerminalScreen(
          puzzleId: 'ep2_probe',
          difficulty: 'hard',
          targetFile: 'vid_abigail_corrupted_01.mp4',
          manual: true,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('[ RUN TRANSMISSION ]'), findsOneWidget);
      expect(find.text('[FREQ]'), findsOneWidget);
      expect(find.text('[AMP]'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('notes opens on the empty state with a create button',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final List<String> errors =
          await pumpCapturingErrors(tester, host(const NotesScreen()));
      expect(errors, isEmpty, reason: errors.join('\n---\n'));
      expect(find.text('No notes yet'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('notes editor: borderless surface, TAG row, tinted rule',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(host(const NotesScreen()));
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(NoteEditorScreen), findsOneWidget);

      // One continuous surface: neither field carries the filled
      // grey-box decoration, and no raw tag name is left on screen.
      final TextField titleField =
          tester.widget<TextField>(find.byType(TextField).first);
      final TextField bodyField =
          tester.widget<TextField>(find.byType(TextField).at(1));
      expect(titleField.decoration?.filled, isFalse);
      expect(bodyField.decoration?.filled, isFalse);
      expect(find.text('TAG'), findsOneWidget);
      expect(find.text('GREY'), findsNothing);
      expect(bodyField.decoration?.hintText, 'Start writing…');

      // The body placeholder disappears on focus.
      await tester.tap(find.byType(TextField).at(1));
      await tester.pump(const Duration(milliseconds: 200));
      final TextField focusedBody =
          tester.widget<TextField>(find.byType(TextField).at(1));
      expect(focusedBody.decoration?.hintText, isNull);

      // Typing autosaves: the header stamp stays live.
      await tester.enterText(find.byType(TextField).first, 'Ledger');
      await tester.enterText(
          find.byType(TextField).at(1), 'low tide at dawn');
      await tester.pump(const Duration(milliseconds: 200));
      expect(titleField.controller?.text, 'Ledger');
      expect(bodyField.controller?.text, 'low tide at dawn');
      expect(find.textContaining('saved '), findsOneWidget);

      // Selecting the red tag tints the hairline under the title.
      await tester.tap(find.byKey(const ValueKey<String>('note-tag-red')));
      await tester.pump(const Duration(milliseconds: 200));
      final Iterable<ColoredBox> redRules = tester.widgetList<ColoredBox>(
        find.byWidgetPredicate((Widget w) =>
            w is ColoredBox && w.color == const Color(0xFFE5484D)),
      );
      expect(redRules, isNotEmpty,
          reason: 'title hairline should take the red tag colour');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('blue opens idle over an empty beaker', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final List<String> errors =
          await pumpCapturingErrors(tester, host(const BlueLabScreen()));
      expect(errors, isEmpty, reason: errors.join('\n---\n'));
      expect(find.text('IDLE'), findsOneWidget);
      expect(find.text('AZ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('blue pours a synthesis into the codex and remembers it',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove('blue.synthesized');

      await tester.pumpWidget(host(const BlueLabScreen()));
      await tester.pump(const Duration(milliseconds: 350));
      // Whatever mix the shared store restored, start from an empty bench.
      await tester.tap(find.text('rinse'));
      await tester.pump(const Duration(milliseconds: 200));

      // Pristine codex: counter at zero, every row unknown, and the
      // untouched beaker holds the resting blue pool.
      expect(find.text('FIELD NOTES'), findsOneWidget);
      expect(find.text('0 of 8 synthesized'), findsOneWidget);
      expect(find.text('??? · unknown compound'), findsNWidgets(8));
      Color? beakerColor;
      for (final CustomPaint paint
          in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
        if (paint.painter.runtimeType.toString().contains('Beaker')) {
          beakerColor = (paint.painter! as dynamic).color as Color;
        }
      }
      expect(beakerColor, const Color(0xFF2F81F7),
          reason: 'resting liquid is translucent cool blue');

      final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(BlueLabScreen)),
          listen: false);
      Map<String, double> mixNow() =>
          container.read(phoneOsProvider).blueMix;
      expect(mixNow(), isEmpty, reason: 'T1 after-rinse mix=${mixNow()}');
      await tester.tap(find.text('AZ'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('MIXING'), findsOneWidget,
          reason: 'T1 AZ tap did not pour mix=${mixNow()}');
      await tester.pump(const Duration(milliseconds: 650));
      expect(mixNow(), <String, double>{'azure': 0.34},
          reason: 'T1 AZ settle mix=${mixNow()}');
      await tester.tap(find.text('CR'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('MIXING'), findsOneWidget,
          reason: 'T1 CR tap did not pour mix=${mixNow()}');
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Synthesized: SEQ-02 · Violet Fume'), findsOneWidget,
          reason: 'T1 CR settle mix=${mixNow()} '
              'reacting=${find.text('REACTING').evaluate().isNotEmpty}');
      expect(find.text('1 of 8 synthesized'), findsOneWidget);
      expect(find.text('SEQ-02 · Violet Fume'), findsOneWidget);
      expect(find.text('??? · unknown compound'), findsNWidgets(7));
      expect(tester.takeException(), isNull);

      // The discovery persists across mounts (device-local, not story).
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(host(const BlueLabScreen()));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 of 8 synthesized'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('blue: amber + crimson is the Flashpoint explosion',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove('blue.synthesized');

      // Smallest phone, codex included: no layout errors allowed.
      final List<String> errors =
          await pumpCapturingErrors(tester, host(const BlueLabScreen()));
      expect(errors, isEmpty, reason: errors.join('\n---\n'));

      await tester.tap(find.text('rinse'));
      await tester.pump(const Duration(milliseconds: 200));
      final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(BlueLabScreen)),
          listen: false);
      Map<String, double> mixNow() =>
          container.read(phoneOsProvider).blueMix;
      expect(mixNow(), isEmpty, reason: 'T2 after-rinse mix=${mixNow()}');
      await tester.tap(find.text('AM'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('MIXING'), findsOneWidget,
          reason: 'T2 AM tap did not pour mix=${mixNow()}');
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(find.text('CR'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.text('Synthesized: SEQ-03 · Flashpoint'), findsOneWidget,
          reason: 'T2 settle mix=${mixNow()}');
      expect(find.text('1 of 8 synthesized'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('relative row stamps (§2)', () {
    test('minutes and hours read as ago', () {
      expect(StoryClock.relativeAgo('07:40 AM', '07:42 AM'), '2m ago');
      expect(StoryClock.relativeAgo('07:42 AM', '07:42 AM'), 'now');
      expect(StoryClock.relativeAgo('06:12 AM', '07:42 AM'), '1h ago');
    });

    test('wraps past midnight instead of going negative', () {
      expect(StoryClock.relativeAgo('11:58 PM', '12:05 AM'), '7m ago');
    });

    test('unparseable stamps fall back to themselves', () {
      expect(StoryClock.relativeAgo('RELAY LOST', '07:42 AM'), 'RELAY LOST');
      expect(StoryClock.relativeAgo('07:40 AM', 'soon'), '07:40 AM');
    });
  });

  group('leave-and-resume stack (§10.3)', () {
    Route<dynamic> named(String name, [Object? arg]) =>
        MaterialPageRoute<void>(
          settings: RouteSettings(name: name, arguments: arg),
          builder: (BuildContext _) => const SizedBox(),
        );

    test('descriptors name tracked routes and ignore the rest', () {
      expect(descriptorForSettings(const RouteSettings(name: 'phone')), 'home');
      expect(descriptorForSettings(const RouteSettings(name: 'inbox')), 'inbox');
      expect(
        descriptorForSettings(
            const RouteSettings(name: 'chat', arguments: 'dm_kai')),
        'chat:dm_kai',
      );
      expect(descriptorForSettings(const RouteSettings(name: 'chat')), isNull);
      expect(descriptorForSettings(const RouteSettings()), isNull);
    });

    test('observer mirrors push/pop and stays silent on the seed push', () {
      final List<String> emitted = <String>[];
      final PhoneRouteObserver observer =
          PhoneRouteObserver(onStackChanged: emitted.add);

      // Relaunch: Home lands first; the persisted stack must survive until
      // Home reads and replays it.
      observer.didPush(named('phone'), null);
      expect(emitted, isEmpty);
      observer.didPush(named('inbox'), named('phone'));
      observer.didPush(chatRoomRoute('dm_kai'), named('inbox'));
      expect(emitted, <String>['home|inbox', 'home|inbox|chat:dm_kai']);

      // Untracked routes (sheets/modals) never touch the stack.
      observer.didPush(named('store_sheet'), named('chat'));
      observer.didPop(named('store_sheet'), named('chat'));
      expect(emitted, hasLength(2));

      observer.didPop(chatRoomRoute('dm_kai'), named('inbox'));
      observer.didPop(named('inbox'), named('phone'));
      expect(emitted.last, 'home');
      observer.didPop(named('phone'), null);
      expect(emitted.last, '');
    });

    test('descriptors rebuild routes, skipping what is gone', () {
      expect(routeForDescriptor('home', const <PlayerNote>[]), isNull);
      expect(routeForDescriptor('chat:dm_kai', const <PlayerNote>[]), isNotNull);
      expect(
          routeForDescriptor('notesEditor:missing', const <PlayerNote>[]), isNull);
      expect(routeForDescriptor('bogus', const <PlayerNote>[]), isNull);
    });
  });

  group('spec audit additions', () {
    testWidgets('edge swipe from the left pops the top screen (§1)',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (BuildContext _) => const EdgeSwipeBack(
                      child: Scaffold(
                        body: ColoredBox(
                          color: Color(0xFF101418),
                          child: Center(child: Text('page two')),
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('page two'), findsOneWidget);
      final TestGesture gesture =
          await tester.startGesture(const Offset(6, 300));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(70, 0));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(90, 0));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('page two'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('seeded notes render in the masonry columns (§6)',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final PhoneOsNotifier notifier =
          container.read(phoneOsProvider.notifier);
      notifier.saveNote(notifier
          .createNote()
          .copyWith(title: 'Alpha note', body: 'one line'));
      notifier.saveNote(notifier.createNote().copyWith(
          title: 'Beta note',
          body: 'a noticeably longer body that wraps onto a second line '
              'and then keeps going with more words here'));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: const NotesScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Alpha note'), findsOneWidget);
      expect(find.text('Beta note'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

}

/// Records the Episode 2 commands; everything else is swallowed the way
/// `_SilentRuntime` in story_clock_test does it.
class _Ep2Runtime implements NtbRuntime {
  final List<ChatMessage> messages = <ChatMessage>[];
  final List<({String character, double seconds})> hallucinations =
      <({String character, double seconds})>[];
  final List<({String character, String location, String time})> locations =
      <({String character, String location, String time})>[];
  final List<String> floatingThoughts = <String>[];
  int hallucinationClears = 0;

  @override
  StoryClockWindow? get sceneWindow => null;

  @override
  String get currentTime => '12:04 AM';

  @override
  bool get isMuted => true;

  @override
  PlayerProfile get profile => const PlayerProfile();

  @override
  String interpolate(String text) => text;

  @override
  void onMessage(ChatMessage message) => messages.add(message);

  @override
  void onHallucination(String character, double durationSeconds) =>
      hallucinations.add((character: character, seconds: durationSeconds));

  @override
  void onCharacterLocation(String character, String location, String time) =>
      locations.add((character: character, location: location, time: time));

  @override
  void onClearHallucination() => hallucinationClears++;

  @override
  void onFloatingThought(String text) => floatingThoughts.add(text);

  @override
  void onFault(String message) {}

  @override
  void onEnvironment({
    String? time,
    String? location,
    String? weather,
    String? network,
  }) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

}
