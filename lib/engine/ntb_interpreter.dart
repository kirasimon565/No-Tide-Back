import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/constants/asset_catalog.dart';
import '../core/util/story_clock.dart';
import '../models/chat_message.dart';
import '../models/chat_thread.dart';
import '../models/evidence_item.dart';
import '../models/ntb_ast_node.dart';
import '../models/player_profile.dart';
import 'ntb_expression.dart';

/// Hosts that want to know why the run parked, so the UI can say "she is
/// waiting for you in the DM" instead of a bare tap-to-continue veil.
///
/// Separate from [NtbRuntime] on purpose: a runtime that does not care (a test
/// driving a scene to its end) must not have to implement it.
abstract interface class ThreadEntryAware {
  void onWaitForThreadEntry(String threadId);
}

/// Everything the interpreter needs from the outside world (UI, audio,
/// haptics, persistence). Implemented by the Riverpod controller so the engine
/// stays free of widget code and is unit-testable.
abstract class NtbRuntime {
  /// Queue a message/thought/system line into the local mirror.
  void onMessage(ChatMessage message);

  /// Update a thread's presence, preview and unread badge.
  void onThreadUpdate(
    String threadId, {
    ThreadStatus? status,
    ChatMessage? message,
    /// Who is typing, when the script knows. A group thread has no single
    /// sender, so without this the indicator can only say "Someone".
    String? typingCharacter,
  });

  /// `@notification` — banner ping, possibly for a thread the player is not in.
  void onNotification({required String threadId, required String senderName, required String text});

  /// `@ui open`
  void onUiOpen(String threadId);

  /// `@environment` changes.
  void onEnvironment({
    String? time,
    String? location,
    String? weather,
    String? network,
  });

  /// `@image` / `@video` / `@audio` derived evidence: file notes are also
  /// vault entries when the multimedia package is owned.
  void onEvidence(EvidenceItem item);

  /// `@react_message`
  void onReaction({
    required String threadId,
    required String targetMessageId,
    required String senderId,
    required String emoji,
  });

  /// `@sound` (one-shot) and `@music` / `@stop_music`.
  void onSound(String file);
  void onMusic(String file, {bool loop = true, double volume = 0.5});
  void onStopMusic({double fadeOut = 1});

  /// `@vibration` and `@camera effect="shake" | "glitch"`.
  void onVibration(String pattern);
  void onCameraEffect(String effect, double duration);

  /// `@hallucination character="abigail" duration="5"` (Episode 2, spec §7).
  ///
  /// Concrete with an empty body, not abstract: six test runtimes implement
  /// [NtbRuntime] by hand, and a new abstract method would break every one of
  /// them for a directive their scripts never emit. Runtimes that care (the
  /// real one) override it.
  void onHallucination(String character, double durationSeconds) {}

  /// `@hallucination character="abigail" clear="true"` (Episode 2, spec §7):
  /// ends a running hallucination beat immediately (timer + ring + glitch)
  /// instead of letting the `duration=` timer expire. Concrete like
  /// [onHallucination] so hand-written test runtimes keep compiling.
  void onClearHallucination() {}

  /// `@thought floating="true" text="…"` (spec §9): bypasses the chat UI
  /// entirely — no thread line is written.
  void onFloatingThought(String text) {}

  /// `@location character="abigail" location="Sub-Level B" time="01:15 AM"`
  /// (spec §4): where a character was last seen, for headers and dossiers.
  void onCharacterLocation(String character, String location, String time) {}

  /// `@show_text` / `@fade_in` / `@fade_out`.
  void onShowText(String text, double duration);
  void onFade({required bool toBlack, double duration = 1});

  /// `@network request` / `@network response` terminal readout.
  void onNetwork({String? request, String? response});

  /// Persist a checkpoint (`@autosave`, choice resolution, scene change).
  void onCheckpoint({required int instructionPointer, required String sceneLabel, bool force = false});

  /// Eight lines of a Multimedia Package find were withheld from a player
  /// without the pack. Once per part, so the offer appears where the player is
  /// reading instead of only in a store sheet they never open.
  void onPackageLocked(String part);

  /// `@unlock_achievement`
  void onAchievement(String id, String title, String description);

  /// `@end_scene`
  void onEndScene(String title, String? nextEpisode);

  /// `@custom action="launch_hacking_tool"` → returns "success" | "fail".
  Future<String> onLaunchHackingTool({
    required String puzzleId,
    required String difficulty,
    required String targetFile,
  });

  /// `@custom action="database_lookup"`
  void onDatabaseLookup(String query);

  /// Gate for `@choice_locked`. Returns `true` when the free-mode build includes
  /// it, the Multimedia Package is owned, or enough coins were spent.
  Future<bool?> requestPremiumUnlock({required String choiceId, required int cost, required String text});

  /// Choice drawer. Returns the chosen node, or null when the script must
  /// simply halt (end of content).
  /// [threadId] is the conversation the choice belongs to: the drawer must not
  /// appear over a different DM.
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId);

  /// Pause until the player taps a chosen reply.
  Future<void> waitForPlayerInput(String prompt);

  bool get isMuted;

  PlayerProfile get profile;

  /// Current in-game clock (from `@environment time=`), stamped on messages.
  String get currentTime;

  /// The working window for the scene now playing, measured by the interpreter.
  ///
  /// The runtime no longer invents a stamp per bubble — it asks the scene. The
  /// window is null before the first `@environment`, which is when the old
  /// fixed-step fallback is still the right answer.
  StoryClockWindow? get sceneWindow;

  /// Dynamic string interpolation for {player_name}, {they}, {them},
  /// {their} and {bro_sis}.
  String interpolate(String text);

  /// A script defect the player would otherwise experience as the story
  /// stopping for no reason (a jump to a scene that does not exist, for
  /// example). Reported on the game screen instead of vanishing into a log the
  /// player cannot see.
  void onFault(String message);
}

enum InterpreterStatus { idle, running, awaitingChoice, awaitingInput, awaitingPuzzle, ended, paused }

/// Executes a linked [NtbProgram] instruction by instruction.
///
/// The interpreter is deliberately a *pull* state machine: [run] loops until it
/// hits something that needs the player, then returns. This keeps Riverpod in
/// charge of ownership and makes save/resume trivial (resume = run(index)).
class NtbInterpreter {
  NtbInterpreter({
    required this.program,
    required this.runtime,
    this.localize,
    Map<String, dynamic>? initialVariables,
    int startIndex = 0,
    this.paceMultiplier = 1.0,
    String? initialThread,
  })  : _variables = <String, dynamic>{
          ...GameSaveStateDefaults.variables,
          ...?initialVariables,
        },
        _index = startIndex,
        // A resumed run starts mid-scene: no `@ui open` has run yet on this
        // pass, so without a seed the first `@thought` or `@choice` before the
        // next `chat=` line would land in the group.
        _currentThread = initialThread,
        // Where a cold start actually is, before a single line has run.
        _lastPart = program.partForIndex(startIndex),
        _sceneLabel = program.length == 0
            ? 'ep1_start'
            : program.sceneForIndex(startIndex) {
    // A resumed run starts *inside* a scene, so it never reads that scene's
    // `@environment` — and without this it fell back to the flat per-message step,
    // which is the drift coming back for every player who closed the app. Rebuild
    // the window from the anchor the run resumed under, counting the bubbles before
    // the pointer as already delivered.
    final int anchor = _anchorAtOrBefore(startIndex);
    if (anchor >= 0) {
      final NtbNode node = program.instructions[anchor];
      if (node.name == 'environment' && node.param('time').isNotEmpty) {
        _openWindow(node.param('time'), anchor);
      }
    }
  }

  final NtbProgram program;
  final NtbRuntime runtime;

  /// Resolves the interpreter's own sentences (presence announcements,
  /// the fallback end title) in the reader's language. The provider
  /// passes its current locale's formatter; null keeps the English
  /// originals for headless runs.
  final String Function(String key, Map<String, Object?> args)? localize;

  String _presence(String key, Map<String, Object?> args) {
    final String Function(String, Map<String, Object?>)? localizer = localize;
    if (localizer != null) return localizer(key, args);
    String out = switch (key) {
      'presence.offline_one' => '{name} went offline.',
      'presence.offline_two' => '{a} and {b} went offline.',
      'presence.offline_many' =>
        'the relay went quiet. {n} of them are offline.',
      'presence.offline_dm' =>
        '{name} went offline. Your chat with {name} is quiet.',
      'episode.end_title_fallback' => 'END OF EPISODE',
      _ => key,
    };
    args.forEach((String name, Object? value) {
      out = out.replaceAll('{$name}', '$value');
    });
    return out;
  }

  /// 1.0 = authored pacing. The reader offers 1x / 2x / instant.
  double paceMultiplier;

  /// Lifecycle pause (spec: Quick Settings pull-down / app switch freezes
  /// the chat stream). While paused, [_wait] holds at the gate: typing
  /// indicators freeze and no further lines are delivered until resume.
  bool _paused = false;
  Completer<void>? _resumeCompleter;

  /// Jitter source for [messageTypingDelay]; unseeded in production.
  final math.Random _typingRandom = math.Random();

  /// Whether the interpreter is currently frozen by lifecycle pause.
  bool get isPaused => _paused;

  /// Freeze or resume story time. Idempotent; safe to call from the app
  /// lifecycle observer (inactive/paused -> true, resumed -> false).
  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (!paused) {
      _resumeCompleter?.complete();
      _resumeCompleter = null;
    }
  }

  final Map<String, dynamic> _variables;
  int _index;

  /// The conversation the script is currently writing in.
  ///
  /// `@typing character="maya"` carries no `chat=` in the group scenes, and the
  /// old default (`dm_maya`) put the indicator in her private chat while the
  /// group bubble was being written — the bleed the player reported. The
  /// interpreter follows the last thread it wrote to instead.
  String? _currentThread;

  void _enterThread(String threadId) {
    _currentThread = threadId;
    _writtenSection = _section++;
  }

  /// Increases each time the script picks a conversation, so `@ui open` and a
  /// `chat=` attribute can be ordered against each other. See [_implicitThread].
  int _section = 0;

  /// The entitlement, read from the economy at launch and at every checkpoint
  /// rather than trusted from the save file — the save's copy of the flag is
  /// refreshed by the controller now, but the economy is the truth.
  bool get multimediaOwned => _variables['multimedia_package_owned'] == true;
  bool _running = false;
  bool _stopRequested = false;
  InterpreterStatus _status = InterpreterStatus.idle;
  String? _pendingChoiceId;

  /// How many times each choice node has been asked during the current walk,
  /// keyed by source line. Used to break a branch that loops onto its own
  /// question instead of spinning forever.
  final Map<int, int> _askedChoices = <int, int>{};
  String _sceneLabel;



  Map<String, dynamic> get variables => Map<String, dynamic>.unmodifiable(_variables);
  int get instructionPointer => _index;
  InterpreterStatus get status => _status;
  String get sceneLabel => _sceneLabel;
  String? get pendingChoiceId => _pendingChoiceId;

  /// Exposed so the UI can echo trust/flag changes in the debug drawer.
  Object? variable(String key) => _variables[key];

  void requestStop() {
    _stopRequested = true;
    // Wake a pause-gated _wait too: a run frozen by the lifecycle pause
    // must still exit on stop instead of suspending on the gate forever.
    _paused = false;
    _resumeCompleter?.complete();
    _resumeCompleter = null;
  }

  void _set(String key, Object? value) {
    // The entitlement belongs to the economy, not to the script. Part 1's
    // preamble sets this false, and it used to run *after* the controller had
    // seeded the real value from Firestore — so a paying player was reset to
    // "does not own the pack" on the first instruction of the episode, and the
    // whole Multimedia Package skipped itself. Only the runtime may write it.
    if (key == 'multimedia_package_owned') return;
    _variables[key] = value;
  }

  /// Re-seeds the entitlement mid-run: a purchase made while the episode is
  /// playing opens the rest of the current part immediately.
  void setMultimediaOwned(bool owned) {
    _variables['multimedia_package_owned'] = owned;
  }

  /// Resume after a UI state change (choice made, puzzle finished, tap).
  void resume() {
    _status = InterpreterStatus.running;
  }

  // ---------------------------------------------------------------------------
  // Main loop
  // ---------------------------------------------------------------------------

  Future<void> run() async {
    // Stop is terminal for this interpreter instance. Resetting the flag here
    // let a deferred `_drive()` restart a run after account teardown had already
    // requested cancellation.
    if (_running || _stopRequested) return;
    _running = true;
    _status = InterpreterStatus.running;
    _askedChoices.clear();

    try {
      while (_index < program.instructions.length && !_stopRequested) {
        final NtbNode node = program.instructions[_index];

        // Anyone queued from the previous line is spoken for before the script moves
        // on: a run of `@offline`s collapses into one banner, and anything else ends
        // the run of them. See [_flushDepartures].
        if (_departures.isNotEmpty && !_isDeparture(node)) {
          await _flushDepartures();
          if (_stopRequested) break;
        }

        _lastPart = node.partNumber;

        if (node.isSceneLabel) {
          _sceneLabel = node.sceneLabel;
          _variables['current_part'] = node.partNumber;
          _variables['current_scene'] = node.sceneLabel;
          runtime.onCheckpoint(
            instructionPointer: _index,
            sceneLabel: node.sceneLabel,
          );
          _index++;
          continue;
        }

        int? jump = await _execute(node);
        if (_stopRequested) break;

        if (jump != null) {
          _index = jump;
          continue;
        }

        if (_status == InterpreterStatus.running) {
          _index++;
        } else {
          // Blocked: the runtime kicked off a UI interaction (choice, puzzle,
          // tap-to-continue). Stop looping; the caller resumes with run().
          break;
        }
      }
    } finally {
      // The loop can exit on a hold, a choice, a fault or the end of the script with
      // departures still queued. Saying them here keeps the last thing the script did
      // from being invisible.
      //
      // Guarded so the common case adds no `await` at all: an await here would put a
      // microtask between the last line and `run()` completing, for every run in the
      // game, whether or not anybody went home.
      if (_departures.isNotEmpty && !_stopRequested) {
        await _flushDepartures();
      } else if (_stopRequested) {
        _departures.clear();
      }
      _running = false;
      if (_stopRequested) {
        _status = InterpreterStatus.paused;
        _pendingChoiceId = null;
      } else if (_index >= program.instructions.length) {
        _status = InterpreterStatus.ended;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Instruction dispatch
  // ---------------------------------------------------------------------------

  /// Returns a jump target when the instruction changes control flow.
  Future<int?> _execute(NtbNode node) async {
    switch (node.name) {
      // ---------------------------------------------------------------- state
      case 'set':
        _setNode(node);
        return null;

      case 'if':
        return _enterIfChain(node);

      case 'elseif':
      case 'else':
        // A branch is chosen up-front by _enterIfChain; if we get here while a
        // branch is already running we jump past the rest of the chain.
        return _skipToChainEnd(node);

      case 'endif':
        return null;

      case 'goto':
        return _jump(node.param('label', node.freeArgs).trim());

      // --------------------------------------------------------------- chat
      case 'message':
        await _executeMessage(node);
        return null;

      case 'thought':
        await _executeThought(node);
        return null;

      case 'system_message':
        await _executeSystem(node);
        return null;

      case 'image':
      case 'video':
      case 'audio':
        await _executeMedia(node);
        return null;

      case 'typing':
        await _executeTyping(node);
        return null;

      // ---------------------------------------------------------- free sample
      case 'package_notice':
        // The script's free sample has just ended; the rest of this part is
        // behind the pack. Buyers are never told, because nothing is withheld
        // from them.
        if (!multimediaOwned) {
          runtime.onPackageLocked(
            node.param('part', _variables['current_part'].toString()),
          );
        }
        return null;

      case 'delay':
        await _wait(node.doubleParam('seconds', 1));
        return null;

      case 'notification':
        await _executeNotification(node);
        return null;

      case 'react_message':
        runtime.onReaction(
          threadId: _threadFor(node.param('chat', node.param('thread'))),
          targetMessageId: node.param('target'),
          senderId: node.param('sender', 'abigail'),
          emoji: node.param('emoji', '❤'),
        );
        return null;

      case 'ui':
        if (node.has('open')) {
          _variables['current_chat'] = node.param('open');
          _enterThread(node.param('open'));
          // `_enterThread` counted the move; this line's own mark is the one that
          // says the script *opened* a conversation rather than writing into one.
          _openSection = _writtenSection;
          // `@ui open` is the script walking the player into the conversation,
          // so it counts as read — unlike a `@message`, which merely writes
          // into a thread. That distinction is the whole gate.
          _enteredThreads.add(node.param('open'));
          runtime.onUiOpen(node.param('open'));
        }
        return null;

      case 'online':
      case 'offline':
        await _executePresence(node);
        return null;

      case 'environment':
        final String? time = node.has('time') ? node.param('time') : null;
        if (time != null && time.isNotEmpty) _openWindow(time, _index);
        runtime.onEnvironment(
          time: time,
          location: node.has('location') ? node.param('location') : null,
          weather: node.has('weather') ? node.param('weather') : null,
          network: node.has('network') ? node.param('network') : null,
        );
        return null;

      case 'character':
        // Metadata only: characters are seeded by the app shell.
        return null;

      case 'add_evidence':
        _executeAddEvidence(node);
        return null;

      // -------------------------------------------------------------- audio
      case 'sound':
        if (!runtime.isMuted) runtime.onSound(node.param('file'));
        return null;

      case 'music':
        if (!runtime.isMuted) {
          runtime.onMusic(
            node.param('file'),
            loop: node.boolParam('loop', true),
            volume: node.doubleParam('volume', 0.5),
          );
        }
        return null;

      case 'stop_music':
        runtime.onStopMusic(fadeOut: node.doubleParam('fade_out', 1));
        return null;

      // ------------------------------------------------------------ hardware
      case 'vibration':
        runtime.onVibration(node.param('pattern', 'short'));
        return null;

      case 'camera':
        runtime.onCameraEffect(
          node.param('effect', 'shake'),
          node.doubleParam('duration', 1),
        );
        return null;

      case 'hallucination':
        // Episode 2 glitch beat (spec §7). Fire-and-forget: the effect lives
        // for `duration=` seconds on the host, the script carries on — a
        // hallucination that paused the story to be looked at would stop
        // being one. `clear="true"` ends the beat now (episode_02_part_2
        // uses it when Abigail comes back to herself) instead of starting
        // a fresh one.
        if (node.boolParam('clear', false)) {
          runtime.onClearHallucination();
          return null;
        }
        runtime.onHallucination(
          node.param('character'),
          node.doubleParam('duration', 5),
        );
        return null;

      case 'location':
        // `@location character="…" location="…" time="…"`. `place=` is
        // accepted as the location key because the spec's own examples use
        // both spellings across sections; last-seen reads either.
        runtime.onCharacterLocation(
          node.param('character'),
          node.param('location', node.param('place')),
          node.param('time'),
        );
        return null;

      // --------------------------------------------------------------- flow
      case 'choice':
        return await _executeChoice(node);

      case 'wait_input':
        _status = InterpreterStatus.awaitingInput;
        runtime.onCheckpoint(
          instructionPointer: _index,
          sceneLabel: _sceneLabel,
          force: true,
        );
        await runtime.waitForPlayerInput(node.param('prompt'));
        if (_stopRequested) return null;
        _status = InterpreterStatus.running;
        // The checkpoint made before the hold is what makes CONTINUE show the
        // same tap gate if the app closes while waiting. Once the player taps,
        // advance the durable pointer too, or an immediate close asks them to
        // tap that gate a second time on resume.
        runtime.onCheckpoint(
          instructionPointer: _index + 1,
          sceneLabel: program.sceneForIndex(_index + 1),
          force: true,
        );
        return null;

      case 'custom':
        return await _executeCustom(node);

      case 'network':
        runtime.onNetwork(
          request: node.has('request') ? node.param('request') : null,
          response: node.has('response') ? node.param('response') : null,
        );
        return null;

      case 'autosave':
        _variables['save_slot'] = node.param('slot', 'active');
        runtime.onCheckpoint(
          instructionPointer: _index,
          sceneLabel: _sceneLabel,
          force: true,
        );
        return null;

      case 'unlock_achievement':
        runtime.onAchievement(
          node.param('id'),
          node.param('title'),
          node.param('description'),
        );
        return null;

      case 'fade_in':
        runtime.onFade(toBlack: false, duration: node.doubleParam('duration', 1));
        return null;

      case 'fade_out':
        runtime.onFade(toBlack: true, duration: node.doubleParam('duration', 1));
        await _wait(node.doubleParam('duration', 1));
        return null;

      case 'show_text':
        runtime.onShowText(
          node.param('text'),
          node.doubleParam('duration', 3),
        );
        await _wait(node.doubleParam('duration', 3));
        return null;

      case 'end_scene':
        _status = InterpreterStatus.ended;
        _variables['episode_complete'] = true;
        // This episode's ending is live. A mark left by the hand-off that *opened*
        // this episode stops being true here, so the next finished chapter can hand
        // off in its turn.
        _variables.remove('hand_off_from_episode');
        runtime.onCheckpoint(
          instructionPointer: _index,
          sceneLabel: _sceneLabel,
          force: true,
        );
        runtime.onEndScene(
          node.param(
            'title',
            _presence('episode.end_title_fallback', const <String, Object?>{}),
          ),
          node.has('next_episode') ? node.param('next_episode') : null,
        );
        return null;

      default:
        debugPrint('[ntb] unhandled directive @${node.name} '
            '(part ${node.partNumber}:${node.lineNumber})');
        return null;
    }
  }

  /// The part of the line the interpreter last executed.
  ///
  /// The save needs this and cannot take it from `current_part`. That variable is
  /// only assigned when the interpreter *executes a scene label*, so a run that has
  /// just been constructed at a restored pointer — the cold-start path — reports the
  /// previous part, and a save parked on `@end_scene` files the ending under the
  /// part before it. Here the ending's own file decides: `@end_scene` sits in the
  /// episode it ends, so it names that episode and never the next one.
  int get lastExecutedPart => _lastPart;
  int _lastPart = 1;

  /// The scene's clock window, rebuilt at every `@environment time=`.
  ///
  /// Built from the *script*, not from the clock: how many bubbles this scene has
  /// and when the next authored time is. That is the only way a hundred-bubble
  /// scene stops claiming to last three and a half hours.
  StoryClockWindow? _window;

  /// The scene's window, for the runtime to stamp from.
  StoryClockWindow? get sceneWindow => _window;

  /// Opens the working window for a scene that just declared [time] at [at].
  ///
  /// Counts the bubbles this scene will actually deliver and finds the next
  /// authored anchor, so the scene's span is a property of the script rather than
  /// of a guess. A resumed run begins mid-scene, so the messages *before* the
  /// pointer are counted as already delivered ([StoryClockWindow.floorLast]) and
  /// the rest of the scene continues the same window instead of restarting it at
  /// the anchor.
  void _openWindow(String time, int at) {
    // Some scripts use this field as a prose label ("Morning", "Later",
    // "Connection Lost"). Those reset the conversation segment but are not
    // clock anchors; fall back to the runtime's ordinary pacing instead of
    // creating a window whose start silently defaults to 08:00 AM.
    if (StoryClock.parse(time) == null) {
      _window = null;
      return;
    }
    final int end = _sceneEnd(at);
    int total = 0;
    int alreadyDelivered = 0;
    for (int i = at; i < end; i++) {
      final NtbNode node = program.instructions[i];
      if (node.name != 'message' &&
          node.name != 'image' &&
          node.name != 'audio' &&
          node.name != 'video' &&
          node.name != 'notification') {
        continue;
      }
      if (i < _index) {
        alreadyDelivered++;
      } else {
        total++;
      }
    }
    _window = StoryClock.windowFor(
      anchor: time,
      messageCount: total + alreadyDelivered,
      nextAnchor: _nextAnchorAfter(at),
      alreadyDelivered: alreadyDelivered,
    );
  }

  /// The nearest `@environment time=` at or before [at], or -1.
  int _anchorAtOrBefore(int at) {
    for (int i = at; i >= 0 && i < program.instructions.length; i--) {
      final NtbNode node = program.instructions[i];
      if (node.name == 'environment' && node.param('time').isNotEmpty) return i;
    }
    return -1;
  }

  /// Index one past the last line of the scene that starts at [from]: the next
  /// `@environment time=` or a new part's first line.
  int _sceneEnd(int from) {
    for (int i = from + 1; i < program.instructions.length; i++) {
      final NtbNode node = program.instructions[i];
      if (node.name == 'environment' && node.has('time')) return i;
      if (node.partNumber != program.instructions[from].partNumber) return i;
    }
    return program.instructions.length;
  }

  /// The authored time that follows this scene, if the script states one.
  ///
  /// `--env time=` is the only clock the script owns; when a scene has no successor
  /// it means the episode ends here, and the window runs at the fallback pace.
  String? _nextAnchorAfter(int from) {
    for (int i = from + 1; i < program.instructions.length; i++) {
      final NtbNode node = program.instructions[i];
      final String time = node.param('time');
      if (node.name == 'environment' && StoryClock.parse(time) != null) {
        return time;
      }
    }
    return null;
  }

  /// Index of the `@endif` that closes the chain opened by the node at
  /// [startIndex]. Nested `@if`s live at a deeper indent, so an indent match is
  /// enough to find the right one.
  int _matchingEndif(int startIndex) {
    final int indent = program.instructions[startIndex].indent;
    for (int cursor = startIndex + 1; cursor < program.instructions.length; cursor++) {
      final NtbNode candidate = program.instructions[cursor];
      if (candidate.indent == indent && candidate.name == 'endif') {
        return cursor;
      }
      if (candidate.indent < indent) return cursor;
    }
    return program.instructions.length;
  }

  /// Branch nodes (`@elseif` / `@else`) of the chain opened at [startIndex].
  List<int> _chainBranches(int startIndex, int endifIndex) {
    final int indent = program.instructions[startIndex].indent;
    final List<int> branches = <int>[];
    for (int cursor = startIndex + 1; cursor < endifIndex; cursor++) {
      final NtbNode candidate = program.instructions[cursor];
      if (candidate.indent == indent &&
          (candidate.name == 'elseif' || candidate.name == 'else')) {
        branches.add(cursor);
      }
    }
    return branches;
  }

  /// Chooses one branch of an `@if` chain and jumps to its body.
  int? _enterIfChain(NtbNode node) {
    final int endifIndex = _matchingEndif(_index);
    final List<int> branches = _chainBranches(_index, endifIndex);

    if (_evaluate(node)) {
      return null; // run the @if body
    }

    for (final int branch in branches) {
      final NtbNode candidate = program.instructions[branch];
      if (candidate.name == 'elseif') {
        if (_evaluate(candidate)) {
          return branch + 1; // run the @elseif body
        }
      } else {
        return branch + 1; // @else body
      }
    }

    // No branch matched: continue after the whole chain.
    return endifIndex;
  }

  /// Jump past the remainder of the chain that owns [node].
  int? _skipToChainEnd(NtbNode node) {
    final int indent = node.indent;
    for (int cursor = _index + 1; cursor < program.instructions.length; cursor++) {
      final NtbNode candidate = program.instructions[cursor];
      if (candidate.indent == indent && candidate.name == 'endif') {
        return cursor;
      }
      if (candidate.indent < indent) return cursor;
    }
    return program.instructions.length;
  }

  int? _jump(String label) {
    if (label.isEmpty) return null;
    final int? target = program.indexOfScene(label);
    if (target == null) {
      // A dangling target used to fail silently: the interpreter kept walking
      // and the story simply stopped making sense. Surface it as a fault so it
      // is reported rather than played through.
      debugPrint('[ntb] @goto unknown scene "$label"');
      final int line = _index >= 0 && _index < program.instructions.length
          ? program.instructions[_index].lineNumber
          : -1;
      runtime.onFault('UNRESOLVED JUMP "$label" (line $line)');
      return null;
    }
    return target;
  }

  bool _evaluate(NtbNode node) => _condition(node);

  void _executeSet(NtbNode node) {
    final String body = node.freeArgs.trim();
    if (body.isEmpty) return;

    // `@set trust_abigail +1` / `@set trust_abigail -2`
    final RegExpMatch? delta =
        RegExp(r'^([A-Za-z_][A-Za-z0-9_]*)\s*([+-])\s*(\d+(?:\.\d+)?)$')
            .firstMatch(body);
    if (delta != null) {
      final String key = delta.group(1)!;
      final double amount = double.parse(delta.group(3)!);
      final num current = _asNum(_variables[key]);
      final num next =
          delta.group(2) == '+' ? current + amount : current - amount;
      _set(key, _normalizeNumber(next));
      if (key == 'evidence_count') _syncEvidenceCountMirror();
      return;
    }

    // `@set flag = true` / `@set trust_kai += 1`
    final RegExpMatch? assign =
        RegExp(r'^([A-Za-z_][A-Za-z0-9_]*)\s*(\+=|-=|=)\s*(.+)$')
            .firstMatch(body);
    if (assign != null) {
      final String key = assign.group(1)!;
      final String op = assign.group(2)!;
      final Object? value = _parseValue(assign.group(3)!.trim());
      if (op == '=') {
        _set(key, value);
      } else {
        final num current = _asNum(_variables[key]);
        final num amount = _asNum(value);
        _set(key, _normalizeNumber(op == '+=' ? current + amount : current - amount));
      }
      if (key == 'evidence_count') _syncEvidenceCountMirror();
      return;
    }

    // `@set achievement_x (bare flag)`
    _set(body, true);
  }

  /// Is this node's condition true?
  ///
  /// Reads the condition as text. Older saves and any directive that still
  /// arrives split into attributes (`{'flag': '='}` plus the leftover `true`)
  /// are reconstructed, so a resumed run cannot evaluate a bare `true`.
  bool _condition(NtbNode node) {
    final String free = node.freeArgs.trim();
    final Map<String, String> params = node.params;
    if (params.isEmpty) return NtbExpression(free).evaluate(_variables);
    const List<String> operators = <String>[
      '==',
      '!=',
      '>=',
      '<=',
      '>',
      '<',
      '=',
    ];
    final StringBuffer buffer = StringBuffer();
    if (free.isNotEmpty) buffer.write('$free ');
    bool first = true;
    for (final MapEntry<String, String> e in params.entries) {
      if (!operators.contains(e.value)) continue;
      if (!first) buffer.write(' && ');
      buffer..write(e.key)..write(e.value == '=' ? ' ==' : ' ${e.value}');
      first = false;
    }
    if (first) return NtbExpression(free).evaluate(_variables);
    return NtbExpression(buffer.toString()).evaluate(_variables);
  }

  /// Applies a `@set` node.
  ///
  /// Assignments are source text (`@set flag = true`), which a parser that
  /// treated them as `key=value` attributes would deliver as
  /// `{'flag': '='}` with the free text `true`. A resumed run may still hold
  /// such a node, so rebuild the assignment rather than silently dropping it.
  void _setNode(NtbNode node) {
    final String body = node.freeArgs.trim();
    final Map<String, String> params = node.params;
    if (body.isEmpty) {
      if (params.isEmpty) return;
      // Shapes a splitter would produce: `{flag: '='}` with the value left as
      // free text (handled above, since `body` is non-empty), or a plain
      // `{flag: 'value'}` pair.
      for (final MapEntry<String, String> e in params.entries) {
        _applySet('${e.key} = ${e.value}', node);
      }
      return;
    }
    if (params.length == 1) {
      final MapEntry<String, String> only = params.entries.single;
      const List<String> operators = <String>['=', '==', '+=', '-='];
      if (operators.contains(only.value)) {
        // The operator was taken as the value and the value was left behind as
        // free text: rebuild `flag = <leftover>`.
        _applySet('${only.key} = $body', node);
        return;
      }
    }
    _executeSet(node);
  }

  /// Runs an assignment built from text (only used for legacy node shapes).
  void _applySet(String assignment, NtbNode node) {
    if (assignment.trim().isEmpty) return;
    _executeSet(
      NtbNode(
        name: 'set',
        params: const <String, String>{},
        freeArgs: assignment,
        children: const <NtbNode>[],
        lineNumber: node.lineNumber,
        partNumber: node.partNumber,
        indent: node.indent,
      ),
    );
  }

  void _syncEvidenceCountMirror() {
    final Object? count = _variables['evidence_count'];
    if (count is num) {
      _variables['evidence_count'] = count;
    }
  }

  static num _asNum(Object? value) {
    if (value is num) return value;
    if (value is bool) return value ? 1 : 0;
    return num.tryParse(value?.toString() ?? '') ?? 0;
  }

  static num _normalizeNumber(num value) =>
      value == value.roundToDouble() ? value.round() : value;

  Object? _parseValue(String raw) {
    final String lower = raw.toLowerCase();
    if (lower == 'true') return true;
    if (lower == 'false') return false;
    if (lower == 'null') return null;
    if (raw.startsWith('"') && raw.endsWith('"') && raw.length >= 2) {
      return runtime.interpolate(raw.substring(1, raw.length - 1));
    }
    final num? number = num.tryParse(raw);
    if (number != null) return number;
    return _variables[raw];
  }

  // ---------------------------------------------------------------------------
  // Chat directives
  // ---------------------------------------------------------------------------

  String _threadFor(String? chat) {
    final String id = (chat ?? 'group_island').trim();
    if (id.isEmpty || id == 'null') return 'group_island';
    if (id == 'system') return 'system';
    return id;
  }

  String _threadForCharacter(String? character) {
    final String id = (character ?? '').toLowerCase();
    if (id.isEmpty) return 'group_island';
    return 'dm_$id';
  }

  String _resolveSender(NtbNode node, String threadId) {
    final String sender = node.param('sender');
    if (sender.isNotEmpty) return sender.toLowerCase();
    return ChatThreads.characterForThread(threadId);
  }

  Future<void> _executeMessage(NtbNode node) async {
    final String threadId = _threadFor(node.param('chat'));
    _enterThread(threadId);
    final String sender = _resolveSender(node, threadId);
    final String text = runtime.interpolate(node.param('text'));

    final ChatMessage message = ChatMessage(
      scriptMessageId: node.param('id', 'msg_${node.lineNumber}'),
      threadId: threadId,
      senderId: sender,
      messageType: MessageType.text,
      bodyText: text,
      sequenceOrder: _index,
      inGameTimestamp: runtime.currentTime,
    );
    await _awaitDelivery(node, threadId, typingCharacter: sender);
    runtime.onMessage(message);
    runtime.onThreadUpdate(threadId, message: message);
    _noteLineDelivered(threadId);

    await _wait(node.doubleParam('wait', 0.15));
  }

  /// The conversation a choice branch plays in, read from its first
  /// `@ui open` / message `chat=` line.
  ///
  /// A choice can be asked in one conversation and answered in another:
  /// the group drawer offers "Chloe, keep Mom down in the kitchen", and
  /// the branch then plays in Chloe's DM. Rendering the player's pick in
  /// the asked-in thread announced that line to the whole group, so the
  /// reply follows the branch instead. The scan stops at the branch's own
  /// `@goto`, a nested `@choice`, or the next scene label — whichever
  /// comes first — and returns null when the branch names no conversation
  /// before any of those, leaving the asked-in thread in charge. `@if`
  /// bodies are scanned in source order; both arms of the branches this
  /// exists for write into the same conversation.
  String? _branchThread(int fromIndex) {
    // A jump target indexes the branch's own `:: label` node (that is what
    // `sceneIndex` stores), so leading scene labels — the branch itself
    // and any stacked aliases falling through into the same block — are
    // stepped over. The first label met after real instructions is the
    // next scene and stops the scan, as before.
    bool entered = false;
    for (int i = fromIndex; i < program.instructions.length; i++) {
      final NtbNode node = program.instructions[i];
      if (node.isSceneLabel) {
        if (!entered) continue;
        return null;
      }
      entered = true;
      switch (node.name) {
        case 'ui':
          if (node.has('open')) return _threadFor(node.param('open'));
          break;
        case 'message':
        case 'thought':
        case 'system_message':
        case 'image':
        case 'video':
        case 'audio':
        case 'notification':
          final String chat = node.param('chat', node.param('thread'));
          if (chat.isNotEmpty) return _threadFor(chat);
          break;
        case 'goto':
        case 'choice':
          return null;
      }
    }
    return null;
  }

  /// Which conversation a line that names no thread belongs to.
  ///
  /// **The line the script just wrote wins.** `@message chat="dm_kai"` means the scene
  /// is in Kai's DM; the choice that follows it belongs to Kai, and asking it anywhere
  /// else put a conversation about being on a boat into the island group. This used to
  /// read `current_chat` first, which only `@ui open` ever sets — so a scene written
  /// entirely with `chat=` attributes inherited whichever conversation the *previous*
  /// scene had opened. The reporter saw exactly that: Kai's five messages in his DM,
  /// then "what do you say" over the group chat with Kai not in it, with the DM itself
  /// saying "a choice is waiting in another conversation".
  ///
  /// `@ui open` is still the answer when it is the more recent of the two, which is the
  /// case it exists for: the script walking the player into a thread before writing
  /// there. Falling straight through to `group_island` was the old bug in the other
  /// direction — the player's thoughts about a video landing in Sector Four.
  String _implicitThread() {
    final String declared = (_variables['current_chat']?.toString() ?? '').trim();
    final bool hasDeclared = declared.isNotEmpty && declared != 'null';
    final String? written = _currentThread;
    final bool hasWritten = written != null && written.isNotEmpty;
    // The more recent of the two wins: whichever the script did last is where the
    // player is standing.
    if (hasWritten && (!hasDeclared || _writtenSection > _openSection)) {
      return written;
    }
    if (hasDeclared) return _threadFor(declared);
    if (hasWritten) return written;
    return 'group_island';
  }

  /// Characters whose departure has been recorded but not yet announced.
  ///
  /// A script that sends five people home writes five `@offline` lines in a row, and
  /// announcing each one put five grey banners in the group — a ledger of status
  /// changes in the middle of a conversation, which is what a player screenshotted.
  /// The status still changes on the line, because the dot has to be right
  /// immediately; only the *saying* waits, to see whether anyone else is leaving too.
  final List<String> _departures = <String>[];

  /// When `@ui open` last chose a conversation, and when a line last named one.
  ///
  /// Two counters rather than a timestamp: the question is only ever which of the two
  /// happened more recently, and a counter cannot tie.
  int _openSection = -1;
  int _writtenSection = -1;

  Future<void> _executeThought(NtbNode node) async {
    // Floating thoughts (spec §9) never enter a thread: they are rendered over
    // whichever screen is current. Non-floating thoughts keep Episode 1's
    // exact behaviour (a player line in the current conversation).
    if (node.boolParam('floating', false)) {
      runtime.onFloatingThought(runtime.interpolate(node.param('text')));
      // Let the line land before the next beat writes over it. The full
      // 1.5s-in / 3s-hold / 1.5s-out belongs to the overlay; half of it here
      // keeps the script breathing without stalling a scene on one sentence.
      await _wait(node.doubleParam('wait', 2));
      return;
    }
    final String threadId = node.has('chat')
        ? _threadFor(node.param('chat'))
        : _implicitThread();
    final ChatMessage message = ChatMessage(
      scriptMessageId: node.has('id') ? node.param('id') : 'thought_${node.lineNumber}',
      threadId: threadId,
      senderId: 'player',
      messageType: MessageType.thought,
      bodyText: runtime.interpolate(node.param('text')),
      sequenceOrder: _index,
      inGameTimestamp: runtime.currentTime,
    );
    // Thoughts are the player's own; they land immediately.
    runtime.onMessage(message);
    await _wait(node.doubleParam('wait', 0));
  }

  /// `@offline character="jessica"` / `@online character="maya"`.
  ///
  /// A character leaving the room is the story's cheapest source of dread, and it
  /// used to be *invisible*: only the avatar's presence dot changed, which a
  /// player reading the group chat never looks at. Going offline now also drops
  /// a system line into the group thread, the same grey centred banner the script
  /// uses for "CONNECTION LOST" — the signal dropping is the point.
  ///
  /// Coming back online is announced only when the character had actually gone
  /// dark. Scripts write `@online` defensively to open scene after scene (61
  /// against 23 `@offline`s), so announcing every one would produce "Maya is
  /// online." above a line Maya is in the middle of typing.
  Future<void> _executePresence(NtbNode node) async {
    final String characterId = node.param('character');
    final String threadId = _threadForCharacter(characterId);
    final bool goingOffline = node.name == 'offline';

    runtime.onThreadUpdate(
      threadId,
      status: goingOffline ? ThreadStatus.offline : ThreadStatus.online,
    );

    if (!goingOffline) {
      // Coming back is **not** announced. A script pairs the two often enough
      // that announcing returns would put a second banner on screen for every
      // departure, and a character reappearing is usually the reveal, not the
      // news — "Jessica is back online." spoils it before she types anything.
      _offlineCharacters.remove(characterId);
      return null;
    }
    // One banner per departure: a scene that says `@offline` twice (a replayed
    // beat, or a script being thorough) must not stack them.
    if (!_offlineCharacters.add(characterId)) return null;

    // Queued, not said. The line after this one is often another `@offline` — the whole
    // cast going home for the night — and five separate banners is a status ledger, not
    // a story beat. [_flushDepartures] speaks for whoever left together.
    final String name = _displayNameFor(characterId);
    if (name.isEmpty) return null;
    // A departure from a **private** chat is the player's business alone.
    //
    // Announcing it in the group put "Jessica went offline." in front of the whole cast
    // at the exact moment they were arguing about whether she had been taken — the app
    // stating her status in a room she is not in, which is the contradiction a tester
    // reported. The group still hears about departures from the group.
    final String where = _currentThread ?? _threadFor('group_island');
    _departures.add('$where\u0000$name');
    _departureNode = node;
    return null;
  }

  /// The `@offline` line the queued departures are announced from.
  ///
  /// Their banner ids derive from it, so a replayed beat cannot stack the group's
  /// version on top of the one already read. The grouping is a pure function of the
  /// offline set at that line, so a replay rebuilds the same four ids and the
  /// controller's de-duplication drops them.
  NtbNode? _departureNode;

  /// Says who left, once, for everyone who left in the same breath.
  ///
  /// Called when the run stops writing consecutive departures — the next real line, a
  /// choice, a scene label, a hold, or the end of the run. Two people leaving together
  /// is one sentence ("Kathy and Jessica went offline."); five is "the relay went
  /// quiet", because a list of five names is a directory, not a goodbye.
  ///
  /// The player's own conversations are handled separately and never grouped with the
  /// group's: a DM going quiet is about the person the player is talking to, and merging
  /// it into "everyone left" would lose the only thing that banner is for.
  Future<void> _flushDepartures() async {
    if (_departures.isEmpty) return;
    final List<String> queued = List<String>.of(_departures);
    _departures.clear();
    final NtbNode? node = _departureNode;
    if (node == null) return;
    const String group = 'group_island';
    final List<String> here =
        queued.where((String e) => e.split('\u0000').first == group).toList();
    final List<String> direct =
        queued.where((String e) => e.split('\u0000').first != group).toList();

    if (here.length == 1) {
      await _announce(
        text: _presence('presence.offline_one', <String, Object?>{
          'name': _nameOf(here.single),
        }),
        idPrefix: 'presence_off',
        node: node,
      );
    } else if (here.length == 2) {
      await _announce(
        text: _presence('presence.offline_two', <String, Object?>{
          'a': _nameOf(here[0]),
          'b': _nameOf(here[1]),
        }),
        idPrefix: 'presence_off',
        node: node,
      );
    } else if (here.length > 2) {
      await _announce(
        text: _presence('presence.offline_many', <String, Object?>{
          'n': here.length,
        }),
        idPrefix: 'presence_off',
        node: node,
      );
    }

    // A DM departure stays in its own chat, one line each: it is not this chat's
    // business and it is not the group's.
    for (final String entry in direct) {
      final List<String> parts = entry.split('\u0000');
      final String name = parts.last;
      await _announce(
        text: _presence('presence.offline_dm', <String, Object?>{'name': name}),
        idPrefix: 'presence_off',
        node: node,
        chat: parts.first,
      );
    }
  }

  String _nameOf(String entry) => entry.split('\u0000').last;

  /// Whether this line is another departure that can join the one being queued.
  ///
  /// Only `@offline`. An `@online` in the middle of a run of departures is a queued
  /// arrival, which is not announced at all, and it must not hold the banner back.
  static bool _isDeparture(NtbNode node) => node.name == 'offline';

  /// A grey banner in the group relay, in the shape the script already uses.
  Future<void> _announce({
    required String text,
    required String idPrefix,
    required NtbNode node,
    String chat = 'group_island',
  }) async {
    final String threadId = _threadFor(chat);
    final ChatMessage message = ChatMessage(
      // Line-numbered so a replayed scene cannot stack the same banner twice.
      scriptMessageId: '${idPrefix}_${node.partNumber}_${node.lineNumber}',
      threadId: threadId,
      senderId: 'system',
      messageType: MessageType.system,
      bodyText: text,
      sequenceOrder: _index,
      inGameTimestamp: runtime.currentTime,
    );
    // Deliberately no `onThreadUpdate`: the presence itself was already sent by
    // the caller, and a thread update would also rewrite the inbox preview and
    // add an unread badge. This is a footnote, not a message.
    runtime.onMessage(message);
  }

  /// The name the cast list gives [characterId], falling back to the id.
  String _displayNameFor(String characterId) {
    if (characterId.isEmpty || characterId == 'system' || characterId == 'player') {
      return '';
    }
    final String fromCast = ChatThreads.displayNameForCharacter(characterId);
    if (fromCast.isNotEmpty) return fromCast;
    final String trimmed = characterId.trim();
    if (trimmed.isEmpty) return '';
    return trimmed[0].toUpperCase() + trimmed.substring(1);
  }

  /// Characters currently dark, so `@online` only speaks when it means something.
  final Set<String> _offlineCharacters = <String>{};

  Future<void> _executeSystem(NtbNode node) async {
    _enterThread(_threadFor(node.param('chat')));
    final String threadId = _threadFor(node.param('chat'));
    final ChatMessage message = ChatMessage(
      scriptMessageId: node.param('id', 'sys_${node.lineNumber}'),
      threadId: threadId,
      senderId: 'system',
      messageType: MessageType.system,
      bodyText: runtime.interpolate(node.param('text')),
      sequenceOrder: _index,
      inGameTimestamp: runtime.currentTime,
    );
    runtime.onMessage(message);
    runtime.onThreadUpdate(threadId, message: message);
    await _wait(node.doubleParam('wait', 0));
  }

  Future<void> _executeMedia(NtbNode node) async {
    final String threadId = _threadFor(node.param('chat'));
    _enterThread(threadId);
    final String sender = _resolveSender(node, threadId);
    final String file = node.param('file');
    final bool encrypted = node.boolParam('encrypted', false);
    // `document=true` is a vault-only file note. A free sample is different:
    // `sample=true` files the find but must still be delivered as a chat bubble.
    final bool documentOnly = node.boolParam('document', false);
    final bool sample = node.boolParam('sample', false);
    final bool fromSample = sample;
    final bool fileAsEvidence = node.boolParam('evidence', true);

    final MessageType type = switch (node.name) {
      'image' => MessageType.image,
      'video' => MessageType.video,
      'audio' => MessageType.audio,
      _ => MessageType.text,
    };

    final ChatMessage message = ChatMessage(
      scriptMessageId: node.param('id', '${node.name}_${node.lineNumber}'),
      threadId: threadId,
      senderId: sender,
      messageType: type,
      bodyText: '',
      sequenceOrder: _index,
      mediaFile: file,
      mediaCaption: runtime.interpolate(node.param('caption')),
      isEncrypted: encrypted,
      audioDuration: node.has('duration') ? node.param('duration') : null,
      inGameTimestamp: runtime.currentTime,
    );

    if (!documentOnly || sample) {
      await _awaitDelivery(node, threadId);
      runtime.onMessage(message);
      runtime.onThreadUpdate(threadId, message: message);
      // A photo or voice note is a line too: it is the one thing an unread
      // conversation receives before the run holds for the player.
      _noteLineDelivered(threadId);
    }

    // A media file also becomes a vault entry when it is a document/scene
    // artefact, a free package sample, or an encrypted find. `evidence=false`
    // lets a visible media bubble point at an explicit `@add_evidence` record
    // without filing a second, bonus copy under the bubble's message id.
    if (fileAsEvidence &&
        (documentOnly || sample || file.startsWith('doc_') || encrypted)) {
      runtime.onEvidence(
        EvidenceItem(
          evidenceId: node.param('id', file),
          episodeNumber: (num.tryParse('${_variables['episode'] ?? 1}') ?? 1).toInt(),
          title: runtime.interpolate(node.param('caption')).split(' - ').first,
          description: runtime.interpolate(node.param('caption')),
          unlockedAt: DateTime.now(),
          imageAsset: file,
          sourceCharacter: sender,
          isMultimediaBonus: true,
          // A free sample is a bonus, but it is not the pack's; keep the vault
          // honest about which half of the file came from where.
          fromSample: fromSample,
          // Numbered like every other exhibit. These used to be filed with no
          // number, which the board printed as the literal "exhibit 00".
          caseNumber: _nextCaseNumber(),
        ),
      );
    }

    await _wait(node.doubleParam('wait', 0.4));
  }

  Future<void> _executeTyping(NtbNode node) async {
    final String character = node.param('character').toLowerCase();
    final String threadId = node.has('chat')
        ? _threadFor(node.param('chat'))
        : (_currentThread ?? _threadForCharacter(character));
    _enterThread(threadId);

    // A typing beat in a conversation the player is not reading is a beat they
    // cannot see: hold for them to walk in first, exactly like a message.
    if (!await _awaitEntry(threadId)) return;

    runtime.onThreadUpdate(
      threadId,
      status: ThreadStatus.typing,
      typingCharacter: character.isEmpty ? null : character,
    );
    await _wait(node.doubleParam('duration', 2));
    runtime.onThreadUpdate(threadId, status: ThreadStatus.online);
  }

  Future<void> _executeNotification(NtbNode node) async {
    final String threadId = _threadFor(node.param('chat'));
    runtime.onNotification(
      threadId: threadId,
      senderName: runtime.interpolate(node.param('sender', ChatThreads.displayNameFor(threadId))),
      text: runtime.interpolate(node.param('text')),
    );
    await _wait(node.doubleParam('delay', 0.6));
  }

  // ---------------------------------------------------------------------------
  // Choices
  // ---------------------------------------------------------------------------

  /// [retry] is set when the premium gate re-enters to re-ask the same choice
  /// after a failed purchase. A retry is not the branch looping back onto its
  /// own question, so it must not count towards [_askedChoices].
  Future<int?> _executeChoice(NtbNode node, {bool retry = false}) async {
    final String choiceId = node.param('id', 'choice_${node.lineNumber}');

    // Options are (in order): @reply, @choice_locked, @choice_if-gated blocks.
    final List<NtbNode> candidates = node.children
        .where((NtbNode child) =>
            child.name == 'reply' ||
            child.name == 'choice_locked' ||
            child.name == 'choice_if')
        .toList(growable: false);

    final List<NtbNode> visible = <NtbNode>[];

    for (final NtbNode candidate in candidates) {
      if (candidate.name == 'choice_if') {
        // The gate applies to its child @reply (or the node itself).
        NtbNode? option;
        for (final NtbNode child in candidate.children) {
          if (child.name == 'reply' || child.name == 'choice_locked') {
            option = child;
            break;
          }
        }
        if (!_evaluate(candidate)) continue;
        final NtbNode target = option ?? candidate;
        if (!_isDuplicateChoice(target, visible)) visible.add(target);
      } else {
        visible.add(candidate);
      }
    }

    if (visible.isEmpty) {
      // **Never walk past a choice.** Returning null here used to advance the
      // index by one and carry on in `running`, so the story continued by itself
      // and the player's branch was silently skipped — the reported "it skipped
      // my choice and the characters kept talking". A choice needs a signal even
      // when every one of its options is gated out, so pause and say so.
      debugPrint('[ntb] choice $choiceId has no visible options');
      runtime.onFault(
        'CHOICE "$choiceId" HAS NO AVAILABLE OPTIONS '
        '(line ${node.lineNumber}) - stopped instead of skipping it',
      );
      _status = InterpreterStatus.paused;
      return null;
    }

    // A choice must be asked once per pass. Reaching the same node twice means
    // the branch looped back onto its own question, and asking again would spin
    // without ever advancing — the player sees a drawer that will not answer.
    final int seen = retry ? 0 : (_askedChoices[node.lineNumber] ?? 0);
    if (seen >= 2) {
      runtime.onFault(
        'CHOICE "$choiceId" WAS REACHED TWICE WITHOUT ADVANCING '
        '(line ${node.lineNumber}) - stopped instead of looping',
      );
      _status = InterpreterStatus.paused;
      return null;
    }
    if (!retry) _askedChoices[node.lineNumber] = seen + 1;

    _pendingChoiceId = choiceId;
    _status = InterpreterStatus.awaitingChoice;

    // Which conversation is the player standing in? `current_chat` is set by
    // `@ui open`, so this is the thread the upcoming reply belongs to.
    final String choiceThread = _implicitThread();

    final NtbNode? chosen =
        await runtime.requestChoice(visible, choiceThread);
    _pendingChoiceId = null;
    _status = InterpreterStatus.running;

    if (chosen == null) {
      // Player dismissed / app resumed elsewhere: halt cleanly.
      _status = InterpreterStatus.paused;
      return null;
    }

    // Premium gate.
    if (chosen.name == 'choice_locked') {
      final int cost = chosen.intParam('cost', 10);
      final bool? unlocked = await runtime.requestPremiumUnlock(
        choiceId: chosen.param('id', choiceId),
        cost: cost,
        text: runtime.interpolate(chosen.param('text')),
      );
      if (unlocked != true) {
        // Store sheet was dismissed without a purchase: keep the drawer open
        // by impressing the same choice again.
        _status = InterpreterStatus.awaitingChoice;
        return await _executeChoice(node, retry: true);
      }
      _variables['last_premium_choice'] = chosen.param('id');
      // The package entitlement bypasses the coin cost. Otherwise record the
      // successful coin-priced unlock in the run's variables.
      if (!multimediaOwned) {
        _variables['coins_spent_${chosen.param('id')}'] = cost;
      }
    }

    // Nested body of the chosen option: `@set`s run after the reply is
    // rendered (as before); the `@goto`, when there is one, is resolved
    // now because it also decides which conversation the reply belongs to.
    final List<NtbNode> body = chosen.children
        .where((NtbNode c) => c.name == 'set' || c.name == 'goto')
        .toList(growable: false);
    int? goto;
    for (final NtbNode action in body) {
      if (action.name == 'goto') {
        goto = _jump(action.param('label', action.freeArgs).trim());
      }
    }

    // Render the player's pick into the conversation the chosen branch
    // plays in. Most branches play where the choice was asked, so this is
    // the asked-in thread; a branch that opens in another conversation
    // (answering Chloe's DM from inside a group choice) puts the reply
    // there instead of announcing "keep Mom down in the kitchen" to the
    // whole group. An explicit `chat=` on the reply still wins over both.
    // `_activeThreadOverride` follows the player's open thread, which is
    // *not* the same thing: reading another DM while the drawer is up must
    // not move the reply — only the branch's own first line may.
    final String branchThread =
        goto == null ? choiceThread : (_branchThread(goto) ?? choiceThread);
    String threadId = _threadFor(chosen.param('chat', branchThread));
    if (threadId == 'system') threadId = choiceThread;
    final String outThread = threadId;

    final ChatMessage reply = ChatMessage(
      scriptMessageId: 'p_${DateTime.now().millisecondsSinceEpoch}',
      threadId: outThread,
      senderId: 'player',
      messageType: MessageType.playerReply,
      bodyText: runtime.interpolate(chosen.param('text')),
      sequenceOrder: _index,
      inGameTimestamp: runtime.currentTime,
    );
    runtime.onMessage(reply);
    runtime.onThreadUpdate(outThread, message: reply);
    if (outThread != choiceThread) {
      // Walk the player into the conversation they just replied in, the
      // same way `@ui open` would: current_chat, the entered-thread mark
      // and the open-section stamp, so the branch's lines land as read.
      _variables['current_chat'] = outThread;
      _enterThread(outThread);
      _openSection = _writtenSection;
      _enteredThreads.add(outThread);
      runtime.onUiOpen(outThread);
    }

    for (final NtbNode action in body) {
      if (action.name == 'set') {
        _executeSet(action);
      }
    }

    // Choice resolution is always a checkpoint, at the line the interpreter
    // will run next. Saving `_index` here pointed at the just-answered choice,
    // so a force-close immediately afterward asked the same choice again.
    final int nextIndex = goto ?? program.blockEnd(_index);
    runtime.onCheckpoint(
      instructionPointer: nextIndex,
      sceneLabel: program.sceneForIndex(nextIndex),
      force: true,
    );

    if (goto != null) return goto;

    // No explicit `@goto`. Two different things look like this, and they must
    // not be treated alike:
    //
    //   * **an acknowledgement** — nobody in this block jumps anywhere, so the
    //     question is only asking to be answered and the conversation carries
    //     on. This is the shape a messaging story needs: most of the player's
    //     lines are a cheap "ok", a "wait, what?" between two beats. Requiring a
    //     label behind every one of them is what pushed the episode towards
    //     forty bubbles and then one decision.
    //
    //   * **a branch someone forgot to finish** — another option in the same
    //     block jumps somewhere, so this one was meant to as well. Staying
    //     silent here would play the story as if the choice did not matter,
    //     which is the old defect. Report it.
    //
    // Resuming at `blockEnd` is the whole mechanism for the first case: the
    // bodies of the other options are indented deeper than the `@choice`, so
    // this lands on the next instruction after the block.
    final bool blockForks = visible.any(_optionForks);
    if (blockForks) {
      runtime.onFault(
        'CHOICE "$choiceId" OPTION '
        '"${chosen.param('id', chosen.lineNumber.toString())}" HAS NO @goto '
        'while its siblings do (line ${chosen.lineNumber})',
      );
    }
    return nextIndex;
  }

  /// Whether an option leads somewhere other than "the next line".
  static bool _optionForks(NtbNode option) {
    if (option.name == 'choice_locked') return true;
    if (option.param('goto').isNotEmpty) return true;
    return option.children.any((NtbNode c) => c.name == 'goto');
  }

  bool _isDuplicateChoice(NtbNode candidate, List<NtbNode> visible) {
    final String id = candidate.param('id');
    if (id.isEmpty) return false;
    return visible.any((NtbNode v) => v.param('id') == id);
  }

  /// Set by the controller so player replies land in the visible thread.
  String? _activeThreadOverride;

  /// Which thread the player is currently reading.
  ///
  /// Deliberately *not* consulted when addressing a bubble: every `@message`
  /// names its own `chat=`, and falling back to "whatever is on screen" leaked
  /// one conversation's lines into another.
  set activeThread(String? threadId) => _activeThreadOverride = threadId;

  /// The thread the thread-local commands (`@message` with no `chat=`) address:
  /// whichever thread the current scene is running in.
  String? get activeThreadId => _activeThreadOverride;

  // ---------------------------------------------------------------------------
  // Custom actions
  // ---------------------------------------------------------------------------

  Future<int?> _executeCustom(NtbNode node) async {
    switch (node.param('action')) {
      case 'launch_hacking_tool':
        _status = InterpreterStatus.awaitingPuzzle;
        runtime.onCheckpoint(
          instructionPointer: _index,
          sceneLabel: _sceneLabel,
          force: true,
        );
        final String result = await runtime.onLaunchHackingTool(
          puzzleId: node.param('puzzle_id', 'ep1_puzzle'),
          difficulty: node.param('difficulty', 'easy'),
          targetFile: node.param('target_file', ''),
        );
        if (_stopRequested) return null;
        _set('puzzle_result', result);
        _status = InterpreterStatus.running;
        _index++;
        // Skip the @wait_input that pairs with the puzzle.
        while (_index < program.instructions.length &&
            program.instructions[_index].name == 'wait_input') {
          _index++;
        }
        // Persist the result and the next runnable line. If the app died after
        // the player solved the puzzle, resuming at the tool directive replayed
        // a puzzle whose answer had already been given.
        runtime.onCheckpoint(
          instructionPointer: _index,
          sceneLabel: program.sceneForIndex(_index),
          force: true,
        );
        return _index;

      case 'database_lookup':
        runtime.onDatabaseLookup(node.param('query'));
        await _wait(1);
        return null;

      default:
        debugPrint('[ntb] unknown custom action "${node.param('action')}"');
        return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Evidence
  // ---------------------------------------------------------------------------

  void _executeAddEvidence(NtbNode node) {
    final String id = node.param('id');
    final int episode =
        (num.tryParse('${_variables['episode'] ?? 1}') ?? 1).toInt();
    runtime.onEvidence(
      EvidenceItem(
        evidenceId: id,
        episodeNumber: episode,
        title: runtime.interpolate(node.param('title', id)),
        description: runtime.interpolate(node.param('description')),
        unlockedAt: DateTime.now(),
        imageAsset: node.has('image') ? node.param('image') : null,
        sourceCharacter: node.has('source') ? node.param('source') : null,
        caseNumber: _nextCaseNumber(),
        // `@add_evidence learned="..."` says how the player came by this, so a
        // second playthrough down a different branch does not read as though it
        // had been told everything the first branch was told.
        howItWasLearned:
            node.has('learned') ? runtime.interpolate(node.param('learned')) : null,
      ),
    );
    // Note: the scripts follow @add_evidence with `@set evidence_count +1`,
    // so the counter is not advanced here. The vault length is authoritative.
  }

  int _nextCaseNumber() {
    final num current = _asNum(_variables['evidence_case_seq']);
    final int next = current.toInt() + 1;
    _variables['evidence_case_seq'] = next;
    return next;
  }

  // ---------------------------------------------------------------------------
  // Timing
  // ---------------------------------------------------------------------------

  /// Pause *before* a bubble lands, so a thread reads like a conversation.
  ///
  /// The scripts carry no `delay=` attributes: 285 of the first 285 `@message`
  /// nodes in part 1 have `wait="0"`, so every thread arrived instantly and in
  /// one frame. This derives the pause from the message itself — a long
  /// paragraph takes longer to "type" than a two-word reply — and scales with
  /// the player's pace setting.
  /// Waits when the line is going into a conversation the player is not in.
  ///
  /// A chat is not a broadcast. The reported behaviour was the opposite of how
  /// people talk: one conversation would finish and the *next* one would carry
  /// on by itself, every beat rendered whether or not the player had opened it,
  /// so the unread badge was at sixteen before they looked. The rule now is the
  /// one a messaging app has —
  ///
  ///   * a thread the player is reading gets the whole run of beats;
  ///   * a thread they are not reading gets **one** line and a badge, and the
  ///     story stops there until they open it.
  ///
  /// Waiting is honest: the script has not moved on, and the resume path
  /// (`openThread`) picks up at the exact instruction that was held.
  Future<bool> _awaitEntry(String threadId) async {
    if (!_deliversOnlyWhenRead) return true;
    final String? open = _activeThreadOverride;
    // The hold exists so the run does not compete with a conversation the
    // player is reading. With no thread open — the inbox, a title card, a cold
    // start before the first `openThread` — there is nothing to compete with,
    // and holding here would leave the phone empty on resume.
    if (open == null || open.isEmpty) return true;
    if (open == threadId) return true;
    // The one line has already gone into this thread. Everything after it waits
    // for the player to walk in — otherwise the "one message" rule would mean
    // zero messages and an empty conversation.
    if (!_oneLineDelivered.contains(threadId)) return true;

    _status = InterpreterStatus.awaitingInput;
    runtime.onCheckpoint(
      instructionPointer: _index,
      sceneLabel: _sceneLabel,
      force: true,
    );
    // Told separately from the runtime interface, so a host that drives a
    // scene headlessly (the tests) does not have to answer it.
    final NtbRuntime host = runtime;
    if (host is ThreadEntryAware) {
      (host as ThreadEntryAware).onWaitForThreadEntry(threadId);
    }
    await runtime.waitForPlayerInput(threadId);
    _status = InterpreterStatus.running;
    return true;
  }

  /// Remembers that a thread the player is not reading has had its one line.
  ///
  /// Only the first line counts: the set is a flag per thread, and the next
  /// message into it is the one that waits.
  void _noteLineDelivered(String threadId) {
    if (!_deliversOnlyWhenRead) return;
    final String? open = _activeThreadOverride;
    if (open == null || open.isEmpty || open == threadId) return;
    _oneLineDelivered.add(threadId);
  }

  /// Threads that have received their single unread line. Cleared when the
  /// player opens the thread, which is what lifts the hold.
  final Set<String> _oneLineDelivered = <String>{};

  /// Conversations the player has walked into this run.
  final Set<String> _enteredThreads = <String>{};

  /// Called by the controller when the player walks into a conversation.
  void notePlayerEnteredThread(String? threadId) {
    if (threadId == null || threadId.isEmpty) return;
    _enteredThreads.add(threadId);
    // Walking in is what lifts a hold: the rest of the conversation may run.
    _oneLineDelivered.remove(threadId);
  }

  /// Whether the player has ever opened [threadId] this run.
  bool hasEnteredThread(String threadId) => _enteredThreads.contains(threadId);

  /// When true, a thread the player is not reading receives one line and the
  /// run holds until they open it. The controller sets this; tests that drive
  /// a scene end to end turn it off.
  bool _deliversOnlyWhenRead = false;

  set deliversOnlyWhenRead(bool value) => _deliversOnlyWhenRead = value;

  Future<void> _awaitDelivery(
    NtbNode node,
    String threadId, {
    String? typingCharacter,
  }) async {
    if (!await _awaitEntry(threadId)) return;
    final double target = () {
      if (node.has('delay')) return node.doubleParam('delay', 0);
      // Human pacing: the gap grows with the bubble about to land
      // (messageTypingDelay: 500ms + ~30ms/char, ±10% jitter, clamped), so a
      // long line takes seconds longer to type than a short one — the old
      // flat 2.2s cap made every bubble feel equally instant.
      return messageTypingDelay(
        runtime.interpolate(node.param('text')),
        random: _typingRandom,
      ).inMilliseconds /
          1000;
    }();
    if (target <= 0) return;

    // The typing indicator covers the whole calculated delay, then the
    // bubble lands — the sender was "typing" for exactly as long as the
    // line took to compose.
    final double typingFor = target;
    if (typingFor > 0.15) {
      // Name the sender of the bubble that is about to land.
      runtime.onThreadUpdate(
        threadId,
        status: ThreadStatus.typing,
        typingCharacter: typingCharacter,
      );
      await _wait(typingFor);
      runtime.onThreadUpdate(threadId, status: ThreadStatus.online);
    }
    await _wait(target - typingFor);
  }

  Future<void> _wait(double seconds) async {
    if (seconds <= 0) return;
    int remainingMs = ((seconds / math.max(paceMultiplier, 0.1)) * 1000)
        .round()
        .clamp(0, 600000)
        .toInt();
    while (remainingMs > 0) {
      if (_paused) {
        await (_resumeCompleter ??= Completer<void>()).future;
        continue;
      }
      final int slice = math.min(remainingMs, 50);
      await Future<void>.delayed(Duration(milliseconds: slice));
      remainingMs -= slice;
    }
    // A pause landing during the final slice must still hold the beat:
    // nothing is delivered until the player is back.
    if (_paused) {
      await (_resumeCompleter ??= Completer<void>()).future;
    }
  }
}

/// Human typing time for a bubble of [text]: 500ms base + ~30ms per
/// character (≈3.5s for 100 characters, the rate chat-simulation pacers
/// converge on), with ±10% jitter so consecutive lines never land on a
/// metronome, clamped to [600ms, 9s] so walls of text stay sane. The
/// interpreter's pace multiplier (settings speed) scales it on top.
Duration messageTypingDelay(String text, {math.Random? random}) {
  final math.Random rng = random ?? math.Random();
  final double ms = (500 + text.length * 30) * (0.9 + rng.nextDouble() * 0.2);
  return Duration(milliseconds: ms.round().clamp(600, 9000).toInt());
}

/// Default variable seed; mirrors the `@set` preamble in part 1.
abstract final class GameSaveStateDefaults {
  static const Map<String, dynamic> variables = <String, dynamic>{
    'episode': 1,
    'current_part': 1,
    'current_scene': 'ep1_start',
    'trust_jessica': 5,
    'trust_abigail': 7,
    'trust_beatrice': 6,
    'trust_maya': 7,
    'trust_kathy': 3,
    'trust_kai': 4,
    'home_safe': true,
    'evidence_count': 0,
    'maya_photo_clue': false,
    'sister_suspicious': false,
    'multimedia_package_owned': false,
  };
}

/// Convenience used by the controller to know where `doc_*` art lives.
@visibleForTesting
String debugResolveAsset(String file) => AssetCatalog.resolve(file);
