<?php
require_once __DIR__ . '/includes/bootstrap.php';
$settings = get_settings($pdo);
$pageMeta = [
    'title' => 'Privacy Policy — No Tide Back | ' . $settings['studio_name'],
    'description' => 'Privacy policy for the Android game No Tide Back (com.eyeswatchinggames.no_tide_back) by EyesWatching Games.',
];
?><!doctype html>
<html lang="en">
<head>
  <?php include __DIR__ . '/includes/head.php'; ?>
  <title>Privacy Policy — No Tide Back | <?= e($settings['studio_name']) ?></title>
  <style>
    .legal-hero, .legal-main {
      --surface: var(--panel, #0f0f11);
      --line: #212126;
      --line-strong: rgba(255,255,255,0.14);
      --muted: #8c8c94;
      --accent-fallback: var(--accent, var(--red-bright, #d91c2a));
    }
    .legal-hero {
      background: radial-gradient(circle at 18% 10%, rgba(var(--accent-rgb, 178, 11, 23), 0.14), transparent 55%), #09090b;
      border-bottom: 1px solid var(--line);
      padding: 64px 44px 48px;
    }
    .legal-hero-inner { max-width: 1180px; margin: 0 auto; }
    .legal-hero h1 {
      font-family: 'Playfair Display', Georgia, serif;
      font-size: clamp(36px, 5vw, 60px);
      line-height: 1.06;
      margin: 12px 0 18px;
      color: #fff;
    }
    .legal-meta-row { display: flex; flex-wrap: wrap; align-items: center; gap: 12px; }
    .legal-pill {
      font-size: 11px;
      letter-spacing: 0.14em;
      text-transform: uppercase;
      padding: 5px 11px;
      border: 1px solid var(--line-strong);
      background: rgba(255,255,255,0.03);
      color: #e4e4e7;
    }
    .legal-pill-link { text-decoration: none; border-color: rgba(var(--accent-rgb, 178, 11, 23), 0.45); color: #fff; }
    .legal-pill-link:hover { background: rgba(var(--accent-rgb, 178, 11, 23), 0.18); }
    .legal-date { font-size: 13px; color: var(--muted); }

    .legal-main {
      max-width: 1180px;
      margin: 0 auto;
      padding: 56px 44px 96px;
      display: grid;
      grid-template-columns: 248px minmax(0, 1fr);
      gap: 56px;
      align-items: start;
    }
    .legal-toc {
      position: sticky;
      top: 98px;
    }
    .legal-toc-title {
      margin: 0 0 12px;
      font-size: 11px;
      letter-spacing: 0.16em;
      text-transform: uppercase;
      color: var(--muted);
    }
    .legal-toc nav { display: grid; gap: 2px; border-left: 1px solid var(--line); }
    .legal-toc nav a {
      padding: 7px 0 7px 14px;
      font-size: 13px;
      color: var(--muted);
      text-decoration: none;
      border-left: 2px solid transparent;
      margin-left: -1px;
      transition: color .18s, border-color .18s;
    }
    .legal-toc nav a:hover { color: #fff; border-left-color: var(--accent, #d91c2a); }
    .legal-toc-card {
      margin-top: 24px;
      padding: 16px;
      border: 1px solid var(--line);
      background: var(--surface);
      font-size: 12px;
      word-break: break-all;
    }
    .legal-toc-card .eyebrow { margin-bottom: 6px; }

    .legal-body { min-width: 0; color: #d4d4d8; line-height: 1.72; font-size: 15.5px; }
    .legal-body code {
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 0.9em;
      padding: 2px 6px;
      background: rgba(255,255,255,0.06);
      border: 1px solid var(--line);
      color: #f4f4f5;
    }
    .legal-body a { color: #fff; text-decoration: none; border-bottom: 1px solid rgba(var(--accent-rgb, 178, 11, 23), 0.55); }
    .legal-body a:hover { border-bottom-color: var(--accent, #d91c2a); }
    .legal-intro { font-size: 17.5px; color: #f4f4f5; line-height: 1.68; margin: 0 0 32px; }
    .legal-scope-note {
      border-left: 3px solid var(--accent, #d91c2a);
      background: var(--surface);
      border-top: 1px solid var(--line);
      border-right: 1px solid var(--line);
      border-bottom: 1px solid var(--line);
      padding: 18px 22px;
      margin-bottom: 28px;
    }
    .legal-scope-note p { margin: 0; font-size: 14.5px; }

    .legal-section { padding-top: 34px; margin-top: 34px; border-top: 1px solid var(--line); scroll-margin-top: 96px; }
    .legal-section:first-of-type { margin-top: 0; }
    .legal-section h2 {
      font-family: 'Playfair Display', Georgia, serif;
      font-size: clamp(24px, 2.8vw, 32px);
      color: #fff;
      margin: 0 0 16px;
      line-height: 1.15;
    }
    .legal-section h3 { font-size: 18px; color: #fff; margin: 26px 0 12px; }
    .legal-summary-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px; }
    .legal-summary-item {
      display: flex;
      gap: 12px;
      padding: 16px 18px;
      border: 1px solid var(--line);
      background: var(--surface);
    }
    .legal-summary-item p { margin: 0; font-size: 14px; line-height: 1.58; color: #e4e4e7; }
    .summary-dot { width: 8px; height: 8px; border-radius: 50%; background: var(--accent, #d91c2a); margin-top: 7px; flex-shrink: 0; }

    .legal-table-wrap { overflow-x: auto; border: 1px solid var(--line); margin: 16px 0 20px; }
    .legal-table { width: 100%; border-collapse: collapse; font-size: 14px; text-align: left; background: #0b0b0e; }
    .legal-table th {
      font-size: 11px;
      letter-spacing: 0.14em;
      text-transform: uppercase;
      color: var(--muted);
      padding: 14px 16px;
      border-bottom: 1px solid var(--line-strong);
      background: #101014;
    }
    .legal-table td { padding: 14px 16px; border-bottom: 1px solid var(--line); vertical-align: top; color: #d4d4d8; line-height: 1.55; }
    .legal-table tr:last-child td { border-bottom: 0; }
    .legal-table td strong { color: #fff; }

    .legal-list, .legal-check-list { margin: 0; padding-left: 20px; display: grid; gap: 10px; }
    .legal-check-list { list-style: none; padding-left: 0; }
    .legal-check-list li {
      position: relative;
      padding: 12px 16px 12px 40px;
      border: 1px solid var(--line);
      background: var(--surface);
      font-size: 14.5px;
    }
    .legal-check-list li::before {
      content: '✕';
      position: absolute;
      left: 16px;
      top: 12px;
      color: var(--accent, #d91c2a);
      font-size: 12px;
      font-weight: 700;
    }

    .legal-steps { list-style: none; margin: 0 0 24px; padding: 0; display: grid; gap: 14px; }
    .legal-steps li {
      display: flex;
      gap: 18px;
      align-items: flex-start;
      padding: 18px 20px;
      border: 1px solid var(--line);
      background: var(--surface);
    }
    .step-num {
      width: 32px;
      height: 32px;
      flex-shrink: 0;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      background: var(--accent, #d91c2a);
      color: var(--accent-ink, #ffffff);
      font-weight: 700;
      font-size: 14px;
    }
    .legal-steps strong { display: block; color: #fff; font-size: 16px; margin-bottom: 3px; }
    .legal-steps p { margin: 0; font-size: 14px; color: var(--muted); }

    .legal-callout {
      border: 1px solid rgba(var(--accent-rgb, 178, 11, 23), 0.35);
      background: rgba(var(--accent-rgb, 178, 11, 23), 0.08);
      padding: 20px 22px;
      margin: 16px 0 20px;
    }
    .legal-callout .eyebrow { margin-bottom: 6px; color: var(--accent, #d91c2a); }
    .legal-callout p { margin: 0; color: #f4f4f5; }

    .legal-contact-card {
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      align-items: center;
      gap: 24px;
      padding: 28px;
      border: 1px solid var(--line-strong);
      background: var(--surface);
      margin-top: 40px;
    }
    .legal-contact-card h2 { margin: 6px 0 6px; }
    .legal-contact-card p { margin: 0; font-size: 14.5px; color: var(--muted); }
    .legal-contact-actions { display: flex; flex-wrap: wrap; gap: 12px; align-items: center; }
    .legal-contact-actions a { border-bottom: 0; }

    @media (max-width: 900px) {
      .legal-hero { padding: 48px 22px 36px; }
      .legal-main { grid-template-columns: 1fr; gap: 28px; padding: 36px 22px 72px; }
      .legal-toc { position: static; border-bottom: 1px solid var(--line); padding-bottom: 20px; }
      .legal-summary-grid { grid-template-columns: 1fr; }
      .legal-contact-card { padding: 22px; }
    }
  </style>
</head>
<body>
<?php include __DIR__ . '/includes/header.php'; ?>

<section class="legal-hero">
  <div class="legal-hero-inner">
    <nav class="breadcrumb" aria-label="Breadcrumb">
      <a href="index.php">Home</a>
      <span>/</span>
      <span>Privacy Policy</span>
    </nav>
    <p class="eyebrow">NO TIDE BACK · COM.EYESWATCHINGGAMES.NO_TIDE_BACK</p>
    <h1>Privacy Policy</h1>
    <div class="legal-meta-row">
      <span class="legal-pill">Android App Only</span>
      <span class="legal-date">Last updated: 2 January 2027</span>
      <a class="legal-pill legal-pill-link" href="delete-account.php">Account Deletion ↗</a>
    </div>
  </div>
</section>

<main class="legal-main">
  <aside class="legal-toc" aria-label="On this page">
    <p class="legal-toc-title">On this page</p>
    <nav>
      <a href="#short-version">The short version</a>
      <a href="#collected">What is collected</a>
      <a href="#not-collected">What is not collected</a>
      <a href="#storage">Where it is stored</a>
      <a href="#access">Who can see it</a>
      <a href="#retention">How long it is kept</a>
      <a href="#deleting">Deleting your account</a>
      <a href="#children">Children</a>
      <a href="#choices">Your choices</a>
      <a href="#payments">Payments &amp; ads</a>
      <a href="#changes">Changes</a>
      <a href="#contact">Contact</a>
    </nav>
    <div class="legal-toc-card">
      <p class="eyebrow">SUPPORT &amp; REQUESTS</p>
      <a class="text-link" href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua <span>↗</span></a>
    </div>
  </aside>

  <article class="legal-body">
    <div class="legal-scope-note">
      <p><strong>This policy covers the Android app only.</strong> The studio website at <code>eyeswatching-games.pp.ua</code> is separate, with no sign-in, no tracking cookies, and no data collection beyond its server's ordinary request logs. If you use the contact form, we only store the information you voluntarily send us so we can reply.</p>
    </div>

    <p class="legal-intro">EyesWatching Games ("we") publishes the Android game <strong>No Tide Back</strong> (<code>com.eyeswatchinggames.no_tide_back</code>). This page explains what the game collects, why, where it goes, and how to remove it.</p>

    <section id="short-version" class="legal-section">
      <h2>The short version</h2>
      <div class="legal-summary-grid">
        <div class="legal-summary-item">
          <span class="summary-dot" aria-hidden="true"></span>
          <p>You can play the opening act without signing in.</p>
        </div>
        <div class="legal-summary-item">
          <span class="summary-dot" aria-hidden="true"></span>
          <p>Signing in with Google creates a game account so progress syncs across devices and can be recovered.</p>
        </div>
        <div class="legal-summary-item">
          <span class="summary-dot" aria-hidden="true"></span>
          <p>We do not sell data, and we run no analytics on your gameplay beyond crash reporting. The only ads are optional rewarded ads in the store (watch one, earn 10 coins); in the EEA and UK, Google asks for your ad-privacy choices before any ad loads.</p>
        </div>
        <div class="legal-summary-item">
          <span class="summary-dot" aria-hidden="true"></span>
          <p>Deleting your account from inside the game deletes your data. You do not have to email us.</p>
        </div>
      </div>
    </section>

    <section id="collected" class="legal-section">
      <h2>What is collected</h2>
      <div class="legal-table-wrap">
        <table class="legal-table">
          <thead>
            <tr>
              <th>Data</th>
              <th>Collected when</th>
              <th>Why</th>
            </tr>
          </thead>
          <tbody>
            <tr>
              <td><strong>Google account identifier, display name, email address</strong></td>
              <td>You choose <em>Sign in with Google</em></td>
              <td>Creating your game account, syncing saves, restoring purchases</td>
            </tr>
            <tr>
              <td><strong>Game progress</strong> — chapter position, choices made, collected evidence, achievements</td>
              <td>While you play</td>
              <td>Saving and syncing your game</td>
            </tr>
            <tr>
              <td><strong>Coin balance and purchase records</strong> (product id, order id, purchase token, timestamp)</td>
              <td>When you buy an in-app product or restore one</td>
              <td>Verifying the purchase with Google Play on our server, granting what you bought, and stopping double-grants on restore</td>
            </tr>
            <tr>
              <td><strong>Rewarded-ad records</strong> (how many ads you watched today, and the date)</td>
              <td>When you claim coins for watching an ad</td>
              <td>Enforcing the limit of three rewarded ads per day, on our server</td>
            </tr>
            <tr>
              <td><strong>Advertising ID and ad data</strong> — device model, OS version, IP address, and whether ads were shown, tapped, or rewarded</td>
              <td>When a rewarded ad is requested; in the EEA/UK, only once Google's consent form has been answered (consent or decline both count — declining means limited, non-personalised ads)</td>
              <td>Google AdMob delivering and measuring the ad, and reporting a completed reward so we can grant your coins</td>
            </tr>
            <tr>
              <td><strong>Ad consent choices</strong></td>
              <td>When Google's consent form is shown, or when you change them in Settings</td>
              <td>Remembering your ad-privacy choices. Stored on your device by Google's UMP SDK and shared with Google's advertising partners</td>
            </tr>
            <tr>
              <td><strong>Display name you type</strong></td>
              <td>If you set one</td>
              <td>Showing your name in the game's own interface</td>
            </tr>
            <tr>
              <td><strong>Profile photo</strong> — the single image you pick from your gallery or take with your camera</td>
              <td>Only when you choose an avatar</td>
              <td>Showing your avatar in the game's own interface</td>
            </tr>
            <tr>
              <td><strong>Camera</strong> — the photo you take, and only if you tap "take a photo"</td>
              <td>Only when you choose to take the avatar with the camera</td>
              <td>Choosing your avatar. The camera is never opened for any other reason</td>
            </tr>
            <tr>
              <td><strong>Chat messages you send inside the game</strong></td>
              <td>While you play</td>
              <td>Part of your save; this is a single-player story, not a social feature</td>
            </tr>
            <tr>
              <td><strong>Crash reports</strong> — device model, Android version, app version, stack trace, the scene you were in</td>
              <td>If the game crashes or hits an error</td>
              <td>Fixing faults</td>
            </tr>
          </tbody>
        </table>
      </div>
      <p>When you buy, Google Play gives the game a signed purchase token. That token is sent to our verification server, which checks it directly with Google Play before anything is granted — a receipt on the device alone never grants coins or unlocks. See <a href="#payments">Payments &amp; ads</a> below.</p>
    </section>

    <section id="not-collected" class="legal-section">
      <h2>What is not collected</h2>
      <ul class="legal-check-list">
        <li>No location data.</li>
        <li>No contacts, calendar, SMS or call logs.</li>
        <li>No analytics or attribution about your gameplay. AdMob measures the ads themselves (see above); we run no analytics SDK on the game.</li>
        <li>No reading of your photo library beyond the single image you pick for your avatar. That image is copied into the app's own storage; the rest of your gallery is never opened or listed.</li>
        <li>No microphone recording and no access to your files or documents.</li>
      </ul>
    </section>

    <section id="storage" class="legal-section">
      <h2>Where it is stored</h2>
      <p>Game data and account data are stored in Google Cloud Firestore, in the project that serves this app. Crash reports go to Firebase Crashlytics. Purchase verification runs on our own server (<code>api.eyeswatching-games.pp.ua</code>, hosted on Cloudflare), which confirms purchases directly with Google Play. Your ad consent choices are stored on your device by Google's UMP SDK. Purchases are processed by Google Play; we never see or store your card details.</p>
      <p>These are Google services (and, for the verification server, Cloudflare) and are covered by their own privacy terms. Data is encrypted in transit.</p>
    </section>

    <section id="access" class="legal-section">
      <h2>Who can see it</h2>
      <p>Us, as the developer, for the purposes above. Google, as our infrastructure provider (Firestore, Play, Crashlytics) and — for ad data only — as our advertising partner through AdMob. Cloudflare hosts the verification server. Nobody else: we do not sell or rent data, and we share it only with those providers for the purposes above.</p>
    </section>

    <section id="retention" class="legal-section">
      <h2>How long it is kept</h2>
      <p>Until you delete your account. Crash reports are retained by Crashlytics for a limited period and then discarded. Your ad consent choices stay on your device until you change them, clear the app's data, or they expire under Google's consent rules.</p>
    </section>

    <section id="deleting" class="legal-section">
      <h2>Deleting your account and your data</h2>
      <div class="legal-callout">
        <p class="eyebrow">IN-GAME DELETION</p>
        <p>Open <strong>your dossier</strong> (the profile page), scroll to the foot of the page, choose <strong>Delete my account</strong>, tick the confirmation and type <code>delete</code>.</p>
      </div>
      <p>This deletes your account document, your saves, your achievements, your chat history, your coin and purchase records (including rewarded-ad records), your profile photo, and the local copy on your phone. It also revokes the game's hold on your Google sign-in. It is immediate and it cannot be undone. If the network drops part-way through, deletion may need a retry; your local copy is kept until deletion completes.</p>
      <p>If you cannot use the in-game route — for example you have uninstalled the game — follow the steps on <a href="delete-account.php">delete-account.php</a>, or email <a href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua</a> from the Google account you used, and we will delete the account for you.</p>
    </section>

    <section id="children" class="legal-section">
      <h2>Children</h2>
      <p>The game is a horror-themed interactive story and is not directed at children under 13. We do not knowingly collect data from children under 13. If you believe a child has created an account, write to us and we will delete it.</p>
    </section>

    <section id="choices" class="legal-section">
      <h2>Your choices</h2>
      <ul class="legal-list">
        <li><strong>Play without an account</strong> for the opening act; nothing is stored remotely.</li>
        <li><strong>Ad privacy:</strong> in the EEA and UK, Google's consent form appears the first time you open the store, and you can change your mind anytime in <strong>Settings → Manage Ad Consent</strong> (that row only appears where Google requires it). If you decline, rewarded ads still load, but without personalisation (limited ads); ads only stay off while no choice has been made yet. Everything else in the game works as before. Rewarded ads are always optional — they only exist in the store, and only if you choose to watch one.</li>
        <li><strong>Delete your account</strong> at any time, from inside the game.</li>
        <li><strong>Ask us what we hold</strong> by emailing <a href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua</a>.</li>
      </ul>
    </section>

    <section id="payments" class="legal-section">
      <h2>Payments &amp; rewarded ads</h2>
      <p>In-app purchases are handled entirely by Google Play. When you buy, Play gives the game a signed purchase token. The game sends that token to our verification server, which checks it directly with Google Play and only then grants your coins or package — nothing is granted from a receipt held on the device alone. We store the product id, order id and timestamp in your account record, and keep the token on your device so an interrupted verification can be retried — so a restore can never grant the same purchase twice. We do not receive your name, your card, or your billing address from Google. Refunds are handled by Google Play under their policy.</p>
      <p>Rewarded ads are free: watching one earns 10 coins, up to three per day, and the count is checked and recorded on our server.</p>
    </section>

    <section id="changes" class="legal-section">
      <h2>Changes</h2>
      <p>If this policy changes materially, the date at the top changes and the new version is published at this address. Continuing to play after a change means you accept the updated policy.</p>
    </section>

    <section id="contact" class="legal-section legal-contact-card">
      <div>
        <p class="eyebrow">CONTACT &amp; DATA REQUESTS</p>
        <h2>EyesWatching Games</h2>
        <p>For any question or request in this document, email us directly.</p>
      </div>
      <div class="legal-contact-actions">
        <a class="red-button" href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua</a>
        <a class="outline-button" href="delete-account.php">Account Deletion ↗</a>
      </div>
    </section>
  </article>
</main>

<?php include __DIR__ . '/includes/footer.php'; ?>
</body>
</html>
