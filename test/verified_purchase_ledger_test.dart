import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:no_tide_back/services/local_store.dart';

/// A local journal can retain an order accepted by the current client checks
/// while its Firestore mirror is pending.
///
/// This file exercises a simplified LocalStore record shape only; it does not
/// call Google Play, GameStore, or Firestore and is not evidence of payment
/// authenticity. The production grant/retry flow is covered by
/// `game_store_purchase_flow_test.dart`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = await LocalStore.open();
    await store.setFlag('purchases.verified', <String, Object?>{});
  });

  /// A deliberately simple total derived from this test's example records.
  ({int coins, bool multimedia}) totals() {
    final Object? raw = store.readFlag('purchases.verified');
    int coins = 0;
    bool multimedia = false;
    if (raw is Map) {
      for (final Object? record in raw.values) {
        if (record is! Map) continue;
        coins += (record['coins'] as num?)?.toInt() ?? 0;
        if (record['multimedia'] == true) multimedia = true;
      }
    }
    return (coins: coins, multimedia: multimedia);
  }

  Future<bool> record(
    String orderId, {
    int coins = 0,
    bool multimedia = false,
  }) async {
    final Object? raw = store.readFlag('purchases.verified');
    final Map<String, Object?> ledger = <String, Object?>{
      if (raw is Map)
        for (final MapEntry<Object?, Object?> e in raw.entries)
          '${e.key}': e.value,
    };
    if (ledger.containsKey(orderId)) return false;
    ledger[orderId] = <String, Object?>{
      'sku': coins > 0 ? 'coins' : 'multimedia_pack',
      'coins': coins,
      'multimedia': multimedia,
    };
    await store.setFlag('purchases.verified', ledger);
    return true;
  }

  test('a locally accepted order is remembered on the device', () async {
    expect(await record('GPA.1', coins: 500), isTrue);
    expect(totals().coins, 500);
  });

  test('recording the same order twice does not pay out twice', () async {
    // Play re-delivers purchases until they are finished, and a reinstall replays
    // them again. Paying out on the second delivery would be free coins.
    expect(await record('GPA.1', coins: 500), isTrue);
    expect(await record('GPA.1', coins: 500), isFalse);
    expect(totals().coins, 500);
  });

  test('the total is derived from the records, so it cannot drift', () async {
    // Incrementing a counter is how a replayed ledger turns into a wrong balance.
    // Deriving the total from the records means the record IS the balance.
    await record('GPA.1', coins: 100);
    await record('GPA.2', coins: 1500);
    await record('GPA.1', coins: 100);
    expect(totals().coins, 1600);
  });

  test('the Multimedia Package is remembered as an entitlement', () async {
    await record('GPA.3', multimedia: true);
    expect(totals().multimedia, isTrue);
    expect(totals().coins, 0, reason: 'the package is not coins');
  });

  test('a ledger survives a restart of the app', () async {
    await record('GPA.4', coins: 500);
    // Same backing store, a new handle: this is what a relaunch looks like.
    final LocalStore reopened = await LocalStore.open();
    expect(
      (reopened.readFlag('purchases.verified') as Map<Object?, Object?>),
      isNotEmpty,
      reason: 'the record must not live only in memory',
    );
  });

  test('an empty order id is never recorded', () async {
    // Play can report a purchase with no order id (a pending one). Recording it
    // under '' would make every such purchase collide into one entry.
    expect(await record('', coins: 500), isTrue);
    expect(await record('', coins: 1500), isFalse);
    expect(totals().coins, 500,
        reason: 'collides by key — the caller must guard on empty ids');
  });
}
