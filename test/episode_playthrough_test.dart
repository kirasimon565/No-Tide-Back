import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_markup.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';

/// Drives the real four-part episode script end to end with a scripted player.
///
/// This is the closest thing to a playthrough that runs without a device: it
/// catches unbalanced `@if` chains, dangling `@goto` targets, missing choice
/// bodies, directive argument regressions and interpolation crashes.
class _RecordingRuntime implements NtbRuntime {
  _RecordingRuntime({this.premiumUnlocked = false, this.puzzleResult = 'success'});

  final bool premiumUnlocked;

  /// What the decryption tool answers. Both branches matter: the story reads
  /// `puzzle_result` and its own `hack_1_success` to decide what the player saw.
  final String puzzleResult;

  final List<ChatMessage> messages = <ChatMessage>[];
  final List<String> notifications = <String>[];
  final List<String> evidence = <String>[];
  final List<String> achievements = <String>[];
  final List<String> uiOpens = <String>[];
  final List<String> threadsTouched = <String>[];
  final List<String> sounds = <String>[];
  final List<String> scenes = <String>[];

  int choiceCount = 0;
  final Map<String, int> sceneVisits = <String, int>{};
  bool _stuck = false;
  int premiumChoices = 0;
  /// Script defects the interpreter surfaced during the walk.
  final List<String> faults = <String>[];
  /// Choices the interpreter had to stop on because no option was available.
  final List<String> choicesSkipped = <String>[];
  int puzzles = 0;
  int inputs = 0;
  bool ended = false;
  String? endTitle;

  @override
  void onMessage(ChatMessage message) => messages.add(message);

  @override
  void onThreadUpdate(
    String threadId, {
    ThreadStatus? status,
    ChatMessage? message,
    String? typingCharacter,
  }) {
    if (!threadsTouched.contains(threadId)) threadsTouched.add(threadId);
    // The indicator must be able to name the sender in a group thread.
    if (status == ThreadStatus.typing && typingCharacter != null) {
      typingCharacters.add(typingCharacter);
    }
  }

  /// Senders the script declared as typing, in order.
  final List<String> typingCharacters = <String>[];

  /// Threads that asked a choice, in order.
  final List<String> choiceThreads = <String>[];

  @override
  void onNotification({required String threadId, required String senderName, required String text}) {
    notifications.add('$threadId|$senderName|$text');
  }

  @override
  void onUiOpen(String threadId) => uiOpens.add(threadId);

  @override
  void onEnvironment({String? time, String? location, String? weather, String? network}) {}

  @override
  void onEvidence(EvidenceItem item) {
    evidence.add(item.evidenceId);
    filed.add(item);
  }

  /// Every exhibit filed, so the free sample can be distinguished from the pack
  /// and checked against the image bubble that delivered it.
  final List<EvidenceItem> filed = <EvidenceItem>[];

  @override
  void onReaction({
    required String threadId,
    required String targetMessageId,
    required String senderId,
    required String emoji,
  }) {}

  @override
  void onSound(String file) => sounds.add(file);

  @override
  void onMusic(String file, {bool loop = true, double volume = 0.5}) => sounds.add(file);

  @override
  void onStopMusic({double fadeOut = 1}) {}

  @override
  void onVibration(String pattern) {}

  @override
  void onCameraEffect(String effect, double duration) {}

  @override
  void onShowText(String text, double duration) {}

  @override
  void onFade({required bool toBlack, double duration = 1}) {}

  @override
  void onNetwork({String? request, String? response}) {}

  @override
  void onCheckpoint({
    required int instructionPointer,
    required String sceneLabel,
    bool force = false,
  }) {
    if (scenes.isEmpty || scenes.last != sceneLabel) scenes.add(sceneLabel);
    final int visits = (sceneVisits[sceneLabel] ?? 0) + 1;
    sceneVisits[sceneLabel] = visits;
    // Episode scripts contain "re-read / stay here" loops that are harmless for
    // a human but infinite for a scripted player. Dismiss instead of spinning.
    if (visits > 12) _stuck = true;
  }

  @override
  void onAchievement(String id, String title, String description) => achievements.add(id);

  @override
  void onEndScene(String title, String? nextEpisode) {
    ended = true;
    endTitle = title;
  }

  @override
  Future<String> onLaunchHackingTool({
    required String puzzleId,
    required String difficulty,
    required String targetFile,
  }) async {
    puzzles++;
    puzzleFiles.add(targetFile);
    return puzzleResult;
  }

  /// Target files the script asked to decrypt, in order.
  final List<String> puzzleFiles = <String>[];

  @override
  void onDatabaseLookup(String query) {}

  /// Parts whose free sample ended. A paid run must report none.
  final List<String> packageLocks = <String>[];

  @override
  void onPackageLocked(String part) => packageLocks.add(part);

  @override
  Future<bool?> requestPremiumUnlock({
    required String choiceId,
    required int cost,
    required String text,
  }) async {
    premiumChoices++;
    return premiumUnlocked;
  }

  /// How many options the drawer offered, in order.
  final List<int> optionCounts = <int>[];

  @override
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId) async {
    choiceCount++;
    optionCounts.add(options.length);
    // Every choice must name the conversation it belongs to, otherwise the
    // drawer can show up in a different chat than the one that asked.
    expect(threadId, isNotEmpty);
    choiceThreads.add(threadId);
    // Two options that answer the same message in opposite directions means a
    // conditional option was let through when its condition was false — which
    // is what `@choice_if flag == true` did while the parser ate the operator.
    final Set<String> texts = <String>{};
    for (final NtbNode option in options) {
      final String text = option.param('text');
      expect(texts.add(text), isTrue,
          reason: 'the same reply was offered twice: $text');
    }
    // Dismissing (null) parks the interpreter, which ends the walk cleanly.
    if (_stuck || choiceCount > 200) {
      _stuck = true;
      return null;
    }
    // A multimedia-owned run must exercise a locked branch at least once;
    // alternating first/last happened to choose the free reply at both paid
    // choices, so the test claimed to cover the branch without ever entering it.
    if (premiumUnlocked) {
      final int locked =
          options.indexWhere((NtbNode option) => option.name == 'choice_locked');
      if (locked >= 0) return options[locked];
    }
    // Alternate between the first and last option so both the forward path and
    // the branch tails get exercised across the passes.
    return choiceCount.isEven ? options.first : options.last;
  }

  @override
  void onFault(String message) {
    faults.add(message);
    if (message.contains('NO AVAILABLE OPTIONS')) choicesSkipped.add(message);
  }

  @override
  Future<void> waitForPlayerInput(String prompt) async => inputs++;

  @override
  bool get isMuted => false;

  @override
  PlayerProfile get profile => const PlayerProfile(
        playerName: 'Rae',
        gender: PlayerGender.female,
      );

  @override
  String get currentTime => '03:14';

  @override
  StoryClockWindow? get sceneWindow => null;

  @override
  String interpolate(String text) {
    final String name = profile.playerName;
    // Same pipeline as GameStateNotifier.interpolate: tokens, then markup.
    return NtbMarkup.clean(text
        .replaceAll('{player_name}', name)
        .replaceAll('{they}', profile.gender.pronounThey)
        .replaceAll('{them}', profile.gender.pronounThem)
        .replaceAll('{their}', profile.gender.pronounTheir)
        .replaceAll('{bro_sis}', profile.gender.broSis));
  }
}

/// Real file loader so the test parses the shipping scripts, not a fixture.
Future<NtbProgram> _parseRealEpisode() {
  final NtbParser parser = NtbParser(
    assetLoader: (String path) async => File(path).readAsString(),
  );
  return parser.parseEpisode();
}

/// Runs the episode with a hard instruction budget so a control-flow bug fails
/// the test instead of hanging CI.
Future<_RecordingRuntime> _play({
  bool premiumUnlocked = false,
  String puzzleResult = 'success',
}) async {
  final NtbProgram program = await _parseRealEpisode();
  final _RecordingRuntime runtime = _RecordingRuntime(
    premiumUnlocked: premiumUnlocked,
    puzzleResult: puzzleResult,
  );
  // What the controller does between building the interpreter and running it
  // (`initialVariables` from the save, then the economic entitlement on top):
  // reproduced here, because the script's own preamble sets the flag false and
  // a read-through without this makes the free run and the paid run the same.
  final NtbInterpreter interpreter = NtbInterpreter(
    program: program,
    runtime: runtime,
    // Pacing is a divisor (`seconds / paceMultiplier`), so the delays collapse
    // to ~0 instead of stretching: a full read-through runs in milliseconds.
    paceMultiplier: 10000,
  );
  interpreter.setMultimediaOwned(runtime.premiumUnlocked);

  // `run()` returns whenever it needs the player; keep going until the script
  // ends, the interpreter parks, or the budget is exhausted.
  for (int i = 0; i < 400; i++) {
    await interpreter.run();
    if (runtime.ended) break;
    final InterpreterStatus status = interpreter.status;
    if (status == InterpreterStatus.ended) break;
    if (status == InterpreterStatus.paused || status == InterpreterStatus.idle) break;
    if (status == InterpreterStatus.awaitingChoice ||
        status == InterpreterStatus.awaitingInput) {
      interpreter.resume();
      continue;
    }
    break;
  }
  return runtime;
}

void main() {
  group('player reply interpolation', () {
    test('the sent bubble uses the chosen profile name', () async {
      const String source = '''
:: start
@choice id="kathy_intro"
  @reply text="Hi. I'm {player_name}"
''';
      final NtbProgram program = NtbParser().parseSource(source);
      final _RecordingRuntime runtime = _RecordingRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();

      final List<ChatMessage> replies = runtime.messages
          .where((ChatMessage message) =>
              message.messageType == MessageType.playerReply)
          .toList();
      expect(replies, hasLength(1));
      expect(replies.single.senderId, 'player');
      expect(replies.single.bodyText, "Hi. I'm Rae");
    });
  });

  // The read-through exercises ~3,000 instructions in five passes.
  group('Episode 1 playthrough (real scripts)', () {
    test('no conversation goes quiet for more than 30 bubbles', () async {
      // Asked for: many small reply moments rather than forty bubbles and then
      // one decision.
      //
      // Measured per thread, not per part. A thread switch is its own pause —
      // Kai's goodbye running into Kathy's DM is not a silent conversation —
      // and the paid file drops are deliberately back to back, so counting them
      // together would report a problem that a player never experiences.
      const int limit = 30;
      final List<String> offenders = <String>[];

      // Every installed script, discovered rather than listed: episode two must
      // be covered by this check the day its files are appended, not the day
      // someone remembers to add it here.
      final List<String> scripts = AppConfig.allScripts;
      for (int index = 0; index < scripts.length; index++) {
        final List<String> lines = File(scripts[index]).readAsLinesSync();
        final int part = index + 1;
        final Map<String, int> run = <String, int>{};
        for (final String line in lines) {
          final String t = line.trim();
          if (t.isEmpty) continue;
          if (t.startsWith('@choice ')) {
            run.clear();
            continue;
          }
          if (t.startsWith('@message') ||
              t.startsWith('@image') ||
              t.startsWith('@video') ||
              t.startsWith('@audio')) {
            final RegExpMatch? chat = RegExp(r'chat="([^"]+)"').firstMatch(t);
            if (chat == null) continue;
            final String thread = chat.group(1)!;
            final int next = (run[thread] ?? 0) + 1;
            run[thread] = next;
            if (next > limit) {
              offenders.add('part $part, $thread: $next bubbles without a reply');
              run[thread] = 0;
            }
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason: 'a conversation this long with nobody speaking as the player is '
            'the thing that was reported: ${offenders.take(5).toList()}',
      );
    });

    test('parses all four parts into one program', () async {
      final NtbProgram program = await _parseRealEpisode();
      expect(program.partStartIndex.keys, containsAll(<int>[1, 2, 3, 4]));
      expect(program.instructions.length, greaterThan(1000));
      // Not a magic number: the point is that every part contributes scenes.
      expect(program.sceneIndex.length, greaterThan(38));
      // Part ordering is strictly increasing.
      final List<int> starts = program.partStartIndex.values.toList()..sort();
      expect(starts.first, 0);
      expect(starts, orderedEquals(starts.toSet().toList()));
    });

    test('morning photo and breakfast lines match the scene', () async {
      final NtbProgram program = await _parseRealEpisode();
      final NtbNode photo = program.instructions.singleWhere(
        (NtbNode node) => node.name == 'image' && node.param('id') == 'm009',
      );
      expect(photo.param('sender'), 'abigail');
      expect(photo.param('file'), 'img_maya_pier_selfie.jpg');

      final NtbNode photoChoice = program.instructions.singleWhere(
        (NtbNode node) =>
            node.name == 'choice' && node.param('id') == 'ack_p1_b',
      );
      expect(
        program.instructions.indexOf(photo),
        lessThan(program.instructions.indexOf(photoChoice)),
      );
      expect(
        photoChoice.children.map((NtbNode node) => node.param('text')),
        orderedEquals(<String>[
          'you do. a dandelion',
          'Maya, you look frozen',
        ]),
      );

      final NtbNode photoFollowUp = program.instructions.singleWhere(
        (NtbNode node) => node.param('id') == 'm009a_1',
      );
      expect(photoFollowUp.param('text'), 'told you. messy, but fine');

      final NtbNode snackChoice = program.instructions.singleWhere(
        (NtbNode node) =>
            node.name == 'choice' && node.param('id') == 'ack_p1_o',
      );
      expect(
        snackChoice.children.single.param('text'),
        'Maya, snacks are not breakfast',
      );
      final NtbNode snackReply = program.instructions.singleWhere(
        (NtbNode node) => node.param('id') == 'm016_3',
      );
      expect(snackReply.param('sender'), 'jessica');
      expect(snackReply.param('text'), 'snacks are breakfast if you\'re tired');
    });

    test('Abigail asks Kathy about taking photos outside', () async {
      final NtbProgram program = await _parseRealEpisode();
      final List<NtbNode> questionNodes = program.instructions
          .where((NtbNode node) => node.param('id') == 'm046a_1')
          .toList();
      expect(questionNodes, hasLength(1));
      final NtbNode question = questionNodes.single;
      expect(question.name, 'message');
      expect(question.param('sender'), 'abigail');

      final int questionIndex = program.instructions.indexOf(question);
      expect(questionIndex, greaterThan(0));
      final NtbNode typing = program.instructions[questionIndex - 1];
      expect(typing.name, 'typing');
      expect(typing.param('character'), 'abigail');
      expect(typing.param('duration'), '3');

      final NtbNode answer = program.instructions.singleWhere(
        (NtbNode node) => node.param('id') == 'm046a_2',
      );
      expect(answer.param('sender'), 'kathy');
    });

    test('Abigail shares the flower photo after the path permission', () async {
      final NtbProgram program = await _parseRealEpisode();
      final int permissionIndex = program.instructions.indexWhere(
        (NtbNode node) => node.param('id') == 'm046a_2',
      );
      final int contextIndex = program.instructions.indexWhere(
        (NtbNode node) => node.param('id') == 'm054_path_context',
      );
      final int photoIndex = program.instructions.indexWhere(
        (NtbNode node) => node.name == 'image' && node.param('id') == 'm054',
      );
      final int reactionIndex = program.instructions.indexWhere(
        (NtbNode node) =>
            node.name == 'react_message' && node.param('target') == 'm054',
      );
      final int windowIndex = program.instructions.indexWhere(
        (NtbNode node) => node.param('id') == 'm053_1',
      );

      expect(permissionIndex, greaterThanOrEqualTo(0));
      expect(contextIndex, greaterThan(permissionIndex));
      expect(photoIndex, greaterThan(contextIndex));
      expect(reactionIndex, greaterThan(photoIndex));
      expect(windowIndex, greaterThan(reactionIndex));

      final NtbNode context = program.instructions[contextIndex];
      expect(context.name, 'message');
      expect(context.param('sender'), 'abigail');
      expect(context.param('text'), 'found these along the path');

      final NtbNode photo = program.instructions[photoIndex];
      expect(photo.param('chat'), 'group_island');
      expect(photo.param('sender'), 'abigail');
      expect(photo.param('file'), 'img_abigail_red_flowers.jpg');
      expect(photo.param('caption'), 'red flowers all over a rusty fence');

      final NtbNode reaction = program.instructions[reactionIndex];
      expect(reaction.param('sender'), 'maya');
      expect(reaction.param('emoji'), '❤️');
    });

    test('every @goto target resolves to a scene label', () async {
      final NtbParser parser = NtbParser(
        assetLoader: (String path) async => File(path).readAsString(),
      );
      final NtbProgram program = await parser.parseEpisode();
      expect(parser.warnings.where((String w) => w.contains('goto')), isEmpty);

      final Set<String> labels = program.sceneIndex.keys.toSet();
      int gotos = 0;
      for (final NtbNode node in program.instructions) {
        if (node.name != 'goto') continue;
        gotos++;
        final String target = node.param('label', node.freeArgs).trim();
        expect(labels, contains(target), reason: 'line ${node.lineNumber} → $target');
      }
      // A literal here rotted the moment the scripts grew. What matters is that
      // the walk actually exercised jumps, not how many there happen to be.
      expect(gotos, greaterThan(68));
    });

    test('plays from the first scene to the stinger without premium', timeout: const Timeout(Duration(minutes: 4)), () async {
      final _RecordingRuntime run = await _play();
      // Every typing beat must name a sender: an anonymous one is what the
      // player saw as "Someone is typing" in the group thread.
      expect(
        run.typingCharacters.where((String c) => c.trim().isEmpty),
        isEmpty,
        reason: 'typing beats without a sender',
      );

      expect(run.messages, isNotEmpty, reason: 'no dialogue was emitted');

      final List<ChatMessage> photoQuestions = run.messages
          .where((ChatMessage message) =>
              message.bodyText == 'can I take photos outside, Kathy?')
          .toList();
      expect(photoQuestions, hasLength(1),
          reason: 'the photo request should be sent once by the player');
      final ChatMessage photoQuestion = photoQuestions.single;
      expect(photoQuestion.scriptMessageId, 'm046a_1');
      expect(photoQuestion.messageType, MessageType.text);
      expect(photoQuestion.senderId, 'abigail');
      expect(photoQuestion.threadId, 'group_island');
      final List<ChatMessage> kathyPhotoAnswers = run.messages
          .where((ChatMessage message) =>
              message.scriptMessageId == 'm046a_2')
          .toList();
      expect(kathyPhotoAnswers, hasLength(1));
      expect(photoQuestion.sequenceOrder,
          lessThan(kathyPhotoAnswers.single.sequenceOrder));

      expect(run.choiceCount, greaterThan(10), reason: 'choices never fired');
      expect(run.scenes.length, greaterThan(20),
          reason: 'too few scenes visited (${run.scenes.length})');
      expect(
        run.ended || run.endTitle != null || run.scenes.length > 25,
        isTrue,
        reason: 'walk stalled after ${run.scenes}',
      );

      // Content sanity: no unresolved script tokens leaked into the UI.
      for (final ChatMessage message in run.messages) {
        expect(message.bodyText, isNot(contains('{player_name}')));
        expect(message.bodyText, isNot(contains('{they}')));
        expect(message.bodyText, isNot(contains('{them}')));
        expect(message.bodyText, isNot(contains('{their}')));
        expect(message.bodyText, isNot(contains('{bro_sis}')));
        // Script-export markup leaked into a bubble once; never again.
        expect(message.bodyText, isNot(contains('【')));
        expect(message.bodyText, isNot(contains('canonical_name')));
        expect(message.bodyText, isNot(contains('entity-')));
      }
      expect(
        run.messages.any((ChatMessage m) => m.bodyText.contains('Rae')),
        isTrue,
        reason: 'player name was never interpolated',
      );
    });

    test('the decryption tool answers the branch the player earned',
        timeout: const Timeout(Duration(minutes: 4)), () async {
      // `@custom launch_hacking_tool` → `@set puzzle_result` → `@if
      // puzzle_result == ...` → `@set hack_1_success` → the whole next scene.
      // Every one of those assignments was being dropped, so the story never
      // learned what the tool did and always played the branch for a missing
      // variable.
      final _RecordingRuntime fixed = await _play();
      expect(fixed.puzzles, greaterThan(0), reason: 'the tool never launched');
      expect(
        fixed.puzzleFiles,
        contains('vid_abigail_corrupted_01.mp4'),
        reason: 'the script target file did not reach the tool',
      );
      final List<String> fixedBodies =
          fixed.messages.map((ChatMessage m) => m.bodyText).toList();
      expect(
        fixedBodies.any((String b) =>
            b.toLowerCase().contains('frame 03 of 04') &&
            b.toLowerCase().contains('fixed')),
        isTrue,
        reason: 'the recovered-frame branch never played on a success',
      );
      expect(
        fixedBodies.any((String b) => b.contains('PARTIAL FIX')),
        isFalse,
        reason: 'a success played the packet-loss branch as well',
      );
      // And the player's reply must match what happened: no claiming a fix
      // when the decrypt failed.
      expect(
        fixedBodies.any((String b) => b.toLowerCase().contains('i fixed it')),
        isTrue,
      );

      final _RecordingRuntime failed = await _play(puzzleResult: 'fail');
      final List<String> failedBodies =
          failed.messages.map((ChatMessage m) => m.bodyText).toList();
      expect(
        failedBodies.any((String b) => b.contains('PARTIAL FIX')),
        isTrue,
        reason: 'a failed decrypt still played the success branch',
      );
      expect(
        failedBodies.any((String b) => b.toLowerCase().contains('i fixed it')),
        isFalse,
        reason: 'the player could claim a fix that never happened',
      );
      expect(
        failedBodies.any((String b) => b.toLowerCase().contains('signal destroyed it')),
        isTrue,
        reason: 'the honest reply was never offered after a failed decrypt',
      );
    });

    test('a free run sees the package sample and is told the rest is locked',
        timeout: const Timeout(Duration(minutes: 4)), () async {
      // The whole pack used to be invisible to everyone: the flag was seeded
      // false and never set true, so `@if multimedia_package_owned == true`
      // skipped for buyers too. Free players must now get the sample *and* the
      // notice, and buyers must get the rest and no notice.
      final _RecordingRuntime free = await _play();
      final List<EvidenceItem> freeSample =
          free.filed.where((EvidenceItem e) => e.fromSample).toList();
      expect(freeSample, isNotEmpty,
          reason: 'a free player got none of the package sample');
      expect(free.packageLocks, isNotEmpty,
          reason: 'the free run was never told the rest needs the pack');
      // The free sample is both filed and sent: the image is a real message in
      // Abigail's DM, not a vault-only item that appears from nowhere.
      final List<ChatMessage> sampleBubbles = free.messages
          .where((ChatMessage m) => m.scriptMessageId == 'mm_p1_f2_img')
          .toList();
      expect(sampleBubbles, hasLength(1),
          reason: 'the free sample image never arrived in chat');
      final ChatMessage sampleBubble = sampleBubbles.single;
      expect(sampleBubble.threadId, 'dm_abigail');
      expect(sampleBubble.messageType, MessageType.image);
      expect(sampleBubble.mediaFile, 'img_abigail_exif_pack.jpg');
      expect(
        freeSample.any((EvidenceItem e) => e.imageAsset == sampleBubble.mediaFile),
        isTrue,
        reason: 'the visible sample bubble and its sample file are no longer linked',
      );

      final _RecordingRuntime paid = await _play(premiumUnlocked: true);
      expect(paid.filed.length, greaterThan(free.filed.length),
          reason: 'buying the pack added nothing to the file');
      // The sample is free for everyone, buyers included — what changes is that
      // the paid run also files the finds that are actually said out loud.
      final Set<String> paidBubbles = paid.messages
          .map((ChatMessage m) => m.mediaFile ?? '')
          .toSet();
      expect(
        paid.filed.where((EvidenceItem e) =>
            !e.fromSample && paidBubbles.contains(e.imageAsset)),
        isNotEmpty,
        reason: 'the paid run filed no find that the story actually sent',
      );
      expect(paid.packageLocks, isEmpty,
          reason: 'a buyer was told content was withheld from them');
    });

    test('Kai sends the inlet chart as a bubble and files that same exhibit',
        timeout: const Timeout(Duration(minutes: 4)), () async {
      final _RecordingRuntime run = await _play();
      final List<ChatMessage> chartBubbles = run.messages
          .where((ChatMessage m) => m.scriptMessageId == 'm134_13')
          .toList();
      expect(chartBubbles, hasLength(1),
          reason: 'Kai filed a chart without sending it in chat');
      final ChatMessage chartBubble = chartBubbles.single;
      expect(chartBubble.threadId, 'dm_kai');
      expect(chartBubble.messageType, MessageType.image);
      expect(chartBubble.mediaFile, 'doc_kai_inlet_map.jpg');

      final List<EvidenceItem> chartExhibits = run.filed
          .where((EvidenceItem item) =>
              item.imageAsset == 'doc_kai_inlet_map.jpg')
          .toList();
      expect(chartExhibits, hasLength(1),
          reason: 'the sent chart was filed twice or not at all');
      expect(chartExhibits.single.evidenceId, 'ev_southwest_inlet');
      expect(chartExhibits.single.isMultimediaBonus, isFalse);
    });

    test('multimedia-owned run unlocks the premium branches', timeout: const Timeout(Duration(minutes: 4)), () async {
      final _RecordingRuntime locked = await _play();
      final _RecordingRuntime unlocked = await _play(premiumUnlocked: true);

      expect(unlocked.premiumChoices, greaterThan(0));
      // Owning the pack opens bonus scenes, so the unlocked run must not be
      // shorter than the coin-gated one.
      expect(
        unlocked.messages.length + unlocked.evidence.length,
        greaterThanOrEqualTo(locked.messages.length + locked.evidence.length),
      );
    });

    test('emits evidence, notifications and sound cues', timeout: const Timeout(Duration(minutes: 4)), () async {
      final _RecordingRuntime run = await _play();
      // Every typing beat must name a sender: an anonymous one is what the
      // player saw as "Someone is typing" in the group thread.
      expect(
        run.typingCharacters.where((String c) => c.trim().isEmpty),
        isEmpty,
        reason: 'typing beats without a sender',
      );
      // Surfaced in CI as a check notice so coverage is visible without logs.
      // ignore: avoid_print
      print('PLAYTHROUGH messages=${run.messages.length} choices=${run.choiceCount} '
          'scenes=${run.scenes.length} evidence=${run.evidence.length} '
          'pings=${run.notifications.length} sounds=${run.sounds.length} '
          'achievements=${run.achievements} premiumChoices=${run.premiumChoices} '
          'faults=${run.faults} skipped=${run.choicesSkipped} '
          'ended=${run.ended} endTitle=${run.endTitle} '
          'typed=${run.typingCharacters.length} '
          'choiceThreads=${run.choiceThreads.toSet().length}');
      // A walk that trips a script fault is not a pass, even if it reaches the
      // end: a dangling jump is exactly what a player sees as the story
      // skipping past them.
      expect(run.faults, isEmpty, reason: 'script faults: ${run.faults}');
      // Every @choice node in the scripts must actually reach the player. A
      // choice whose options are all gated out used to return null and let the
      // story walk on, which is exactly "it skipped my choice and the
      // characters kept talking".
      expect(run.choicesSkipped, isEmpty,
          reason: 'choices with no options: ${run.choicesSkipped}');
      // A choice must offer something: an empty drawer is the story talking to
      // itself.
      expect(run.optionCounts.every((int n) => n > 0), isTrue,
          reason: 'choice option counts: ${run.optionCounts}');
      expect(run.evidence, isNotEmpty, reason: '@add_evidence never fired');
      expect(run.notifications, isNotEmpty, reason: '@notification never fired');
      expect(run.sounds, isNotEmpty, reason: '@sound/@music never fired');
      expect(run.achievements, isNotEmpty, reason: '@unlock_achievement never fired');
    });
  });
}
