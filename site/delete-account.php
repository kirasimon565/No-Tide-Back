<?php
/**
 * Delete your account — No Tide Back
 *
 * Play's Data safety form asks for a deletion route *by URL*, separately from
 * the privacy policy, and this page is what satisfies that field. It has to
 * work for someone who has already uninstalled the game, so it explains both
 * routes: the in-app one (fast, immediate) and the email one (works without the
 * app installed).
 *
 * The <style> block is a copy of privacy-policy.php on purpose — see the note
 * there.
 */
$support = 'support@eyeswatching-games.pp.ua';
?>
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Delete your account — No Tide Back</title>
<meta name="description" content="How to delete your No Tide Back account and everything stored with it.">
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
  p, li { font-size:16px; }
  table { width:100%; border-collapse:collapse; margin:12px 0 4px; font-size:14.5px; }
  th, td { text-align:left; padding:9px 10px; border-bottom:1px solid #232a36; vertical-align:top; }
  th { color:#9aa0a6; font-size:12.5px; font-weight:600; letter-spacing:.05em; text-transform:uppercase; }
  a { color:#38bdf8; text-decoration:none; }
  a:hover { text-decoration:underline; }
  code { background:#151b26; border-radius:4px; padding:1px 5px; font-size:13.5px; }
  ol, ul { padding-left:22px; }
  li { margin:8px 0; }
  footer { margin-top:44px; padding-top:20px; border-top:1px solid #232a36;
           color:#9aa0a6; font-size:13.5px; }
  footer a { color:#9aa0a6; text-decoration:underline; }
</style>
</head>
<body>
<div class="wrap">

  <p class="brand"><a href="/">EyesWatching Games</a></p>
  <h1>Delete your account</h1>
  <p class="meta">Applies to the Android game No Tide Back
    (<code>com.eyeswatchinggames.no_tide_back</code>)</p>
  <hr>

  <div class="callout">
    <p>Deleting your account is permanent. Your progress, chat history, coins and
    purchases cannot be recovered afterwards, and purchases are not refunded by
    deletion.</p>
  </div>

  <h2>If you still have the game installed</h2>
  <p>This is the fastest route and it takes effect immediately, without waiting
  for us to read an email.</p>
  <ol>
    <li>Open <strong>No Tide Back</strong> and sign in.</li>
    <li>Open <strong>your dossier</strong> — the profile page.</li>
    <li>Scroll to the <strong>foot of the page</strong> and tap
      <strong>Delete my account</strong>.</li>
    <li>Tick the confirmation box and type <code>delete</code>.</li>
    <li>Confirm.</li>
  </ol>

  <h2>If you have already uninstalled the game</h2>
  <p>Email <a href="mailto:<?= htmlspecialchars($support) ?>?subject=Delete%20my%20account"><?= htmlspecialchars($support) ?></a>
  <strong>from the Google account you used to play</strong>, with the subject
  “Delete my account”. Write from that address — it is how we find the account,
  and we cannot action a request sent from an address that was never used in the
  game.</p>
  <p>We will delete the account and reply to confirm. Requests are handled within
  <strong>30 days</strong>, usually much sooner.</p>

  <h2>What gets deleted</h2>
  <table>
    <thead>
      <tr><th>Data</th><th>What happens</th></tr>
    </thead>
    <tbody>
      <tr><td>Account and profile (sign-in id, email, display name)</td><td>Deleted</td></tr>
      <tr><td>Game saves, chapter progress and achievements</td><td>Deleted</td></tr>
      <tr><td>Chat history in the game</td><td>Deleted</td></tr>
      <tr><td>Coin balance and purchase records</td><td>Deleted</td></tr>
      <tr><td>Your profile photo</td><td>Deleted, from the app's storage as well as the profile</td></tr>
      <tr><td>The copy stored on your phone</td><td>Removed on the device; uninstalling the app removes the rest</td></tr>
      <tr><td>Crash reports</td><td>Retained by Crashlytics for a limited period, then discarded. They contain no account identifier</td></tr>
      <tr><td>Purchase receipts held by Google Play</td><td>Retained by Google under their own policy; they are Google's records, not ours</td></tr>
    </tbody>
  </table>

  <h2>What is not affected</h2>
  <ul>
    <li><strong>Refunds.</strong> Deleting an account does not refund purchases.
      Refund requests go through Google Play.</li>
    <li><strong>Reinstalling.</strong> You can play again at any time; you will
      start a fresh account with no progress from the deleted one.</li>
  </ul>

  <p>For the full picture of what the game holds and why, see the
  <a href="/privacy-policy.php">privacy policy</a>.</p>

  <footer>
    <p>© <?= date('Y') ?> EyesWatching Games ·
      <a href="/games.php">Games</a> ·
      <a href="/game.php?id=2">No Tide Back</a> ·
      <a href="/privacy-policy.php">Privacy policy</a></p>
  </footer>

</div>
</body>
</html>
