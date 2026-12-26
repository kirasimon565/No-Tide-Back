import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:no_tide_back/core/i18n/app_localizations.dart';
import 'package:no_tide_back/providers/language_provider.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:no_tide_back/ui/screens/episode_arrival_screen.dart';
import 'package:no_tide_back/ui/screens/settings_screen.dart';
import 'package:no_tide_back/ui/widgets/media_viewer_overlay.dart';
import 'package:no_tide_back/ui/widgets/subtitle_overlay.dart';

/// Phase 1–5 proof: the language system itself — JSON parity, the
/// notifier's persistence, German rendering on the two surfaces the
/// spec names (Settings, Episode Arrival), the subtitle wiring from
/// voice-note playback to the caption pill, and the locale-native
/// date/time/number formatting. The captures in
/// `tool/store_assets/screen_capture_test.dart` are the visual half.

class _ForcedLanguage extends LanguageNotifier {
  _ForcedLanguage(this.initial);

  final Locale initial;

  @override
  Locale build() => initial;
}

class _ForcedSubtitles extends SubtitlesNotifier {
  _ForcedSubtitles(this.initial);

  final bool initial;

  @override
  bool build() => initial;
}

/// Mirrors app.dart: the MaterialApp locale follows the notifier, so
/// a choice made in the sheet rebuilds the tree in the new language.
Widget _host(
  Widget child, {
  Locale forced = const Locale('de'),
  bool subtitles = true,
}) {
  return ProviderScope(
    overrides: [
      languageProvider.overrideWith(() => _ForcedLanguage(forced)),
      subtitlesEnabledProvider.overrideWith(() => _ForcedSubtitles(subtitles)),
    ],
    child: Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) {
        final Locale locale = ref.watch(languageProvider);
        return MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            ...AppLocalizations.delegates,
          ],
          // Material ancestor: hosts assert InkWell (voice-note bubble)
          // needs one; a bare Stack home throws "No Material widget
          // found" building it.
          home: Material(child: child),
        );
      },
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
  });

  group('translations JSON', () {
    Future<Map<String, dynamic>> load(String code) async {
      final String raw =
          await rootBundle.loadString('assets/translations/$code.json');
      return jsonDecode(raw) as Map<String, dynamic>;
    }

    testWidgets('en, de and fr carry exactly the same keys',
        (WidgetTester tester) async {
      // Asset reads are real async IO; run them in the real zone
      // (the capture harness's pattern) instead of stalling the
      // fake-async zone on rootBundle.
      final Map<String, dynamic> en =
          (await tester.runAsync(() => load('en')))!;
      final Map<String, dynamic> de =
          (await tester.runAsync(() => load('de')))!;
      final Map<String, dynamic> fr =
          (await tester.runAsync(() => load('fr')))!;
      expect(de.keys.toSet(), en.keys.toSet());
      expect(fr.keys.toSet(), en.keys.toSet());
      // The runtime consts must mirror the shipped JSON exactly —
      // they are generated from these files, and this is the guard
      // that fails CI if a translator edits JSON without regenerating.
      void parity(
        Map<String, dynamic> json,
        Map<String, String> consts,
        Map<String, List<SubtitleCue>> cueConsts,
      ) {
        final Map<String, String> strJson = <String, String>{};
        final Map<String, List<dynamic>> cueJson =
            <String, List<dynamic>>{};
        json.forEach((String k, dynamic v) {
          if (v is String) {
            strJson[k] = v;
          } else if (v is List) {
            cueJson[k] = v;
          }
        });
        expect(consts.keys.toSet(), strJson.keys.toSet());
        strJson.forEach((String k, String v) {
          expect(consts[k], v, reason: 'const mirror drifted from JSON at $k');
        });
        expect(cueConsts.keys.toSet(), cueJson.keys.toSet());
        cueJson.forEach((String k, List<dynamic> cues) {
          final List<SubtitleCue> mine = cueConsts[k]!;
          expect(mine.length, cues.length,
              reason: 'cue count drifted at $k');
          for (int i = 0; i < cues.length; i++) {
            final Map<String, dynamic> c =
                cues[i] as Map<String, dynamic>;
            expect(mine[i].t, (c['t'] as num).toDouble(),
                reason: 'cue time drifted at $k#$i');
            expect(mine[i].text, c['text'],
                reason: 'cue text drifted at $k#$i');
            expect(mine[i].speaker, c['speaker'],
                reason: 'cue speaker drifted at $k#$i');
            // Two rendered lines at 14px in a 90%-wide pill: authored
            // cues must stay short or the pill ellipsizes mid-sentence
            // (seen live on the 80-char German opener).
            expect((c['text'] as String).length, lessThanOrEqualTo(70),
                reason: 'cue too long for two lines at $k#$i');
          }
        });
      }

      parity(en, AppLocalizations.stringsEn, AppLocalizations.subtitleCuesEn);
      parity(de, AppLocalizations.stringsDe, AppLocalizations.subtitleCuesDe);
      parity(fr, AppLocalizations.stringsFr, AppLocalizations.subtitleCuesFr);
    });

    testWidgets('spot values are the languages they claim to be',
        (WidgetTester tester) async {
      final Map<String, dynamic> de =
          (await tester.runAsync(() => load('de')))!;
      final Map<String, dynamic> fr =
          (await tester.runAsync(() => load('fr')))!;
      expect(de['settings.language'], 'Sprache');
      expect(de['settings.sound.subtitles'], 'Untertitel');
      expect(de['common.continue'], 'Geschichte fortsetzen');
      expect(fr['settings.language'], 'Langue');
      String cueText(Map<String, dynamic> json, String key) =>
          (json[key] as List<dynamic>)
              .map((dynamic c) =>
                  (c as Map<String, dynamic>)['text'] as String)
              .join(' ');
      expect(
        cueText(fr, 'subtitle.ep2_jessica_full_voice').contains('taupe'),
        isTrue,
      );
      expect(
        cueText(de, 'subtitle.ep2_jessica_voice_fragment').contains('Rohre'),
        isTrue,
      );
    });
  });

  group('locale formatting (Phase 5)', () {
    final AppLocalizations en =
        AppLocalizations(const Locale('en'), const <String, String>{});
    final AppLocalizations de =
        AppLocalizations(const Locale('de'), const <String, String>{});
    final AppLocalizations fr =
        AppLocalizations(const Locale('fr'), const <String, String>{});
    final DateTime at = DateTime(2026, 12, 25, 17, 57);

    test('dates and times are native per locale', () {
      expect(en.formatDateTime(at), 'Dec 25 · 5:57 PM');
      expect(de.formatDateTime(at), '25. Dez · 17:57');
      expect(fr.formatDateTime(at), '25 déc. · 17:57');
      expect(de.formatTimeOfDay(at), '17:57');
      expect(fr.formatShortDate(at), '25 déc.');
    });

    test('numbers take the locale thousands separator', () {
      expect(en.formatNumber(1234567), '1,234,567');
      expect(de.formatNumber(1234567), '1.234.567');
      expect(fr.formatNumber(1234), '1 234');
      expect(de.formatNumber(47), '47');
      expect(de.formatNumber(-1234), '-1.234');
    });

    test('of-total goes through the translated template', () {
      final AppLocalizations deJ = AppLocalizations(
        const Locale('de'),
        const <String, String>{'format.of_total': '{a} von {b}'},
      );
      expect(deJ.formatOfTotal(47, 47), '47 von 47');
    });
  });

  group('LanguageNotifier', () {
    testWidgets('the choice persists across launches', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ProviderContainer first = ProviderContainer();
      addTearDown(first.dispose);
      await first
          .read(languageProvider.notifier)
          .setLanguage(const Locale('fr'));
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ntb.language'), 'fr');

      final ProviderContainer second = ProviderContainer();
      addTearDown(second.dispose);
      // Read first: build() kicks the async load. Then flush a bounded
      // number of microtasks (never pumpEventQueue, whose loop can
      // starve in fake async) until the stored choice lands.
      second.read(languageProvider);
      for (int i = 0; i < 20; i++) {
        await Future<void>.microtask(() {});
      }
      expect(second.read(languageProvider), const Locale('fr'));
    });

    testWidgets('subtitles preference persists too', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ProviderContainer first = ProviderContainer();
      addTearDown(first.dispose);
      await first.read(subtitlesEnabledProvider.notifier).setEnabled(true);

      final ProviderContainer second = ProviderContainer();
      addTearDown(second.dispose);
      second.read(subtitlesEnabledProvider);
      for (int i = 0; i < 20; i++) {
        await Future<void>.microtask(() {});
      }
      expect(second.read(subtitlesEnabledProvider), isTrue);
    });
  });

  group('German UI (Phase 2 surfaces)', () {
    testWidgets('Settings renders in German; the sheet switches instantly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_host(const SettingsScreen()));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Einstellungen'), findsOneWidget);
      expect(find.text('Untertitel'), findsOneWidget);
      expect(find.text('KLANG'), findsOneWidget);
      final Object? pendingGerman = tester.takeException();
      expect(pendingGerman, isNull,
          reason: 'exception during German Settings pump: $pendingGerman');

      // Bring PLAYBACK (and its Language row) into view.
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      for (int i = 0;
          i < 8 && find.text('Sprache').evaluate().isEmpty;
          i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sprache'), findsOneWidget);
      expect(find.text('Deutsch'), findsOneWidget,
          reason: 'the row value names the current language in its own tongue');

      await tester.tap(find.text('Sprache'));
      // The sheet route installs during the first pump's build (slide
      // animation still at 0, options below the surface); the second
      // pump lets the slide-up finish so option tiles are tappable.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Français'), findsOneWidget);

      // Tap the option tile itself (third of en/de/fr), not the text:
      // the tile is the hit target that must fire.
      await tester.tap(find.byType(ListTile).at(2));
      await tester.pump(const Duration(milliseconds: 400));
      // Second pump: the pop animation (installed during the first
      // pump's frame) finishes, so the sheet's own 'Langue' header is
      // gone and only the Settings row matches.
      await tester.pump(const Duration(milliseconds: 300));
      // The list is still scrolled to PLAYBACK, where the Language row
      // is in view: it must already read French — the switch-proof.
      expect(find.text('Langue'), findsOneWidget);
      // Bring the (now French) title back into the built viewport.
      for (int i = 0;
          i < 10 && find.text('Réglages').evaluate().isEmpty;
          i++) {
        await tester.drag(find.byType(ListView), const Offset(0, 400));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Réglages'), findsOneWidget,
          reason: 'einstellungen='
              '${find.text('Einstellungen').evaluate().isNotEmpty} '
              'listviews=${find.byType(ListView).evaluate().length}');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Episode Arrival button widens for German', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_host(
        EpisodeArrivalScreen(episodeNumber: 2, onBegin: () {}),
      ));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Starten'), findsOneWidget);
      expect(tester.takeException(), isNull,
          reason: 'the Start plate must grow, not clip, in German');
    });

    testWidgets('English is unchanged', (tester) async {
      await tester.pumpWidget(_host(
        EpisodeArrivalScreen(episodeNumber: 2, onBegin: () {}),
        forced: const Locale('en'),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Start'), findsOneWidget);
    });
  });

  group('subtitles (Phase 3)', () {
    testWidgets('playing a voice note shows its German caption line',
        (tester) async {
      await tester.pumpWidget(_host(
        Stack(
          children: <Widget>[
            const AudioWaveformBubble(
              assetPath: 'assets/audio/voice/ep2_jessica_full_voice.mp3',
              duration: '0:10',
            ),
            Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? _) {
                final SubtitleFrame? frame =
                    ref.watch(subtitleCaptionProvider);
                final bool on = ref.watch(subtitlesEnabledProvider);
                final SubtitleCue? cue = frame?.active;
                return Positioned.fill(
                  child: IgnorePointer(
                    child: cue != null && on
                        ? SubtitleCaption(
                            text: cue.text,
                            speaker:
                                frame!.showSpeaker ? cue.speaker : null,
                            accent: frame.accent,
                          )
                        : const SizedBox.shrink(),
                  ),
                );
              },
            ),
          ],
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));

      // The bubble's icon settles after its first frames; wait for the
      // play affordance to exist before tapping it.
      for (int i = 0;
          i < 25 && find.byIcon(Icons.play_arrow_rounded).evaluate().isEmpty;
          i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      for (int i = 0;
          i < 25 && find.byIcon(Icons.pause_rounded).evaluate().isEmpty;
          i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // First German cue (t=0) is up as soon as playback starts...
      expect(find.byType(SubtitleCaption), findsOneWidget);
      expect(
        tester.widget<SubtitleCaption>(find.byType(SubtitleCaption)).text,
        startsWith('Wer immer du bist'),
      );
      // ...and the pill advances with the audio clock: ~6s into the
      // clip the Maulwurf cue (t=5.0) is the one showing, and the
      // elapsed/total clock has ticked with playback.
      final String clockBefore =
          tester.widget<Text>(find.textContaining('/')).data!;
      await tester.pump(const Duration(seconds: 6));
      final String clockAfter =
          tester.widget<Text>(find.textContaining('/')).data!;
      expect(clockAfter, endsWith('/ 0:10'));
      expect(clockAfter, isNot(clockBefore),
          reason: 'elapsed clock must tick with playback');
      expect(
        tester.widget<SubtitleCaption>(find.byType(SubtitleCaption)).text,
        contains('Maulwurf'),
      );

      // Pause hides the caption again.
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SubtitleCaption), findsNothing);
    });

    testWidgets('the host gate keeps the pill off while subtitles are off',
        (tester) async {
      await tester.pumpWidget(_host(
        Stack(
          children: <Widget>[
            const AudioWaveformBubble(
              assetPath: 'assets/audio/voice/ep2_jessica_full_voice.mp3',
              duration: '0:10',
            ),
            Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? _) {
                final SubtitleFrame? frame =
                    ref.watch(subtitleCaptionProvider);
                final bool on = ref.watch(subtitlesEnabledProvider);
                final SubtitleCue? cue = frame?.active;
                return Positioned.fill(
                  child: IgnorePointer(
                    child: cue != null && on
                        ? SubtitleCaption(
                            text: cue.text,
                            speaker:
                                frame!.showSpeaker ? cue.speaker : null,
                            accent: frame.accent,
                          )
                        : const SizedBox.shrink(),
                  ),
                );
              },
            ),
          ],
        ),
        subtitles: false,
        forced: const Locale('en'),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      for (int i = 0;
          i < 25 && find.byIcon(Icons.play_arrow_rounded).evaluate().isEmpty;
          i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump(const Duration(milliseconds: 300));

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(AudioWaveformBubble)),
        listen: false,
      );
      // The bubble did set the caption state (English here, the
      // test's forced locale); the enabled gate is what keeps the
      // pill off screen, exactly as NtbOverlayHost gates it.
      expect(container.read(subtitlesEnabledProvider), isFalse);
      final SubtitleFrame? frame = container.read(subtitleCaptionProvider);
      expect(frame, isNotNull);
      expect(frame!.clipKey, 'subtitle.ep2_jessica_full_voice');
      expect(
        frame.cues.map((SubtitleCue c) => c.text).join(' '),
        contains('never the mole'),
      );
      expect(find.byType(SubtitleCaption), findsNothing);
    });

    test('chunkCues splits a legacy line evenly across the clip', () {
      final List<SubtitleCue> cues = AppLocalizations.chunkCues(
        'one two three four five six seven eight nine ten eleven twelve '
        'thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty '
        'twentyone twentytwo twentythree twentyfour twentyfive twentysix',
        const Duration(seconds: 10),
      );
      expect(cues.length, greaterThanOrEqualTo(2));
      expect(cues.first.t, 0);
      for (final SubtitleCue c in cues) {
        expect(c.text.length, lessThanOrEqualTo(80));
      }
      final double step = cues[1].t - cues[0].t;
      for (int i = 2; i < cues.length; i++) {
        expect(cues[i].t - cues[i - 1].t, closeTo(step, 0.001));
      }
    });

    testWidgets('speaker tag prefixes the cue uppercase', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SubtitleCaption(text: 'Hello there.', speaker: 'Jessica'),
        ),
      );
      final Text rich = tester.widget<Text>(find.byType(Text));
      expect(
        (rich.textSpan! as TextSpan).toPlainText(),
        'JESSICA: Hello there.',
      );
    });
  });
}
