# Privacy policy — No Tide Back

**Last updated:** 23 December 2026

**This policy covers the Android app only.** The studio website at
eyeswatching-games.pp.ua is a separate thing with no sign-in, no tracking
cookies, and no data collection beyond its server's ordinary request logs.
If you use the contact form, we only store the information you voluntarily
send us so we can reply.

> **The published PHP pages are not included in this checkout.** This markdown
> is the policy source available here; update the studio-site policy separately
> and compare it with this text before submission so the public copy does not
> drift from the app's current practices.

EyesWatching Games ("we") publishes the Android game **No Tide Back**
(`com.eyeswatchinggames.no_tide_back`). This page says what the game collects,
why, where it goes, and how to get rid of it.

Contact: support@eyeswatching-games.pp.ua — this is also the address to use for
any request in this document.

---

## The short version

* You can play the opening act without signing in.
* Signing in with Google creates a game account so progress syncs across
  devices and can be recovered.
* We do not sell data, and we run no analytics on your gameplay beyond crash
  reporting. The only ads are optional rewarded ads in the store (watch one,
  earn 10 coins); in the EEA and UK, Google asks for your ad-privacy choices
  before any ad loads.
* Deleting your account from inside the game deletes your data. You do not
  have to email us.

## What is collected

| Data | Collected when | Why |
| --- | --- | --- |
| Google account identifier, display name, email address | You choose **Sign in with Google** | Creating your game account, syncing saves, restoring purchases |
| Game progress — chapter position, choices made, collected evidence, achievements | While you play | Saving and syncing your game |
| Coin balance and purchase records (product id, order id, purchase token, timestamp) | When you buy an in-app product or restore one | Verifying the purchase with Google Play on our server, granting what you bought, and stopping double-grants on restore |
| Rewarded-ad records (how many ads you watched today, and the date) | When you claim coins for watching an ad | Enforcing the limit of three rewarded ads per day, on our server |
| Advertising ID and ad data — device model, OS version, IP address, and whether ads were shown, tapped, or rewarded | When a rewarded ad is requested; in the EEA/UK, only once Google's consent form has been answered (consent or decline both count — declining means limited, non-personalised ads) | Google AdMob delivering and measuring the ad, and reporting a completed reward so we can grant your coins |
| Ad consent choices | When Google's consent form is shown, or when you change them in Settings | Remembering your ad-privacy choices. Stored on your device by Google's UMP SDK and shared with Google's advertising partners |
| Display name you type | If you set one | Showing your name in the game's own interface |
| **Profile photo** — the single image you pick from your gallery or take with your camera | Only when you choose an avatar | Showing your avatar in the game's own interface |
| **Camera** — the photo you take, and only if you tap "take a photo" | Only when you choose to take the avatar with the camera | Choosing your avatar. The camera is never opened for any other reason |
| Chat messages you send inside the game | While you play | Part of your save; this is a single-player story, not a social feature |
| Crash reports — device model, Android version, app version, stack trace, the scene you were in | If the game crashes or hits an error | Fixing faults |

When you buy, Google Play gives the game a signed purchase token. That token is
sent to our verification server, which checks it directly with Google Play
before anything is granted — a receipt on the device alone never grants coins
or unlocks. See *Payments* below.

## What is not collected

* No location data.
* No contacts, calendar, SMS or call logs.
* No analytics or attribution about your gameplay. AdMob measures the ads
  themselves (see above); we run no analytics SDK on the game.
* No reading of your photo library beyond the single image you pick for your
  avatar. That image is copied into the app's own storage; the rest of your
  gallery is never opened or listed.
* No microphone recording and no access to your files or documents.

## Where it is stored

Game data and account data are stored in Google Cloud Firestore, in the project
that serves this app. Crash reports go to Firebase Crashlytics. Purchase
verification runs on our own server (api.eyeswatching-games.pp.ua, hosted on
Cloudflare), which confirms purchases directly with Google Play. Your ad
consent choices are stored on your device by Google's UMP SDK. Purchases are
processed by Google Play; we never see or store your card details.

These are Google services (and, for the verification server, Cloudflare) and
are covered by their own privacy terms. Data is encrypted in transit.

## Who can see it

Us, as the developer, for the purposes above. Google, as our infrastructure
provider (Firestore, Play, Crashlytics) and — for ad data only — as our
advertising partner through AdMob. Cloudflare hosts the verification server.
Nobody else: we do not sell or rent data, and we share it only with those
providers for the purposes above.

## How long it is kept

Until you delete your account. Crash reports are retained by Crashlytics for a
limited period and then discarded. Your ad consent choices stay on your device
until you change them, clear the app's data, or they expire under Google's
consent rules.

## Deleting your account and your data

**In the game:** open **your dossier** (the profile page), scroll to the foot of
the page, choose **Delete my account**, tick the confirmation and type
`delete`.

This deletes your account document, your saves, your achievements, your chat
history, your coin and purchase records (including rewarded-ad records), your
profile photo, and the local copy on your phone. It also revokes the game's
hold on your Google sign-in. It is immediate and it cannot be undone. If the
network drops part-way through, deletion may need a retry; your local copy is
kept until deletion completes.

If you cannot use the in-game route — for example you have uninstalled the
game — follow the steps on `delete-account.php`, or email the address at the
top of this page from the Google account you used, and we will delete the
account for you.

## Children

The game is a horror-themed interactive story and is not directed at children
under 13. We do not knowingly collect data from children under 13. If you
believe a child has created an account, write to us and we will delete it.

## Your choices

* **Play without an account** for the opening act; nothing is stored remotely.
* **Ad privacy:** in the EEA and UK, Google's consent form appears the first
  time you open the store, and you can change your mind anytime in
  **Settings → Manage Ad Consent** (that row only appears where Google
  requires it). If you decline, rewarded ads still load, but without
  personalisation (limited ads); ads only stay off while no choice has been
  made yet. Everything else in the game works as before. Rewarded ads are
  always optional — they
  only exist in the store, and only if you choose to watch one.
* **Delete your account** at any time, from inside the game.
* **Ask us what we hold** by emailing the address above.

## Payments

In-app purchases are handled entirely by Google Play. When you buy, Play gives
the game a signed purchase token. The game sends that token to our verification
server, which checks it directly with Google Play and only then grants your
coins or package — nothing is granted from a receipt held on the device alone.
We store the product id, order id and timestamp in your account record, and
keep the token on your device so an interrupted verification can be retried —
so a restore can never grant the same purchase twice. We do not receive your
name, your card, or your billing address from Google. Refunds are handled by
Google Play under their policy.

Rewarded ads are free: watching one earns 10 coins, up to three per day, and
the count is checked and recorded on our server.

## Changes

If this policy changes materially, the date at the top changes and the new
version is published at this address. Continuing to play after a change means
you accept the updated policy.

## Contact

EyesWatching Games — support@eyeswatching-games.pp.ua
