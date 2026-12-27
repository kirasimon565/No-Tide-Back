import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// An account deletion that did not finish, with a sentence for the player.
class AccountDeletionException implements Exception {
  const AccountDeletionException(this.message, {this.key, this.args});

  final String message;

  /// Localization key for the sentence, resolved by the screen that
  /// shows it; [message] remains the English fallback.
  final String? key;
  final Map<String, String>? args;

  @override
  String toString() => message;
}

/// Deletes the player's account, and everything the game stored for it.
///
/// This is the app's client-side account-deletion flow. No trusted deletion
/// backend is configured in this repository. That deployment fact is separate
/// from the Firestore economy security gate; do not rely on owner-wide writes as
/// a security design. See `docs/payments.md`.
///
/// ## The order, and why it is this order
///
///   1. **The content.** Saves, achievements and chat are deleted while the
///      parent document exists. Firestore does not cascade a document delete,
///      so each child document must be removed explicitly.
///   2. **The account document.** `players/{uid}` itself. Removing it closes
///      parent-gated story writes and is required before ledger rows can be
///      deleted under `firestore.rules`.
///   3. **The ledgers.** Purchases and failed-purchase reports are deleted only
///      after the parent is gone; that is the only state in which the rules
///      permit their deletion.
///   4. **The login.** `deleteUser` needs a recent sign-in. If Google considers
///      the session stale it refuses with `requires-recent-login`, and the
///      screen asks the player to sign in again rather than pretending.
///
/// The phone's copy is wiped by `GameStore.deleteAccount`, and only after this
/// class returns cleanly. The caller records a UID-scoped pending-deletion marker
/// before invoking this service; a failure keeps local data and the marker so a
/// later retry can repeat already-completed delete steps without reopening writes.
/// Wiping first would leave a player who lost signal with an empty game while
/// their cloud account and story data were still present.
///
/// ## What this cannot do
///
/// A client cannot delete its own Firebase Auth user without a fresh credential,
/// and it cannot reach anything the rules withhold. So the player's data is
/// removed, but a *server-admin* view of the (now empty) uid is not. For this
/// app that is the honest description: there are no other copies of the data.
class AccountDeletion {
  AccountDeletion({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _authOverride = auth,
        _firestoreOverride = firestore;

  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _firestoreOverride;
  FirebaseAuth? _auth;
  FirebaseFirestore? _db;

  FirebaseAuth get _authClient => _authOverride ?? (_auth ??= FirebaseAuth.instance);
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? (_db ??= FirebaseFirestore.instance);

  static const String _players = 'players';

  /// Player content collections that can be removed while the parent exists.
  static const List<String> contentCollections = <String>[
    'saves',
    'achievements',
    'messages',
  ];

  /// Purchase receipts are server-owned; client deletion is allowed only
  /// after the parent player document is gone.
  static const String ledgerCollection = 'purchases';

  /// Failed-grant reports follow the same delete-after-parent rule as the ledger.
  static const String purchaseFailuresCollection = 'purchaseFailures';

  /// Collections whose rules allow deletion only after `players/{uid}` is gone.
  static const List<String> collectionsDeletedAfterPlayerDocument = <String>[
    ledgerCollection,
    purchaseFailuresCollection,
  ];

  /// True when there is an account to delete. The dossier shows the control on
  /// the same condition, so a signed-out player never sees a dead button.
  bool get isAvailable => _authClient.currentUser != null;

  static const String _notSignedIn = 'You are not signed in, so there is no '
      'account to delete.';

  static const String _staleSession = 'Your game data was deleted, but Google '
      'needs a fresh sign-in before it will remove this login. Sign in again, '
      'then choose Delete my account again.';

  /// Deletes the account. Returns normally only when everything above is done.
  ///
  /// The caller wipes the local mirror afterwards; this class only touches the
  /// server and the login.
  Future<void> deleteAccount({required String expectedUid}) async {
    final User? user = _authClient.currentUser;
    if (user == null)
      throw const AccountDeletionException(
        _notSignedIn,
        key: 'delete.not_signed_in',
      );
    if (user.uid != expectedUid) {
      throw const AccountDeletionException(
        'The signed-in account changed before deletion began. No remote '
        'deletion was sent; choose the intended account and try again.',
        key: 'delete.session_changed',
      );
    }
    final String uid = user.uid;

    final DocumentReference<Map<String, dynamic>> player =
        _firestore.collection(_players).doc(uid);

    try {
      // 1. Delete content while the player document still exists.
      for (final String name in contentCollections) {
        await _deleteCollection(player.collection(name));
      }

      // 2. The rules refuse ledger deletes until this document is gone. Its
      // removal also closes the create gates for purchases and failure reports.
      await player.delete();

      // 3. Firestore does not cascade. These two child collections explicitly
      // allow delete only after the parent has been removed.
      for (final String name in collectionsDeletedAfterPlayerDocument) {
        await _deleteCollection(player.collection(name));
      }
    } on FirebaseException catch (error) {
      // Firestore work spans several requests, so a later failure can leave
      // cloud data partly removed. The local copy is deliberately kept until
      // all remote steps finish, and the message must not promise otherwise.
      final ({String key, Map<String, String>? args}) localized =
          firestoreErrorKey(error);
      throw AccountDeletionException(
        readableFirestoreError(error),
        key: localized.key,
        args: localized.args,
      );
    }

    // 4. The login. Last, because it is the one step that can demand a fresh
    // sign-in, and doing it earlier would strand the data behind a session that
    // no longer exists.
    try {
      await user.delete();
    } on FirebaseAuthException catch (error) {
      // `readableAuthError` decides the wording for every case, including
      // `requires-recent-login`: one place to look, one place to test.
      final String message = readableAuthError(error);
      if (message.isEmpty) return; // already deleted: that was the goal
      final ({String? key, Map<String, String>? args}) localized =
          authErrorKey(error);
      throw AccountDeletionException(
        message,
        key: localized.key,
        args: localized.args,
      );
    }
  }

  /// Deletes every document in [collection], in pages.
  ///
  /// Firestore has no recursive delete on the client, so this is the loop every
  /// client-side deletion ends up writing. Paged rather than one `get()`: a
  /// long chat history can exceed the query limit.
  Future<void> _deleteCollection(CollectionReference<Object?> collection) async {
    const int pageSize = 200;
    while (true) {
      final QuerySnapshot<Object?> page =
          await collection.limit(pageSize).get();
      if (page.docs.isEmpty) return;

      final WriteBatch batch = _firestore.batch();
      for (final QueryDocumentSnapshot<Object?> doc in page.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();

      // A short page means that was the last of it.
      if (page.docs.length < pageSize) return;
    }
  }

  /// Firestore's codes, in words the player can act on.
  ///
  /// Visible for testing because these sentences are the whole of what a player
  /// sees when a deletion fails, and "permission-denied" helps nobody.
  /// The localization key (and args) for [readableFirestoreError]'s
  /// sentence, branch for branch.
  static ({String key, Map<String, String>? args}) firestoreErrorKey(
    FirebaseException error,
  ) {
    switch (error.code) {
      case 'permission-denied':
        return (key: 'delete.server_refused', args: null);
      case 'unavailable':
      case 'network-request-failed':
        return (key: 'delete.connection_failed', args: null);
      case 'unauthenticated':
        return (key: 'delete.signin_expired', args: null);
      default:
        return (
          key: 'delete.server_error',
          args: <String, String>{'code': error.code},
        );
    }
  }

  /// The localization key (and args) for [readableAuthError]'s sentence.
  /// A null key means the empty message: already deleted, nothing to say.
  static ({String? key, Map<String, String>? args}) authErrorKey(
    FirebaseAuthException error,
  ) {
    switch (error.code) {
      case 'requires-recent-login':
        return (key: 'delete.stale_login', args: null);
      case 'network-request-failed':
        return (key: 'delete.login_unconfirmed', args: null);
      case 'user-not-found':
        return (key: null, args: null);
      default:
        return (
          key: 'delete.login_removal_failed',
          args: <String, String>{'code': error.code},
        );
    }
  }

  @visibleForTesting
  static String readableFirestoreError(FirebaseException error) {
    switch (error.code) {
      case 'permission-denied':
        return 'The server refused a deletion step. Firestore rules for this '
            'Firebase project may need to be deployed or updated. Cloud '
            'deletion may be incomplete; your local data remains on this phone.';
      case 'unavailable':
      case 'network-request-failed':
        return 'The server connection failed during deletion. Some cloud data '
            'may already have been removed; your local copy remains on this '
            'phone. Check your connection and try again.';
      case 'unauthenticated':
        return 'Your sign-in expired during deletion. Some cloud data may '
            'already have been removed; your local copy remains. Sign in again '
            'and retry.';
      default:
        return 'The server could not complete deletion (${error.code}). Some '
            'cloud data may already have been removed; your local copy remains. '
            'Try again or contact support.';
    }
  }

  @visibleForTesting
  static String readableAuthError(FirebaseAuthException error) {
    switch (error.code) {
      case 'requires-recent-login':
        // The data is gone but the login is not. Signing out here would leave
        // the player with a stranded session and no way to finish, so they stay
        // signed in and are told exactly what to do.
        return _staleSession;
      case 'network-request-failed':
        return 'Your cloud game data was deleted, but Google did not confirm '
            'whether the login was removed. Reconnect and choose Delete my '
            'account again to retry the remaining step.';
      case 'user-not-found':
        // Already deleted by an earlier attempt: that is the goal.
        return '';
      default:
        return 'Your data was deleted, but the sign-in itself could not be '
            'removed (${error.code}). Sign out and back in, then try again.';
    }
  }
}
