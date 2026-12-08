import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// A deletion that did not happen, with a sentence for the player.
class AccountDeletionException implements Exception {
  const AccountDeletionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Deletes the player's account, and everything the game stored for it.
///
/// This is the app's side of Google Play's account-deletion requirement, and it
/// runs entirely on the device — there is no Cloud Function behind it, because
/// this project is on the free Firebase plan and functions need the paid one.
///
/// ## The order, and why it is this order
///
///   1. **The receipts.** `players/{uid}/purchases` is append-only by rule while
///      the account is alive, so the rows have to go first, before the parent
///      document exists. See `firestore.rules` — a receipt can only be deleted
///      while there is no parent, which is exactly this window.
///   2. **The subcollections.** Saves, achievements and chat are removed the
///      same way Firestore requires: no server here, so each document is
///      deleted explicitly. Firestore does not cascade a document delete.
///   3. **The account document.** `players/{uid}` itself. After this the ledger
///      rule stops allowing creates, so nothing can grow back during step 4.
///   4. **The login.** `deleteUser` needs a recent sign-in. If Google considers
///      the session stale it refuses with `requires-recent-login`, and the
///      screen asks the player to sign in again rather than pretending.
///
/// The phone's copy is wiped by `GameStore.deleteAccount`, and only after this
/// class returns cleanly. Wiping first would leave a player who lost signal with
/// an empty game *and* an account still holding their coins.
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

  /// Subcollections under `players/{uid}` that hold the player's content.
  /// The ledger is handled first and separately — see [deleteAccount].
  static const List<String> contentCollections = <String>[
    'saves',
    'achievements',
    'messages',
  ];

  /// The purchase receipts. Append-only by rule while the account exists, which
  /// is why [deleteAccount] clears it before the account document and again
  /// after.
  static const String ledgerCollection = 'purchases';

  /// True when there is an account to delete. The dossier shows the control on
  /// the same condition, so a signed-out player never sees a dead button.
  bool get isAvailable => _authClient.currentUser != null;

  static const String _notSignedIn = 'You are not signed in, so there is no '
      'account to delete.';

  static const String _staleSession = 'Google needs you to sign in again before '
      'the account can be deleted — it is a check that nobody else is using '
      'this phone. Sign in, then choose Delete my account again.';

  /// Deletes the account. Returns normally only when everything above is done.
  ///
  /// The caller wipes the local mirror afterwards; this class only touches the
  /// server and the login.
  Future<void> deleteAccount() async {
    final User? user = _authClient.currentUser;
    if (user == null) throw const AccountDeletionException(_notSignedIn);
    final String uid = user.uid;

    final DocumentReference<Map<String, dynamic>> player =
        _firestore.collection(_players).doc(uid);

    try {
      // 1. Receipts, while the parent still exists to be checked against.
      await _deleteCollection(player.collection(ledgerCollection));

      // 2. Everything the player wrote or was sent.
      for (final String name in contentCollections) {
        await _deleteCollection(player.collection(name));
      }

      // 3. The account document. Its removal is what closes the ledger rule.
      await player.delete();

      // Anything written between step 1 and step 3 would be a receipt created
      // by a purchase finishing mid-deletion. Clear the ledger once more now
      // that the parent is gone — the rule still allows delete, and no longer
      // allows create, so this cannot loop.
      await _deleteCollection(player.collection(ledgerCollection));
    } on FirebaseException catch (error) {
      // The data is still there; say so and leave the phone alone.
      throw AccountDeletionException(readableFirestoreError(error));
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
      throw AccountDeletionException(message);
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
  @visibleForTesting
  static String readableFirestoreError(FirebaseException error) {
    switch (error.code) {
      case 'permission-denied':
        return 'The server refused the deletion. Firestore rules may not be '
            'deployed for this build; nothing was deleted.';
      case 'unavailable':
      case 'network-request-failed':
        return 'Could not reach the server. Nothing was deleted; check your '
            'connection and try again.';
      case 'unauthenticated':
        return _notSignedIn;
      default:
        return 'The account was not deleted (${error.code}). Try again.';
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
        return 'The login could not be removed because the server was '
            'unreachable. Your data is gone; sign out and back in, then try '
            'again to finish removing the login.';
      case 'user-not-found':
        // Already deleted by an earlier attempt: that is the goal.
        return '';
      default:
        return 'Your data was deleted, but the sign-in itself could not be '
            'removed (${error.code}). Sign out and back in, then try again.';
    }
  }
}
