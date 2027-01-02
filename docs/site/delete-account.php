<?php
require_once __DIR__ . '/includes/bootstrap.php';
$settings = get_settings($pdo);
$pageMeta = [
    'title' => 'Delete Account & Data — No Tide Back | ' . $settings['studio_name'],
    'description' => 'How to delete your No Tide Back game account and associated data from EyesWatching Games.',
];
?><!doctype html>
<html lang="en">
<head>
  <?php include __DIR__ . '/includes/head.php'; ?>
  <title>Delete Account &amp; Data — No Tide Back | <?= e($settings['studio_name']) ?></title>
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
      <span>Account Deletion</span>
    </nav>
    <p class="eyebrow">NO TIDE BACK · COM.EYESWATCHINGGAMES.NO_TIDE_BACK</p>
    <h1>Delete your account and data</h1>
    <div class="legal-meta-row">
      <span class="legal-pill">Immediate In-Game Route</span>
      <span class="legal-date">Last updated: 23 December 2026</span>
      <a class="legal-pill legal-pill-link" href="privacy-policy.php">Privacy Policy ↗</a>
    </div>
  </div>
</section>

<main class="legal-main">
  <aside class="legal-toc" aria-label="On this page">
    <p class="legal-toc-title">On this page</p>
    <nav>
      <a href="#no-account">If you never signed in</a>
      <a href="#in-game">Delete it in the game</a>
      <a href="#email-route">If you can't use the app</a>
      <a href="#not-removed">What is not removed</a>
      <a href="#after">After deletion</a>
      <a href="#contact">Contact</a>
    </nav>
    <div class="legal-toc-card">
      <p class="eyebrow">SUPPORT &amp; REQUESTS</p>
      <a class="text-link" href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua <span>↗</span></a>
    </div>
  </aside>

  <article class="legal-body">
    <p class="legal-intro">EyesWatching Games ("we") publishes the Android game <strong>No Tide Back</strong> (<code>com.eyeswatchinggames.no_tide_back</code>). This page explains how to delete your game account and the data stored with it, and what happens to copies we do not control.</p>

    <section id="no-account" class="legal-section">
      <h2>If you never signed in</h2>
      <div class="legal-scope-note">
        <p>Playing without an account stores nothing remotely. Your progress exists only on your phone: uninstalling the game, or clearing the app's data in Android Settings, removes it completely. There is nothing for us to delete.</p>
      </div>
    </section>

    <section id="in-game" class="legal-section">
      <h2>Fastest way: delete it in the game</h2>
      <ol class="legal-steps">
        <li>
          <span class="step-num">1</span>
          <div>
            <strong>Open your dossier</strong>
            <p>Go to the profile page inside <em>No Tide Back</em>.</p>
          </div>
        </li>
        <li>
          <span class="step-num">2</span>
          <div>
            <strong>Choose Delete my account</strong>
            <p>Scroll to the foot of the page and tap the deletion option.</p>
          </div>
        </li>
        <li>
          <span class="step-num">3</span>
          <div>
            <strong>Confirm permanently</strong>
            <p>Tick the confirmation box and type <code>delete</code> to confirm.</p>
          </div>
        </li>
      </ol>

      <div class="legal-callout legal-callout-warn">
        <p class="eyebrow">IMMEDIATE &amp; PERMANENT</p>
        <p>Deletion is immediate and cannot be undone. If the network drops part-way through, deletion may need a retry; your local copy is kept until deletion completes, and the game will offer the deletion again.</p>
      </div>

      <h3>What deletion removes</h3>
      <ul class="legal-list">
        <li>Your account document — including your coin balance, package entitlement, display name, and rewarded-ad records (how many ads you watched per day);</li>
        <li>Your saves — chapter position, choices, collected evidence, achievements;</li>
        <li>Your chat history with the game's characters;</li>
        <li>Your purchase records (product id, order id, timestamp) and any failed-verification reports;</li>
        <li>Your profile photo and the game's local copy of everything on your phone;</li>
        <li>The game's Google sign-in for this account.</li>
      </ul>
    </section>

    <section id="email-route" class="legal-section">
      <h2>If you can't use the in-game route</h2>
      <p>For example, if you have uninstalled the game: email <a href="mailto:support@eyeswatching-games.pp.ua"><strong>support@eyeswatching-games.pp.ua</strong></a> from the Google account you used to sign in, and ask for your account to be deleted. We confirm the address matches the account and then delete the same data listed above. <strong>Email-requested deletions are completed within 30 days at the latest.</strong></p>
    </section>

    <section id="not-removed" class="legal-section">
      <h2>What deletion does not remove</h2>
      <ul class="legal-list">
        <li><strong>Your Google Play purchase history.</strong> Google keeps its own transaction records under its policies; deleting the game account does not refund purchases and does not erase Play's records.</li>
        <li><strong>Crash reports already sent.</strong> Firebase Crashlytics retains them for a limited period and then discards them.</li>
        <li><strong>Ad consent choices</strong> are stored only on your device and are removed with the app's local data.</li>
      </ul>
    </section>

    <section id="after" class="legal-section">
      <h2>After deletion</h2>
      <p>Your progress, coins earned from rewarded ads, and achievements are gone. If you sign in again later, you start from the beginning — and purchases that Google Play still shows as owned by your Google account can be restored in the store, as usual.</p>
    </section>

    <section id="contact" class="legal-section legal-contact-card">
      <div>
        <p class="eyebrow">NEED HELP?</p>
        <h2>EyesWatching Games</h2>
        <p>Email us from the Google account linked to your game profile to request manual deletion.</p>
      </div>
      <div class="legal-contact-actions">
        <a class="red-button" href="mailto:support@eyeswatching-games.pp.ua">support@eyeswatching-games.pp.ua</a>
        <a class="outline-button" href="privacy-policy.php">Privacy Policy ↗</a>
      </div>
    </section>
  </article>
</main>

<?php include __DIR__ . '/includes/footer.php'; ?>
</body>
</html>
