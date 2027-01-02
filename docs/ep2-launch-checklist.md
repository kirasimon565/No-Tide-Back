# Episode 2 early-drop launch checklist

**Decision (2 January 2027):** Episode 2 ships as a surprise early drop,
brought forward from the announced January 14, 2027 date. Episode 2's
scripts are already inside the build with no date lock, so publishing the
cutover build (3.0.0) launches Episode 2 immediately for every player who
finished Episode 1 (waiting → arrival hand-off). An early surprise is a
bonus, never a broken promise.

**Candidate build:** `no-tide-back-aab-3.0.0-1702` (from commit `16ffe13`).
Documentation/site-only changes after that commit do not alter the app
binary, so 1702 stays the production candidate unless a code fix appears
during testing.

## Gate A — device: Internal testing (must pass before submitting)

Upload the 1702 AAB to **Internal testing**, opt the test phone in, update,
then run through:

- [ ] Cold launch: no crash (verifies the launch-crash fix end to end).
- [ ] Phone home: Store tile in the top row (Blue · Profile · Settings ·
      Store); Dead Reckoning wraps to row two under Blue; swipe-up drawer
      shows the aligned 4-column grid.
- [ ] Gesture pill inside Store/Notes/Messages/etc. lands on the phone
      home screen — **not** the splash/title screen.
- [ ] Island Group chat: bubbles stay put as messages/typing arrive; the
      reaction pill overlaps its bubble's corner. Repeat after switching
      the app language to Deutsch/Français (long labels must not drift).
- [ ] Store app: balance and EGP prices load; **Watch Ad** grants +10
      coins, counter increments, daily cap (3) trips with the limit
      message; **Restore purchases** runs without double-granting.
- [ ] Purchases with the license-tester `always approves` card, confirming
      in Firestore (`players/{uid}` + `players/{uid}/purchases/{orderId}`,
      **no `simulated` flag**):
  - [ ] `coins_100`, `coins_500`, `coins_1500` — balance rises by exactly
        100 / 500 / 1500; receipt row created for each.
  - [ ] Buy `coins_100` a second time (pack must be re-purchasable after
        consumption — Worker confirms, client consumes).
  - [ ] `multimedia_pack` — entitlement lands; buying again takes the
        already-owned path without a second charge/grant.
  - [ ] Fresh install (uninstall → reinstall from Internal testing →
        sign in): **Restore** recovers the Multimedia Package and owned
        state with no double coin grant.
- [ ] Episode 2 arrival: on an account that finished Episode 1 (waiting
      screen), update to 1702 → "Episode 2 is here" arrival → Episode 2
      part 1 plays.
- [ ] UMP (only if an EEA exit/IP is available; an Egyptian IP will not
      trigger the form, and Settings showing no consent row there is
      correct): form appears before the first rewarded ad; declining
      still lets limited ads load; Settings → Manage Ad Consent reopens
      the form.

## Gate B — website (before submitting; ~10 minutes)

Upload both files from `docs/site/` into the same `public_html` root that
already serves `app-ads.txt` (File Manager upload, same as app-ads.txt):

- [ ] `privacy-policy.php` → replaces the live page. This corrects the
      EEA decline wording (decline = limited ads still load) and the
      Advertising ID row to match `docs/privacy-policy.md`.
- [ ] `delete-account.php` → replaces the live page (content matches
      `docs/delete-account.md`).
- [ ] Verify both URLs in a signed-out/private tab: HTTPS, no sign-in,
      correct text, cross-links work.

## Gate C — consoles (before submitting)

- [ ] **AdMob:** European consent message status = **Published**;
      app-ads.txt = Authorised; app **Verify app** done; Play listing
      linked; status should leave "Needs attention" → "Getting ready" →
      "Ready" after review.
- [ ] **Play Console → Production:** upload the same 1702 AAB.
- [ ] In the same release submission complete: Ads declaration = Yes;
      Advertising ID purpose = **Advertising or marketing**; Data Safety
      per `docs/play-console-guide.md` §5–§6 (submit **with** this
      release — do not submit a standalone Data Safety change);
      account-deletion URL =
      `https://eyeswatching-games.pp.ua/delete-account.php`;
      privacy policy URL =
      `https://eyeswatching-games.pp.ua/privacy-policy.php`.
- [ ] Leave **release blocking errors OFF** until 3.0.0 is live in
      production (the old live artifact lacks `AD_ID`); turn it back ON
      immediately after.
- [ ] Confirm the live Firebase rules are still **stage 1** (client
      updates may not change `adsWatchedToday`/`lastAdDate`) — text in
      `docs/payments.md`.

## Submit → rollout → rules (in this order)

1. Submit the production release. Review typically takes 1–7 days for an
   update; watch email and the release page.
2. Roll out **staged** (e.g. 50% → 100% within 24–48 h). Watch Android
   vitals / pre-launch report / Crashlytics for a crash spike; halt the
   rollout in Play Console if one appears.
3. **Only once rollout is at 100% and the first hours look healthy,**
   publish the stage-2 `firestore.rules` (Firebase console paste or
   `firebase deploy --only firestore:rules`). Publishing earlier would
   reject purchase grants from any still-live Episode 1 build. After
   publishing, confirm one purchase grant still lands (the Worker
   bypasses rules; a receipt row should appear).
4. Announce the surprise drop once rollout is underway/completed,
   e.g.: *"Episode 2 is here — a few days early. The island is waiting.
   Thank you for sticking with the story."* Add matching WhatsNew text
   to the store listing if desired.
5. Turn **release blocking errors back ON**. Monitor AdMob status
   (→ Ready), first-day purchases, and crash-free rate for a few days.

## Explicit don'ts

- Don't publish stage-2 rules before the cutover build is live at 100%.
- Don't submit the Data Safety / Ads declarations as a standalone change.
- Don't turn release-blocking errors on while 2.0.0 is still the live
  production artifact.
- Don't ship a code change after Gate A without re-running the affected
  device checks on a fresh Internal testing build.
