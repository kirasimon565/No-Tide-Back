# How payments work, and why there is no server

This file exists so the decisions do not have to be re-derived in six months, and
so the trade-offs are written down before a player discovers them.

## The short version

```
Play's purchase sheet → receipt (signed by Google) → verify signature on device
                     → grant in Firestore → finish the transaction
```

No Cloud Function. No service account. No Firebase Blaze plan. No billing card.
The app talks to Play, and Play's signature is checked inside the app.

## Why not verify on a server

The standard advice is to check a purchase token against Play's **Developer
API**. It is better than what this app does, in one specific way: it reads the
*live* state of the purchase, so a refund or a chargeback is visible, and a
revoked purchase stops being valid.

It also needs:

* a Google Cloud service account, with its JSON key held privately,
* a Cloud Function to hold that key, since it must never ship in an APK,
* the Firebase **Blaze** plan, because functions cannot be deployed on Spark,
* a billing account on Google Cloud.

That last item is the wall. Google Cloud billing accepts **no** bank accounts
outside eight countries (US, UK, Austria, France, Germany, Italy, Netherlands,
Spain), has no EGP billing, and refuses prepaid cards and virtual cards outright
— and a rejected card can freeze the billing account. From Egypt that means a
real Visa or Mastercard that will take recurring USD charges. For a game that has
not sold a copy yet, that is not a reasonable thing to build on.

Note that Play Console's own merchant side is *not* affected by this. Egypt is a
supported merchant country and payouts arrive by USD wire. The gap is only in
Google **Cloud** billing.

## What the app checks instead

`lib/services/play_signature.dart` verifies the RSA/SHA-1 signature Play attaches
to every purchase, against the app's licensing key from Play Console. It is
implemented directly (no crypto package): a small DER reader, a SHA-1, and
`BigInt.modPow`.

`lib/services/play_verifier.dart` then requires that:

1. Play's purchase state is `0` — purchased, not pending or cancelled;
2. the product id is one this app sells, and matches the one in the receipt;
3. the package name in the receipt is this app;
4. the signature verifies against the licensing key.

Any failure refuses the purchase, and the transaction is left unfinished so Play
re-delivers it rather than charging twice.

If the licensing key is absent, release builds refuse **everything** and the
store sheet closes itself with an explanation. Money is never taken for a pack
the app must then refuse to grant.

## What this does not defend against

**A modified APK.** The check lives in the app, so a build that removes it grants
whatever it is told. There is no way around this without a server.

**Refunds.** A refunded purchase keeps its original signature. The app will not
know. The player keeps the coins unless the account is deleted.

This was accepted knowingly. What is being sold is optional story content in a
single-player game — coins unlock extra choices, and the Multimedia Package makes
those choices free. There is no competitive economy, no trading, no leaderboard,
and no way to convert coins into anything. A cracked copy costs one sale to a
person who was not going to pay. The alternative was no payments at all.

Flutter/Dart does raise the effort over a Unity or IL2CPP game — patching
AOT-compiled ARM64 is real work — but the tooling that defeats mobile purchases
mostly hooks the billing response rather than the game's own code, so language
choice should not be mistaken for a defence.

## Account deletion has the same story

Google Play requires an in-app way to delete an account, and the deletion has to
actually happen. With no server, it runs against Firestore directly from the
device (`lib/services/account_deletion.dart`), in this order:

1. the purchase receipts — the rule allows a client to delete these only while
   the account document does not exist, so they have to go before it;
2. saves, achievements and chat;
3. `players/{uid}` itself, which closes the door the receipts came through;
4. the phone's copy — only after the server has agreed, so a dropped connection
   never leaves a player with an empty game and an account still holding coins;
5. the Google sign-in, which Google only allows with a recent login. If it needs
   one, the screen asks for it instead of pretending.

A server could do all of this in one call. Without one, it takes a handful of
batched deletes and a sign-in check. The player-visible result is the same.

## If you later want the server

Nothing here has to be rewritten to switch. The purchase object already carries
the token, the raw JSON and the signature. Adding server verification means:

1. a card that Blaze accepts, and a billing account;
2. a Cloud Function that calls `purchases.products.get`;
3. `PlayVerifier` preferring the server's answer and falling back to the local
   signature.

Keep the local check either way: it costs nothing, and it catches a forged
receipt before it reaches the network.
