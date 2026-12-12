import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/account_deletion.dart';

/// Account deletion.
///
/// Deliberately narrow: this tests the decisions that can be made without a
/// Firestore server — which collections are cleared, and what a failure says to
/// the player. The deletion *order* (receipts, content, account document, then
/// login) is enforced by `firestore.rules` itself, which is where it belongs: a
/// rule cannot be bypassed by a build, and a test cannot prove a rule works.
void main() {
  group('what gets deleted', () {
    test('every collection the game writes to is cleared', () {
      // If a new subcollection is added under players/{uid} and this list is not
      // updated, the Data safety answer becomes a lie. Keep them together.
      expect(
        AccountDeletion.contentCollections,
        containsAll(<String>['saves', 'achievements', 'messages']),
      );
    });

    test('the ledger is handled separately from content', () {
      // It has its own rule (append-only while the account lives), so clearing
      // it inline with the rest would silently fail.
      expect(
        AccountDeletion.contentCollections,
        isNot(contains(AccountDeletion.ledgerCollection)),
      );
      expect(AccountDeletion.ledgerCollection, 'purchases');
    });

    test('no collection names are empty or duplicated', () {
      final List<String> all = <String>[
        ...AccountDeletion.contentCollections,
        AccountDeletion.ledgerCollection,
      ];
      expect(all.where((String c) => c.trim().isEmpty), isEmpty);
      expect(all.toSet().length, all.length);
    });
  });

  group('what a failure says', () {
    FirebaseException firestore(String code) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);

    test('a rules refusal names the likely cause', () {
      final String message =
          AccountDeletion.readableFirestoreError(firestore('permission-denied'));
      expect(message, contains('refused'));
      expect(message, contains('nothing was deleted'));
    });

    test('a network failure promises the data is intact', () {
      for (final String code in <String>['unavailable', 'network-request-failed']) {
        final String message =
            AccountDeletion.readableFirestoreError(firestore(code));
        expect(message, contains('Nothing was deleted'), reason: code);
      }
    });

    test('being signed out reads as signed out, not as an error code', () {
      final String message =
          AccountDeletion.readableFirestoreError(firestore('unauthenticated'));
      expect(message, contains('not signed in'));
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
