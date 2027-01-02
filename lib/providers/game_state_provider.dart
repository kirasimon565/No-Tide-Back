import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../engine/ntb_interpreter.dart';
import '../engine/ntb_markup.dart';
import '../core/constants/app_config.dart';
import '../core/constants/episode_arrival.dart';
import '../core/constants/asset_catalog.dart';
import '../core/util/story_clock.dart';
import '../core/i18n/app_localizations.dart';
import '../models/chat_message.dart';
import '../models/chat_thread.dart';
import '../models/evidence_item.dart';
import '../models/game_save_state.dart';
import '../models/phone_os.dart' show CharacterPresence, FloatingThought;
import '../models/ntb_ast_node.dart';
import '../models/player_profile.dart';
import '../services/audio_service.dart';
import '../services/cloud_save_service.dart';
import '../services/isar_service.dart';
import '../services/local_store.dart';
import '../services/profile_photo.dart';
import 'app_providers.dart';
import 'language_provider.dart';
import 'auth_store_provider.dart';
import '../core/util/crash.dart';
import '../core/util/report.dart';

/// Immutable view of the simulated phone (Screen 4 / 5 chrome).
class GameScreenState {
  const GameScreenState({
    this.profile = const PlayerProfile(),
    this.threads = const <ChatThread>[],
    this.openThreadId,
    this.evidence = const <EvidenceItem>[],
    this.environmentTime = '07:42 AM',
    this.environmentLocation = 'Home - Bedroom',
    this.environmentWeather = 'Clear',
    this.networkStatus = 'ONLINE',
    this.batteryLevel = 82,
    this.signalStrength = 4,
    this.unreadByThread = const <String, int>{},
    this.pendingNotification,
    this.activeChoice,
    this.choiceThreadId,
    this.waitingOnThreadId,
    this.pendingChoiceCost,
    this.pendingChoiceId,
    this.pendingPurchaseRequest = 0,
    this.interpreterStatus = InterpreterStatus.idle,
    this.puzzleRequest,
    this.puzzleRequestSeq = 0,
    this.fadeToBlack = false,
    this.showTextBanner,
    this.showTextCards = const <ShowTextLine>[],
    this.cameraEffect,
    this.ending,
    this.achievements = const <String>[],
    this.isMuted = false,
    this.musicMuted = false,
    this.sfxMuted = false,
    this.paceMultiplier = 1.0,
    this.isRunning = false,
    this.lastSyncedAt,
    this.save,
    this.bootStatus,
    this.bootError,
    this.saveIncompatible = false,
    this.packageNoticePart,
    this.openingEpisode,
    this.openingIsNew = false,
    this.arrivedEpisode,
    this.hallucinatingCharacter,
    this.floatingThought,
    this.glitchTearSeq = 0,
    this.presenceByCharacter = const <String, CharacterPresence>{},
  });

  /// The player's own identity. Mirrored into state (rather than read off the
  /// notifier) so widgets rebuild when the photo or name changes.
  final PlayerProfile profile;

  final List<ChatThread> threads;
  final String? openThreadId;
  final List<EvidenceItem> evidence;
  final String environmentTime;
  final String environmentLocation;
  final String environmentWeather;
  final String networkStatus;
  final int batteryLevel;
  final int signalStrength;
  final Map<String, int> unreadByThread;

  /// In-app banner for a ping in a thread the player is not looking at.
  final InAppNotification? pendingNotification;

  /// Options of the choice drawer currently on screen.
  final List<NtbNode>? activeChoice;

  /// Thread the pending choice belongs to. The drawer must only appear in that
  /// conversation — it used to render in whichever chat was open, so a choice
  /// asked in the group chat could be answered from a private DM.
  final String? choiceThreadId;

  /// The conversation the story is holding for. Non-null means the run has said
  /// its one line and is paused until the player opens that thread — the UI
  /// shows a ping rather than the blocking tap-to-continue veil.
  final String? waitingOnThreadId;

  final int? pendingChoiceCost;

  /// Incremented for every coin request, so the UI can tell "same option asked
  /// again" from "the request I already handled". Without it, a dismissed store
  /// sheet either reopened on every rebuild or swallowed the next attempt.
  final int pendingPurchaseRequest;
  final String? pendingChoiceId;
  final InterpreterStatus interpreterStatus;
  final HackingRequest? puzzleRequest;

  /// Increases with every tool request the script makes.
  ///
  /// The host keys on this rather than on the puzzle id: a script may ask for
  /// the same id twice (`ep1_vid_frame_01` is asked again after a failed run),
  /// and the old dedupe by id could answer *silently* — the request set, no tool
  /// pushed, and a chat that sat on a live request looking frozen.
  final int puzzleRequestSeq;

  final bool fadeToBlack;
  final String? showTextBanner;

  /// Every `@show_text` seen since the episode started, in order. Screen 9
  /// replays these as the title cards of the stinger.
  final List<ShowTextLine> showTextCards;

  final String? cameraEffect;
  final EpisodeEnding? ending;
  final List<String> achievements;
  final bool isMuted;

  /// The two sound switches, persisted locally (see [LocalStore.setFlag]).
  /// [isMuted] stays as the combined read for the composer's speaker button.
  final bool musicMuted;
  final bool sfxMuted;
  final double paceMultiplier;
  final bool isRunning;
  final DateTime? lastSyncedAt;
  final GameSaveState? save;

  /// Live stage text while a game is being (re)started: "SYNCING SAVE...",
  /// "LOADING EPISODE...". Null once the first frame of the relay is ready —
  /// the UI shows a determinate boot plate instead of an endless spinner.
  final String? bootStatus;

  /// The part whose package content is currently withheld, so the chat can show
  /// the offer inline instead of only in a store sheet.
  final String? packageNoticePart;

  /// The chapter the game is assembling before it may speak again.
  ///
  /// Set by a hand-off from a finished episode, or by a cold start that wants to
  /// announce a chapter which arrived while the player was away. The run is
  /// constructed and parked until the screen hands it back through
  /// [GameStateNotifier.beginEpisode], so no bubble can land behind the screen the
  /// player is reading.
  final int? openingEpisode;

  /// True when [openingEpisode] arrived after the player last played, so the gate
  /// is also the announcement.
  final bool openingIsNew;

  /// A chapter that landed while the player was away, to be announced before play
  /// resumes. Set by [GameStateNotifier.noteEpisodeArrival].
  final int? arrivedEpisode;

  /// `@hallucination` target while the effect runs (Episode 2, spec §7). The
  /// overlay host shakes and adds noise for whoever this names; the timer that
  /// clears it lives in the notifier.
  final String? hallucinatingCharacter;

  /// The current `@thought floating="true"` line (spec §9), or null. Rendered
  /// by the overlay host over every route; cleared by the notifier after the
  /// authored 1.5s-in / 3s-hold / 1.5s-out.
  final FloatingThought? floatingThought;

  /// Bumped when the player crosses group → DM mid-hallucination (spec §7's
  /// screen tear). Keyed, not boolean, so two tears in a row both replay.
  final int glitchTearSeq;

  /// Last-seen presence per character (`@online`/`@offline`/`@location`
  /// under the current `@environment`). Drives the chat header status and
  /// the dossier's "last seen" data point.
  final Map<String, CharacterPresence> presenceByCharacter;

  /// True when the fake status bar should read "No Service" in muted red:
  /// one bar or less, a jammer/lockdown network readout, or a hallucination.
  bool get signalLost {
    if (hallucinatingCharacter != null) return true;
    if (signalStrength <= 1) return true;
    final String net = networkStatus.toUpperCase();
    return net.contains('LOCKDOWN') ||
        net.contains('TIMEOUT') ||
        net.contains('INTERFERENCE') ||
        net.contains('NO SERVICE') ||
        net.contains('OFFLINE');
  }

  CharacterPresence presenceFor(String characterId) =>
      presenceByCharacter[characterId.toLowerCase()] ??
      const CharacterPresence(online: false);

  /// Set when booting failed. The setup screen surfaces this instead of
  /// spinning forever with no explanation.
  final String? bootError;

  /// True when the save on file cannot be mapped onto the current program:
  /// its pointer no longer names the line it was saved on (the script
  /// changed under it since) and no anchored node identifies where it
  /// belongs. No interpreter is created in this state — resuming onto a
  /// guessed line replays answered choices and skips pending ones, which
  /// reads as a scrambled chat. The overlay host offers a reset instead;
  /// the history stays browsable until the player chooses.
  final bool saveIncompatible;

  int get unreadTotal =>
      unreadByThread.values.fold<int>(0, (int sum, int v) => sum + v);

  int get evidenceCount => evidence.length;

  /// Messenger-list rule: the group chat is always present, but a private
  /// thread only exists once that character has actually written to it. Every
  /// character used to sit in the inbox from the first frame, which spoils the
  /// cast (Kathy, Kai, Beatrice) before the script ever introduces them.
  ///
  /// [startedThreads] is the set of thread ids that ever received a message;
  /// it is persisted with the save so a resumed run keeps its inbox.
  List<ChatThread> threadsFor(
    ChatCategory? category, {
    Set<String> startedThreads = const <String>{},
  }) {
    final List<ChatThread> source = <ChatThread>[
      // Optional threads (the B.H. records line) are not part of the seeded
      // list, so they are merged in here — and, like a DM, only once they
      // actually carry a line.
      ...threads,
      for (final ChatThread t in ChatThreads.optional)
        if (thread(t.threadId) == null) t,
    ].where((ChatThread t) {
      if (category != null && t.category != category) return false;
      if (t.isGroup) return true; // the island group chat is always online
      // A thread that already carries a preview has content by definition, even
      // if the started-set was lost in a restore.
      if (t.lastMessagePreview.isNotEmpty) return true;
      return startedThreads.contains(t.threadId);
    }).toList()
      ..sort((ChatThread a, ChatThread b) => a.sortOrder.compareTo(b.sortOrder));
    return List<ChatThread>.unmodifiable(source);
  }

  /// The conversation a pending choice belongs to, resolved to a thread the UI
  /// can actually open. Null when nothing is pending.
  String? get pendingChoiceThread {
    final String? owner = choiceThreadId;
    if (owner == null || owner.isEmpty) return null;
    // A script can name a conversation that has not been seeded (a DM the cast
    // list does not key on). The drawer is gated on the owner matching the open
    // thread, so an unresolvable id left the choice unanswerable and the story
    // walked past it. Normalise the known shapes.
    if (thread(owner) != null) return owner;
    if (owner == 'group' || owner == 'group_chat') return 'group_island';
    if (!owner.startsWith('dm_')) {
      final String candidate = 'dm_$owner';
      if (thread(candidate) != null) return candidate;
    }
    return owner;
  }

  ChatThread? thread(String? id) {
    if (id == null) return null;
    for (final ChatThread t in threads) {
      if (t.threadId == id) return t;
    }
    for (final ChatThread t in ChatThreads.optional) {
      if (t.threadId == id) return t;
    }
    return null;
  }

  GameScreenState copyWith({
    List<ChatThread>? threads,
    String? openThreadId,
    bool clearOpenThread = false,
    List<EvidenceItem>? evidence,
    String? environmentTime,
    String? environmentLocation,
    String? environmentWeather,
    String? networkStatus,
    int? batteryLevel,
    int? signalStrength,
    PlayerProfile? profile,
    Map<String, int>? unreadByThread,
    InAppNotification? pendingNotification,
    bool clearNotification = false,
    List<NtbNode>? activeChoice,
    String? choiceThreadId,
    String? waitingOnThreadId,
    bool clearWaitingOnThread = false,
    bool clearChoice = false,
    int? pendingChoiceCost,
    String? pendingChoiceId,
    int? pendingPurchaseRequest,
    InterpreterStatus? interpreterStatus,
    HackingRequest? puzzleRequest,
    bool clearPuzzle = false,
    int? puzzleRequestSeq,
    bool? fadeToBlack,
    String? showTextBanner,
    bool clearTextBanner = false,
    List<ShowTextLine>? showTextCards,
    String? cameraEffect,
    bool clearCameraEffect = false,
    EpisodeEnding? ending,
    bool clearEnding = false,
    List<String>? achievements,
    bool? isMuted,
    bool? musicMuted,
    bool? sfxMuted,
    double? paceMultiplier,
    bool? isRunning,
    DateTime? lastSyncedAt,
    GameSaveState? save,
    String? bootStatus,
    String? bootError,
    bool? saveIncompatible,
    bool clearBoot = false,
    String? packageNoticePart,
    bool clearPackageNotice = false,
    int? openingEpisode,
    bool clearOpening = false,
    bool? openingIsNew,
    int? arrivedEpisode,
    bool clearArrived = false,
    String? hallucinatingCharacter,
    bool clearHallucination = false,
    FloatingThought? floatingThought,
    bool clearFloatingThought = false,
    int? glitchTearSeq,
    Map<String, CharacterPresence>? presenceByCharacter,
  }) =>
      GameScreenState(
        profile: profile ?? this.profile,
        threads: threads ?? this.threads,
        openThreadId: clearOpenThread ? null : (openThreadId ?? this.openThreadId),
        evidence: evidence ?? this.evidence,
        environmentTime: environmentTime ?? this.environmentTime,
        environmentLocation: environmentLocation ?? this.environmentLocation,
        environmentWeather: environmentWeather ?? this.environmentWeather,
        networkStatus: networkStatus ?? this.networkStatus,
        batteryLevel: batteryLevel ?? this.batteryLevel,
        signalStrength: signalStrength ?? this.signalStrength,
        unreadByThread: unreadByThread ?? this.unreadByThread,
        pendingNotification:
            clearNotification ? null : (pendingNotification ?? this.pendingNotification),
        activeChoice: clearChoice ? null : (activeChoice ?? this.activeChoice),
        choiceThreadId: clearChoice ? null : (choiceThreadId ?? this.choiceThreadId),
        waitingOnThreadId: clearWaitingOnThread
            ? null
            : (waitingOnThreadId ?? this.waitingOnThreadId),
        pendingChoiceCost: pendingChoiceCost ?? this.pendingChoiceCost,
        pendingChoiceId: pendingChoiceId ?? this.pendingChoiceId,
        pendingPurchaseRequest:
            pendingPurchaseRequest ?? this.pendingPurchaseRequest,
        interpreterStatus: interpreterStatus ?? this.interpreterStatus,
        puzzleRequest: clearPuzzle ? null : (puzzleRequest ?? this.puzzleRequest),
        puzzleRequestSeq: puzzleRequestSeq ?? this.puzzleRequestSeq,
        fadeToBlack: fadeToBlack ?? this.fadeToBlack,
        showTextBanner:
            clearTextBanner ? null : (showTextBanner ?? this.showTextBanner),
        showTextCards: showTextCards ?? this.showTextCards,
        cameraEffect: clearCameraEffect ? null : (cameraEffect ?? this.cameraEffect),
        ending: clearEnding ? null : (ending ?? this.ending),
        achievements: achievements ?? this.achievements,
        isMuted: isMuted ?? this.isMuted,
        musicMuted: musicMuted ?? this.musicMuted,
        sfxMuted: sfxMuted ?? this.sfxMuted,
        paceMultiplier: paceMultiplier ?? this.paceMultiplier,
        isRunning: isRunning ?? this.isRunning,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        save: save ?? this.save,
        bootStatus: clearBoot ? null : (bootStatus ?? this.bootStatus),
        bootError: clearBoot ? null : (bootError ?? this.bootError),
        saveIncompatible: saveIncompatible ?? this.saveIncompatible,
        packageNoticePart: clearPackageNotice
            ? null
            : (packageNoticePart ?? this.packageNoticePart),
        openingEpisode:
            clearOpening ? null : (openingEpisode ?? this.openingEpisode),
        openingIsNew: openingIsNew ?? (clearOpening ? false : this.openingIsNew),
        arrivedEpisode:
            clearArrived ? null : (arrivedEpisode ?? this.arrivedEpisode),
        hallucinatingCharacter: clearHallucination
            ? null
            : (hallucinatingCharacter ?? this.hallucinatingCharacter),
        floatingThought: clearFloatingThought
            ? null
            : (floatingThought ?? this.floatingThought),
        glitchTearSeq: glitchTearSeq ?? this.glitchTearSeq,
        presenceByCharacter: presenceByCharacter ?? this.presenceByCharacter,
      );
}

class InAppNotification {
  const InAppNotification({
    required this.threadId,
    required this.senderName,
    required this.text,
    this.senderId = '',
  });

  final String threadId;
  final String senderName;
  final String text;

  /// Who wrote it, so the pop-up can wear their face instead of a bell icon.
  final String senderId;

  /// No lifetime: the card is persistent by design and stays until the
  /// player taps it open, closes it, or swipes it down. Queued cards
  /// wait in the provider and advance on dismissal.
}

class HackingRequest {
  const HackingRequest({
    required this.puzzleId,
    required this.difficulty,
    required this.targetFile,
    required this.completer,
  });

  final String puzzleId;
  final String difficulty;
  final String targetFile;

  /// Resolves the suspended `@custom action="launch_hacking_tool"`.
  final Completer<String> completer;
}

/// One `@show_text` card captured from the script, in authored order.
class ShowTextLine {
  const ShowTextLine({required this.text, required this.duration});

  final String text;

  /// `duration=` in seconds.
  final double duration;
}

class EpisodeEnding {
  const EpisodeEnding({
    required this.title,
    this.nextEpisode,
    this.evidenceCount = 0,
    this.trust = const <String, int>{},
  });

  final String title;
  final String? nextEpisode;
  final int evidenceCount;
  final Map<String, int> trust;
}

/// Owns the interpreter, the local mirror and every directive side effect.
class GameStateNotifier extends Notifier<GameScreenState>
    implements NtbRuntime, ThreadEntryAware {
  /// The reader's strings, resolved fresh on every use: a sentence
  /// composed here (a boot failure, a package gate, a presence line)
  /// follows the current language instead of the one at boot.
  AppLocalizations get _l10n =>
      AppLocalizations.forLocale(ref.read(languageProvider));

  IsarService? _db;
  NtbInterpreter? _interpreter;

  /// True while a chapter is parked behind its gates (assemble, then
  /// arrival) with an interpreter waiting to be driven. Set wherever
  /// `openingEpisode` is parked; consumed when the gates hand the run back.
  bool _chapterParked = false;
  NtbProgram? _program;

  /// The language [_program] was parsed in. [_program] outlives a locale
  /// switch (it is assigned by start/resume and never by the language
  /// provider), so resume() must not trust it blindly after Settings has
  /// changed the language under a finished run. Null means "not tracked"
  /// (a caller-supplied program), which is trusted as-is.
  String? _programLanguageCode;

  /// Generation of the latest language-swap request. A swap awaits a
  /// parse and a persist; a second switch (or an account change) bumps
  /// this so the stale swap stands down before it touches the run.
  int _languageSwapSerial = 0;
  PlayerProfile _profile = const PlayerProfile();

  /// True once the player has completed Screen 3, so a cloud checkpoint never
  /// overwrites an existing profile with the default one.
  bool _profileSet = false;
  final Map<String, List<ChatMessage>> _messages = <String, List<ChatMessage>>{};

  /// Pairs the interpreter's synchronous `onMessage` / `onThreadUpdate` calls.
  ///
  /// On resume the pointer can land on a bubble that was already mirrored. The
  /// bubble itself is deduplicated, and its bookkeeping update must be too —
  /// otherwise one replayed line increments the unread badge a second time.
  String? _lastOnMessageThreadId;
  String? _lastOnMessageDeliveryKey;
  bool _lastOnMessageWasDuplicate = false;

  Completer<NtbNode?>? _choiceCompleter;
  Completer<void>? _inputCompleter;

  /// The tool answer the interpreter is parked on.
  ///
  /// The request itself lives in the state, but the interpreter is parked on
  /// this future, so keeping it here lets a teardown reason about it without
  /// reading `state` in a lifecycle hook. It is cleared whenever it is answered.
  ///
  /// Read by the teardown path only, through [_releasePuzzle], which is why the
  /// analyzer cannot see a use at the assignment sites.
  @visibleForTesting
  Completer<String>? puzzleCompleterForTest;
  bool _syncing = false;
  bool _accountSwitchInProgress = false;
  String? _restoringAccountUid;
  int _accountGeneration = 0;
  Completer<void>? _autosaveCompletion;
  Completer<void>? _persistCompletion;
  final Set<Future<void>> _accountScopedWrites = <Future<void>>{};

  /// The season table the hand-off reads.
  ///
  /// Defaults to the real one. The hand-off from a finished episode to the next
  /// one cannot be tested any other way while only Episode 1 is installed — the
  /// branch that matters is precisely the one that does not exist yet — so a test
  /// hands it a two-episode table and drives the real code.
  @visibleForTesting
  Map<int, List<String>> seasonScripts = AppConfig.episodeScripts;

  /// Set when the container goes away.
  ///
  /// The interpreter is driven in the background (it parks on choices and
  /// bubbles, so it cannot be awaited), which means a resume can be in flight
  /// when the app is torn down. Publishing after that touched a disposed `ref`
  /// and threw inside the run; nothing should publish once the state is gone.
  bool _disposed = false;
  String _saveSlot = 'active';

  bool _accountOperationIsCurrent(int generation) =>
      !_disposed &&
      !_accountDeleted &&
      !_accountSwitchInProgress &&
      generation == _accountGeneration;

  Future<void> _trackAccountScopedWrite(Future<void> write) {
    _accountScopedWrites.add(write);
    return write.whenComplete(() => _accountScopedWrites.remove(write));
  }

  /// Threads that have carried at least one message (or that the script
  /// explicitly opened). Persisted through the save variables so the inbox
  /// does not "un-reveal" a conversation on resume.
  final Set<String> _startedThreads = <String>{};

  Set<String> get startedThreads => Set<String>.unmodifiable(_startedThreads);

  void _markThreadStarted(String threadId) {
    if (threadId.isEmpty) return;
    if (_startedThreads.add(threadId)) {
      // Cheap state bump so the inbox re-renders with the new row.
      state = state.copyWith(threads: state.threads);
    }
  }

  /// True once the local feed came back from the cloud, so a resumed run can
  /// skip re-delivering lines it already has.
  bool _restoredFromCloud = false;

  /// Removes messages the interpreter emits that the restored feed already
  /// contains. Called at a checkpoint, i.e. exactly where a resume begins.
  void _dedupeRestored() {
    if (!_restoredFromCloud) return;
    _restoredFromCloud = false;
    for (final MapEntry<String, List<ChatMessage>> entry in _messages.entries) {
      final Set<String> seen = <String>{};
      final List<ChatMessage> unique = <ChatMessage>[];
      for (final ChatMessage message in entry.value) {
        if (!seen.add(message.deliveryKey)) continue;
        unique.add(message);
      }
      if (unique.length != entry.value.length) {
        entry.value
          ..clear()
          ..addAll(unique);
      }
    }
    state = state.copyWith(threads: state.threads);
  }

  static Set<String> _decodeStarted(Object? raw) {
    if (raw is List) return raw.map((Object? e) => '$e').toSet();
    if (raw is String && raw.isNotEmpty) return raw.split(',').toSet();
    return <String>{};
  }

  IsarService get db {
    final IsarService? service = _db;
    if (service == null) throw StateError('Local mirror is not open yet');
    return service;
  }

  @override
  GameScreenState build() {
    ref.onDispose(() {
      // Publish nothing from here on. The run is deliberately *not* woken: a
      // completer completed at teardown lets the interpreter execute one more
      // instruction, and that instruction writes to a state that is gone.
      // Leaving it parked is what a torn-down app wants anyway.
      _disposed = true;
      _hallucinationTimer?.cancel();
      _floatingThoughtTimer?.cancel();
      _interpreter?.requestStop();
    });
    // Buying the pack mid-episode has to open the rest of the current part, not
    // the next one. Nothing used to carry the purchase into a running
    // interpreter, which is a second reason the pack looked inert.
    ref.listen<PlayerEconomyState>(economyProvider, (PlayerEconomyState? before, PlayerEconomyState after) {
      before ??= const PlayerEconomyState();
      if (before.multimediaUnlocked == after.multimediaUnlocked) return;
      _interpreter?.setMultimediaOwned(after.multimediaUnlocked);
    });
    // A live language switch must move the RUN, not just the chrome.
    // The interpreter holds the program it was constructed with forever,
    // so without this the stream keeps speaking the boot language (and
    // the delivered history stays in it) while every UI string around
    // it has already changed. The swap reuses the cold-resume hand-off:
    // persist the live pointer, stop the old interpreter, re-map the
    // delivered history onto the new program by node identity, and
    // resume from exactly there.
    ref.listen<Locale>(languageProvider, (Locale? before, Locale after) {
      if (before == null || before.languageCode == after.languageCode) {
        return;
      }
      // "A run is loaded", NOT state.isRunning: that flag mirrors
      // interpreter.status == running, so it is false at every park —
      // a choice on screen, a delivery gate, a puzzle. Those are
      // exactly the moments a mid-scene switch must still swap (the
      // parked node re-executes against the new program). Only a run
      // at its end stands down; the next start/resume resolves the
      // current language fresh.
      if (_interpreter == null ||
          _program == null ||
          _interpreter!.status == InterpreterStatus.ended) {
        return;
      }
      unawaited(_swapLanguageProgram(after));
    });
    // Hydrate synchronously from the local mirror so the first paint already
    // shows the inbox. Screen 0 guarantees the DB is open before any screen
    // reads this provider; the guard keeps widget tests able to build it.
    final IsarService? service = IsarService.available;
    _db = service;
    if (service == null) {
      return const GameScreenState(threads: ChatThreads.seed);
    }
    final String? activeUid = service.activeAccountUid;
    _accountDeleted = activeUid != null &&
        service.store?.isAccountDeletionPending(activeUid) == true;
    _accountSwitchInProgress = _accountDeleted;
    _profile = service.loadProfile();
    _profileSet = service.readProfileRaw();
    final List<ChatThread> threads = service.loadThreads();
    final GameSaveState? save = service.activeSave;
    final List<EvidenceItem> evidence = service.loadEvidence();
    for (final ChatThread thread in threads) {
      final List<ChatMessage> stored = service.loadMessages(thread.threadId);
      _messages[thread.threadId] = stored;
      // A thread with history is a thread the player has opened the phone for.
      if (stored.isNotEmpty) _startedThreads.add(thread.threadId);
    }
    _startedThreads.addAll(_decodeStarted(save?.variables['started_threads']));
    _startedThreads.add('group_island');
    // Sound switches are a phone setting, so they are read here — with the
    // store already open — and applied to the audio service straight away, so
    // the intro's first cue is already silent for a player who muted it last
    // time. State carries the same two values below.
    final Map<String, Object?> flags =
        service.store?.readFlags() ?? const <String, Object?>{};
    final bool sfxOff = flags['sfxMuted'] as bool? ?? false;
    final bool musicOff = flags['musicMuted'] as bool? ?? false;
    if (AudioService.canUsePlatform) {
      final audio = ref.read(audioServiceProvider);
      audio.setSfxMuted(sfxOff);
      audio.setMusicMuted(musicOff);
    }
    // After the buckets, so a real conversation is never replaced by a
    // one-line record.
    _restoreLastMedia(service.loadInboxLastMedia());

    return GameScreenState(
      profile: _profile,
      threads: threads,
      evidence: evidence,
      save: save,
      environmentTime: save?.environmentTime ?? '07:42 AM',
      environmentLocation: save?.environmentLocation ?? 'Home - Bedroom',
      environmentWeather: save?.environmentWeather ?? 'Clear',
      achievements: save?.achievements ?? const <String>[],
      // The thread rows persist their own unread counts, and every card, badge
      // and dock number reads from this map. Hydrating it empty meant a restart
      // silently cleared the board: no glow, no count, on a conversation whose
      // row still said "2".
      unreadByThread: <String, int>{
        for (final ChatThread thread in threads)
          if (thread.unreadCount > 0) thread.threadId: thread.unreadCount,
      },
      isMuted: sfxOff && musicOff,
      sfxMuted: sfxOff,
      musicMuted: musicOff,
    );
  }

  // ------------------------------------------------------------------ profile
  PlayerProfile get profile => _profile;

  /// Applies a text-only edit (name, pronouns, bio, notes).
  ///
  /// Text edits must never touch the photo: the profile screen saves on every
  /// keystroke, and a stale snapshot racing a pending photo pick would either
  /// drop the new path or delete the file that was just written. This keeps
  /// whatever portrait is currently stored.
  Future<void> updateProfileText({
    String? playerName,
    PlayerGender? gender,
    String? bio,
    String? notes,
  }) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    final AuthUserInfo? auth = ref.read(authUserProvider).value;
    final String? accountUid =
        auth != null && auth.isSignedIn ? auth.uid : null;
    // `playerName` is only honoured while no name has been chosen; after that
    // the field is locked and the request is dropped rather than written.
    final PlayerProfile next = _profile.copyWith(
      playerName: _profile.hasChosenName ? null : playerName,
      gender: gender,
      bio: bio,
      notes: notes,
    );
    if (next == _profile) return;
    _profile = next;
    _profileSet = true;
    state = state.copyWith(profile: _profile);
    await _trackAccountScopedWrite(db.saveProfile(next));
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    if (accountUid != null &&
        ref.read(authUserProvider).value?.uid == accountUid) {
      try {
        await _trackAccountScopedWrite(
          ref.read(gameStoreProvider).saveProfile(next),
        );
      } catch (_) {
        // Best-effort cloud mirror: the local save above already landed.
        // Without an initialized Firebase app the store provider is in
        // error state and reading it throws — swallow rather than fail
        // the whole save (widget tests, a broken google-services.json).
      }
    }
  }

  Future<void> saveProfile(PlayerProfile profile) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    final AuthUserInfo? auth = ref.read(authUserProvider).value;
    final String? accountUid =
        auth != null && auth.isSignedIn ? auth.uid : null;
    final String? previousPhoto = _profile.photoPath;
    // The name is fixed once chosen — see [PlayerProfile.hasChosenName]. The UI
    // locks the field, and this is the enforcement behind it: a stale save, a
    // restored cloud profile or a replay must not rename a running character.
    final PlayerProfile next = _profile.hasChosenName
        ? profile.copyWith(playerName: _profile.playerName)
        : profile;
    _profile = next;
    _profileSet = true;
    state = state.copyWith(profile: _profile);
    await _trackAccountScopedWrite(db.saveProfile(next));
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    // Only after the new path is persisted, drop the old file. Guarded so a
    // save that carries the same path twice cannot delete the live photo.
    if (previousPhoto != null &&
        previousPhoto != next.photoPath &&
        ProfilePhoto.exists(previousPhoto)) {
      await ProfilePhoto.discard(previousPhoto);
    }
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    if (accountUid != null &&
        ref.read(authUserProvider).value?.uid == accountUid) {
      try {
        await _trackAccountScopedWrite(
          ref.read(gameStoreProvider).saveProfile(next),
        );
      } catch (_) {
        // Best-effort cloud mirror: the local save above already landed.
        // Without an initialized Firebase app the store provider is in
        // error state and reading it throws — swallow rather than fail
        // the whole save (widget tests, a broken google-services.json).
      }
    }
  }

  // ------------------------------------------------------------- interpreter
  /// Starts a brand new playthrough at `:: ep1_start`.
  ///
  /// **This must never block.** `NtbInterpreter.run()` does not return when it
  /// needs the player: it parks inside `@choice` / `@wait_input` until the UI
  /// answers. `ep1_start` reaches its first `@choice` after ~20 messages, so
  /// awaiting `run()` here made the caller's `await` hang forever — that is
  /// exactly what "BOOTING DEVICE..." spinning with no end was.
  ///
  /// Also: the interpreter is a *pull* state machine that only publishes via
  /// `state = ...` when something is emitted. Awaiting it on the UI isolate
  /// gave the frame loop nothing to paint between directives, so the phone sat
  /// on the first two messages. Awaiting just the first scene (which lands in
  /// `awaitingChoice`) and letting the reader continue by choice fixes both.
  Future<void> startNewGame({NtbProgram? program}) => _startRun(program: program);

  /// Replays one chapter, leaving the rest of the season alone.
  ///
  /// REPLAY used to call [startNewGame], which opens the whole installed program at
  /// its first line. With a later episode installed that means a player sitting at
  /// the end of Episode 1 is restarted into Episode 1 while the save says they are
  /// in Episode 2 — and the hand-off does not rescue it, because their pointer is no
  /// longer on an ending. This opens *this* chapter's first part, which is what the
  /// button has always said it does.
  ///
  /// Variables are reset to the chapter's defaults, exactly as a full replay reset
  /// them: replaying is starting over, and a replay that kept the last run's flags
  /// would answer its own choices.
  Future<void> startEpisode({
    required int episodeNumber,
    NtbProgram? program,
  }) =>
      _startRun(program: program, episodeNumber: episodeNumber);

  /// Developer testing aid (hidden Settings gesture): start a fresh run at an
  /// arbitrary part, driving straight in with no arrival screen. Episode
  /// openings go through [startEpisode] instead so they keep the gate a real
  /// hand-off shows. Exists so verifying a late scene never means replaying
  /// the season from the top.
  Future<void> debugJumpToPart(int partNumber, {NtbProgram? program}) =>
      _startRun(program: program, partNumber: partNumber);

  Future<void> _startRun({
    NtbProgram? program,
    int? episodeNumber,
    int? partNumber,
  }) =>
      _trackAccountScopedWrite(
        _startRunBody(
          program: program,
          episodeNumber: episodeNumber,
          partNumber: partNumber,
        ),
      );

  Future<void> _startRunBody({
    NtbProgram? program,
    int? episodeNumber,
    int? partNumber,
  }) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    state = state.copyWith(bootStatus: 'LOADING EPISODE...');

    final NtbProgram resolved =
        program ?? (await ref.read(ntbProgramProvider.future)).program;
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    _program = resolved;
    _programLanguageCode = program == null
        ? ref.read(languageProvider).languageCode
        : null;

    // The next run must not inherit a banner or a queued ping from the run being
    // replaced. A stale banner timer is also guarded by notification identity in
    // NotificationBannerHost, so it cannot dismiss a new run's first message.
    _pingQueue.clear();
    state = state.copyWith(
      bootStatus: 'CLEARING OLD RELAY...',
      clearNotification: true,
    );
    await db.clearMessages();
    if (!_accountOperationIsCurrent(accountGeneration)) return;

    // And the cloud copy of the conversation, not only the device's.
    //
    // This is what Stacey hit: a replay wiped the local mirror, then the first
    // checkpoint of the new run pulled the finished run's chat back out of
    // Firestore and mixed it into the opening scenes. The push only appends, so
    // nothing short of deleting the mirrored threads removes them.
    //
    // Not awaited: a replay must start even with no network, and `pullMessages`
    // independently refuses a previous run by its run id.
    String? accountId;
    try {
      accountId = ref.read(gameStoreProvider).uid;
    } catch (_) {
      // No initialized Firebase on this run: nothing cloud-side to clear.
    }
    if (accountId != null) {
      unawaited(
        _trackAccountScopedWrite(
          _clearCloudThreadsForAccount(
            accountId,
            accountGeneration: accountGeneration,
          ),
        ),
      );
    }

    // Clear every run-scoped cache, not just seeded message buckets. DMs and
    // the optional records thread can be created dynamically; reactions,
    // thumbnails, typing names and cloud mirror counts are all keyed to the old
    // history and otherwise leak into a replay that reuses its script ids.
    _messages.clear();
    for (final ChatThread thread in ChatThreads.seed) {
      _messages[thread.threadId] = <ChatMessage>[];
    }
    _messages['system'] = <ChatMessage>[];
    _thumbnailFallback.clear();
    _mirroredCount.clear();
    _pingQueue.clear();
    _typingCharacters.clear();
    _reactions.clear();
    _reactionSenders.clear();
    _lastStampedThread = null;
    _sceneStamps = 0;
    _restoredFromCloud = false;
    _lastOnMessageThreadId = null;
    _lastOnMessageDeliveryKey = null;
    _lastOnMessageWasDuplicate = false;
    _saveSlot = 'active';

    await db.saveInboxLastMedia(<String, dynamic>{});
    await db.saveEvidence(<EvidenceItem>[]);
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    await db.saveThreads(ChatThreads.seed);
    if (!_accountOperationIsCurrent(accountGeneration)) return;

    // Fresh run: only the island group chat exists until someone DMs you.
    _startedThreads
      ..clear()
      ..add('group_island');

    state = state.copyWith(bootStatus: 'SEEDING DEVICE...');
    // A new playthrough gets its own id. Everything the interpreter emits from
    // here carries it, which is what lets a cloud copy from a finished run be
    // told apart from the run in progress — the script ids are identical on every
    // playthrough, so nothing else can.
    final String runId = 'run_${DateTime.now().millisecondsSinceEpoch}';
    // Where the run opens: the start of the whole season for a new game, or the
    // start of one chapter for a replay.
    final int startPart = partNumber ??
        (episodeNumber == null
            ? 1
            : AppConfig.startPartIn(seasonScripts, episodeNumber));
    final GameSaveState fresh = GameSaveState.fresh.copyWith(
      slotId: 'active',
      runId: runId,
      partNumber: startPart,
      episodeNumber: AppConfig.episodeForPartIn(seasonScripts, startPart),
      instructionPointerIndex: resolved.partStartIndex[startPart] ?? 0,
      variables: <String, dynamic>{
        ...GameSaveStateDefaults.variables,
        'multimedia_package_owned':
            ref.read(economyProvider).multimediaUnlocked,
        'player_name': _profile.playerName,
      },
      updatedAt: DateTime.now(),
    );
    await db.saveActive(fresh);
    if (!_accountOperationIsCurrent(accountGeneration)) return;

    final GameScreenState previousState = state;
    // A fresh run is a new phone session, not a partial patch on the old one.
    // Rebuilding the state clears transient overlays, old network/clock values,
    // waiting markers, puzzle requests, and the banner that copyWith would keep
    // unless each nullable field were cleared by hand. Keep only player settings.
    state = GameScreenState(
      profile: _profile,
      threads: ChatThreads.seed,
      evidence: const <EvidenceItem>[],
      environmentTime: '07:42 AM',
      environmentLocation: 'Home - Bedroom',
      environmentWeather: 'Clear',
      networkStatus: 'ONLINE',
      batteryLevel: previousState.batteryLevel,
      signalStrength: 4,
      unreadByThread: const <String, int>{},
      puzzleRequestSeq: previousState.puzzleRequestSeq,
      achievements: const <String>[],
      isMuted: previousState.isMuted,
      musicMuted: previousState.musicMuted,
      sfxMuted: previousState.sfxMuted,
      paceMultiplier: previousState.paceMultiplier,
      save: fresh,
      bootStatus: 'OPENING RELAY...',
    );

    _interpreter = NtbInterpreter(
      program: resolved,
      runtime: this,
      localize: (String key, Map<String, Object?> args) =>
          _l10n.tf(key, args),
      initialVariables: fresh.variables,
      paceMultiplier: state.paceMultiplier,
      startIndex: startPart > 1 ? (resolved.partStartIndex[startPart] ?? 0) : 0,
    )
      // A conversation the player is not reading gets one line and waits for
      // them. Off only in headless consumers, never in the app.
      ..deliversOnlyWhenRead = true;

    // A replay of a chapter that is not the first one assembles behind the same
    // screen a hand-off uses, so the player is not dropped mid-chapter with the
    // season's own chapter card already gone.
    if (episodeNumber != null && startPart > 1) {
      _chapterParked = true;
      state = state.copyWith(
        openingEpisode: episodeNumber,
        openingIsNew: false,
      );
      return;
    }

    unawaited(_drive());
  }

  Future<void> _clearCloudThreadsForAccount(
    String accountUid, {
    required int accountGeneration,
  }) async {
    try {
      if (!_accountOperationIsCurrent(accountGeneration) ||
          ref.read(authUserProvider).value?.uid != accountUid) {
        return;
      }
      final CloudSaveService cloud =
          await ref.read(cloudSaveServiceProvider.future);
      if (!_accountOperationIsCurrent(accountGeneration) ||
          ref.read(authUserProvider).value?.uid != accountUid) {
        return;
      }
      await cloud.clearCloudThreads(accountUid);
    } catch (error) {
      debugPrint('startNewGame: cloud thread wipe skipped: $error');
    }
  }

  /// Runs the interpreter until it needs the player, without ever blocking the
  /// caller. Safe to call after every choice / tap: `run()` is re-entrant and
  /// returns immediately while a previous pass is still parked.
  Future<void> _drive() async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final NtbInterpreter? interpreter = _interpreter;
    if (interpreter == null) return;
    try {
      await interpreter.run();
    } catch (error, stack) {
      if (_disposed ||
          _accountSwitchInProgress ||
          _accountDeleted ||
          !identical(_interpreter, interpreter)) {
        return;
      }
      state = state.copyWith(
        // The player gets a sentence, the log gets the exception. This string
        // used to be 'RELAY FAULT: <raw exception>' and nothing displayed it.
        bootError: Report.fault(
          'GameStateNotifier._drive',
          error,
          playerMessage: _l10n.t('notify.relay_dropped_save'),
        ),
        bootStatus: null,
        interpreterStatus: InterpreterStatus.paused,
        isRunning: false,
      );
      debugPrint('GameStateNotifier: interpreter fault: $error\n$stack');
      return;
    }
    // Reading `state` is as forbidden as writing it once the notifier is gone,
    // and the run above yields for as long as the script paces.
    if (_disposed ||
        _accountSwitchInProgress ||
        _accountDeleted ||
        !identical(_interpreter, interpreter)) {
      return;
    }
    if (state.bootStatus != null) {
      state = state.copyWith(clearBoot: true);
    }
    _publishStatus();
  }

  /// Clears a boot failure so the player can retry from the setup screen.
  void clearBootError() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    state = state.copyWith(clearBoot: true);
  }

  /// Resumes the run in progress at its stored pointer.
  ///
  /// **This used to restart the story on a cold start.** `_program` is only
  /// assigned by [startNewGame] and [resume] itself, so on a fresh launch it is
  /// null even though a save exists — and `resolved == null` fell through to
  /// `startNewGame()`. The player closed the app mid-episode, opened it, tapped
  /// CONTINUE, and every conversation began again from the first line.
  ///
  /// The parsed program is a provider, not local state, so resolving it here
  /// (it is already parsed during boot, so this does not block) is enough.
  Future<void> resume({NtbProgram? program}) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    final GameSaveState? save = state.save ?? db.activeSave;
    NtbProgram? resolved = program ?? _program;
    if (program == null &&
        resolved != null &&
        _programLanguageCode != null &&
        _programLanguageCode !=
            ref.read(languageProvider).languageCode) {
      // The cache was parsed in the previous language (the player
      // switched while no run was live, so no swap fired). Re-resolving
      // is safe: locale scripts are structural twins, so every save
      // pointer and node id still lines up.
      resolved = null;
    }
    if (save == null) {
      // No run at all: this really is a new game.
      await startNewGame(program: resolved);
      return;
    }
    bool resolvedFresh = false;
    if (resolved == null) {
      try {
        resolved = (await ref.read(ntbProgramProvider.future)).program;
        resolvedFresh = resolved != null;
      } catch (error) {
        debugPrint('GameStateNotifier.resume: episode would not parse: $error');
      }
      if (!_accountOperationIsCurrent(accountGeneration)) return;
      if (resolved == null) {
        // Parsing failed *and* there is a save to honour. Starting over would
        // throw the run away, and there is nothing useful to resume into, so
        // say so rather than silently replaying the episode.
        state = state.copyWith(
          isRunning: false,
          bootError: _l10n.t('notify.episode_open_failed'),
        );
        return;
      }
    }
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    _program = resolved;
    _programLanguageCode = program == null
        ? ref.read(languageProvider).languageCode
        : _programLanguageCode;
    if (resolvedFresh) {
      // A program parsed just now, in the current language, against
      // history delivered in an earlier one (a switch made while no run
      // was live, or a cold launch after one). Re-mapping by node
      // identity is a no-op when the languages already match — the
      // interpolated texts compare equal — so this is safe to run on
      // every fresh resolution.
      _remapHistoryToProgram(resolved);
    }

    // The saved pointer must still name the line it was saved on in THIS
    // program. Locale twins guarantee that across a language switch; a
    // script edited since the save was written does not, and resuming
    // onto a guessed line scrambles the chat. An unmappable save stops
    // here — no interpreter, history intact — and the overlay host
    // offers the reset (see `saveIncompatible`).
    final int? startIndex = validatedPointer(resolved, save);
    if (startIndex == null) {
      debugPrint(
        'GameStateNotifier.resume: save pointer '
        '${save.instructionPointerIndex} does not map onto the '
        '${resolved.length}-instruction program '
        '(scene ${save.currentSceneLabel}); holding for reset',
      );
      _interpreter = null;
      state = state.copyWith(
        isRunning: false,
        interpreterStatus: InterpreterStatus.idle,
        saveIncompatible: true,
        clearBoot: true,
      );
      return;
    }

    // **A finished episode hands over to the next one, if it is installed.**
    //
    // Without this a player who reached `@end_scene` is resumed onto the very same
    // `@end_scene` — the pointer sits on it — so they get the stinger again, land
    // on the waiting screen again, and REPLAY is the only way out. The
    // `next_episode` value in the script used to only key the stinger; here it
    // finally starts something.
    final int? handOffPart = _handOffPart(startIndex, save, resolved);
    if (handOffPart != null) {
      await _trackAccountScopedWrite(
        _startNextEpisode(
          resolved,
          save,
          handOffPart,
          accountGeneration: accountGeneration,
        ),
      );
      return;
    }

    _startedThreads.addAll(_decodeStarted(save.variables['started_threads']));
    _startedThreads.add('group_island');
    _interpreter = NtbInterpreter(
      program: resolved,
      runtime: this,
      localize: (String key, Map<String, Object?> args) =>
          _l10n.tf(key, args),
      initialVariables: <String, dynamic>{
        ...save.variables,
        // The save's copy of this flag is whatever it was at boot, and the
        // player may have bought the pack since. The economy is the truth.
        'multimedia_package_owned': ref.read(economyProvider).multimediaUnlocked,
        'started_threads': _startedThreads.toList(),
      },
      startIndex: startIndex,
      paceMultiplier: state.paceMultiplier,
      // Where the script was writing when the run was saved. The player's own
      // thoughts and the choice that follows them belong there, not in the
      // group thread the old fallback defaulted to.
      initialThread: (save.variables['current_chat'] as String?) ??
          state.openThreadId,
    )
      // Same rule on a resumed run as on a fresh one: one line into a thread
      // the player is not reading, then wait for them.
      ..deliversOnlyWhenRead = true;
    state = state.copyWith(
      environmentTime: save.environmentTime,
      environmentLocation: save.environmentLocation,
      environmentWeather: save.environmentWeather,
      isRunning: true,
      bootStatus: 'RESUMING RELAY...',
      saveIncompatible: false,
    );

    // A save parked on a chapter's first line by a hand-off the player never
    // got to begin (the app closed during the gates) resumes BEHIND the
    // gates again, not straight into the story: assemble, then arrival,
    // then the chapter talks — on every path, cold starts included.
    final Object? handedOffRaw = save.variables['hand_off_from_episode'];
    final int? handedOffFrom =
        handedOffRaw is num ? handedOffRaw.toInt() : null;
    if (handedOffFrom != null &&
        seasonScripts.containsKey(handedOffFrom + 1) &&
        save.episodeNumber == handedOffFrom + 1 &&
        startIndex ==
            resolved.partStartIndex[
                AppConfig.startPartIn(seasonScripts, handedOffFrom + 1)]) {
      _chapterParked = true;
      state = state.copyWith(
        isRunning: false,
        interpreterStatus: InterpreterStatus.idle,
        clearBoot: true,
        openingEpisode: handedOffFrom + 1,
        openingIsNew: true,
        arrivedEpisode: handedOffFrom + 1,
      );
      return;
    }

    // Deliberately not awaited: `run()` parks on the first @choice, and awaiting
    // it there froze the screen on "SYNCING..." until the player made a choice
    // they could not see. Drive in the background and let the UI proceed.
    unawaited(_drive());
  }

  /// Moves a live run onto the new language's program.
  ///
  /// Order matters. The new program is resolved FIRST: if it will not
  /// parse, the old interpreter keeps running in the old language rather
  /// than the run dying mid-sentence. Then the live pointer and
  /// variables are persisted while the old interpreter is still the
  /// authority, the old interpreter is stopped, the delivered history
  /// is re-mapped onto the new program, and [resume] recreates the
  /// interpreter at the persisted pointer — the same hand-off a cold
  /// restart makes, without the process death. Choice and puzzle parks
  /// re-present themselves: the pointer sits on their node, so the new
  /// interpreter executes it again against the new program.
  Future<void> _swapLanguageProgram(Locale locale) async {
    final int serial = ++_languageSwapSerial;
    final int generation = _accountGeneration;
    try {
      // Invalidate BEFORE reading: this runs synchronously inside the
      // language-change notification, and a plain read can still hand
      // back the previous language's cached future if it beats the
      // program provider's own invalidation to it — the swap would
      // then faithfully resume the OLD program and nothing would
      // change. Invalidating first makes the read re-parse in the new
      // language no matter who wins that race.
      ref.invalidate(ntbProgramProvider);
      final NtbProgram resolved =
          (await ref.read(ntbProgramProvider.future)).program;
      if (serial != _languageSwapSerial ||
          !_accountOperationIsCurrent(generation)) {
        return;
      }
      await persistNow();
      if (serial != _languageSwapSerial ||
          !_accountOperationIsCurrent(generation)) {
        return;
      }
      _interpreter?.requestStop();
      // Release the parks the old interpreter is suspended on, so the new
      // one starts from a clean slate. The choice completer completes null:
      // the old `_executeChoice` reads that as a clean pause and stops at
      // its stop-check. The input completer is dropped, not completed —
      // completing it would let the stopped interpreter emit its held line
      // before the re-map, and leaving it armed would make the NEW
      // interpreter's first `waitForPlayerInput` await a future nobody owns
      // (the delivery hold then never lifts, and the story freezes on
      // entering the thread the run is holding for).
      _choiceCompleter?.complete(null);
      _choiceCompleter = null;
      _inputCompleter = null;
      state = state.copyWith(
        clearChoice: true,
        clearWaitingOnThread: true,
        pendingChoiceCost: -1,
        pendingChoiceId: '',
      );
      _remapHistoryToProgram(resolved);
      await resume(program: resolved);
      _programLanguageCode = locale.languageCode;
    } catch (error, stack) {
      debugPrint('GameStateNotifier: language swap fault: $error\n$stack');
    }
  }

  /// The node id at [pointer] in [program], recorded into the save at
  /// every checkpoint (see [validatedPointer]). Empty when the node
  /// carries no id or the program is not to hand.
  static String _pointerAnchor(NtbProgram? program, int pointer) {
    if (program == null || pointer < 0 || pointer >= program.length) {
      return '';
    }
    return program.instructions[pointer].param('id');
  }

  /// Resolves a saved pointer against [program] — possibly re-parsed in
  /// another language, possibly parsed from scripts that were edited
  /// after the save was written.
  ///
  /// Returns the index to resume at, or null when the save cannot be
  /// mapped onto this program honestly. Locale twins make the common
  /// path trivial (same index, same node id, same scene). Drift is the
  /// hostile case: lines inserted or deleted above the pointer leave
  /// the stored index naming a *different* instruction, and resuming
  /// there replays answered choices, skips the pending one and delivers
  /// branch bodies as if they were the story — the scrambled chat this
  /// guard exists to prevent. When the stored `pointer_node_id` anchor
  /// still identifies exactly one instruction, the resume adopts that
  /// instruction's index and the drift heals silently; when it
  /// identifies none (or several), the caller must not guess.
  int? validatedPointer(NtbProgram program, GameSaveState save) {
    final int length = program.length;
    if (length == 0) return null;
    int pointer = save.instructionPointerIndex;
    if (pointer < 0) return null;
    // One past the last instruction is a finished run persisted between
    // the final node and the loop exit; the end node re-runs and hands
    // off. Anything further was never a position in this program.
    if (pointer >= length) {
      if (pointer == length) {
        pointer = length - 1;
      } else {
        return null;
      }
    }
    final String recordedScene = save.currentSceneLabel;
    final Object? rawAnchor = save.variables['pointer_node_id'];
    final String anchor = rawAnchor is String ? rawAnchor : '';
    final String idAtPointer = program.instructions[pointer].param('id');
    // Identity beats geography. An anchored save whose node id matches
    // the one under the pointer is correctly placed even if a scene
    // label moved above it. Saves written before anchors existed carry
    // none — for them the bounds check above is the only hard evidence
    // and the scene label is advisory: it can hold a template default
    // (`ep1_start` on a fresh save) that was never observed at that
    // pointer, and refusing on it would brick such a save outright.
    if (anchor.isEmpty || anchor == idAtPointer) return pointer;

    // The stored pointer no longer names the anchored line: the script
    // changed under this save. Relocate by the anchored node id when it
    // identifies exactly one instruction (preferring the recorded
    // scene); anything else cannot be mapped honestly.
    final bool sceneKnown = program.sceneIndex.containsKey(recordedScene);
    final List<int> hits = <int>[];
    final List<int> inScene = <int>[];
    for (int i = 0; i < length; i++) {
      if (program.instructions[i].param('id') != anchor) continue;
      hits.add(i);
      if (sceneKnown && program.sceneForIndex(i) == recordedScene) {
        inScene.add(i);
      }
    }
    final List<int> candidates = inScene.isNotEmpty ? inScene : hits;
    return candidates.length == 1 ? candidates.single : null;
  }

  /// Rewrites every delivered line's text (and media caption) in the new
  /// language, matched by node identity.
  ///
  /// Identity is the instruction index plus the node id — `sequenceOrder`
  /// IS the index the interpreter emitted the line from, and locale
  /// scripts are structural twins (same order, same ids, enforced by the
  /// parity gate), so the node at that index in the new program is the
  /// same line the player already read. Player replies are skipped: they
  /// carry a one-off timestamp id (`p_<millis>`) and their node is the
  /// `@choice`, from which the picked option cannot be recovered — the
  /// player's own taps stay as tapped.
  void _remapHistoryToProgram(NtbProgram program) {
    final List<NtbNode> instructions = program.instructions;
    bool changed = false;

    ChatMessage? remapped(ChatMessage message) {
      if (message.messageType == MessageType.playerReply) return null;
      final int index = message.sequenceOrder;
      if (index < 0 || index >= instructions.length) return null;
      final NtbNode node = instructions[index];
      final String nodeId = node.param('id');
      if (nodeId.isNotEmpty &&
          message.scriptMessageId.isNotEmpty &&
          nodeId != message.scriptMessageId) {
        return null;
      }
      switch (node.name) {
        case 'message':
        case 'thought':
        case 'system_message':
          final String text = interpolate(node.param('text'));
          return text == message.bodyText
              ? null
              : message.copyWith(bodyText: text);
        case 'image':
        case 'video':
        case 'audio':
          final String caption = interpolate(node.param('caption'));
          return caption == (message.mediaCaption ?? '')
              ? null
              : message.copyWith(mediaCaption: caption);
        default:
          return null;
      }
    }

    for (final MapEntry<String, List<ChatMessage>> entry
        in _messages.entries) {
      final List<ChatMessage> bucket = entry.value;
      for (int i = 0; i < bucket.length; i++) {
        final ChatMessage? next = remapped(bucket[i]);
        if (next != null) {
          bucket[i] = next;
          changed = true;
        }
      }
    }

    // Inbox thumbnails for threads with no in-memory lines: their stored
    // id is synthetic, so match on the instruction index and the file.
    for (final MapEntry<String, ChatMessage> entry
        in _thumbnailFallback.entries) {
      final ChatMessage message = entry.value;
      final int index = message.sequenceOrder;
      if (index < 0 || index >= instructions.length) continue;
      final NtbNode node = instructions[index];
      if (node.name != 'image' &&
          node.name != 'video' &&
          node.name != 'audio') {
        continue;
      }
      if (node.param('file') != message.mediaFile) continue;
      final String caption = interpolate(node.param('caption'));
      if (caption != (message.mediaCaption ?? '')) {
        _thumbnailFallback[entry.key] =
            message.copyWith(mediaCaption: caption);
        changed = true;
      }
    }

    // Exhibits filed their wording in the pickup language. Script exhibits
    // carry a stable id, so re-read title/description/learned off the new
    // program's `@add_evidence` node like any other line. Keyed exhibits
    // (Dart-side finds) resolve through l10n keys at display time and
    // already follow the language — leave those alone.
    List<EvidenceItem>? remappedEvidence;
    if (state.evidence.isNotEmpty) {
      final Map<String, NtbNode> evidenceNodes = <String, NtbNode>{
        for (final NtbNode node in instructions)
          if (node.name == 'add_evidence' && node.param('id').isNotEmpty)
            node.param('id'): node,
      };
      if (evidenceNodes.isNotEmpty) {
        bool evidenceChanged = false;
        final List<EvidenceItem> updated = <EvidenceItem>[];
        for (final EvidenceItem item in state.evidence) {
          final NtbNode? node =
              item.titleKey == null ? evidenceNodes[item.evidenceId] : null;
          if (node == null) {
            updated.add(item);
            continue;
          }
          final String title =
              interpolate(node.param('title', item.evidenceId));
          final String description = interpolate(node.param('description'));
          final String? learned = node.has('learned')
              ? interpolate(node.param('learned'))
              : item.howItWasLearned;
          if (title == item.title &&
              description == item.description &&
              learned == item.howItWasLearned) {
            updated.add(item);
            continue;
          }
          evidenceChanged = true;
          updated.add(item.copyWith(
            title: title,
            description: description,
            howItWasLearned: learned,
          ));
        }
        if (evidenceChanged) remappedEvidence = updated;
      }
    }

    if (!changed && remappedEvidence == null) return;
    state = state.copyWith(
      threads: <ChatThread>[
        for (final ChatThread thread in state.threads)
          _previewAfterRemap(thread),
      ],
      evidence: remappedEvidence,
    );
    unawaited(_trackAccountScopedWrite(_persistThreadState()));
  }

  /// The thread row's preview after a re-map: the same derivation
  /// `onThreadUpdate` applies to a fresh line (body, else caption, else
  /// the media marker), taken from the bucket's last line that carries a
  /// preview — thoughts never set one, so they are skipped.
  ChatThread _previewAfterRemap(ChatThread thread) {
    final List<ChatMessage> bucket =
        _messages[thread.threadId] ?? const <ChatMessage>[];
    for (int i = bucket.length - 1; i >= 0; i--) {
      final ChatMessage message = bucket[i];
      if (message.messageType == MessageType.thought) continue;
      final String preview = message.bodyText.isEmpty
          ? (message.mediaCaption ?? '[media]')
          : message.bodyText;
      return preview == thread.lastMessagePreview
          ? thread
          : thread.copyWith(lastMessagePreview: preview);
    }
    return thread;
  }

  /// The global part number the next episode starts at, or null when the player
  /// is not standing at the end of a finished episode.
  ///
  /// "Standing at the end" is decided by the program, not by a stored flag: the
  /// instruction the save points at is the `@end_scene` of the last part of an
  /// episode, and an episode after that one is installed.
  int? _handOffPart(int index, GameSaveState save, NtbProgram program) {
    // **A hand-off that already happened is not an ending any more.**
    //
    // `_startNextEpisode` advances the save as it parks the chapter, so a player who
    // closed the app during the chapter screen comes back to a save that points at
    // the new episode's first line with `episode_complete` already reset. This
    // guard is what tells that save apart from one still standing on an ending:
    // without it the hand-off fires a second time, at the *next* episode, because
    // `episode_complete` was the only thing marking an ending and it has been
    // cleared. With it, a finishing move and a plain resume look different, and the
    // difference is the whole state — which is what "an ending was handled" is.
    final bool alreadyHandled = save.variables['hand_off_from_episode'] != null;
    if (alreadyHandled) return null;

    if (index < 0 || index >= program.instructions.length) return null;
    final NtbNode node = program.instructions[index];
    // Not at an ending: an ordinary resume.
    final bool atEnding = node.name == 'end_scene' || save.variables['episode_complete'] == true;
    if (!atEnding) return null;

    final int finishedEpisode =
        AppConfig.episodeForPartIn(seasonScripts, node.partNumber);
    final int next = finishedEpisode + 1;
    if (!seasonScripts.containsKey(next)) {
      // Nothing installed yet: the player belongs on the waiting screen, and the
      // save must stay exactly where it is so a later build picks it up.
      return null;
    }
    return AppConfig.startPartIn(seasonScripts, next);
  }

  /// Opens [episodeStartPart]'s episode with the player's own history intact.
  ///
  /// Carries the variables — trust, flags, who knows what — because the whole
  /// point of a season is that Episode 2 remembers Episode 1. The
  /// conversations themselves carry over too: a season-long chat is never
  /// wiped at a chapter boundary. Only the run resets (pointer, episode
  /// flags, thread presence), never the history.
  Future<void> _startNextEpisode(
    NtbProgram program,
    GameSaveState save,
    int episodeStartPart, {
    required int accountGeneration,
  }) async {
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    final int episodeNumber =
        AppConfig.episodeForPartIn(seasonScripts, episodeStartPart);
    state = state.copyWith(
      bootStatus: 'OPENING EPISODE $episodeNumber...',
      clearEnding: true,
      clearChoice: true,
      clearTextBanner: true,
    );

    // Season history is never wiped at a hand-off: Episode 2 continues the
    // same conversations Episode 1 left behind, exactly as a messaging app
    // would. Only the run (pointer, episode flags) resets below; the chats
    // themselves carry over untouched.
    await db.saveEvidence(state.evidence);
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    await db.saveThreads(ChatThreads.seed);
    if (!_accountOperationIsCurrent(accountGeneration)) return;

    // Started threads carry over with the history: the inbox must not
    // "un-reveal" Episode 1 conversations when Episode 2 opens.
    _startedThreads.add('group_island');

    final Map<String, dynamic> carried = <String, dynamic>{
      ...save.variables,
      // Entitlements come from the current economy, never a potentially stale
      // save from an earlier release.
      'multimedia_package_owned':
          ref.read(economyProvider).multimediaUnlocked,
      // The old run is over; the new episode's own script sets this again when it
      // reaches its end.
      'episode_complete': false,
      'current_part': episodeStartPart,
      // Proof that this ending has been handled, so a cold start during the
      // chapter screen resumes instead of handing off again — to the chapter after
      // the next one. Cleared by the new episode's own `@end_scene`.
      'hand_off_from_episode': save.episodeNumber,
      // The pointer just moved to the new episode's first line; the anchor
      // describing the ending must not travel with it, or the next resume
      // would relocate onto the ending it just handed off from.
      'pointer_node_id': _pointerAnchor(
        program,
        program.partStartIndex[episodeStartPart] ??
            save.instructionPointerIndex,
      ),
    };
    final GameSaveState fresh = save.copyWith(
      slotId: 'active',
      episodeNumber: episodeNumber,
      partNumber: episodeStartPart,
      currentSceneLabel: 'episode_$episodeNumber',
      instructionPointerIndex: program.partStartIndex[episodeStartPart] ?? save.instructionPointerIndex,
      variables: carried,
      runId: 'run_${DateTime.now().millisecondsSinceEpoch}',
      updatedAt: DateTime.now(),
    );
    await db.saveActive(fresh);
    if (!_accountOperationIsCurrent(accountGeneration)) return;

    state = state.copyWith(
      threads: ChatThreads.seed,
      save: fresh,
      environmentTime: save.environmentTime,
      environmentLocation: save.environmentLocation,
      environmentWeather: save.environmentWeather,
      // A new chapter starts with a live relay even when the last one ended in
      // a jammer: scripts restore the bars explicitly when a scene wants them
      // down, and nothing in the new episode re-lifts a strength the previous
      // episode's ending took away.
      networkStatus: 'ONLINE',
      signalStrength: 4,
      isRunning: false,
      interpreterStatus: InterpreterStatus.idle,
    );

    _interpreter = NtbInterpreter(
      program: program,
      runtime: this,
      localize: (String key, Map<String, Object?> args) =>
          _l10n.tf(key, args),
      initialVariables: carried,
      startIndex: program.partStartIndex[episodeStartPart] ?? 0,
      paceMultiplier: state.paceMultiplier,
    )..deliversOnlyWhenRead = true;

    // **Parked, not driven.** The chapter assembles itself on its own screen first
    // (`EpisodeAssembleScreen`), and a run that started driving here would deliver
    // its opening bubbles behind that screen — the player would arrive at the chat
    // to find the first exchange already over. `beginEpisode` hands it back.
    _chapterParked = true;
    state = state.copyWith(
      openingEpisode: episodeNumber,
      openingIsNew: true,
      // Both gates, in order: the chapter assembles first, then the arrival
      // announcement, and only then does the run start talking. The overlay
      // host shows `openingEpisode` ahead of `arrivedEpisode`.
      arrivedEpisode: episodeNumber,
    );

    debugPrint('GameStateNotifier: handed off to episode $episodeNumber '
        '(part $episodeStartPart) from the end of ${save.episodeNumber}');
  }

  /// Lets the parked chapter start talking.
  ///
  /// The gate a hand-off or a cold start leaves behind. Safe to call when nothing
  /// is parked, because the screen that calls it can be dismissed twice.
  void beginEpisode() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final bool hadOpening = state.openingEpisode != null;
    if (!hadOpening && state.arrivedEpisode == null) return;
    state = state.copyWith(clearOpening: true, clearArrived: true);
    // Only a parked chapter is driven. A gate that was purely an announcement has
    // no interpreter waiting on it, and driving one anyway would replay an ending
    // the player has already read.
    if (!hadOpening) return;
    _driveParkedChapter();
  }

  /// The assemble screen finished: the chapter gate lifts. If the arrival
  /// announcement is still pending it shows next and hands the run back
  /// itself (see [beginArrival]); otherwise the parked chapter starts now.
  void finishAssemble() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (state.openingEpisode == null) return;
    state = state.copyWith(clearOpening: true);
    if (state.arrivedEpisode == null) _driveParkedChapter();
  }

  /// Drives the interpreter a chapter gate parked, exactly once. A gate that
  /// was purely an announcement leaves nothing parked, so this is a no-op
  /// there — driving anyway would replay an ending already read.
  void _driveParkedChapter() {
    if (!_chapterParked) return;
    _chapterParked = false;
    final NtbInterpreter? interpreter = _interpreter;
    if (interpreter == null) return;
    if (interpreter.status != InterpreterStatus.idle) return;
    unawaited(_drive());
  }

  /// Decides whether a chapter arrived while the player was away.
  ///
  /// Called once at boot, before [resume]. A fresh install has no record of what it
  /// was introduced to and nothing to announce; an update that brought a new
  /// chapter to someone who was already waiting has something to say, and says it
  /// **before** the story resumes — otherwise the hand-off opens Episode 2 and the
  /// only sign it arrived is that the chat is suddenly different.
  ///
  /// The record is written immediately rather than on dismissal: a card that comes
  /// back after the player has read it is worse than no card at all.
  Future<void> noteEpisodeArrival(GameSaveState? save) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final LocalStore? store = IsarService.available?.store;
    if (store == null) return;
    final EpisodeArrival arrival = EpisodeArrival(
      installed: AppConfig.currentEpisode,
      introduced: EpisodeArrival.readIntroduced(store.readFlags()),
    );
    if (arrival.introduced == null) {
      // First run of the flag: this device has never been told about anything, so
      // everything installed is simply what the game is. Record it silently so the
      // *next* episode can be news.
      await EpisodeArrival.markIntroduced(store.setFlag, AppConfig.currentEpisode);
      return;
    }
    if (!arrival.hasNews) return;
    await EpisodeArrival.markIntroduced(store.setFlag, AppConfig.currentEpisode);

    // **Only announce to someone who is actually waiting.**
    //
    // A player part-way through Episode 1 is not waiting for anything: dropping a
    // "new chapter" screen over their run mid-scene would interrupt the story to
    // advertise the sequel. They meet the new chapter the correct way — by finishing
    // the one they are in, at which point the hand-off opens it with
    // `openingIsNew`, and the screen says "NEW CHAPTER" because it is.
    //
    // The player this is for has finished the last introduced episode and has been
    // sitting on the waiting screen since. Their save says exactly that.
    final bool finishedLastIntroduced = save != null &&
        save.episodeNumber >= arrival.introduced! &&
        save.variables['episode_complete'] == true;
    if (!finishedLastIntroduced) return;
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    state = state.copyWith(arrivedEpisode: arrival.newsEpisode);
  }

  /// Dismisses the announcement card and starts the parked chapter.
  ///
  /// The announcement is the LAST gate: the chapter assembled first
  /// (`finishAssemble`), and dismissing this card is the player's "begin".
  /// With nothing parked (a pure announcement) this only clears the card.
  void beginArrival() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (state.arrivedEpisode == null) return;
    state = state.copyWith(clearArrived: true);
    _driveParkedChapter();
  }

  /// The part the player is standing in.
  ///
  /// Read from the line the interpreter last executed, **not** from the
  /// `current_part` variable. That variable is only assigned when a scene label
  /// runs, so a run constructed at a restored pointer — every cold start, and the
  /// hand-off between episodes — has executed nothing and still reports the
  /// previous part. Falling back to the save's own part number keeps a run that is
  /// not driving (parked on an ending, or before the first line) from regressing
  /// the number the save already holds.
  ///
  /// Two save paths and the exhibit filing read this, so the rule lives here once.
  int get playerPart {
    final NtbInterpreter? live = _interpreter;
    if (live != null && live.status != InterpreterStatus.idle) {
      return live.lastExecutedPart;
    }
    return state.save?.partNumber ??
        (live?.variables['current_part'] as num?)?.toInt() ??
        1;
  }

  /// The episode the player is actually in, derived from the part they are in.
  ///
  /// Every part belongs to exactly one episode, so the save does not need a second
  /// source of truth for this and cannot drift from the pointer. Anything that
  /// files content by episode — exhibits, the end screen, replay copy — reads this
  /// rather than `AppConfig.currentEpisode`, which is "the newest installed
  /// episode" and would file Episode 2's finds under Episode 1.
  int get playerEpisode =>
      AppConfig.episodeForPartIn(seasonScripts, playerPart);

  void _publishStatus() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final NtbInterpreter? interpreter = _interpreter;
    if (interpreter == null) return;
    state = state.copyWith(
      interpreterStatus: interpreter.status,
      isRunning: interpreter.status == InterpreterStatus.running,
    );
  }

  Future<void> chooseOption(NtbNode option) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final Completer<NtbNode?>? completer = _choiceCompleter;
    _choiceCompleter = null;
    state = state.copyWith(clearChoice: true, pendingChoiceCost: -1, pendingChoiceId: '');
    completer?.complete(option);
    await _drive();
  }

  /// Puts the choice down without answering it.
  ///
  /// The pending completer is completed with null, which parks the interpreter
  /// as `paused`. It deliberately does not resume on its own: answering a
  /// choice the player never read is worse than waiting for them.
  void dismissChoice() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final Completer<NtbNode?>? completer = _choiceCompleter;
    _choiceCompleter = null;
    state = state.copyWith(clearChoice: true);
    completer?.complete(null);
    _publishStatus();
  }

  /// Called by the store sheet: retry the blocked premium option.
  ///
  /// The pending request is cleared *before* driving again. It used to survive
  /// the retry, so a player who closed the sheet without buying left
  /// `pendingChoiceCost` set — and the chat screen reopens the store sheet from
  /// a post-frame hook on every rebuild, which made the popup unclosable.
  Future<void> retryPendingChoice() async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    state = state.copyWith(pendingChoiceCost: -1, pendingChoiceId: '');
    await _drive();
  }

  void tapToContinue() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final Completer<void>? completer = _inputCompleter;
    _inputCompleter = null;
    completer?.complete();
    unawaited(_drive());
  }

  Future<void> setPace(double multiplier) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    state = state.copyWith(paceMultiplier: multiplier);
    _interpreter?.paceMultiplier = multiplier;
  }

  /// One-tap silence from the chat composer: both channels together.
  Future<void> toggleMute() async {
    final bool muted = !state.isMuted;
    setSoundEnabled(sfx: !muted, music: !muted);
  }

  /// The two settings switches, saved as they are tapped.
  ///
  /// A preference that resets on relaunch is the bug players report, not the
  /// fix, so the write goes straight to [LocalStore] rather than through the
  /// per-save document — these are app settings, not story progress, and they
  /// must survive an account change inside the same install.
  void setSoundEnabled({bool? sfx, bool? music}) {
    // Null under `flutter test`: constructing an AudioPlayer there reaches a
    // channel the test binding never answers. The flags and the saved
    // preference still change, which is what a widget test can observe.
    final audio =
        AudioService.canUsePlatform ? ref.read(audioServiceProvider) : null;
    bool nextSfx = state.sfxMuted;
    bool nextMusic = state.musicMuted;
    if (sfx != null) {
      nextSfx = !sfx;
      audio?.setSfxMuted(nextSfx);
    }
    if (music != null) {
      nextMusic = !music;
      audio?.setMusicMuted(nextMusic);
    }
    state = state.copyWith(
      sfxMuted: nextSfx,
      musicMuted: nextMusic,
      isMuted: nextSfx && nextMusic,
    );
    final LocalStore? store = _db?.store;
    if (store == null) return;
    unawaited(
      store.setFlags(<String, Object?>{
        'sfxMuted': nextSfx,
        'musicMuted': nextMusic,
      }).catchError((Object error) {
        debugPrint('GameStateNotifier.setSoundEnabled: $error');
      }),
    );
  }

  // -------------------------------------------------------------------- inbox
  /// Drops only notifications for a thread as it is read.
  ///
  /// Opening one conversation must not erase a still-unread pop-up for another.
  /// A queued ping for the thread being opened is stale too, and if its card is
  /// currently visible the next unread conversation gets its turn immediately.
  void _discardPingsForReadThread(String threadId) {
    final bool dismissCurrent =
        state.pendingNotification?.threadId == threadId;
    _pingQueue.removeWhere((InAppNotification n) => n.threadId == threadId);
    if (dismissCurrent) dismissNotification();
  }

  Future<void> openThread(String threadId) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    _noteThreadEntryForTear(threadId);
    final Map<String, int> unread = Map<String, int>.from(state.unreadByThread)
      ..remove(threadId);
    state = state.copyWith(
      openThreadId: threadId,
      unreadByThread: unread,
      clearWaitingOnThread: true,
    );
    _discardPingsForReadThread(threadId);
    _interpreter?.activeThread = threadId;
    _interpreter?.notePlayerEnteredThread(threadId);
    // Walking into the conversation the run is holding for is the signal to
    // continue it. Without this the story waited for a tap on the wrong thing.
    _releaseInputHold();
    await _trackAccountScopedWrite(_persistThreadState());
  }

  /// Completes a hold armed by the interpreter, if there is one.
  void _releaseInputHold() {
    final Completer<void>? completer = _inputCompleter;
    _inputCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void closeThread() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    state = state.copyWith(clearOpenThread: true);
    // The waiting ping is about a specific thread. Leaving the phone entirely
    // should not keep the "she is waiting" line on a screen with no inbox on it.
    state = state.copyWith(clearWaitingOnThread: true);
    // Clearing the active thread is what pauses the run: with nothing open the
    // interpreter delivers, so leaving a chat lets it continue to the next
    // conversation — where it sends one line and waits for the player again.
    _interpreter?.activeThread = null;
  }

  /// The conversation a pending choice belongs to, as a thread id the UI can
  /// open. Null when nothing is pending.
  String? get pendingChoiceThread => state.pendingChoiceThread;

  List<ChatMessage> messagesFor(String threadId) =>
      List<ChatMessage>.unmodifiable(
        _messages[threadId] ?? const <ChatMessage>[],
      );

  /// Every conversation the player has received, by thread.
  ///
  /// Read-only, and only what has already arrived: this is what the character
  /// dossiers read to build a gallery of what someone has sent. Unmodifiable
  /// lists over a copy of the map, so a caller cannot reach into the notifier's
  /// own buckets.
  Map<String, List<ChatMessage>> get receivedMessages =>
      <String, List<ChatMessage>>{
        for (final MapEntry<String, List<ChatMessage>> entry in _messages.entries)
          if (entry.value.isNotEmpty)
            entry.key: List<ChatMessage>.unmodifiable(entry.value),
      };

  /// The newest line in a thread, for the inbox card.
  ///
  /// The thread's `lastMessagePreview` is a string, which is enough for a row
  /// but not for a card that has to show the photograph itself: `[media]` is a
  /// filing decision, and the red flowers are a story beat. The card needs the
  /// message, so it asks for it.
  ///
  /// When the conversation is not in memory — a restart, where the mirror only
  /// holds lines for chats that have been opened — the one-line record kept by
  /// [_persistLastMedia] answers instead. That record is deliberately *not*
  /// written into `_messages`: a synthetic line there would render as a stray
  /// bubble in the chat room.
  ChatMessage? lastMessageFor(String threadId) {
    final List<ChatMessage>? lines = _messages[threadId];
    if (lines != null && lines.isNotEmpty) {
      return lines.reduce((ChatMessage a, ChatMessage b) =>
          a.sequenceOrder >= b.sequenceOrder ? a : b);
    }
    return _thumbnailFallback[threadId];
  }

  /// Media-only stand-ins restored from the mirror, keyed by thread.
  final Map<String, ChatMessage> _thumbnailFallback = <String, ChatMessage>{};

  // The single definition lives with the ping queue, further down.

  /// Locks account writes while deletion is underway or has partially/fully
  /// completed. Only a successful authenticated restore releases this lock.
  bool _accountDeleted = false;

  // ------------------------------------------------------------ save handling
  /// Stops writes before opening the Google sign-in flow. Firebase can change
  /// Auth before its sign-in future returns, so the outgoing run must already be
  /// paused when that happens.
  void pauseWritesForAccountSwitch() {
    _accountGeneration++;
    _accountSwitchInProgress = true;
    _restoringAccountUid = null;
  }

  /// Resumes the current local account when sign-in is cancelled or fails
  /// without changing the authenticated UID.
  void cancelAccountRestore({String? accountUid}) {
    if (_accountDeleted) return;
    final String? localUid = _db?.activeAccountUid;
    if (accountUid != null && localUid != accountUid) return;
    // A sign-in attempt cancelled after sign-out must not re-open a previous
    // account's local namespace to a signed-out session.
    if (accountUid == null && localUid != null) return;
    _accountGeneration++;
    _accountSwitchInProgress = false;
    _restoringAccountUid = localUid;
  }

  void _stopInterpreterForAccountChange() {
    _interpreter?.requestStop();
    _interpreter = null;
    _program = null;
    _programLanguageCode = null;
    _languageSwapSerial++;

    // Wake only the waits owned by the outgoing account. The interpreter's
    // terminal stop flag makes its next continuation exit without delivering a
    // line into the incoming account's cleared state.
    final Completer<NtbNode?>? choice = _choiceCompleter;
    _choiceCompleter = null;
    if (choice != null && !choice.isCompleted) choice.complete(null);
    final Completer<void>? input = _inputCompleter;
    _inputCompleter = null;
    if (input != null && !input.isCompleted) input.complete();
    final Completer<String>? puzzle = puzzleCompleterForTest;
    puzzleCompleterForTest = null;
    if (puzzle != null && !puzzle.isCompleted) puzzle.complete('fail');
  }

  /// Clears in-memory state after authentication succeeds, before the local
  /// mirror is switched to the new account. A durable deletion lock is retained
  /// for that same UID until the deletion flow completes and clears its namespace.
  void beginAccountRestore({required String accountUid}) {
    _accountGeneration++;
    _accountSwitchInProgress = true;
    _restoringAccountUid = accountUid;
    final bool? deletionPending =
        _db?.store?.isAccountDeletionPending(accountUid);
    if (deletionPending != null) _accountDeleted = deletionPending;
    _clearInMemoryAccountState();
  }

  /// Ends the signed-in session without erasing its parked local data. The
  /// account namespace stays write-locked until the next authenticated restore.
  /// A failed deletion lock, if present, is deliberately preserved.
  void clearForSignedOutAccount() {
    _accountGeneration++;
    _accountSwitchInProgress = true;
    _restoringAccountUid = null;
    _clearInMemoryAccountState();
  }

  /// Whether a deletion attempt has locked writes for the current account.
  bool get accountDeletionPending => _accountDeleted;

  /// Whether account activation/restore is still pausing writes.
  bool get accountSwitchInProgress => _accountSwitchInProgress;

  /// Reads the durable marker even when [accountUid] is parked rather than active.
  bool isAccountDeletionPendingFor(String accountUid) {
    final LocalStore? store = _db?.store ?? LocalStore.instance;
    return store?.isAccountDeletionPending(accountUid) ?? false;
  }

  /// Persists the deletion lock before remote deletion begins. The lock survives
  /// process death so startup restore cannot recreate data after a partial delete.
  Future<void> persistAccountDeletionPending(String accountUid) async {
    final LocalStore? store = _db?.store ?? LocalStore.instance;
    if (store == null) {
      throw StateError('Local storage is not available for deletion recovery');
    }
    await store.markAccountDeletionPending(accountUid);
  }

  /// Permanently closes this session's write paths before remote deletion starts.
  /// If the server only partially completes, a later sign-in attempt that is
  /// cancelled must not resume writes into a possibly half-deleted account.
  void beginAccountDeletion() {
    if (_disposed) return;
    _accountGeneration++;
    _accountSwitchInProgress = true;
    _restoringAccountUid = null;
    _accountDeleted = true;
    _stopInterpreterForAccountChange();
  }

  void _clearInMemoryAccountState() {
    _stopInterpreterForAccountChange();
    _profile = const PlayerProfile();
    _profileSet = false;
    _messages.clear();
    _startedThreads
      ..clear()
      ..add('group_island');
    _mirroredCount.clear();
    _thumbnailFallback.clear();
    _pingQueue.clear();
    _typingCharacters.clear();
    _reactions.clear();
    _reactionSenders.clear();
    _lastStampedThread = null;
    _sceneStamps = 0;
    _restoredFromCloud = false;
    _lastOnMessageThreadId = null;
    _lastOnMessageDeliveryKey = null;
    _lastOnMessageWasDuplicate = false;
    _saveSlot = 'active';
    state = GameScreenState(
      threads: ChatThreads.seed,
      isMuted: state.isMuted,
      musicMuted: state.musicMuted,
      sfxMuted: state.sfxMuted,
      paceMultiplier: state.paceMultiplier,
    );
  }

  /// Waits for a save already in flight before the account's local namespace is
  /// moved. New writes are blocked by [beginAccountRestore].
  Future<void> waitForAutosave() async {
    final List<Future<void>> pending = <Future<void>>[
      if (_autosaveCompletion != null) _autosaveCompletion!.future,
      if (_persistCompletion != null) _persistCompletion!.future,
      ..._accountScopedWrites,
    ];
    if (pending.isNotEmpty) {
      try {
        await Future.wait<void>(pending);
      } catch (error) {
        // Wait for every operation to settle, but a failed best-effort local
        // write must not strand account activation or deletion indefinitely.
        debugPrint('GameStateNotifier.waitForAutosave: $error');
      }
    }
  }

  Future<void> autosaveNow({
    String? slotId,
    bool force = false,
    int? instructionPointerOverride,
    String? sceneLabelOverride,
    int? partNumberOverride,
  }) async {
    if (_disposed || _accountDeleted || _accountSwitchInProgress) return;
    if (_syncing) return;
    _syncing = true;
    final Completer<void> completion = Completer<void>();
    _autosaveCompletion = completion;
    final bool forceSync = force;
    try {
      final NtbInterpreter? interpreter = _interpreter;
      final int part = partNumberOverride ?? playerPart;
      final int pointerIndex = instructionPointerOverride ??
          interpreter?.instructionPointer ??
          state.save?.instructionPointerIndex ??
          0;
      final GameSaveState next = (state.save ?? GameSaveState.fresh).copyWith(
        slotId: slotId ?? _saveSlot,
        episodeNumber: partNumberOverride == null
            ? playerEpisode
            : AppConfig.episodeForPartIn(seasonScripts, part),
        partNumber: part,
        currentSceneLabel: sceneLabelOverride ??
            interpreter?.sceneLabel ??
            state.save?.currentSceneLabel,
        instructionPointerIndex: pointerIndex,
        environmentTime: state.environmentTime,
        environmentLocation: state.environmentLocation,
        environmentWeather: state.environmentWeather,
        variables: <String, dynamic>{
          ...?interpreter?.variables,
          'multimedia_package_owned': ref.read(economyProvider).multimediaUnlocked,
          'player_name': _profile.playerName,
          'started_threads': _startedThreads.toList(),
          'pointer_node_id': _pointerAnchor(_program, pointerIndex),
        },
        unlockedEvidenceIds:
            state.evidence.map((EvidenceItem e) => e.evidenceId).toList(),
        achievements: state.achievements,
        updatedAt: DateTime.now(),
      );

      await db.saveGame(next.slotId, next);
      if (next.slotId == 'active') await db.saveActive(next);
      if (_disposed || _accountSwitchInProgress) return;
      state = state.copyWith(save: next);

      final AuthUserInfo? auth = ref.read(authUserProvider).value;
      if (auth != null && auth.isSignedIn) {
        final String uid = auth.uid!;
        final CloudSaveService cloud =
            await ref.read(cloudSaveServiceProvider.future);
        if (_disposed ||
            _accountSwitchInProgress ||
            ref.read(authUserProvider).value?.uid != uid) {
          return;
        }
        if (next.slotId == 'active') {
          await cloud.pushActiveSave(
            uid,
            next,
            profile: _profileSet ? _profile : null,
          );
        } else {
          await cloud.pushSlot(uid, next.slotId, next);
        }
        if (forceSync) {
          await cloud.pushEvidence(uid, state.evidence);
        }
        // The conversation itself, so a reinstall can show it again. Threads are
        // pushed only when they changed and only the new lines go up, so this is
        // a small write rather than the whole episode each time.
        await _pushChangedThreads(cloud, uid);
        if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
        state = state.copyWith(lastSyncedAt: DateTime.now());
      }
      if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
      await _persistThreadState();
    } catch (error) {
      // Offline is fine: the local mirror already has the checkpoint.
      // ignore: avoid_print
      debugPrint('GameStateNotifier.autosaveNow: $error');
    } finally {
      _syncing = false;
      if (identical(_autosaveCompletion, completion)) {
        _autosaveCompletion = null;
      }
      if (!completion.isCompleted) completion.complete();
    }
  }

  Future<void> _persistThreadState() async {
    // Persist the *live* counts, not the row's original ones: a conversation
    // the player has since read must not come back lit on the next launch.
    await db.saveThreads(<ChatThread>[
      for (final ChatThread thread in state.threads)
        thread.copyWith(
          unreadCount: state.unreadByThread[thread.threadId] ?? 0,
        ),
    ]);
    for (final MapEntry<String, List<ChatMessage>> entry in _messages.entries) {
      await db.saveMessages(entry.key, entry.value);
    }
    await db.saveEvidence(state.evidence);
    await _persistLastMedia();
  }

  /// Last image per thread, mirrored so the case board can draw its thumbnail
  /// on the next launch.
  ///
  /// Message buckets are only re-read for threads the mirror already knows, so
  /// before this the board had a thread's text preview but no message at all —
  /// and every photograph it should have shown was grey until the player opened
  /// the conversation.
  Future<void> _persistLastMedia() async {
    final Map<String, dynamic> out = <String, dynamic>{};
    for (final ChatThread thread in state.threads) {
      final ChatMessage? last = lastMessageFor(thread.threadId);
      if (last == null || !last.isImage) continue;
      out[thread.threadId] = <String, dynamic>{
        'senderId': last.senderId,
        'messageType': last.messageType.name,
        'mediaFile': last.mediaFile,
        'mediaCaption': last.mediaCaption,
        'isEncrypted': last.isEncrypted,
        'isDecrypted': last.isDecrypted,
        'sequenceOrder': last.sequenceOrder,
      };
    }
    await db.saveInboxLastMedia(out);
  }

  /// Rebuilds [_thumbnailFallback] from the mirror. A real feed always wins;
  /// the card only falls back to these when the thread has no lines in memory.
  void _restoreLastMedia(Map<String, dynamic> stored) {
    _thumbnailFallback.clear();
    for (final MapEntry<String, dynamic> entry in stored.entries) {
      // The record exists because the conversation is not in memory, so the
      // started-set has to be told: it is what decides whether the DM is on the
      // board at all after a restart.
      _startedThreads.add(entry.key);
      if ((_messages[entry.key] ?? const <ChatMessage>[]).isNotEmpty) continue;
      final Object? raw = entry.value;
      if (raw is! Map) continue;
      final String? file = raw['mediaFile'] as String?;
      if (file == null || file.isEmpty) continue;
      final String id = entry.key;
      _thumbnailFallback[id] = ChatMessage(
        scriptMessageId: 'inbox_thumb_$id',
        threadId: id,
        senderId: (raw['senderId'] as String?) ?? 'system',
        messageType: MessageType.fromId(raw['messageType'] as String?),
        bodyText: '',
        sequenceOrder: (raw['sequenceOrder'] as num?)?.toInt() ?? 0,
        mediaFile: file,
        mediaCaption: raw['mediaCaption'] as String?,
        isEncrypted: (raw['isEncrypted'] as bool?) ?? false,
        isDecrypted: (raw['isDecrypted'] as bool?) ?? true,
      );
    }
  }

  /// Number of lines already mirrored per thread, so a checkpoint does not
  /// re-upload a conversation that has not moved.
  final Map<String, int> _mirroredCount = <String, int>{};

  Future<void> _pushChangedThreads(CloudSaveService cloud, String uid) async {
    for (final MapEntry<String, List<ChatMessage>> entry in _messages.entries) {
      if (entry.value.isEmpty) continue;
      if (_mirroredCount[entry.key] == entry.value.length) continue;
      await cloud.pushThreadMessages(uid, entry.key, entry.value);
      _mirroredCount[entry.key] = entry.value.length;
    }
  }

  /// Re-reads the local mirror after a cloud restore.
  ///
  /// Sign-in can replace the profile, save and whole chat. The account guard is
  /// only released when the mirror confirms it belongs to the UID being opened;
  /// if account activation failed, the previous account must not start writing
  /// under the new UID.
  Future<void> reloadFromMirror({String? accountUid}) async {
    final IsarService? service = _db;
    if (service == null) return;
    if (accountUid != null && _restoringAccountUid != accountUid) {
      debugPrint(
        'GameStateNotifier.reloadFromMirror: restore for $accountUid is no '
        'longer current; writes remain paused',
      );
      return;
    }
    if (accountUid != null && service.activeAccountUid != accountUid) {
      debugPrint(
        'GameStateNotifier.reloadFromMirror: local account is not $accountUid; '
        'writes remain paused',
      );
      return;
    }

    _profile = service.loadProfile();
    _profileSet = service.readProfileRaw();
    _messages.clear();
    _startedThreads
      ..clear()
      ..add('group_island');
    _thumbnailFallback.clear();
    final List<ChatThread> threads = service.loadThreads();
    for (final ChatThread thread in threads) {
      _messages[thread.threadId] = service.loadMessages(thread.threadId);
      if (_messages[thread.threadId]!.isNotEmpty) {
        _startedThreads.add(thread.threadId);
      }
    }
    final GameSaveState? save = service.activeSave;
    _startedThreads.addAll(_decodeStarted(save?.variables['started_threads']));
    _saveSlot = 'active';
    _mirroredCount
      ..clear()
      ..addAll(<String, int>{
        for (final MapEntry<String, List<ChatMessage>> e in _messages.entries)
          e.key: e.value.length,
      });
    // A restored feed already contains the lines the interpreter is about to
    // re-emit from the checkpoint; the next checkpoint drops the duplicates.
    _restoredFromCloud = _messages.values.any(
      (List<ChatMessage> lines) => lines.isNotEmpty,
    );
    // Same rule as the first hydrate: fill thumbnails only where the restored
    // feed has no lines.
    _restoreLastMedia(service.loadInboxLastMedia());
    state = state.copyWith(
      profile: _profile,
      threads: threads.isEmpty ? ChatThreads.seed : threads,
      evidence: service.loadEvidence(),
      save: save,
      environmentTime: save?.environmentTime ?? '07:42 AM',
      environmentLocation: save?.environmentLocation ?? 'Home - Bedroom',
      environmentWeather: save?.environmentWeather ?? 'Clear',
      achievements: save?.achievements ?? const <String>[],
    );
    if (accountUid != null && _restoringAccountUid == accountUid) {
      _restoringAccountUid = null;
    }
    _accountSwitchInProgress = _accountDeleted;
  }

  /// Commits the current position to the local mirror without touching the
  /// cloud. Used when the app is backgrounded, which is the last moment Android
  /// guarantees before the process may be killed.
  ///
  /// Deliberately bypasses [autosaveNow]: that one takes the sync lock (and
  /// returns immediately if a sync is already running), and it may push to
  /// Firestore. Losing a local write because a cloud push was in flight is
  /// exactly the failure this is here to prevent.
  Future<void> persistNow() async {
    if (_disposed || _accountDeleted || _accountSwitchInProgress) return;
    // A write already in flight must not swallow this one: the caller
    // (the language swap above all) needs the pointer it persisted to be
    // the live one, not the previous writer's. Wait for the in-flight
    // write, then write ours.
    Completer<void>? inFlight = _persistCompletion;
    while (inFlight != null) {
      await inFlight.future;
      inFlight = _persistCompletion;
    }
    final IsarService? service = _db;
    if (service == null) return;
    final Completer<void> completion = Completer<void>();
    _persistCompletion = completion;
    try {
      final NtbInterpreter? interpreter = _interpreter;
      final GameSaveState next = (state.save ?? GameSaveState.fresh).copyWith(
        slotId: 'active',
        episodeNumber: playerEpisode,
        partNumber: playerPart,
        currentSceneLabel: interpreter?.sceneLabel ?? state.save?.currentSceneLabel,
        instructionPointerIndex:
            interpreter?.instructionPointer ?? state.save?.instructionPointerIndex ?? 0,
        environmentTime: state.environmentTime,
        environmentLocation: state.environmentLocation,
        environmentWeather: state.environmentWeather,
        variables: <String, dynamic>{
          ...?interpreter?.variables,
          'multimedia_package_owned': ref.read(economyProvider).multimediaUnlocked,
          'player_name': _profile.playerName,
          'started_threads': _startedThreads.toList(),
          'pointer_node_id': _pointerAnchor(
            _program,
            interpreter?.instructionPointer ??
                state.save?.instructionPointerIndex ??
                0,
          ),
        },
        achievements: state.achievements,
        updatedAt: DateTime.now(),
      );
      await service.saveActive(next);
      if (_disposed || _accountSwitchInProgress) return;
      state = state.copyWith(save: next);
      await _persistThreadState();
    } catch (error) {
      debugPrint('GameStateNotifier.persistNow: $error');
    } finally {
      if (identical(_persistCompletion, completion)) {
        _persistCompletion = null;
      }
      if (!completion.isCompleted) completion.complete();
    }
  }

  /// Loads a cloud/local slot (Saves & Chapters modal).
  ///
  /// Track the whole operation, not only the final active-save write: the cloud
  /// loader also writes the fetched slot into LocalStore before it returns.
  Future<void> loadSlot(String slotId) =>
      _trackAccountScopedWrite(_loadSlot(slotId));

  Future<void> _loadSlot(String slotId) async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    GameSaveState? save = db.loadSave(slotId);
    final AuthUserInfo? auth = ref.read(authUserProvider).value;
    if (auth != null && auth.isSignedIn) {
      final String accountUid = auth.uid!;
      final CloudSaveService cloud =
          await ref.read(cloudSaveServiceProvider.future);
      if (!_accountOperationIsCurrent(accountGeneration) ||
          ref.read(authUserProvider).value?.uid != accountUid) {
        return;
      }
      save = await cloud.loadSlot(accountUid, slotId) ?? save;
    }
    if (!_accountOperationIsCurrent(accountGeneration) || save == null) return;
    final GameSaveState active = save;
    _saveSlot = 'active';
    await _trackAccountScopedWrite(
      db.saveActive(active.copyWith(slotId: 'active')),
    );
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    state = state.copyWith(
      save: active,
      environmentTime: active.environmentTime,
      environmentLocation: active.environmentLocation,
      environmentWeather: active.environmentWeather,
      achievements: active.achievements,
    );
    await resume();
  }

  List<SaveSlotInfo> slots() {
    final List<SaveSlotInfo> result = <SaveSlotInfo>[];
    for (int i = 1; i <= 3; i++) {
      final String id = 'save_slot_$i';
      result.add(
        SaveSlotInfo(
          slotId: id,
          title: 'Slot $i',
          subtitle: db.loadSave(id) == null ? 'EMPTY' : 'SAVED',
          save: db.loadSave(id),
        ),
      );
    }
    return result;
  }

  Future<void> saveToSlot(String slotId) => autosaveNow(slotId: slotId, force: true);

  /// Forgets the whole run in memory after the account behind it was deleted.
  ///
  /// Mirrors what the [initState] hydrate does for a player who has never
  /// played: the seed thread list, no profile of their own, nothing restored
  /// from a cloud. Without this the deleted player's name and conversations
  /// would sit in memory and repaint the moment the next screen was built,
  /// even though the mirror on disk had been wiped.
  void clearForDeletedAccount() {
    // Nothing may be written again. A save that fires after this point would
    // rebuild the mirror the deletion just removed, and a cloud push would
    // recreate `players/{uid}` for an account that no longer has an owner.
    _accountGeneration++;
    _accountSwitchInProgress = true;
    _restoringAccountUid = null;
    _accountDeleted = true;
    _clearInMemoryAccountState();
  }

  Future<void> resetProgress() =>
      _trackAccountScopedWrite(_resetProgressBody());

  Future<void> _resetProgressBody() async {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    await db.clearMessages();
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    await db.deleteSave('active');
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    for (int i = 1; i <= 3; i++) {
      await db.deleteSave('save_slot_$i');
      if (!_accountOperationIsCurrent(accountGeneration)) return;
    }
    await db.saveEvidence(<EvidenceItem>[]);
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    _messages.clear();
    state = GameScreenState(threads: ChatThreads.seed);
  }

  // ------------------------------------------------------------------ evidence
  void _addEvidence(EvidenceItem item) {
    if (_accountSwitchInProgress) return;
    if (state.evidence.any((EvidenceItem e) => e.evidenceId == item.evidenceId)) {
      return;
    }
    final List<EvidenceItem> next = <EvidenceItem>[...state.evidence, item];
    state = state.copyWith(evidence: next);
    unawaited(_trackAccountScopedWrite(db.saveEvidence(next)));
  }

  /// Files the recovered frame as the next exhibit.
  ///
  /// The script never adds the decrypted image on the win path — it sends it as
  /// a bubble in the DM — so the player could win the puzzle, read "frame
  /// recovered", and find nothing new in the vault. The tool knows what it
  /// recovered, so it files it.
  void _fileDecryptedFrame(String targetFile) {
    const String frame = 'img_hack1_decrypted_frame.jpg';
    final String id = 'ev_decrypted_${targetFile.split('/').last.replaceAll(RegExp('[^A-Za-z0-9]'), '_')}';
    if (state.evidence.any((EvidenceItem e) => e.evidenceId == id)) {
      // Re-filing an exhibit that is already there would duplicate the case
      // number, so only add it once.
      return;
    }
    final int caseNumber = state.evidence
            .where((EvidenceItem e) => !e.isMultimediaBonus)
            .length +
        1;
    _addEvidence(
      EvidenceItem(
        evidenceId: id,
        episodeNumber: playerEpisode,
        title: 'Recovered frame',
        description: 'Night vision frame pulled out of $targetFile: a biohazard '
            'crate, someone strapped to a gurney, and a woman in a black jacket '
            'at the keypad.',
        // Display resolves through the keys, so the caption follows the
        // reader's language instead of the language it was filed under.
        titleKey: 'evidence.recovered_frame.title',
        descriptionKey: 'evidence.recovered_frame.description',
        descriptionArg: targetFile,
        unlockedAt: DateTime.now(),
        imageAsset: frame,
        sourceCharacter: 'system',
        caseNumber: caseNumber,
      ),
    );
  }

  // ------------------------------------------------------- NtbRuntime plumbing
  @override
  bool get isMuted => state.isMuted;

  @override
  String get currentTime => state.environmentTime;

  @override
  StoryClockWindow? get sceneWindow => _interpreter?.sceneWindow;

  @override
  String interpolate(String text) {
    if (text.isEmpty) return text;
    String result = text;
    _profile.interpolationTokens.forEach((String key, String value) {
      result = result.replaceAll('{$key}', value);
    });
    // Script-export markup (【entity-…】) must never reach a bubble as raw text.
    return NtbMarkup.clean(result);
  }

  @override
  void onMessage(ChatMessage message) {
    if (_disposed || _accountSwitchInProgress) return;
    if (_chatPaused) {
      _pausedEvents.add(() => onMessage(message));
      return;
    }
    final List<ChatMessage> bucket =
        _messages.putIfAbsent(message.threadId, () => <ChatMessage>[]);
    // The same source instruction never arrives twice.
    //
    // A resume replays the scene from the last checkpoint, and the checkpoint
    // sits *before* the lines that follow it — so a player who closed the app
    // mid-conversation could otherwise get the tail of that conversation twice.
    // Script ids alone are not unique, though: Part 3 reuses `m137_17` and
    // `m137_18` for different lines in the same group. The instruction order
    // separates those authored lines, while a replay of the same source line
    // retains the same key.
    // Key on that identity, not on the text, so repeated deliveries are dropped
    // without deleting legitimate messages that happen to share an id.
    final String currentRun = state.save?.runId ?? '';
    final ChatMessage identified = message.runId.isEmpty && currentRun.isNotEmpty
        ? message.copyWith(runId: currentRun)
        : message;
    _lastOnMessageThreadId = identified.threadId;
    _lastOnMessageDeliveryKey = identified.deliveryKey;
    _lastOnMessageWasDuplicate = false;
    if (identified.scriptMessageId.isNotEmpty &&
        bucket.any((ChatMessage existing) =>
            existing.deliveryKey == identified.deliveryKey)) {
      _lastOnMessageWasDuplicate = true;
      // The checkpoint can land on the bubble that was mirrored just before the
      // app was backgrounded. It is not a new line for the player, but it still
      // occupies its place in the scene clock; otherwise the next real bubble
      // would reuse the duplicate's timestamp after resume.
      final bool newConversation = _lastStampedThread != identified.threadId;
      _lastStampedThread = identified.threadId;
      _sceneStamps++;
      _interpreter?.sceneWindow?.stampAt(
        _sceneStamps,
        sceneChanged: newConversation,
      );
      return;
    }
    // Every bubble gets its own stamp, but the *pace* belongs to the scene.
    //
    // This used to add a flat two minutes per bubble, which reads well for a short
    // exchange and destroys a long scene: part 3 anchors 12:04 AM and plays 107
    // bubbles, so the clock ran to 03:38 AM while the group chat was reporting
    // Jessica missing at 2. A player read her private messages past 3 a.m. in the
    // same night other conversations were happening at 12:04 — and said so.
    //
    // The interpreter now measures the scene: how many bubbles until the next
    // `@environment` and what that anchor says. The scene's timestamps therefore
    // stay between its own anchors, and a DM opening is a gap inside that window
    // rather than a wildcard that can push the clock past the next scene.
    final bool newConversation = _lastStampedThread != message.threadId;
    _lastStampedThread = message.threadId;
    _sceneStamps++;
    final StoryClockWindow? window = _interpreter?.sceneWindow;
    final String stamp = window == null
        // No anchor yet (before the episode's first `@environment`): keep the old
        // fallback, which is the one case it is still right for.
        ? StoryClock.advance(state.environmentTime, sceneChanged: newConversation)
        : window.stampAt(_sceneStamps, sceneChanged: newConversation);
    // Stamp the playthrough too. Without it a line is indistinguishable from the
    // same line in a previous run, and the cloud copy hands the finished run back
    // to a replay — the bug this whole change exists for.
    final ChatMessage stamped = identified.copyWith(inGameTimestamp: stamp);
    bucket.add(stamped);
    // The environment readout (phone, chat header, save file) shows story time,
    // so it moves with the conversation instead of lagging behind the bubbles.
    state = state.copyWith(environmentTime: stamp);
    // After the clock, so the banner is built on the same state the bubble is.
    _raiseMessagePing(stamped);
    // A DM appears in the inbox the moment the character writes to it.
    _markThreadStarted(message.threadId);
  }

  /// Bubbles stamped since the last `@environment time=`.
  ///
  /// The scene's window turns this into a time; the count resets at every anchor so
  /// a long scene cannot run past the next one.
  int _sceneStamps = 0;

  /// Character ids currently "typing" in each thread, in arrival order,
  /// cleared when the status leaves [ThreadStatus.typing]. Drives the
  /// name(s) on the indicator bubble.
  final Map<String, List<String>> _typingCharacters =
      <String, List<String>>{};

  /// Lifecycle pause (Quick Settings pull-down / app switch): the chat
  /// stream freezes — interpreter waits hold, message/thread updates queue
  /// in [_pausedEvents] and replay on resume (landing behind the thread's
  /// NEW MESSAGES divider), and typing indicators are suspended.
  bool _chatPaused = false;
  final List<void Function()> _pausedEvents = <void Function()>[];
  Map<String, List<String>> _suspendedTyping = <String, List<String>>{};

  /// Whether the chat stream is frozen by lifecycle pause.
  bool get chatPaused => _chatPaused;

  /// First typist's display name, or null when nobody is identified.
  String? typingNameFor(String threadId) {
    final List<String> names = typingNamesFor(threadId);
    return names.isEmpty ? null : names.first;
  }

  /// Display names of everyone typing in [threadId], in arrival order and
  /// de-duplicated — the indicator names one typist, or two joined by
  /// "and", as the beats stack up.
  List<String> typingNamesFor(String threadId) {
    if (_chatPaused) return const <String>[];
    final ChatThread? thread = state.thread(threadId);
    if (thread == null || thread.onlineStatus != ThreadStatus.typing) {
      return const <String>[];
    }
    final List<String>? ids = _typingCharacters[threadId];
    if (ids == null || ids.isEmpty) return const <String>[];
    final List<String> names = <String>[];
    for (final String id in ids) {
      final String name = ChatThreads.displayNameForCharacter(id);
      if (name.isNotEmpty && !names.contains(name)) names.add(name);
    }
    return List<String>.unmodifiable(names);
  }

  @override
  void onThreadUpdate(
    String threadId, {
    ThreadStatus? status,
    ChatMessage? message,
    String? typingCharacter,
  }) {
    if (_disposed || _accountSwitchInProgress) return;
    if (_chatPaused) {
      _pausedEvents.add(
        () => onThreadUpdate(
          threadId,
          status: status,
          message: message,
          typingCharacter: typingCharacter,
        ),
      );
      return;
    }
    ChatMessage? appliedMessage = message;
    if (message != null &&
        _lastOnMessageThreadId == threadId &&
        _lastOnMessageDeliveryKey == message.deliveryKey) {
      if (_lastOnMessageWasDuplicate) appliedMessage = null;
      _lastOnMessageThreadId = null;
      _lastOnMessageDeliveryKey = null;
      _lastOnMessageWasDuplicate = false;
    }
    if (status == ThreadStatus.typing) {
      if (typingCharacter != null && typingCharacter.isNotEmpty) {
        final List<String> typists = _typingCharacters.putIfAbsent(
          threadId,
          () => <String>[],
        );
        if (!typists.contains(typingCharacter)) typists.add(typingCharacter);
      }
      // The indicator used to be silent. Only the conversation the player is
      // actually looking at, so a group scene does not blip while they are in a
      // DM — and the audio service does its own throttling on top.
      if (state.openThreadId == threadId) {
        ref.read(audioServiceProvider).noteTyping(threadId: threadId);
      }
    } else if (status != null) {
      _typingCharacters.remove(threadId);
      // The bed follows the indicator off, not a fixed timer: when the beat
      // stops being typing, the sound should stop being typing too.
      if (state.openThreadId == threadId) {
        ref.read(audioServiceProvider).stopTyping();
      }
    }
    bool matched = false;
    final List<ChatThread> next = state.threads.map((ChatThread thread) {
      if (thread.threadId != threadId) return thread;
      matched = true;
      final bool isOpen = state.openThreadId == threadId;
      return thread.copyWith(
        onlineStatus: status ?? thread.onlineStatus,
        lastMessagePreview: appliedMessage == null
            ? thread.lastMessagePreview
            : (appliedMessage.bodyText.isEmpty
                ? (appliedMessage.mediaCaption ?? '[media]')
                : appliedMessage.bodyText),
        lastUpdatedInGameTime: appliedMessage == null
            ? thread.lastUpdatedInGameTime
            : state.environmentTime,
        unreadCount: appliedMessage == null
            ? thread.unreadCount
            : (isOpen ? 0 : thread.unreadCount + 1),
      );
    }).toList();

    // An optional thread (the B.H. records line) is not in the seeded list, so
    // the first line written to it has to create the row — otherwise the badge
    // counts a conversation the inbox cannot show.
    final ChatThread? optional =
        matched ? null : ChatThreads.byId(threadId);
    if (optional != null && appliedMessage != null) {
      next.add(
        optional.copyWith(
          lastMessagePreview: appliedMessage.bodyText.isEmpty
              ? (appliedMessage.mediaCaption ?? '[media]')
              : appliedMessage.bodyText,
          lastUpdatedInGameTime: state.environmentTime,
          unreadCount: state.openThreadId == threadId ? 0 : 1,
        ),
      );
    }

    final Map<String, int> unread = Map<String, int>.from(state.unreadByThread);
    if (appliedMessage != null && state.openThreadId != threadId) {
      unread[threadId] = (unread[threadId] ?? 0) + 1;
    }

    state = state.copyWith(threads: next, unreadByThread: unread);
    // Presence for the OS headers/dossiers (spec §4): a DM's status *is* its
    // character's. Going offline stamps where/when they were last seen under
    // the current `@environment`; coming back online keeps that stamp.
    if (status != null && threadId.startsWith('dm_')) {
      final String character = ChatThreads.characterForThread(threadId);
      final CharacterPresence previous = state.presenceFor(character);
      final bool online = status != ThreadStatus.offline;
      final Map<String, CharacterPresence> presence =
          Map<String, CharacterPresence>.from(state.presenceByCharacter);
      presence[character] = online
          ? previous.copyWith(online: true)
          : previous.copyWith(
              online: false,
              location: state.environmentLocation,
              time: state.environmentTime,
            );
      state = state.copyWith(presenceByCharacter: presence);
    }
  }

  @override
  void onNotification({
    required String threadId,
    required String senderName,
    required String text,
  }) {
    if (_disposed || _accountSwitchInProgress) return;
    // Hallucination ducking (spec §7): no transport filter exists in
    // audioplayers, so chimes drop in volume under the tinnitus instead of
    // being low-passed. Documented in docs/phone-os-episode2.md.
    unawaited(ref.read(audioServiceProvider).playSfx(
          'notification_chime.mp3',
          volume: state.hallucinatingCharacter != null ? 0.3 : 1.0,
        ));
    if (state.openThreadId == threadId) return;
    _pingQueue.removeWhere((InAppNotification n) => n.threadId == threadId);
    _enqueuePing(
      InAppNotification(
        threadId: threadId,
        senderName: senderName,
        senderId: ChatThreads.characterForThread(threadId),
        text: text,
      ),
    );
  }

  Timer? _hallucinationTimer;
  Timer? _floatingThoughtTimer;
  int _floatingThoughtSeq = 0;

  /// Spec §7's tear: crossing from the island group into a DM *while* a
  /// hallucination is live tears the screen for 0.3s before the chat loads.
  /// Checked at every thread entry (script `@ui open` and manual opens), so
  /// it fires however the player got there.
  void _noteThreadEntryForTear(String threadId) {
    final String? previous = state.openThreadId;
    final bool groupToDm = previous != null &&
        previous.startsWith('group') &&
        threadId.startsWith('dm_');
    if (groupToDm && state.hallucinatingCharacter != null) {
      state = state.copyWith(glitchTearSeq: state.glitchTearSeq + 1);
    }
  }

  /// Freeze/resume the chat stream for app-lifecycle changes (the root
  /// observer calls this on inactive/paused -> true, resumed -> false).
  /// Pausing closes the provider gate first (events queue), freezes the
  /// interpreter's waits, and suspends typing indicators (snapshot +
  /// clear + thread status back to online, typing bed stopped). Resuming
  /// opens the interpreter, restores typing, then replays queued events
  /// in arrival order — flushed bubbles land after the thread's
  /// opened-at snapshot, so the NEW MESSAGES divider draws itself above
  /// them via the existing snapshot logic.
  void setChatPaused(bool paused) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (_chatPaused == paused) return;
    _chatPaused = paused;
    _interpreter?.setPaused(paused);
    if (paused) {
      if (_typingCharacters.isNotEmpty) {
        _suspendedTyping = _typingCharacters.map(
          (String threadId, List<String> ids) =>
              MapEntry<String, List<String>>(threadId, List<String>.from(ids)),
        );
        _typingCharacters.clear();
        state = state.copyWith(
          threads: state.threads
              .map(
                (ChatThread t) => _suspendedTyping.containsKey(t.threadId)
                    ? t.copyWith(onlineStatus: ThreadStatus.online)
                    : t,
              )
              .toList(),
        );
        final String? openThreadId = state.openThreadId;
        if (openThreadId != null &&
            _suspendedTyping.containsKey(openThreadId)) {
          ref.read(audioServiceProvider).stopTyping();
        }
      }
      return;
    }
    if (_suspendedTyping.isNotEmpty) {
      _typingCharacters.addAll(_suspendedTyping);
      state = state.copyWith(
        threads: state.threads
            .map(
              (ChatThread t) => _suspendedTyping.containsKey(t.threadId)
                  ? t.copyWith(onlineStatus: ThreadStatus.typing)
                  : t,
            )
            .toList(),
      );
      _suspendedTyping = <String, List<String>>{};
    }
    final List<void Function()> queued =
        List<void Function()>.from(_pausedEvents);
    _pausedEvents.clear();
    for (final void Function() event in queued) {
      event();
    }
  }

  @override
  void onHallucination(String character, double durationSeconds) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final String target = character.trim().toLowerCase();
    if (target.isEmpty) return;
    _hallucinationTimer?.cancel();
    state = state.copyWith(hallucinatingCharacter: target);
    // The tinnitus ring (spec §7): a generated 14kHz sine loop at low volume.
    // audioplayers exposes no low-pass filter, so notification chimes are
    // ducked instead of filtered while this runs — see docs/phone-os-episode2.md.
    if (AudioService.canUsePlatform) {
      unawaited(ref.read(audioServiceProvider).playTinnitus());
    }
    final int generation = _accountGeneration;
    _hallucinationTimer = Timer(
      Duration(milliseconds: (durationSeconds * 1000).round()),
      () {
        if (!_accountOperationIsCurrent(generation)) return;
        _hallucinationTimer = null;
        state = state.copyWith(clearHallucination: true);
        if (AudioService.canUsePlatform) {
          unawaited(ref.read(audioServiceProvider).stopTinnitus());
        }
      },
    );
  }

  @override
  void onClearHallucination() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    // Explicit clear (spec §7, `clear="true"`): end the beat now instead of
    // waiting for the duration timer — cancel it, clear the glitch state,
    // and stop the tinnitus ring.
    _hallucinationTimer?.cancel();
    _hallucinationTimer = null;
    state = state.copyWith(clearHallucination: true);
    if (AudioService.canUsePlatform) {
      unawaited(ref.read(audioServiceProvider).stopTinnitus());
    }
  }

  @override
  void onFloatingThought(String text) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (text.trim().isEmpty) return;
    _floatingThoughtTimer?.cancel();
    final int seq = ++_floatingThoughtSeq;
    state = state.copyWith(floatingThought: FloatingThought(text: text, seq: seq));
    final int generation = _accountGeneration;
    // 1.5s fade-in + 3s hold + 1.5s fade-out (spec §9).
    _floatingThoughtTimer = Timer(const Duration(seconds: 6), () {
      if (!_accountOperationIsCurrent(generation)) return;
      if (state.floatingThought?.seq == seq) {
        state = state.copyWith(clearFloatingThought: true);
      }
    });
  }

  @override
  void onCharacterLocation(String character, String location, String time) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final String id = character.trim().toLowerCase();
    if (id.isEmpty) return;
    final Map<String, CharacterPresence> presence =
        Map<String, CharacterPresence>.from(state.presenceByCharacter);
    final CharacterPresence previous = state.presenceFor(id);
    presence[id] = previous.copyWith(
      location: location.isEmpty ? previous.location : location,
      time: time.isEmpty ? previous.time : time,
    );
    state = state.copyWith(presenceByCharacter: presence);
  }

  @override
  void onUiOpen(String threadId) {
    if (_disposed || _accountSwitchInProgress) return;
    _noteThreadEntryForTear(threadId);
    Crash.progress(thread: threadId);
    _markThreadStarted(threadId);
    final Map<String, int> unread = Map<String, int>.from(state.unreadByThread)
      ..remove(threadId);
    state = state.copyWith(
      openThreadId: threadId,
      unreadByThread: unread,
      clearWaitingOnThread: true,
    );
    _discardPingsForReadThread(threadId);
    _interpreter?.activeThread = threadId;
    _interpreter?.notePlayerEnteredThread(threadId);
    _releaseInputHold();
  }

  @override
  void onEnvironment({
    String? time,
    String? location,
    String? weather,
    String? network,
  }) {
    if (_disposed || _accountSwitchInProgress) return;
    // The anchor is authoritative: it jumps the clock to the authored time and
    // ends the current conversation, so the next bubble opens past it.
    if (time != null && time.isNotEmpty) {
      _lastStampedThread = null;
      // A new anchor is a new scene: its own window starts counting from zero.
      _sceneStamps = 0;
    }
    // Lockdown/jammer readouts drop the fake phone to one bar (spec §1);
    // an explicit ONLINE/RESTORED readout brings the signal back — without
    // the restore, the first TIMEOUT in Episode 1 left the bar dead forever.
    int? signal;
    if (network != null) {
      final String net = network.toUpperCase();
      if (net.contains('LOCKDOWN') ||
          net.contains('JAM') ||
          net.contains('TIMEOUT') ||
          net.contains('OFFLINE') ||
          net.contains('NO SERVICE')) {
        signal = 1;
      } else if (net.contains('ONLINE') || net.contains('RESTORED') || net.contains('CLEAR')) {
        signal = 4;
      }
    }
    state = state.copyWith(
      environmentTime: time,
      environmentLocation: location,
      environmentWeather: weather,
      networkStatus: network,
      signalStrength: signal,
    );
  }

  @override
  void onEvidence(EvidenceItem item) {
    if (_disposed || _accountSwitchInProgress) return;
    _addEvidence(item);
  }

  @override
  void onReaction({
    required String threadId,
    required String targetMessageId,
    required String senderId,
    required String emoji,
  }) {
    if (_disposed || _accountSwitchInProgress) return;
    final List<ChatMessage> bucket = _messages.putIfAbsent(threadId, () => <ChatMessage>[]);
    final bool found =
        bucket.any((ChatMessage m) => m.scriptMessageId == targetMessageId);
    if (!found) return;
    // Reactions are stored inline on the target message; the UI renders the
    // emoji pill under the bubble.
    _reactions[targetMessageId] = emoji;
    _reactionSenders[targetMessageId] = senderId;
  }

  /// Thread that received the most recent bubble, used to detect the start of a
  /// new conversation (which opens with a longer in-world gap).
  String? _lastStampedThread;

  /// Raised when a bubble lands in a conversation the player is not reading.
  ///
  /// Only `@notification` used to ping, and the scripts use that directive a
  /// dozen times in an episode while writing hundreds of bubbles — so a DM from
  /// Abigail could land behind the player's eyes in another chat and the only
  /// sign was a number on the inbox they were not looking at.
  void _raiseMessagePing(ChatMessage message) {
    if (message.threadId == 'system') return;
    if (message.threadId == state.openThreadId) return;
    if (message.senderId == 'system') return;
    // One live pop-up at a time, and a message per thread in the queue: three
    // bubbles from Maya must not stack three cards on top of each other, they
    // must leave one card that says she is still talking.
    _pingQueue.removeWhere((InAppNotification n) => n.threadId == message.threadId);
    final String name = ChatThreads.displayNameForCharacter(message.senderId);
    final String preview = message.bodyText.isNotEmpty
        ? message.bodyText
        : (message.mediaCaption ?? 'sent a file');
    _enqueuePing(
      InAppNotification(
        threadId: message.threadId,
        senderName: name,
        senderId: message.senderId,
        // A group bubble names its sender on the banner, so the player can tell
        // who is talking without leaving the conversation they are in.
        text: message.threadId.startsWith('group')
            ? '$name: $preview'
            : preview,
      ),
    );
  }

  /// Ships waiting to be shown, oldest first.
  final List<InAppNotification> _pingQueue = <InAppNotification>[];

  void _enqueuePing(InAppNotification notification) {
    // The card on screen is not in the queue, so a second message from the same
    // conversation has to *replace* it — otherwise that conversation gets queued
    // again and pops a second time, in a row, after everything else.
    if (state.pendingNotification?.threadId == notification.threadId) {
      state = state.copyWith(pendingNotification: notification);
      return;
    }
    _pingQueue.add(notification);
    if (state.pendingNotification == null) _showNextPing();
  }

  void _showNextPing() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (_pingQueue.isEmpty) {
      state = state.copyWith(clearNotification: true);
      return;
    }
    // A plain assignment, not `copyWith`: the queued card is the state this
    // field should have, and `copyWith` treats `pendingNotification: null` as
    // "unchanged", so a null could never be written through it.
    state = state.copyWith(pendingNotification: _pingQueue.removeAt(0));
  }

  /// The card has been read or has timed out: show the next one, if any.
  void dismissNotification() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    state = state.copyWith(clearNotification: true);
    if (_pingQueue.isNotEmpty) {
      // A zero-length timer, not a microtask: the next card has to animate in
      // after the first has gone, and a microtask runs before the frame that
      // hides it — the second card replaced the first in place and neither
      // transition was ever seen.
      Timer(Duration.zero, () {
        if (!_accountOperationIsCurrent(accountGeneration)) return;
        if (state.pendingNotification == null) _showNextPing();
      });
    }
  }

  final Map<String, String> _reactions = <String, String>{};
  final Map<String, String> _reactionSenders = <String, String>{};

  String? reactionFor(String messageId) => _reactions[messageId];
  String? reactionSenderFor(String messageId) => _reactionSenders[messageId];

  @override
  void onSound(String file) {
    if (_disposed || _accountSwitchInProgress) return;
    ref.read(audioServiceProvider).playSfx(file);
  }

  @override
  void onMusic(String file, {bool loop = true, double volume = 0.5}) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    ref.read(audioServiceProvider).playMusic(file, loop: loop, volume: volume);
  }

  @override
  void onStopMusic({double fadeOut = 1}) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    ref.read(audioServiceProvider).stopMusic(fadeOut: fadeOut);
  }

  @override
  void onVibration(String pattern) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    ref.read(hapticsServiceProvider).vibrate(pattern);
  }

  @override
  void onCameraEffect(String effect, double duration) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    state = state.copyWith(cameraEffect: effect);
    Future<void>.delayed(
      Duration(milliseconds: (duration * 1000).round()),
      () {
        if (!_accountOperationIsCurrent(accountGeneration)) return;
        if (state.cameraEffect == effect) {
          state = state.copyWith(clearCameraEffect: true);
        }
      },
    );
  }

  @override
  void onShowText(String text, double duration) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final int accountGeneration = _accountGeneration;
    final String resolved = interpolate(text);
    state = state.copyWith(
      showTextBanner: resolved,
      // Cards accumulate in authored order; `startNewGame` clears the list.
      showTextCards: <ShowTextLine>[
        ...state.showTextCards,
        ShowTextLine(text: resolved, duration: duration),
      ],
    );
    Future<void>.delayed(
      Duration(milliseconds: (duration * 1000).round()),
      () {
        if (!_accountOperationIsCurrent(accountGeneration)) return;
        if (state.showTextBanner == interpolate(text)) {
          state = state.copyWith(clearTextBanner: true);
        }
      },
    );
  }

  @override
  void onFade({required bool toBlack, double duration = 1}) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    state = state.copyWith(fadeToBlack: toBlack);
  }

  @override
  void onNetwork({String? request, String? response}) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (request != null) state = state.copyWith(networkStatus: 'PINGING...');
    if (response != null) {
      final bool lost = response.contains('TIMEOUT') ||
          response.toUpperCase().contains('LOCKDOWN') ||
          response.toUpperCase().contains('JAM');
      state = state.copyWith(
        networkStatus: lost ? 'RELAY INTERFERENCE' : response,
        // A later healthy response restores the bars (see onEnvironment).
        signalStrength: lost ? 1 : (state.signalStrength <= 1 ? 4 : state.signalStrength),
      );
    }
  }

  @override
  void onCheckpoint({
    required int instructionPointer,
    required String sceneLabel,
    bool force = false,
  }) {
    if (_disposed || _accountSwitchInProgress) return;
    // Dropping a restored line the interpreter emits again.
    //
    // The cloud mirrors the conversation (see [CloudSaveService.pullMessages]),
    // and on a resumed run the interpreter re-emits from the checkpoint onward.
    // Without this the restored history would appear twice. The delivery key
    // includes the script id and instruction order: separate instructions can
    // reuse an id, while the same instruction replayed from a checkpoint
    // retains its key.
    _dedupeRestored();

    // Where the player was, for the crash report. No message text, no name:
    // just the scene and the conversation, which is what a fix needs.
    Crash.progress(
      scene: sceneLabel,
      thread: state.openThreadId,
      evidence: state.evidence.length,
    );

    final GameSaveState current = state.save ?? GameSaveState.fresh;
    // The part the line belongs to, not the part the player is *standing* in.
    // `@end_scene` lives in the episode it ends and must be saved as such; deriving
    // it from `current_part` would let the ending that follows Episode 2's last
    // line be filed as Episode 2 content.
    final NtbProgram? program = _program;
    final int part = program == null
        ? (_interpreter?.lastExecutedPart ?? playerEpisode)
        : program.partForIndex(instructionPointer);
    final GameSaveState next = current.copyWith(
      currentSceneLabel: sceneLabel,
      instructionPointerIndex: instructionPointer,
      partNumber: part,
      episodeNumber: AppConfig.episodeForPartIn(seasonScripts, part),
      variables: <String, dynamic>{
        ...current.variables,
        'pointer_node_id': _pointerAnchor(_program, instructionPointer),
      },
    );
    state = state.copyWith(save: next);
    final IsarService? service = _db;
    if (service == null) return;
    // **Write the pointer through, every time.**
    //
    // This used to only touch in-memory state, so the on-disk checkpoint was
    // whatever the last *forced* autosave wrote. A player who answered a choice
    // (→ forced save) and then read and tapped through the next scene had no
    // checkpoint written for that scene: closing the app and tapping CONTINUE
    // replayed everything from the choice, which reads as "the chat starts from
    // the beginning". The pointer is a small map in the local mirror, cheap
    // enough to persist at every scene boundary and every tap-to-continue.
    //
    // No cloud push here: Firestore is still only written on forced checkpoints
    // (autosave / choice / scene start), so this stays a local write.
    unawaited(
      _trackAccountScopedWrite(
        service.saveGame('active', next).catchError((Object error) {
          debugPrint('GameStateNotifier.onCheckpoint: local write failed: $error');
        }),
      ),
    );
    if (force) {
      unawaited(
        autosaveNow(
          instructionPointerOverride: instructionPointer,
          sceneLabelOverride: sceneLabel,
          partNumberOverride: part,
        ),
      );
    }
  }

  @override
  void onAchievement(String id, String title, String description) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (state.achievements.contains(id)) return;
    state = state.copyWith(achievements: <String>[...state.achievements, id]);
    final AuthUserInfo? auth = ref.read(authUserProvider).value;
    if (auth != null && auth.isSignedIn) {
      final String uid = auth.uid!;
      final int accountGeneration = _accountGeneration;
      unawaited(
        _trackAccountScopedWrite(
          _mirrorAchievement(
            uid,
            id,
            title,
            description,
            accountGeneration: accountGeneration,
          ),
        ),
      );
    }
  }

  Future<void> _mirrorAchievement(
    String uid,
    String id,
    String title,
    String description, {
    required int accountGeneration,
  }) async {
    try {
      if (!_accountOperationIsCurrent(accountGeneration) ||
          ref.read(authUserProvider).value?.uid != uid) {
        return;
      }
      final CloudSaveService cloud =
          await ref.read(cloudSaveServiceProvider.future);
      if (!_accountOperationIsCurrent(accountGeneration) ||
          ref.read(authUserProvider).value?.uid != uid) {
        return;
      }
      await cloud.unlockAchievement(
        uid,
        id,
        title: title,
        description: description,
      );
    } catch (error) {
      debugPrint('GameStateNotifier: achievement mirror skipped: $error');
    }
  }

  @override
  void onEndScene(String title, String? nextEpisode) {
    if (_disposed || _accountSwitchInProgress) return;
    state = state.copyWith(
      ending: EpisodeEnding(
        title: title,
        nextEpisode: nextEpisode,
        evidenceCount: state.evidence.length,
        trust: <String, int>{
          for (final String c in <String>[
            'jessica',
            'beatrice',
            'abigail',
            'maya',
            'kathy',
            'kai',
          ])
            c: (state.save?.trust(c) ?? 0),
        },
      ),
      isRunning: false,
    );
    unawaited(_forceCloudSync());
  }

  Future<void> _forceCloudSync() async {
    await autosaveNow(slotId: AppConfig.completionSlot, force: true);
  }

  @override
  Future<String> onLaunchHackingTool({
    required String puzzleId,
    required String difficulty,
    required String targetFile,
  }) async {
    if (_disposed || _accountSwitchInProgress) return 'fail';

    final Completer<String> completer = Completer<String>();
    state = state.copyWith(
      puzzleRequest: HackingRequest(
        puzzleId: puzzleId,
        difficulty: difficulty,
        targetFile: targetFile,
        completer: completer,
      ),
      puzzleRequestSeq: state.puzzleRequestSeq + 1,
    );
    puzzleCompleterForTest = completer;
    unawaited(autosaveNow());
    final String result = await completer.future;
    puzzleCompleterForTest = null;
    if (_disposed || _accountSwitchInProgress) return 'fail';
    state = state.copyWith(clearPuzzle: true);
    return result;
  }

  /// Asks the host to open the tool for the request that is still pending.
  ///
  /// Used when the request exists but its screen does not — the player is
  /// looking at a live request with no tool on it. Bumping the generation is
  /// all it takes: the host pushes on any generation it has not served.
  void reopenPuzzle() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (state.puzzleRequest == null) return;
    state = state.copyWith(puzzleRequestSeq: state.puzzleRequestSeq + 1);
  }

  /// Answers a tool request the player never actually got, so the script does
  /// not wait on it forever, and lets the host open the tool again.
  ///
  /// The state this serves is the reported freeze: the request was in the state
  /// but no tool was ever pushed for it, so the chat sat on a live request and
  /// nothing moved. It is not an abandon — nothing was attempted — so it is
  /// reported as a failure the script already has a branch for, and the run
  /// carries on to the next line.
  void retryPuzzle(String reason) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final HackingRequest? request = state.puzzleRequest;
    if (request == null) return;
    debugPrint('GameStateNotifier.retryPuzzle: $reason (${request.puzzleId})');
    resolvePuzzle('fail');
  }

  /// Called when the player leaves the tool without an outcome (the system back
  /// gesture, a frozen frame, a nav reset).
  ///
  /// The interpreter is parked inside `onLaunchHackingTool` waiting on a
  /// completer that only the tool can fill. Leaving without filling it stranded
  /// the story on a paused interpreter until the app restarted, so the exit is
  /// reported as the failure branch the tool's own ABORT uses.
  void abandonPuzzle() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    if (state.puzzleRequest == null) return;
    resolvePuzzle('fail');
  }

  /// Marks the file the tool recovered as decrypted wherever it appears.
  ///
  /// Winning the puzzle used to only answer the script; the attachment the
  /// player had been staring at stayed encrypted, so the win had no visible
  /// effect anywhere in the story. The same file can be referenced by the
  /// sender's handle or the full asset path, so both forms are matched.
  void _decryptAttachment(String puzzleId, String targetFile) {
    final String name = targetFile.split('/').last;
    if (name.isEmpty) return;
    final Set<String> targets = <String>{
      name,
      targetFile,
      AssetCatalog.resolve(name),
    };
    bool changed = false;
    final Map<String, List<ChatMessage>> next =
        <String, List<ChatMessage>>{};
    for (final MapEntry<String, List<ChatMessage>> entry in _messages.entries) {
      final List<ChatMessage> list = entry.value;
      bool touched = false;
      final List<ChatMessage> copy = <ChatMessage>[];
      for (final ChatMessage message in list) {
        final bool match = message.mediaFile != null &&
            targets.contains(message.mediaFile) &&
            !message.isDecrypted;
        if (match) {
          touched = true;
          copy.add(message.copyWith(isDecrypted: true));
        } else {
          copy.add(message);
        }
      }
      next[entry.key] = touched ? copy : list;
      changed = changed || touched;
    }
    if (changed) {
      _messages
        ..clear()
        ..addAll(next);
      // threadMessagesProvider watches gameStateProvider, so republishing the
      // state is what redraws the bubble — invalidating a family from here
      // would drop every thread's cache for nothing.
      state = state.copyWith();
    }
  }

  /// Registers the pending tool request without waiting on it.
  ///
  /// The screen normally gets its [HackingRequest] from `onLaunchHackingTool`,
  /// which is suspended until the tool answers; a test needs to place one and
  /// answer it without an interpreter behind it.
  @visibleForTesting
  void setPuzzleRequestForTest(HackingRequest request) {
    // Bump the generation: the host opens the tool on a generation it has not
    // served, so a request placed without one would never be shown.
    puzzleCompleterForTest = request.completer;
    state = state.copyWith(
      puzzleRequest: request,
      puzzleRequestSeq: state.puzzleRequestSeq + 1,
    );
  }

  /// Places a pending choice without an interpreter behind it, for
  /// captures and widget tests that need the choice panel on screen.
  @visibleForTesting
  void setChoiceForTest(List<NtbNode> options, {String? threadId}) {
    state = state.copyWith(
      activeChoice: options,
      choiceThreadId: threadId,
      interpreterStatus: InterpreterStatus.awaitingChoice,
    );
  }

  /// Called by the hacking screen when the puzzle resolves.
  void resolvePuzzle(String result) {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    final HackingRequest? request = state.puzzleRequest;
    if (request == null) return;
    if (result == 'success') {
      _decryptAttachment(request.puzzleId, request.targetFile);
      _fileDecryptedFrame(request.targetFile);
    }
    puzzleCompleterForTest = null;
    state = state.copyWith(clearPuzzle: true);
    request.completer.complete(result);
    unawaited(_runAfterPuzzle());
  }

  Future<void> _runAfterPuzzle() async {
    final int accountGeneration = _accountGeneration;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!_accountOperationIsCurrent(accountGeneration)) return;
    // The pointer is already past the end of the program; re-driving it would
    // restart the stinger (and the `@end_scene` it carries) a second time.
    if (_interpreter?.status == InterpreterStatus.ended) return;
    await _drive();
  }

  int _nextSequenceOrderFor(String threadId) {
    int greatest = -1;
    for (final ChatMessage message in messagesFor(threadId)) {
      if (message.sequenceOrder > greatest) greatest = message.sequenceOrder;
    }
    return greatest + 1;
  }

  @override
  void onPackageLocked(String part) {
    if (_disposed || _accountSwitchInProgress) return;
    // The thread the player is reading, and the script's own open thread as a
    // fallback: the notice has to land where the sample they just read was.
    final String threadId = state.openThreadId ??
        _interpreter?.activeThreadId ??
        'group_island';
    final ChatMessage message = ChatMessage(
      scriptMessageId: 'pkg_locked_$part',
      threadId: threadId,
      senderId: 'system',
      messageType: MessageType.system,
      bodyText: _l10n.t('gate.multimedia'),
      // The interpreter's pointer is the same order space as scripted lines.
      // A bucket length is not: using it put the notice near the start of a long
      // DM when the player sorted the conversation by sequenceOrder.
      sequenceOrder: _interpreter?.instructionPointer ??
          _nextSequenceOrderFor(threadId),
      inGameTimestamp: state.environmentTime,
    );
    onMessage(message);
    onThreadUpdate(threadId, message: message);
    state = state.copyWith(packageNoticePart: part);
  }

  /// The player has read the offer; stop showing it for this part.
  void dismissPackageNotice() {
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return;
    state = state.copyWith(clearPackageNotice: true);
  }

  @override
  void onDatabaseLookup(String query) {
    if (_disposed || _accountSwitchInProgress) return;
    onSound('notification_chime.mp3');
  }

  @override
  Future<bool?> requestPremiumUnlock({
    required String choiceId,
    required int cost,
    required String text,
  }) async {
    if (_disposed || _accountSwitchInProgress) return null;

    final bool? unlocked =
        await ref.read(economyProvider.notifier).unlockPremiumAction(cost);
    if (_disposed || _accountSwitchInProgress || _accountDeleted) return null;
    if (unlocked == true) {
      if (!ref.read(economyProvider).multimediaUnlocked) {
        onSound('hack_success.mp3');
      }
      return true;
    }
    // A null result means the cloud balance could not be confirmed. Keep the
    // script parked; do not invite the player to buy more coins or unlock free.
    if (unlocked == null) return null;
    // Not enough coins: ask the UI to open the store sheet, then retry.
    state = state.copyWith(
      pendingChoiceCost: cost,
      pendingChoiceId: choiceId,
      pendingPurchaseRequest: state.pendingPurchaseRequest + 1,
    );
    return false;
  }

  /// Script defects are surfaced on the game screen, not in a log the player
  /// cannot read: a silent fault is precisely what makes a broken branch look
  /// like the story "skipping past" the player.
  @override
  void onFault(String message) {
    if (_disposed || _accountSwitchInProgress) return;
    debugPrint('GameStateNotifier: script fault: $message');
    lastFaultContext = message;
    // `showTextBanner` is the episode-card surface (ntb_overlay_host) - it is
    // laid out in the game's display face at 30px. Putting the interpreter's
    // own diagnosis in there (choice id, line number, "REACHED TWICE") handed
    // the player a debug readout in the middle of a horror episode. The detail
    // goes to the log; the screen says what happened in the game's voice.
    state = state.copyWith(
      showTextBanner: _l10n.t('notify.relay_dropped_short'),
    );
  }

  @override
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId) async {
    if (_disposed || _accountSwitchInProgress) return null;

    final Completer<NtbNode?> completer = Completer<NtbNode?>();
    _choiceCompleter = completer;
    // The script has something on screen: the "loading / syncing" banner is
    // finished even though `run()` will not return until the player picks.
    state = state.copyWith(
      activeChoice: options,
      choiceThreadId: threadId,
      interpreterStatus: InterpreterStatus.awaitingChoice,
      clearBoot: true,
    );
    return completer.future;
  }

  @override
  void onWaitForThreadEntry(String threadId) {
    if (_disposed || _accountSwitchInProgress) return;
    state = state.copyWith(waitingOnThreadId: threadId);
  }

  Future<void> waitForPlayerInput(String prompt) async {
    if (_disposed || _accountSwitchInProgress) return;

    // A second hold means the run is already parked. Returning here used to be
    // harmless, but the interpreter now also parks on "the player has not
    // opened this conversation yet", which can arrive while a previous hold is
    // armed — and dropping the *new* completer would leave the caller waiting on
    // one nothing will ever complete.
    if (_inputCompleter != null) {
      await _inputCompleter!.future;
      if (_disposed || _accountSwitchInProgress) return;
    }
    final Completer<void> completer = Completer<void>();
    _inputCompleter = completer;
    state = state.copyWith(
      interpreterStatus: InterpreterStatus.awaitingInput,
      clearBoot: true,
    );
    await completer.future;
  }
}

final gameStateProvider =
    NotifierProvider<GameStateNotifier, GameScreenState>(GameStateNotifier.new);
