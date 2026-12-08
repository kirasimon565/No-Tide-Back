<?php
/**
 * Privacy policy — No Tide Back
 *
 * Standalone page: it carries its own header, style and footer so it can be
 * uploaded as-is. If the site grows a shared `partials/head.php` and
 * `partials/footer.php`, replace the <header>/<footer> blocks below with those
 * includes and keep the <main> content exactly as it is.
 *
 * The <style> block is duplicated in delete-account.php on purpose. Two files
 * that each work alone are harder to break than two files that need a third.
 */
$updated = '8 December 2026';
?>
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Privacy policy — No Tide Back</title>
<meta name="description" content="What No Tide Back collects, why, where it is stored, and how to delete it.">
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body { background:#0b0e13; color:#e8eaed; margin:0; line-height:1.65;
         font-family: system-ui, -apple-system, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; }
  .wrap { max-width:720px; margin:0 auto; padding:32px 20px 64px; }
  .brand { color:#38bdf8; font-size:12px; font-weight:700; letter-spacing:.18em;
           text-transform:uppercase; margin:0 0 18px; }
  .brand a { color:inherit; text-decoration:none; }
  h1 { font-size:34px; line-height:1.15; margin:0 0 14px; }
  .meta { color:#9aa0a6; font-size:14px; margin:0 0 26px; }
  hr { border:0; border-top:1px solid #232a36; margin:26px 0; }
  .callout { background:#0f141c; border-left:4px solid #38bdf8; border-radius:10px;
             padding:18px 20px; margin:0 0 28px; }
  .callout p { margin:0; }
  h2 { font-size:19px; margin:34px 0 10px; }
  h3 { font-size:16px; margin:22px 0 8px; color:#c9ced6; }
  p, li { font-size:16px; }
  table { width:100%; border-collapse:collapse; margin:12px 0 4px; font-size:14.5px; }
  th, td { text-align:left; padding:9px 10px; border-bottom:1px solid #232a36; vertical-align:top; }
  th { color:#9aa0a6; font-size:12.5px; font-weight:600; letter-spacing:.05em; text-transform:uppercase; }
  a { color:#38bdf8; text-decoration:none; }
  a:hover { text-decoration:underline; }
  code { background:#151b26; border-radius:4px; padding:1px 5px; font-size:13.5px; }
  ul, ol { padding-left:22px; }
  li { margin:6px 0; }
  footer { margin-top:44px; padding-top:20px; border-top:1px solid #232a36;
           color:#9aa0a6; font-size:13.5px; }
  footer a { color:#9aa0a6; text-decoration:underline; }
</style>
</head>
<body>
<div class="wrap">

  <p class="brand"><a href="/">EyesWatching Games</a></p>
  <h1>Privacy policy — No Tide Back</h1>
  <p class="meta">Last updated: <?= htmlspecialchars($updated) ?></p>
  <hr>

  <div class="callout">
    <p><strong>This policy covers the Android app only.</strong> The studio website
    at <a href="https://eyeswatching-games.pp.ua">eyeswatching-games.pp.ua</a> is a
    separate thing with no sign-in, no tracking cookies, and no data collection
    beyond its server's ordinary request logs.</p>
  </div>

  <p>EyesWatching Games (“we”) publishes the Android game <strong>No Tide Back</strong>
  (<code>com.eyeswatchinggames.no_tide_back</code>). This page says what the game
  collects, why, where it goes, and how to get rid of it.</p>

  <p>Contact: <a href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua</a>
  — this is also the address to use for any request in this document.</p>

  <h2>The short version</h2>
  <ul>
    <li>You can play the opening act without signing in.</li>
    <li>Signing in with Google creates a game account so progress syncs across devices and can be recovered.</li>
    <li>We do not sell data, show third-party ads, or run analytics beyond crash reporting.</li>
    <li>Deleting your account from inside the game deletes your data. You do not have to email us.</li>
  </ul>

  <h2>What is collected</h2>
  <table>
    <thead>
      <tr><th>Data</th><th>Collected when</th><th>Why</th></tr>
    </thead>
    <tbody>
      <tr>
        <td>Google account identifier, display name, email address</td>
        <td>You choose <strong>Sign in with Google</strong></td>
        <td>Creating your game account, syncing saves, restoring purchases</td>
      </tr>
      <tr>
        <td>Game progress — chapter position, choices made, collected evidence, achievements</td>
        <td>While you play</td>
        <td>Saving and syncing your game</td>
      </tr>
      <tr>
        <td>In-game coin balance and purchase records (product id, order id, purchase token, timestamp)</td>
        <td>When you buy an in-app product</td>
        <td>Granting what you bought, and restoring it</td>
      </tr>
      <tr>
        <td>Display name you type</td>
        <td>If you set one</td>
        <td>Showing your name in the game's own interface</td>
      </tr>
      <tr>
        <td><strong>Profile photo</strong> — the single image you pick from your gallery or take with your camera</td>
        <td>Only when you choose an avatar</td>
        <td>Showing your avatar in the game's own interface</td>
      </tr>
      <tr>
        <td><strong>Camera</strong> — the photo you take, and only if you tap “take a photo”</td>
        <td>Only when you choose to take the avatar with the camera</td>
        <td>Choosing your avatar. The camera is never opened for any other reason</td>
      </tr>
      <tr>
        <td>Chat messages you send inside the game</td>
        <td>While you play</td>
        <td>Part of your save; this is a single-player story, not a social feature</td>
      </tr>
      <tr>
        <td>Crash reports — device model, Android version, app version, stack trace, the scene you were in</td>
        <td>If the game crashes or hits an error</td>
        <td>Fixing faults</td>
      </tr>
    </tbody>
  </table>

  <p>The game reads Google Play's purchase receipt to confirm a purchase. That
  receipt is signed by Google and is checked on your device — see
  <a href="#payments">Payments</a> below.</p>

  <h2>What is not collected</h2>
  <ul>
    <li>No advertising identifier, and no advertising SDK.</li>
    <li>No location data.</li>
    <li>No contacts, calendar, SMS or call logs.</li>
    <li>No analytics or attribution SDKs.</li>
    <li>No reading of your photo library beyond the single image you pick for your avatar. That image is copied into the app's own storage; the rest of your gallery is never opened or listed.</li>
    <li>No microphone recording and no access to your files or documents.</li>
  </ul>

  <h2>Where it is stored</h2>
  <p>Game data and account data are stored in Google Cloud Firestore, in the
  project that serves this app. Crash reports go to Firebase Crashlytics.
  Purchases are processed by Google Play; we never see or store your card
  details.</p>
  <p>Both are Google services and are covered by Google's own privacy terms.
  Data is encrypted in transit.</p>

  <h2>Who can see it</h2>
  <p>Us, as the developer, for the purposes above. Google, as the infrastructure
  provider. Nobody else — we do not sell, rent, or share data with third parties,
  and there is no advertising partner to share it with.</p>

  <h2>How long it is kept</h2>
  <p>Until you delete your account. Crash reports are retained by Crashlytics for
  a limited period and then discarded.</p>

  <h2 id="deletion">Deleting your account and your data</h2>
  <p><strong>In the game:</strong> open <strong>your dossier</strong> (the profile
  page), scroll to the foot of the page, choose <strong>Delete my account</strong>,
  tick the confirmation and type <code>delete</code>.</p>
  <p>This deletes your account document, your saves, your achievements, your chat
  history, your coin and purchase records, your profile photo, and the local copy
  on your phone. It also revokes the game's hold on your Google sign-in. It is
  immediate and it cannot be undone.</p>
  <p>If you cannot use the in-game route — for example you have uninstalled the
  game — follow the steps on
  <a href="/delete-account.php">delete-account.php</a>, or email the address at the
  top of this page from the Google account you used, and we will delete the
  account for you.</p>

  <h2>Children</h2>
  <p>The game is a horror-themed interactive story and is not directed at children
  under 13. We do not knowingly collect data from children under 13. If you
  believe a child has created an account, write to us and we will delete it.</p>

  <h2>Your choices</h2>
  <ul>
    <li><strong>Play without an account</strong> for the opening act; nothing is stored remotely.</li>
    <li><strong>Delete your account</strong> at any time, from inside the game.</li>
    <li><strong>Ask us what we hold</strong> by emailing the address above.</li>
  </ul>

  <h2 id="payments">Payments</h2>
  <p>In-app purchases are handled entirely by Google Play. We receive
  confirmation that a purchase happened and which product it was; we do not
  receive your name, your card, or your billing address from Google. Refunds are
  handled by Google Play under their policy.</p>

  <h2>Changes</h2>
  <p>If this policy changes materially, the date at the top changes and the new
  version is published at this address. Continuing to play after a change means
  you accept the updated policy.</p>

  <h2>Contact</h2>
  <p>EyesWatching Games —
  <a href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua</a></p>

  <footer>
    <p>© <?= date('Y') ?> EyesWatching Games ·
      <a href="/games.php">Games</a> ·
      <a href="/game.php?id=2">No Tide Back</a> ·
      <a href="/delete-account.php">Delete your account</a></p>
  </footer>

</div>
</body>
</html>
