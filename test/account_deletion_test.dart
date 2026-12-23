import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/account_deletion.dart';

/// Account deletion.
///
/// Deliberately narrow: this tests the deletion plan and player-facing errors
/// without a Firestore server. The server rules still need to be deployed to the
/// app's Firebase project; these unit tests cannot verify remote enforcement.
void main() {
  group('what gets deleted', () {
    test('player content is cleared while the parent exists', () {
      expect(
        AccountDeletion.contentCollections,
        <String>['saves', 'achievements', 'messages'],
      );
    });

    test('restricted ledgers are removed after the player document', () {
      // Firestore permits these deletes only once players/{uid} is gone.
      expect(
        AccountDeletion.collectionsDeletedAfterPlayerDocument,
        <String>['purchases', 'purchaseFailures'],
      );
      expect(AccountDeletion.ledgerCollection, 'purchases');
      expect(AccountDeletion.purchaseFailuresCollection, 'purchaseFailures');
    });

    test('no collection names are empty or duplicated', () {
      final List<String> all = <String>[
        ...AccountDeletion.contentCollections,
        ...AccountDeletion.collectionsDeletedAfterPlayerDocument,
      ];
      expect(all.where((String c) => c.trim().isEmpty), isEmpty);
      expect(all.toSet().length, all.length);
    });
  });

  test('a UID change is rejected before any remote deletion step', () async {
    final AccountDeletion deletion = AccountDeletion(
      auth: _FakeAuth(_FakeUser('different-account')),
      firestore: _UnusedFirestore(),
    );

    await expectLater(
      deletion.deleteAccount(expectedUid: 'intended-account'),
      throwsA(isA<AccountDeletionException>()),
    );
  });

  group('what a failure says', () {
    FirebaseException firestore(String code) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);

    test('a rules refusal names the deployment possibility without claiming '
        'nothing changed', () {
      final String message =
          AccountDeletion.readableFirestoreError(firestore('permission-denied'));
      expect(message, contains('Firestore rules'));
      expect(message, contains('may be incomplete'));
      expect(message, contains('local data remains'));
      expect(message.toLowerCase(), isNot(contains('nothing was deleted')));
    });

    test('a network failure warns that cloud deletion may be partial', () {
      for (final String code in <String>['unavailable', 'network-request-failed']) {
        final String message =
            AccountDeletion.readableFirestoreError(firestore(code));
        expect(message, contains('may already have been removed'), reason: code);
        expect(message, contains('local copy remains'), reason: code);
      }
    });

    test('an expired Firestore sign-in allows for partial progress', () {
      final String message =
          AccountDeletion.readableFirestoreError(firestore('unauthenticated'));
      expect(message, contains('Sign in again'));
      expect(message, contains('may already have been removed'));
    });

    test('an unexpected code still produces a sentence', () {
      final String message =
          AccountDeletion.readableFirestoreError(firestore('internal'));
      expect(message, contains('internal'));
      expect(message, isNot(contains('null')));
    });

    test('a stale session asks for a sign-in, not for a retry', () {
      final String message = AccountDeletion.readableAuthError(
        FirebaseAuthException(code: 'requires-recent-login'),
      );
      expect(message.toLowerCase(), contains('sign in again'));
    });

    test('an Auth network error does not claim whether login removal succeeded',
        () {
      final String message = AccountDeletion.readableAuthError(
        FirebaseAuthException(code: 'network-request-failed'),
      );
      expect(message, contains('did not confirm'));
      expect(message, contains('Delete my account again'));
    });

    test('an already-deleted login has nothing to report', () {
      // Empty means "treat as done": an error dialog here would tell a player
      // their deletion failed when it had already succeeded.
      expect(
        AccountDeletion.readableAuthError(
          FirebaseAuthException(code: 'user-not-found'),
        ),
        isEmpty,
      );
    });
  });
}

class _FakeAuth implements FirebaseAuth {
  const _FakeAuth(this.currentUser);

  @override
  final User? currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeAuth.${invocation.memberName}');
}

class _FakeUser implements User {
  const _FakeUser(this.uid);

  @override
  final String uid;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeUser.${invocation.memberName}');
}

class _UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected Firestore call: ${invocation.memberName}');
}
