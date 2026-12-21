import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_config.dart';
import '../core/constants/store_skus.dart';
import '../models/chat_message.dart';
import '../models/evidence_item.dart';
import '../models/game_save_state.dart';
import '../models/player_profile.dart';
import 'isar_service.dart';

/// Keeps the local mirror and Firestore in sync.
///
/// Cloud schema:
///   players/{uid}                     profile, activeSave, evidenceIndex,
///                                     coins, multimediaUnlocked (client-written
///                                     under the Spark-plan owner rules)
///   players/{uid}/saves/{slotId}      full save snapshots (3 slots + the
///                                     completion slot, `ep1_complete`)
///   players/{uid}/achievements/{id}   unlocked achievements
class CloudSaveService {
  CloudSaveService({
    required IsarService local,
    FirebaseFirestore? firestore,
  })  : _local = local,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final IsarService _local;
  final FirebaseFirestore _firestore;
  Future<void> _restoreTail = Future<void>.value();

  static const int maxSlots = 3;

  DocumentReference<Map<String, dynamic>> _playerDoc(String uid) =>
      _firestore.collection(StoreSkus.playersCollection).doc(uid);

  void _requireActiveAccount(String uid) {
    if (_local.activeAccountUid != uid) {
      throw StateError(
        'Local story data is not active for this account. Restore the account '
        'before writing its save.',
      );
    }
  }

  // ------------------------------------------------------------------- writes
  /// Pushes the active save as a merge so concurrent devices cannot clobber
  /// coins/entitlements stored on the same document.
  Future<void> pushActiveSave(
    String uid,
    GameSaveState save, {
    PlayerProfile? profile,
  }) async {
    _requireActiveAccount(uid);
    final DateTime now = DateTime.now().toUtc();
    final GameSaveState stamped = save.copyWith(updatedAt: now, lastSyncedAt: now);
    await _local.saveGame(save.slotId, stamped);

    final Map<String, dynamic> payload = <String, dynamic>{
      FirestoreFields.activeSave: stamped.toJson(),
      FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
    };
    if (profile != null) {
      payload[FirestoreFields.profile] = profile.toJson();
    }
    try {
      await _playerDoc(uid).set(payload, SetOptions(merge: true));
    } catch (error) {
      debugPrint('CloudSaveService.pushActiveSave failed: $error');
      rethrow;
    }
  }

  /// Writes a named slot (save_slot_1..3 or AppConfig.completionSlot).
  Future<void> pushSlot(String uid, String slotId, GameSaveState save) async {
    _requireActiveAccount(uid);
    final GameSaveState stamped = save.copyWith(
      slotId: slotId,
      updatedAt: DateTime.now().toUtc(),
      lastSyncedAt: DateTime.now().toUtc(),
    );
    await _local.saveGame(slotId, stamped);
    try {
      await _playerDoc(uid)
          .collection(FirestoreFields.saves)
          .doc(slotId)
          .set(stamped.toJson());
    } catch (error) {
      debugPrint('CloudSaveService.pushSlot($slotId) failed: $error');
      rethrow;
    }
  }

  Future<void> pushEvidence(String uid, List<EvidenceItem> items) async {
    if (_local.activeAccountUid != uid) return;
    try {
      await _playerDoc(uid).set(<String, dynamic>{
        'evidenceIndex': items
            .map((EvidenceItem e) => <String, dynamic>{
                  'evidenceId': e.evidenceId,
                  'title': e.title,
                  'episode': e.episodeNumber,
                  'multimedia': e.isMultimediaBonus,
                  'unlockedAt': e.unlockedAt.toUtc().toIso8601String(),
                })
            .toList(),
        FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('CloudSaveService.pushEvidence failed: $error');
    }
  }

  Future<void> unlockAchievement(
    String uid,
    String id, {
    String title = '',
    String description = '',
  }) async {
    if (_local.activeAccountUid != uid) return;
    try {
      await _playerDoc(uid)
          .collection(FirestoreFields.achievements)
          .doc(id)
          .set(<String, dynamic>{
        'id': id,
        'title': title,
        'description': description,
        'unlockedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('CloudSaveService.unlockAchievement failed: $error');
    }
  }

  // -------------------------------------------------------------------- reads
  /// Pulls the cloud save into the local mirror. Returns null when the cloud
  /// has no active save yet (fresh install on a new device).
  Future<GameSaveState?> pullActiveSave(String uid) async {
    _requireActiveAccount(uid);
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _playerDoc(uid).get();
    if (_local.activeAccountUid != uid) return null;
    final Map<String, dynamic>? data = doc.data();
    if (data == null) return null;
    final Object? raw = data[FirestoreFields.activeSave];
    if (raw is! Map) return null;
    final GameSaveState save = GameSaveState.fromJson(
      raw.map((Object? k, Object? v) => MapEntry<String, dynamic>(k.toString(), v)),
    );

    // **Never restore an older pointer over a newer local run.**
    //
    // The cloud save is written on forced checkpoints; the local mirror is
    // written on every scene boundary. So the local copy is normally ahead, and
    // a blanket overwrite here threw away whatever the player had played since
    // the last cloud push — which is what put a paying customer back at the
    // first message when a purchase triggered a refresh. Play, then grant, then
    // restore is a normal order of events, and it must not cost progress.
    final GameSaveState? local = _local.activeSave;
    if (_local.activeAccountUid == uid &&
        local != null &&
        _isAhead(local, save)) {
      debugPrint(
        'CloudSaveService.pullActiveSave: keeping the newer local checkpoint '
        '(${local.instructionPointerIndex} vs ${save.instructionPointerIndex}), '
        'pushing it up instead of overwriting it',
      );
      // The cloud is the one that is behind: hand it the newer pointer so the
      // other device catches up, rather than leaving the divergence in place.
      try {
        await _playerDoc(uid).set(
          <String, dynamic>{
            FirestoreFields.activeSave: local.toJson(),
            FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      } catch (error) {
        debugPrint('CloudSaveService.pullActiveSave: push-back failed: $error');
      }
      return local;
    }

    await _local.saveGame('active', save.copyWith(lastSyncedAt: DateTime.now()));
    return save;
  }

  /// True when [local] is the newer checkpoint for the active account.
  ///
  /// Within one run the instruction pointer, episode and part are authoritative.
  /// At an equal position, `updatedAt` breaks the tie because state can change
  /// between pointer checkpoints. A different local run can have a lower pointer
  /// after replay, so its timestamp is compared before the pointer.
  bool _isAhead(GameSaveState local, GameSaveState cloud) {
    final DateTime? localUpdatedAt = local.updatedAt;
    final DateTime? cloudUpdatedAt = cloud.updatedAt;
    final bool localTimestampIsNewer = localUpdatedAt != null &&
        (cloudUpdatedAt == null || localUpdatedAt.isAfter(cloudUpdatedAt));

    // A replay moves the pointer backwards. When the local run id is new, its
    // newer save time is the signal that this is an intentional restart rather
    // than a stale device; otherwise the old cloud run would undo the replay.
    if (local.runId.isNotEmpty && local.runId != cloud.runId) {
      return localTimestampIsNewer;
    }

    final int localIndex = local.instructionPointerIndex;
    final int cloudIndex = cloud.instructionPointerIndex;
    if (localIndex != cloudIndex) return localIndex > cloudIndex;
    // A pointer only moves at a checkpoint, so two saves can share one while one
    // of them has read further into the episode.
    if (local.episodeNumber != cloud.episodeNumber) {
      return local.episodeNumber > cloud.episodeNumber;
    }
    if (local.partNumber != cloud.partNumber) {
      return local.partNumber > cloud.partNumber;
    }
    // The pointer is only checkpointed at scene boundaries, so changes made
    // after that scene can produce a newer save with the same position. Both
    // timestamps originate from this device's save writes; when available, the
    // later snapshot wins. A legacy cloud save with no timestamp cannot erase a
    // timestamped local checkpoint.
    return localTimestampIsNewer;
  }

  Future<Map<String, GameSaveState>> pullSlots(String uid) async {
    _requireActiveAccount(uid);
    final QuerySnapshot<Map<String, dynamic>> snapshot =
        await _playerDoc(uid).collection(FirestoreFields.saves).get();
    if (_local.activeAccountUid != uid) return <String, GameSaveState>{};
    final Map<String, GameSaveState> slots = <String, GameSaveState>{};
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snapshot.docs) {
      if (_local.activeAccountUid != uid) return <String, GameSaveState>{};
      final GameSaveState save = GameSaveState.fromJson(doc.data());
      slots[doc.id] = save.copyWith(slotId: doc.id);
      await _local.saveGame(doc.id, save.copyWith(slotId: doc.id));
    }
    return slots;
  }

  /// Cloud → local restore for a fresh install: pulls the profile and the
  /// active save so the player resumes exactly where they left off. The whole
  /// operation is serialized because each account switch changes the shared
  /// active local namespace, not just a UID-specific Firestore document.
  Future<PlayerProfile?> restoreInto(
    String uid, {
    bool restoreCloud = true,
  }) {
    final Future<void> previous = _restoreTail;
    final Completer<void> completed = Completer<void>();
    _restoreTail = completed.future;
    return _restoreAfter(
      previous,
      uid,
      completed,
      restoreCloud: restoreCloud,
    );
  }

  Future<PlayerProfile?> _restoreAfter(
    Future<void> previous,
    String uid,
    Completer<void> completed, {
    required bool restoreCloud,
  }) async {
    try {
      await previous.catchError((Object _) {});
      return await _restoreAccount(uid, restoreCloud: restoreCloud);
    } finally {
      if (!completed.isCompleted) completed.complete();
    }
  }

  Future<PlayerProfile?> _restoreAccount(
    String uid, {
    required bool restoreCloud,
  }) async {
    await _local.activateAccount(uid);
    if (_local.activeAccountUid != uid) return null;
    // A deletion retry may need to reactivate the owner's local namespace, but
    // it must not push or pull data while the server deletion is incomplete.
    if (!restoreCloud) return _local.loadProfile();
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _playerDoc(uid).get();
    if (_local.activeAccountUid != uid) return null;
    final Map<String, dynamic>? data = doc.data();
    if (data == null) return null;

    final Object? profileRaw = data[FirestoreFields.profile];
    if (profileRaw is Map) {
      final PlayerProfile profile = PlayerProfile.fromJson(
        profileRaw.map((Object? k, Object? v) => MapEntry<String, dynamic>(k.toString(), v)),
      );
      await _local.saveProfile(profile);
      if (_local.activeAccountUid != uid) return null;
    }

    await pullActiveSave(uid);
    if (_local.activeAccountUid != uid) return null;
    await pullSlots(uid);
    if (_local.activeAccountUid != uid) return null;
    // The save carries the pointer, not the conversation: without this the
    // player resumes at the right line but with an empty chat above it.
    await pullMessages(uid);
    if (_local.activeAccountUid != uid) return null;
    return _local.loadProfile();
  }

  /// Restores a specific slot into the active save (Saves & Chapters modal).
  Future<GameSaveState?> loadSlot(String uid, String slotId) async {
    _requireActiveAccount(uid);
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _playerDoc(uid).collection(FirestoreFields.saves).doc(slotId).get();
    if (_local.activeAccountUid != uid) return null;
    final Map<String, dynamic>? data = doc.data();
    if (data == null) {
      return _local.loadSave(slotId);
    }
    final GameSaveState save = GameSaveState.fromJson(data);
    await _local.saveGame(slotId, save);
    return save;
  }

  Future<void> deleteSlot(String uid, String slotId) async {
    _requireActiveAccount(uid);
    await _local.deleteSave(slotId);
    if (_local.activeAccountUid != uid) return;
    try {
      await _playerDoc(uid).collection(FirestoreFields.saves).doc(slotId).delete();
    } catch (error) {
      debugPrint('CloudSaveService.deleteSlot failed: $error');
    }
  }

  /// Writes every thread to the local mirror. Cloud mirroring is separate — see
  /// [pushThreadMessages].
  Future<void> mirrorMessagesSnapshot(String uid, Map<String, List<ChatMessage>> byThread) async {
    _requireActiveAccount(uid);
    for (final MapEntry<String, List<ChatMessage>> entry in byThread.entries) {
      if (_local.activeAccountUid != uid) return;
      await _local.saveMessages(entry.key, entry.value);
    }
    debugPrint('CloudSaveService: mirrored ${byThread.length} threads for $uid');
  }

  /// Deletes every mirrored conversation for this account.
  ///
  /// Called when a playthrough starts over. Clearing only the device leaves the
  /// finished run in the cloud, and the first checkpoint of the new run pulls it
  /// straight back — which is how the end of Episode 1 ended up above a fresh
  /// m001. The push only ever appends, so nothing else would ever remove it.
  ///
  /// Best-effort on purpose: a replay must not be blocked by the network. If this
  /// fails, `pullMessages` still refuses the previous run by its run id.
  Future<void> clearCloudThreads(String uid) async {
    try {
      _requireActiveAccount(uid);
      final QuerySnapshot<Map<String, dynamic>> snapshot =
          await _playerDoc(uid).collection(FirestoreFields.messages).get();
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snapshot.docs) {
        await doc.reference.delete();
      }
      debugPrint('CloudSaveService.clearCloudThreads: ${snapshot.docs.length} removed');
    } catch (error) {
      debugPrint('CloudSaveService.clearCloudThreads failed: $error');
    }
  }

  // --------------------------------------------------------------- chat history
  /// `players/{uid}/messages/{threadId}` — one document per conversation.
  ///
  /// The chat has to live in Firestore or a reinstall loses it: the local mirror
  /// dies with the install. It is stored as a subcollection document rather than
  /// a field because of the 1 MiB limit — the island group alone is ~160 KiB and
  /// every thread together would not fit beside the save.
  DocumentReference<Map<String, dynamic>> _threadDoc(String uid, String threadId) =>
      _playerDoc(uid).collection(FirestoreFields.messages).doc(threadId);

  static const String _messageLines = 'lines';

  /// Uploads a thread, keeping the document in sync with the local feed.
  ///
  /// Only the deliveries that are *not already in the document* are appended,
  /// so a checkpoint costs one small write instead of rewriting the whole
  /// conversation. Identity includes script id and source order: script ids
  /// can repeat for distinct lines in one thread. Firestore's own
  /// `arrayUnion` would be simpler but it cannot cap the array, and a thread
  /// document must stay well under 1 MiB.
  Future<void> pushThreadMessages(
    String uid,
    String threadId,
    List<ChatMessage> messages,
  ) async {
    if (messages.isEmpty) return;
    try {
      _requireActiveAccount(uid);
      final DocumentReference<Map<String, dynamic>> doc = _threadDoc(uid, threadId);
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await doc.get();
      final List<dynamic> existing =
          (snapshot.data()?[_messageLines] as List<dynamic>?) ?? const <dynamic>[];
      final Set<String> known = <String>{
        for (final dynamic line in existing)
          if (line is Map)
            ChatMessage.fromJson(
              line.map((Object? k, Object? v) =>
                  MapEntry<String, dynamic>('$k', v)),
            ).deliveryKey,
      };
      final List<Map<String, dynamic>> fresh = <Map<String, dynamic>>[
        for (final ChatMessage message in messages)
          if (!known.contains(message.deliveryKey)) message.toJson(),
      ];
      if (fresh.isEmpty) return;
      await doc.set(<String, dynamic>{
        _messageLines: FieldValue.arrayUnion(fresh),
        'threadId': threadId,
        'messageCount': existing.length + fresh.length,
        FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      // History mirroring is best-effort: a rules or network problem must never
      // interrupt play. The local mirror still has the conversation.
      debugPrint('CloudSaveService.pushThreadMessages($threadId) failed: $error');
    }
  }

  /// True when the cloud copy of a thread belongs to a playthrough that is not
  /// the one in progress.
  ///
  /// Two signals, because each one alone misses a case:
  ///
  ///   * **Run id.** A replay assigns a new one, so every cloud line carrying the
  ///     old id is from a different run. Lines written before run ids existed
  ///     carry none, so this cannot be the only test.
  ///   * **Pointer.** A replay also moves the pointer back to the start, which no
  ///     legitimate pull ever does: the pointer only moves forward during a run.
  ///     A local pointer at the beginning therefore means the cloud is the
  ///     finished run, even when nothing in it has a run id.
  bool _isPreviousRun({required String local, required List<ChatMessage> cloud}) {
    final String here = _local.activeSave?.runId ?? '';
    final Set<String> cloudRuns = <String>{
      for (final ChatMessage message in cloud)
        if (message.runId.isNotEmpty) message.runId,
    };
    if (here.isNotEmpty && cloudRuns.isNotEmpty && !cloudRuns.contains(here)) {
      return true;
    }
    // The pointer: a fresh run sits near zero, a cloud thread came from somewhere
    // much later. The margin is generous because the exact index of the first
    // checkpoint is a script detail, not a contract.
    final int pointer = _local.activeSave?.instructionPointerIndex ?? 0;
    return pointer < _kFreshRunPointer && cloud.length > _kPreviousRunLength;
  }

  /// A pointer below this is the beginning of a run. `ep1_start` reaches its
  /// first checkpoint well inside the first few hundred instructions.
  static const int _kFreshRunPointer = 200;

  /// A cloud thread longer than this came from a run that actually played. The
  /// opening scenes produce far fewer lines, so a fresh run never trips it.
  static const int _kPreviousRunLength = 60;

  /// Pulls every mirrored conversation into the local mirror.
  ///
  /// Called on sign-in, which is what a reinstall looks like: the save arrives
  /// from the cloud, and this brings the chat back with it so the player sees
  /// the story they left instead of a fresh feed from the checkpoint.
  Future<int> pullMessages(String uid) async {
    _requireActiveAccount(uid);
    int restored = 0;
    try {
      final QuerySnapshot<Map<String, dynamic>> snapshot =
          await _playerDoc(uid).collection(FirestoreFields.messages).get();
      if (_local.activeAccountUid != uid) return 0;
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snapshot.docs) {
        if (_local.activeAccountUid != uid) return 0;
        final List<dynamic> raw =
            (doc.data()[_messageLines] as List<dynamic>?) ?? const <dynamic>[];
        if (raw.isEmpty) continue;
        final List<ChatMessage> messages = <ChatMessage>[
          for (final dynamic line in raw)
            if (line is Map)
              ChatMessage.fromJson(
                line.map((Object? k, Object? v) => MapEntry<String, dynamic>('$k', v)),
              ),
        ]..sort((ChatMessage a, ChatMessage b) =>
            a.sequenceOrder.compareTo(b.sequenceOrder));
        if (messages.isEmpty) continue;

        // **Never restore a conversation from a previous playthrough.**
        //
        // This is the bug that put the end of Episode 1 above a fresh m001. A
        // replay clears the local mirror and starts again, but the cloud keeps
        // every line of the finished run — the push only ever appends — and the
        // very first checkpoint of a new run triggers a pull that copies them
        // back. The two rules below combine to prevent that, and neither works
        // alone: the run id catches a replay, and the pointer catches a pull that
        // arrives mid-run.
        if (_isPreviousRun(local: doc.id, cloud: messages)) {
          debugPrint(
            'CloudSaveService.pullMessages: ${doc.id} belongs to an earlier '
            'playthrough; not restoring it',
          );
          continue;
        }

        // Same rule as the pointer: a conversation the player has already read
        // further into must not be shortened by a pull. The cloud document is
        // written on checkpoints, the local mirror on every line, so the local
        // copy is normally the longer one.
        final List<ChatMessage> local = _local.loadMessages(doc.id);
        if (local.length > messages.length) {
          debugPrint(
            'CloudSaveService.pullMessages: keeping ${local.length} local lines '
            'for ${doc.id} over ${messages.length} cloud ones',
          );
          continue;
        }
        await _local.saveMessages(doc.id, messages);
        restored += messages.length;
      }
    } catch (error) {
      debugPrint('CloudSaveService.pullMessages failed: $error');
    }
    return restored;
  }
}
