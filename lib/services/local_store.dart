import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// JSON-document store backing the local offline mirror.
///
/// The design document specifies Isar for threads / messages / evidence /
/// saves. Isar requires a build_runner codegen step and a native library per
/// ABI, and its 3.x line is no longer maintained, so this app ships the same
/// collection/JSON contracts on top of a synchronous document store:
///
///   threads/v1            List<ChatThread json>
///   messages/v1/{thread}  List<ChatMessage json>   (700+ per episode)
///   evidence/v1           List<EvidenceItem json>
///   saves/v1/{slot}       GameSaveState json
///   profile/v1            PlayerProfile json
///
/// Reads are synchronous (no await before first paint) and writes are batched
/// per thread, which keeps the 700-message feeds instant while removing the
/// codegen + native-lib build risk. Swapping in Isar later only requires a new
/// implementation of this class.
class LocalStore {
  LocalStore._(this._prefs);

  final SharedPreferences _prefs;

  static const String _threadsKey = 'ntb.threads.v1';
  static const String _evidenceKey = 'ntb.evidence.v1';
  static const String _profileKey = 'ntb.profile.v1';
  static const String _flagsKey = 'ntb.flags.v1';
  static const String _messagesPrefix = 'ntb.messages.v1.';
  static const String _savePrefix = 'ntb.save.v1.';
  static const String _activeAccountKey = 'ntb.account.active.v1';
  static const String _accountDataPrefix = 'ntb.account.data.v1.';
  static const String _accountFlagsPrefix = 'ntb.account.flags.v1.';
  static const String _accountDeletionPendingFlag = 'accountDeletionPending';
  static const String _unassignedAccount = '__unassigned_legacy_data__';

  /// Last media line per thread, kept beside the threads so the inbox board can
  /// draw its thumbnails before any conversation has been opened.
  static const String _inboxMediaKey = 'ntb.inboxmedia.v1';

  static LocalStore? _instance;
  Future<void> _accountActivationTail = Future<void>.value();
  Future<void> _flagsTail = Future<void>.value();
  final Map<String, Future<void>> _accountFlagTails = <String, Future<void>>{};

  static bool get isReady => _instance != null;

  /// The open store, or null before [open]. Used by services that must not throw
  /// when storage was never initialised (tests, a failed boot).
  static LocalStore? get instance => _instance;

  static Future<LocalStore> open() async {
    final LocalStore? existing = _instance;
    if (existing != null) return existing;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final LocalStore store = LocalStore._(prefs);
    _instance = store;
    return store;
  }

  /// The account whose story data currently occupies the legacy, unprefixed
  /// keys. The app keeps those keys as the fast active mirror, while parked
  /// snapshots below preserve other accounts on a shared device.
  String? get activeAccountUid => _prefs.getString(_activeAccountKey);

  /// Switches the active local story mirror to [uid].
  ///
  /// Saves, messages, evidence and profile data used to share one device-global
  /// namespace. Signing into a second Google account could therefore make that
  /// account's cloud restore compare against and upload the first account's
  /// local save. Park the outgoing account's data, then restore only the
  /// incoming account's snapshot. Legacy data with no recorded owner is kept
  /// in an unassigned namespace and is never attached to the first account that
  /// happens to sign in after this update.
  Future<void> activateAccount(String uid) {
    if (uid.trim().isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'must not be empty');
    }
    final Future<void> previousActivation = _accountActivationTail;
    final Completer<void> completed = Completer<void>();
    _accountActivationTail = completed.future;
    return _activateAccountAfter(previousActivation, uid, completed);
  }

  Future<void> _activateAccountAfter(
    Future<void> previousActivation,
    String uid,
    Completer<void> completed,
  ) async {
    try {
      // Multiple callers (sign-in and restore) can request the same switch.
      // Serialize them so two accounts cannot interleave park/clear/restore.
      await previousActivation.catchError((Object _) {});
      if (activeAccountUid == uid) return;

      final String previous = activeAccountUid ?? _unassignedAccount;
      await _parkPlayerData(previous);
      // If the process dies midway, a null owner makes the next activation
      // treat any leftover active keys as unassigned. It must never mistake a
      // half-restored mirror for the outgoing account's current snapshot.
      await _prefs.remove(_activeAccountKey);
      await _clearActivePlayerData();
      await _restorePlayerData(uid);
      await _prefs.setString(_activeAccountKey, uid);
    } finally {
      if (!completed.isCompleted) completed.complete();
    }
  }

  /// Erases only [uid]'s parked story/economy data, preserving other accounts
  /// and app-wide preferences on a shared device.
  Future<void> clearAccount(String uid) async {
    final String accountPrefix = _accountDataPrefixFor(uid);
    for (final String key in _prefs.getKeys().toList()) {
      if (key.startsWith(accountPrefix) || key == _accountFlagsKey(uid)) {
        await _prefs.remove(key);
      }
    }
    if (activeAccountUid == uid) {
      await _prefs.remove(_activeAccountKey);
      await _clearActivePlayerData();
    }
  }

  // ------------------------------------------------------------------ helpers
  bool _isPlayerDataKey(String key) =>
      key == _threadsKey ||
      key == _evidenceKey ||
      key == _profileKey ||
      key == _inboxMediaKey ||
      key.startsWith(_messagesPrefix) ||
      key.startsWith(_savePrefix);

  List<String> _activePlayerDataKeys() =>
      _prefs.getKeys().where(_isPlayerDataKey).toList();

  String _encodeAccountPart(String value) =>
      base64Url.encode(utf8.encode(value)).replaceAll('=', '');

  String _decodeAccountPart(String value) {
    final int paddedLength = ((value.length + 3) ~/ 4) * 4;
    return utf8.decode(base64Url.decode(value.padRight(paddedLength, '=')));
  }

  String _accountDataPrefixFor(String uid) =>
      '$_accountDataPrefix${_encodeAccountPart(uid)}.';

  Future<void> _parkPlayerData(String uid) async {
    final String prefix = _accountDataPrefixFor(uid);
    final Set<String> retainedKeys = <String>{};
    for (final String key in _activePlayerDataKeys()) {
      final String? raw = _prefs.getString(key);
      if (raw == null) continue;
      final String parkedKey = '$prefix${_encodeAccountPart(key)}';
      await _prefs.setString(parkedKey, raw);
      retainedKeys.add(parkedKey);
    }

    // Copy current values first, then prune stale parked keys. Resets/deletes
    // made while this account was active must not reappear when it signs in
    // again. If the process stops during the copy, the next switch repeats this
    // reconciliation before any old parked value is restored.
    for (final String key in _prefs.getKeys().where(
      (String key) => key.startsWith(prefix) && !retainedKeys.contains(key),
    ).toList()) {
      await _prefs.remove(key);
    }
  }

  Future<void> _restorePlayerData(String uid) async {
    final String prefix = _accountDataPrefixFor(uid);
    for (final String parkedKey in _prefs.getKeys().where((String key) =>
        key.startsWith(prefix)).toList()) {
      final String activeKey;
      try {
        activeKey = _decodeAccountPart(parkedKey.substring(prefix.length));
      } on FormatException {
        continue;
      }
      if (!_isPlayerDataKey(activeKey)) continue;
      final String? raw = _prefs.getString(parkedKey);
      if (raw != null) await _prefs.setString(activeKey, raw);
    }
  }

  Future<void> _clearActivePlayerData() async {
    for (final String key in _activePlayerDataKeys()) {
      await _prefs.remove(key);
    }
  }

  List<Map<String, dynamic>> _readList(String key) {
    final String? raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded
          .whereType<Map<Object?, Object?>>()
          .map((Map<Object?, Object?> m) => m.map(
                (Object? k, Object? v) => MapEntry<String, dynamic>(k.toString(), v),
              ))
          .toList();
    } catch (error) {
      debugPrint('LocalStore: corrupt list at $key ($error)');
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> _writeList(String key, List<Map<String, dynamic>> value) =>
      _prefs.setString(key, jsonEncode(value));

  Map<String, dynamic>? _readMap(String key) {
    final String? raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return decoded.map(
        (Object? k, Object? v) => MapEntry<String, dynamic>(k.toString(), v),
      );
    } catch (error) {
      debugPrint('LocalStore: corrupt map at $key ($error)');
      return null;
    }
  }

  Future<void> _writeMap(String key, Map<String, dynamic> value) =>
      _prefs.setString(key, jsonEncode(value));

  // ------------------------------------------------------------------ threads
  List<Map<String, dynamic>> readThreads() => _readList(_threadsKey);

  Future<void> writeThreads(List<Map<String, dynamic>> threads) =>
      _writeList(_threadsKey, threads);

  // ----------------------------------------------------------------- messages
  List<Map<String, dynamic>> readMessages(String threadId) =>
      _readList('$_messagesPrefix$threadId');

  Future<void> writeMessages(
    String threadId,
    List<Map<String, dynamic>> messages,
  ) =>
      _writeList('$_messagesPrefix$threadId', messages);

  /// Every known thread id, discovered from stored messages.
  List<String> knownThreadsWithMessages() {
    final List<String> result = <String>[];
    for (final String key in _prefs.getKeys()) {
      if (key.startsWith(_messagesPrefix)) {
        result.add(key.substring(_messagesPrefix.length));
      }
    }
    return result;
  }

  Future<void> clearAllMessages() async {
    for (final String key in _prefs.getKeys().toList()) {
      if (key.startsWith(_messagesPrefix)) {
        await _prefs.remove(key);
      }
    }
  }

  // ----------------------------------------------------------------- evidence
  List<Map<String, dynamic>> readEvidence() => _readList(_evidenceKey);

  Future<void> writeEvidence(List<Map<String, dynamic>> items) =>
      _writeList(_evidenceKey, items);

  Map<String, dynamic> readInboxLastMedia() =>
      _readMap(_inboxMediaKey) ?? <String, dynamic>{};

  Future<void> writeInboxLastMedia(Map<String, dynamic> byThread) =>
      _writeMap(_inboxMediaKey, byThread);

  // -------------------------------------------------------------------- saves
  Map<String, dynamic>? readSave(String slotId) =>
      _readMap('$_savePrefix$slotId');

  Future<void> writeSave(String slotId, Map<String, dynamic> save) =>
      _writeMap('$_savePrefix$slotId', save);

  Future<void> deleteSave(String slotId) =>
      _prefs.remove('$_savePrefix$slotId');

  List<String> knownSaveSlots() {
    final List<String> result = <String>[];
    for (final String key in _prefs.getKeys()) {
      if (key.startsWith(_savePrefix)) {
        result.add(key.substring(_savePrefix.length));
      }
    }
    return result;
  }

  // ------------------------------------------------------------------ profile
  Map<String, dynamic>? readProfile() => _readMap(_profileKey);

  /// Reads the local profile for [uid], whether it is active or parked. Used
  /// when deleting an account so only that account's avatar file is removed.
  Map<String, dynamic>? readProfileForAccount(String uid) {
    if (activeAccountUid == uid) return readProfile();
    final String parkedKey =
        '${_accountDataPrefixFor(uid)}${_encodeAccountPart(_profileKey)}';
    return _readMap(parkedKey);
  }

  Future<void> writeProfile(Map<String, dynamic> profile) =>
      _writeMap(_profileKey, profile);

  // -------------------------------------------------------------------- flags
  Map<String, dynamic> readFlags() => _readMap(_flagsKey) ?? <String, dynamic>{};

  Future<void> setFlag(String key, Object? value) =>
      setFlags(<String, Object?>{key: value});

  /// Serializes app-wide preference updates so concurrent sound/onboarding
  /// writes cannot replace one another with stale copies of the flags map.
  Future<void> setFlags(Map<String, Object?> values) async {
    if (values.isEmpty) return;
    final Future<void> previous = _flagsTail;
    final Completer<void> completed = Completer<void>();
    _flagsTail = completed.future;
    try {
      await previous.catchError((Object _) {});
      final Map<String, dynamic> next = readFlags()..addAll(values);
      await _writeMap(_flagsKey, next);
    } finally {
      if (!completed.isCompleted) completed.complete();
    }
  }

  bool get isOnboarded => (readFlags()['onboarded'] as bool?) ?? false;

  /// One flag value, for callers that keep their own record under a key.
  ///
  /// `readFlags` returns the whole map, which is the wrong shape for a value that
  /// is itself a map (the verified-purchase ledger).
  Object? readFlag(String key) => readFlags()[key];

  String _accountFlagsKey(String uid) =>
      '$_accountFlagsPrefix${_encodeAccountPart(uid)}';

  Map<String, dynamic> readAccountFlags(String uid) =>
      _readMap(_accountFlagsKey(uid)) ?? <String, dynamic>{};

  Object? readAccountFlag(String uid, String key) =>
      readAccountFlags(uid)[key];

  bool isAccountDeletionPending(String uid) =>
      readAccountFlag(uid, _accountDeletionPendingFlag) == true;

  Future<void> markAccountDeletionPending(String uid) =>
      setAccountFlag(uid, _accountDeletionPendingFlag, true);

  Future<void> setAccountFlag(String uid, String key, Object? value) =>
      setAccountFlags(uid, <String, Object?>{key: value});

  /// Serializes a read/modify/write of one account's flags. This keeps two
  /// simultaneous purchase deliveries from replacing each other's ledger rows.
  Future<T> updateAccountFlags<T>(
    String uid,
    T Function(Map<String, dynamic> flags) update,
  ) async {
    final Future<void> previous =
        _accountFlagTails[uid] ?? Future<void>.value();
    final Completer<void> completed = Completer<void>();
    _accountFlagTails[uid] = completed.future;
    try {
      await previous.catchError((Object _) {});
      final Map<String, dynamic> next = readAccountFlags(uid);
      final T result = update(next);
      await _writeMap(_accountFlagsKey(uid), next);
      return result;
    } finally {
      if (!completed.isCompleted) completed.complete();
      if (identical(_accountFlagTails[uid], completed.future)) {
        _accountFlagTails.remove(uid);
      }
    }
  }

  /// Updates multiple values in one preferences write. The purchase journal and
  /// cached cloud balance use this to move from pending to acknowledged without
  /// a crash window that could either double a grant or forget its balance.
  Future<void> setAccountFlags(String uid, Map<String, Object?> values) =>
      updateAccountFlags<void>(uid, (Map<String, dynamic> flags) {
        flags.addAll(values);
      });

  Future<void> wipe() async {
    for (final String key in _prefs.getKeys().toList()) {
      if (key.startsWith('ntb.')) await _prefs.remove(key);
    }
  }

  /// [wipe] that does nothing when the store was never opened, so account
  /// deletion can call it unconditionally.
  static Future<void> wipeIfReady() async {
    final LocalStore? store = _instance;
    if (store == null) return;
    await store.wipe();
  }

  /// Remaining local flags (used by the settings sheet for diagnostics).
  Map<String, dynamic> debugSnapshot() => <String, dynamic>{
        'threads': readThreads().length,
        'evidence': readEvidence().length,
        'saves': knownSaveSlots(),
        'onboarded': isOnboarded,
      };
}
