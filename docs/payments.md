# Payments: current safe mode and future backend gate

## Release status

There is no trusted purchase-grant or coin-spending backend in this repository.
The checked-in Firestore rules therefore use the fail-closed path: clients cannot
change economy fields or create purchase rows. `StoreSkus.paidEconomyEnabled` is
`false` in this build, Play checkout and restore are disabled, the coin balance
is ignored, and the Multimedia Package and coin-gated story choices are included
for free. A client-held balance or signature check is not payment authority.

**Paid products must remain inactive until a trusted backend is deployed and
verified.** If an older client version is already available to players, disable
its Play products before deploying restrictive rules; that old client could
still open checkout even though its Firestore grant would be refused.

A paid launch can be re-enabled only after implementing a trusted service that
verifies Play purchase tokens, grants orders idempotently, and spends coins
server-side. Firestore rules must continue to deny client writes to
`coins`, `multimediaUnlocked`, `unlockedEntitlements`, and purchase records.
This requires Play API credentials/IAM and an operationally funded hosting path.
The current branch deliberately does not pretend that client-side checks provide
that authority.

## Current client behavior

The release app does not open the Play purchase sheet or query the catalogue.
The store sheet says purchases are disabled and that premium story content is
included. `EconomyNotifier` presents zero coins and an unlocked Multimedia
Package, so coin-gated choices and multimedia content do not become dead ends.
Normal account profile, active-save, evidence, chat, and save-slot sync remain
available under owner-scoped rules.

The previous Play client implementation remains in source for future server
integration and for isolated tests. It is not reachable from the normal build:
`GameStore.buy`, restore, grants, and spending fail closed when the paid-economy
switch is off. Its `PlayVerifier` checks purchase state, package name, and
product id locally; the licensing-key signature check is diagnostic only. None
of these checks is server-authoritative or resistant to a modified client.

## Reserved Play product IDs

These IDs are retained in code/docs for a future trusted billing implementation;
do not activate them for production sales in the current build.

| Product id | Intended effect | Intended Play completion |
| --- | --- | --- |
| `coins_100` | 100 coins | Consume after trusted grant |
| `coins_500` | 500 coins | Consume after trusted grant |
| `coins_1500` | 1,500 coins | Consume after trusted grant |
| `multimedia_pack` | Permanent package entitlement | Acknowledge after trusted grant |

## Firestore authorization

`firestore.rules` now follows these constraints:

* An owner may create a player document only with a zero/absent coin balance, a
  false/absent package entitlement, and an allowlisted set of profile/story
  fields.
* Client updates to `players/{uid}` are limited to `profile`, `activeSave`,
  `evidenceIndex`, and the server-timestamped `updatedAt`. Economy and purchase
  fields cannot be changed by a client.
* Purchase and failed-grant records are read-only to clients. Their deletion is
  allowed only after the parent player document is absent, to support account
  teardown.
* Story subcollections remain owner-scoped; create/update requires the parent
  player document to exist, preventing writes from recreating children during a
  partial deletion.

These are checked-in rules; do not assume they are deployed to the live Firebase
project. Deploy and verify them with the owner before releasing an app that relies
on them. The in-repository client purchase-failure recorder is intentionally
unable to create a server record in this safe mode.

## Re-enabling paid purchases

Before turning `paidEconomyEnabled` on:

1. Implement and deploy an authenticated backend that verifies each Play token
   against Google's Android Publisher API, binds it to the expected package,
   product, and account, and grants the order idempotently.
2. Move coin spending to a trusted transaction. Do not allow clients to submit
   arbitrary balances or entitlements.
3. Keep client rules deny-by-default for economy fields and purchase rows; allow
   only the backend (Admin SDK) to write them.
4. Keep the emulator-backed Firestore allow/deny suite in
   `firestore-rules-tests/` passing in CI. Add backend end-to-end purchase tests
   before enabling sales, including duplicate delivery, pending/cancelled orders,
   account switching, deletion, refunds and network failures.
5. Confirm current Play Console product, tester, merchant, and payout setup with
   the project owner before activating production products.

## Account deletion

`AccountDeletion` remains a client flow: it removes content collections, deletes
the player document, deletes the purchase and failed-grant subcollections after
the parent is gone, then deletes the Firebase Auth user. The rules permit this
ordered teardown and block new child writes once the parent has disappeared. A
future trusted billing backend must coordinate deletion and any server-side
purchase records with this flow.
