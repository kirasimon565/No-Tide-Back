# Privacy policy — No Tide Back

**Last updated:** <!-- fill in the date you publish this -->

**This policy covers the Android app only.** The studio website at
eyeswatching-games.pp.ua is a separate thing with no sign-in, no tracking
cookies, and no data collection beyond its server's ordinary request logs.

> **The publishable files are `site/privacy-policy.php` and
> `site/delete-account.php`.** This markdown file is the source text; the two
> PHP pages are what go on the domain. Change both, or change the PHP and treat
> this as historical — do not let them drift apart.

EyesWatching Games ("we") publishes the Android game **No Tide Back**
(`com.eyeswatchinggames.no_tide_back`). This page says what the game collects,
why, where it goes, and how to get rid of it.

Site: <https://eyeswatching-games.pp.ua> — Contact:
<!-- your support email --> — this is also the address to use for any request in
this document.

---

## The short version

* You can play the first act without signing in.
* Signing in with Google creates a game account so progress syncs across devices
  and can be recovered.
* We do not sell data, show third-party ads, or run analytics beyond crash
  reporting.
* Deleting your account from inside the game deletes your data. You do not have
  to email us.

## What is collected

| Data | Collected when | Why |
| --- | --- | --- |
| Google account identifier, display name, email address | You choose **Sign in with Google** | Creating your game account, syncing saves, restoring purchases |
| Game progress — chapter position, choices made, collected evidence, achievements | While you play | Saving and syncing your game |
| In-game coin balance and purchase records (product id, order id, purchase token, timestamp) | When you buy an in-app product | Granting what you bought, and restoring it |
| Failed-grant reports (product id, order id, reason, timestamp) | If a Play payment succeeds but the game cannot grant the product | Resolving purchase problems |
| Display name you type | If you set one | Showing your name in the game's own interface |
| **Profile photo** — the single image you pick from your gallery or take with your camera | Only when you choose an avatar | Showing your avatar in the game's own interface |
| **Camera** — the photo you take, and only if you tap "take a photo" | Only when you choose to take the avatar with the camera | Choosing your avatar. The camera is never opened for any other reason |
| Chat messages you send inside the game | While you play | Part of your save; this is a single-player story, not a social feature |
| Crash reports — device model, Android version, app version, stack trace, the scene you were in | If the game crashes or hits an error | Fixing faults |

The game reads Google Play's purchase receipt to confirm a purchase. That receipt
is signed by Google and is checked on your device — see *Payments* below.

## What is not collected

* No advertising identifier, and no advertising SDK.
* No location data.
* No contacts, calendar, SMS or call logs.
* No analytics or attribution SDKs.
* No reading of your photo library beyond the single image you pick for your
  avatar, which is copied into the app's own storage.
* No microphone recording, and no access to your files or documents.

## Where it is stored

Game data and account data are stored in Google Cloud Firestore, in the project
that serves this app. Crash reports go to Firebase Crashlytics. Purchases are
processed by Google Play; we never see or store your card details.

Both are Google services and are covered by Google's own privacy terms. Data is
encrypted in transit.

## Who can see it

Us, as the developer, for the purposes above. Google, as the infrastructure
provider. Nobody else — we do not sell, rent, or share data with third parties,
and there is no advertising partner to share it with.

## How long it is kept

Until you delete your account. Crash reports are retained by Crashlytics for a
limited period and then discarded.

## Deleting your account and your data

In the game: open **your dossier** (the profile page), scroll to the foot of the
page, choose **Delete my account**, tick the confirmation and type `delete`.

This deletes your account document, your saves, your achievements, your chat
history, your coin and purchase records (including failed-grant reports), and
the local copy on your phone. It also revokes the game's hold on your Google
sign-in. It is immediate and it cannot be undone.

If you cannot use the in-game route — for example you have uninstalled the game —
email the address at the top of this page from the Google account you used, and
we will delete the account for you.

## Children

The game is a horror-themed interactive story and is not directed at children
under 13. We do not knowingly collect data from children under 13. If you believe
a child has created an account, write to us and we will delete it.

## Your choices

* **Play without an account** for the opening act; nothing is stored remotely.
* **Delete your account** at any time, from inside the game.
* **Ask us what we hold** by emailing the address above.

## Payments

In-app purchases are handled entirely by Google Play. We receive confirmation
that a purchase happened and which product it was; we do not receive your name,
your card, or your billing address from Google. Refunds are handled by Google
Play under their policy.

## Changes

If this policy changes materially, the date at the top changes and the new
version is published at this address. Continuing to play after a change means
you accept the updated policy.

## Contact

<!-- your support email -->
EyesWatching Games — <https://eyeswatching-games.pp.ua>
