# Getting paid: the Play Console walkthrough

For a first Play Console account, on the free Firebase plan, in Egypt. It is
written to be followed in order, and every menu path is spelled out because
Google moves them.

> **The short version.** Nothing in this app needs a server you pay for. The two
> things that used to need one — checking a purchase with Google, and deleting an
> account — are done inside the app now. The only account you need is the Play
> Console one you already have, and Egypt is a supported merchant country.

---

## 0. What you are setting up, and why it is two separate accounts

Two different Google accounts get confused constantly, so before anything:

| Account | What it is for | Do you have it |
| --- | --- | --- |
| **Play Console** (developer account) | Selling the app. Products, prices, payouts, review. | Yes — verified |
| **Firebase** (the free Spark plan) | The game's saves and coins in Firestore. | Yes — free plan, fine |
| **Google Cloud billing** (Blaze) | Would be for running server code. | **Not needed. Not used.** |

Nothing below asks you for a credit card for Google Cloud. If a page you reach
starts asking for one, you are in the wrong place — back out.

---

## 1. The payments profile — where your money lands

This is the step people skip, and then wonder why "Create product" is greyed
out. A developer account is not a merchant account; you need both.

But notice what the profile actually needs to be *finished*: a name, an address,
tax details, a support email. The bank section is the last tab, and it does not
have to be filled in for the billing pages to open. Create the profile, save it,
leave "How you get paid" empty for now, and go on to the products.

1. Play Console → **Settings** (the gear, bottom of the left sidebar).
2. **Payments profile** (older consoles say *Payments settings*; newer ones keep
   it under **Manage account → Play apps settings → Monetisation settings →
   Payments profile**).
3. **Create payments profile**.
4. Legal name and address. Use the name and address on your official documents.
   A PO box is refused. This name appears on customers' receipts.
5. Primary contact: an email you actually read, and a phone number.
6. Public business information: a support email, and the name that appears on
   customers' card statements. Pick something a buyer will recognise, not a
   stranger's name — an unrecognised charge is a chargeback.
7. Submit.

### Your bank account

Egypt is on Google's merchant list — but the account is a specific kind, and this
is the part that has no shortcut.

**Corrected after asking Google directly.** Play Console's payout form says the
account must be *"located in Egypt and in US Dollar currency"*, and it will not
accept US routing or account numbers. But Google's own payout answer adds
something the form does not say:

> Google issues wire transfer payouts in USD for Egypt-based merchants. However,
> your financial institution in Egypt can automatically exchange the USD payout
> to Egyptian Pounds (EGP) upon deposit, meaning you do not strictly require a
> USD-denominated bank account.

So an **ordinary EGP account at an Egyptian bank** is a candidate, not a
disqualified one. The form's "US Dollar currency" wording describes how Google
sends the money, and the receiving bank converts. Confirm it with the bank before
relying on it — that is one phone call, and it is the difference between needing
a foreign-currency account and needing any account at all.

What did not change: the account must be in **Egypt**, and it must be reachable
by a SWIFT wire — an `EG` IBAN plus a live Egyptian SWIFT/BIC. A US account is not
a substitute, whatever its currency.

#### Egypt Post accounts

An Egypt Post savings account is the closest thing to a candidate that does not
require opening a bank account, and the IBAN is real. Two things still have to
hold, and one of them looks doubtful:

* **The BIC has to be live.** `PSTEEGC1` / `PSTEEGC1XXX` (National Post
  Organization, Attaba Square) is listed by SWIFT-code registries as **inactive /
  passive** — *"a passive participant in the SWIFT network, BIC is not
  connected"*. A passive BIC receives no wires. If that is accurate, Google
  cannot pay into it whatever the IBAN says. Verify with the post office, not with
  a lookup site.
* **It has to credit an account, not pay out at a counter.** Egypt Post's
  international transfer service is a *remittance payout*: funds are collected at
  any post office with a national ID, and the Post's own announcements say
  incoming transfers are disbursed **in local currency**. That is a different
  mechanism from a SWIFT credit to an IBAN, and Google's form expects the latter.

A pension account adds a third question, because disbursement accounts often
restrict the credits they will accept. Ask rather than assume.

So the check is a phone call to the Post (**16789**) or a branch, with three
questions: (1) *does this account accept an incoming USD commercial wire by SWIFT,
credited to the IBAN* — not collected over the counter; (2) *what is the live
SWIFT/BIC for the institution*; (3) *does a pension account accept incoming
credits from a foreign company*.

Only after a yes on all three is it worth typing into the payout form. A BIC that
fails to resolve is exactly the "added but unverifiable" state that triggers
review — see *The one thing that puts the listing at risk*.

If you do not have one, that is a real constraint — see *A dollar account that is
not in Egypt* and *If you cannot open a USD account* below. It does not block
anything except getting paid.

#### What it costs to close that gap

Worth knowing before deciding it is out of reach, using Banque Misr's published
terms as an example (verify current figures at a branch, terms move):

| Account | Minimum to open | Documents |
| --- | --- | --- |
| Foreign-currency savings (USD) | **USD 50** | national ID only; no proof of profession required |
| *Hewalty* USD remittance account | **none** | national ID, age 21+; built for incoming transfers from abroad |
| Foreign-currency current | 100 units | national ID |

So the account itself is **$0–$100 to open and one branch visit**, not a wealth
requirement — and if the EGP-account route above holds, the opening minimum may
be lower still.

There is a second number that matters and it is Google's, not the bank's:
**payouts by wire are only released once the balance clears US$100.** Below that
the money accumulates on the profile and nothing moves. This is the figure that
decides when the first payout actually leaves, and it is separate from any
minimum balance the bank imposes.

Three things to ask the branch, because they decide whether a merchant payout
will land: (1) **will an incoming USD commercial wire from a US company be
accepted and converted to EGP automatically** — this is the EGP-account question
above; (2) is a *correspondent/intermediary bank* needed for that wire, and what
are its details — Google's form has a field for it and it is not on a statement;
(3) does the account have any **incoming-transfer restriction**, since remittance
accounts are sometimes intended for personal transfers only.

1. Play Console → **Settings → Payments settings → How you get paid → Add
   payment method**.
2. **Name on bank account**: the name **as the bank holds it**, not your store
   name. If the account is personal, this is your legal name — and the payments
   profile has to be an *individual* profile for that to match. An
   organization profile needs a business account in the organization's name.
3. Account type: **checking**, savings, or business — whichever your bank calls
   it.
4. **SWIFT/BIC** and **IBAN**. An Egyptian IBAN is 29 characters and starts
   `EG`. If yours is shorter, check it before saving.
5. **Intermediary bank** and **FFC/FBO** are optional here but often required for
   a USD wire into Egypt. Ask your bank for "USD wire instructions, including
   the correspondent bank and any further-credit details" — do this before
   filling the form, because they are not on your statement.

### The mismatch that freezes payouts

The field in your screenshot is **Name on bank account**, and it says *"exactly
as it appears on your bank statement"*. It is not your store name.

* **Individual** payments profile → the account must be in your **legal name**
  as the bank holds it. `EyesWatching Games` typed into a personal account fails
  verification, and the payout is held.
* **Organization** payments profile → the account must be in the
  **organization's** registered name, which means a business account.

If the profile and the bank disagree, Google does not pay and reviews the
account. Pick the one that is true and make the profile match it — do not type
the brand name into an individual account because it looks tidier.

### A dollar account that is not in Egypt

A US-dollar account and a *US* account are not the same thing, and Google tests
both separately. Its requirement is three clauses:

* able to receive EFT or wire;
* **in the same country or region as the merchant account**;
* in that country's currency (EFT) or in USD (wire).

So for an Egypt profile the account must be **in Egypt and in USD**. The currency
clause is satisfied by dollars; the location clause is not. The one documented
exception is EEA merchants, who may nominate a SEPA-reachable account elsewhere
in the EEA — nothing equivalent exists for Egypt.

This matters for accounts like a WorldFirst World Account. It provides *local US
receiving details* — an ABA routing number and a US account number, issued by a
payments institution rather than a bank, and no `EG…` IBAN. Those details cannot
be entered truthfully into the Egypt form, which asks for an IBAN and a SWIFT/BIC
for an Egyptian bank. Entering them under a US bank-country selection while the
profile says Egypt is exactly the mismatch Google names in its own failed-deposit
list: *"Your bank isn't located in the same country you entered in your payments
profile."* It may save. The failure surfaces at the first payout, after you have
sold copies, which is the worst possible time to discover it.

A WorldFirst account is still a good thing to have — it receives USD from
marketplaces and clients and converts to EGP. It is just not an answer to this
particular question.

Legitimately paying into a US account would mean the merchant profile country is
the US, which means a real US entity, a new payments profile, and — because the
Console-to-profile link happens once — a new developer account, another
registration fee, and an app transfer. That is a decision for when there is
revenue to justify it, not before.

### Asking Google instead of assuming

The documented rule is clear enough that guessing is unnecessary, and Google can
be asked directly. It is free and it does not touch the account, unlike trying the
account in the payout form and seeing whether the deposit fails.

**Where:** Play Console → **Help** in the left sidebar → **Get help from our
support team → Create support ticket**. In this console all three boxes on that
page are: Help Center (documentation), Play Academy (courses), and the support
ticket. There is no chat button, so the ticket is the route; the reply arrives by
email.

That changes the wording, not just the channel: **a ticket gets one reply, not a
conversation.** Support answers what is in the first message and closes. So put
the whole situation and every question in the first message — a polite follow-up
is a new ticket and a new queue. Do not open with a one-line question and plan to
elaborate later.

**The form that works** (checked in the console): topic **Monetization** → *Which
best describes your issue or request?* **Managing your merchant account or
payments profile** → **I have questions about my payment profile**. That routes to
payments support directly and does not require a bank account to be present.

The form then asks for a **Payments profile ID** (12 digits, as in a Google
Payments email) and a **Merchant ID** (16–20 digits, on `payments.google.com` under
Settings). Fill both if known; the profile ID can be left blank. Neither is a
credential — but do not paste them into a public issue or a support forum, and they
do not belong in this repository.

Ask these four, in this order, because the first three decide whether the fourth
matters:

1. *"My payments profile is registered in Egypt. Can I add a USD bank account
   located in the United States, issued by WorldFirst, without changing my
   merchant country?"* — the documented answer is no, because the account must be
   in the same country as the merchant account. Worth having them say it.
2. *"If my business is genuinely registered in the US through an entity, what is
   the process to move a payments profile from Egypt to the US, and does that
   require a new developer account and an app transfer?"* — they can confirm the
   one-way link and the transfer path.
3. *"If I start selling now with no payout method attached, will my app be
   removed for an unverified bank account before I am able to add one?"* — the
   answer defines the size of the window described above.
4. *"Is there any mechanism for an Egypt-registered merchant to be paid into an
   account in another country?"* — the only documented exception is EEA merchants
   and SEPA, so expect "no", but ask.

#### What Google answered

The assistant on the ticket form answers before the ticket is ever sent, and its
answer is more specific than the help pages. Recorded because it is what to cite
if a payout is later disputed:

* **A WorldFirst US account cannot be used.** The wire form requires an Egyptian
  bank account with an Egyptian SWIFT-BIC and an Egyptian IBAN; it does not accept
  US ABA routing or US account numbers.
* **An EGP account may be enough**, because the Egyptian bank converts the USD
  payout on deposit — see *Your bank account*.
* **No cross-border payout exists for Egypt.** Naming an account in another
  country is limited to SEPA-reachable accounts for EEA merchants.
* **Changing country means starting over:** a new payments profile *and* a new
  developer account, then an app transfer.
* **Selling without a payout method does not remove the app.** The balance
  accumulates; disbursement is held until an Egyptian account is added and the
  **US$100 wire threshold** is met.

Treat this as strong evidence, not a contract. It came from an assistant, the form
warns it "may make mistakes", and no human had read the ticket when it answered.
The two facts that change what to do next — the EGP conversion and the US$100
threshold — are each cheap to verify, at the bank and in the Console. The one
worth a human's written confirmation before any bank details are entered is the
account format.

#### The message to send

Paste this into **Describe your issue**, in one go. It states the situation, asks
the single question, and asks for the fallback in the same breath so a "no" does
not cost another ticket:

> I have a personal developer account registered in Egypt, and I sell in-app
> products through Google Play Billing.
>
> My payments profile is registered in Egypt. I do not have an Egyptian bank
> account that can hold US dollars, and I am not able to open one at this time.
>
> I do have a WorldFirst World Account, which provides USD receiving details: a US
> account number and an ABA routing number, issued by WorldFirst, which is a
> payments institution rather than an Egyptian bank.
>
> My question: can I add those WorldFirst US account details as my payout method
> on my Egypt-registered payments profile, without changing the merchant country?
> Your help page on entering merchant bank account information says the account
> must be in the same country or region where the merchant account is registered,
> so I would like to confirm whether this account is acceptable before I enter
> anything.
>
> If the answer is no, please tell me my options for receiving payouts:
> 1. Is there any mechanism for an Egypt-registered merchant to be paid into an
>    account located in another country?
> 2. If not, is changing the merchant country the only route, and would that
>    require a new payments profile, a new developer account and an app transfer?
>
> I also want to confirm: if I begin selling with no payout method attached to the
> profile, will my app be removed for an unverified bank account before I am able
> to add one?

**Attach:** a screenshot of the payout screen showing *"Bank account must be
located in Egypt and in US Dollar currency"*. Not the WorldFirst details page —
the question is about their rule, and that screenshot is the rule.

Why it is written that way:

* It **quotes the rule back to them** and asks whether their rule permits this
  case. That is a question support can answer, unlike "is this okay?".
* It **never claims the account is an Egyptian account** and never asks for an
  exception. It asks what the rules allow, which is the only thing support can
  speak to.
* It asks for the **fallback in the same message**, so one reply settles the
  question instead of three.
* It says **"before I enter anything"**, which puts on record that you did not
  add an unverifiable method — the thing that triggers removal.

Do not attach bank details to the message. They are not needed to answer the
question, and there is no reason to put account numbers into a support system.
Screenshots of the payout form are fine and often help; account numbers are not.

Two things not to say: do not offer to enter details that are not accurate, and do
not ask for an exception to the country match. Support cannot grant one, and the
question you want answered is about the *process*, not a waiver.

Keep the answer. If they say yes to something the help pages say no to, the chat
transcript is the only thing that protects you at payout time.

### If you cannot open a USD account

There is no third option here. Google pays Egyptian merchants by USD wire only;
it will not send EGP, and it will not send to an account outside Egypt unless the
merchant is registered there.

What not to do: someone else's account, a friend's USD account, a foreign
company you do not control. The country and the name both have to match the
payments profile, so this does not fail quietly — it fails by freezing the payout
and putting the developer account under review, after you have already sold
copies.

What to do instead: **sell now, get paid later.** A product can be active and
purchasable with no bank account on the profile; the balance simply sits there
until one is attached and verified — Google confirmed this in writing. §6 has the
order, and *Launching without payments* has the limits, the main one being that
nothing is released below **US$100**.

Money still owed to you does not evaporate immediately — Google holds the
balance on the profile, and adding a valid account later releases it. But this is
not a free loan: Google treats a long-dormant balance as abandoned property and
escheats it to a US state (Delaware, for non-US merchants), after which the only
way to recover it is a claim with that state's unclaimed-property office. So a
short gap is survivable. Parking revenue there for a year is not.

### The one thing that puts the listing at risk

Adding a payout method you cannot verify. Google's rule is that any developer
who **makes money** through Play must have a **verified** payment method, and the
penalty is explicit: *"Developers with unverified bank accounts will have their
developer presence and apps removed from Google Play."* In practice that arrives
as a red banner with a removal date while the account sits in review.

Note what triggers it: *"As soon as you add a form of payment to your developer
account to receive your earnings, you must verify it."* Before you add anything,
there is nothing to verify and nothing to remove. So the safe posture is
precisely the honest one — **do not add the US account to get it out of the way.**
An empty "How you get paid" section is safe; a rejected one is not.

If it does happen, it is recoverable: apps are reinstated once verification
passes, and a removal for this reason is not a ban.

### You do not need the bank account yet

Two different things: **selling** and **being paid**. The payments profile can be
saved while the bank account is still being sorted, and products can be created
and test purchases made in that state. Payouts simply sit until an account is
attached and verified.

So the bank account is the *last* thing that has to be true, not the first. Do
not stall the whole listing on it — and do not put someone else's account in
here to move faster. The country has to match the profile, the name has to match
the bank's record, and a mismatch is how a payout gets frozen and an account gets
reviewed.

**Payout threshold.** Google pays out when your balance passes a minimum, and
then monthly. You will not see anything for the first few sales; a small balance
sits there until it crosses the threshold. That is normal, not a failure.

**Tax.** Google asks for tax information in the same settings area. Egypt has no
tax treaty with the US for Play, so expect US withholding on US sales. Answer
honestly; it is a form, not a trap.

---

## 2. The four products

The game asks Play for four product ids. They must match **exactly** — the ids
are compiled into the app.

| Product id | What it is | What the player gets |
| --- | --- | --- |
| `coins_100` | Starter Pack | 100 coins |
| `coins_500` | Relay Pack | 500 coins |
| `coins_1500` | Deep Water Pack | 1500 coins |
| `multimedia_pack` | The Multimedia Package | every premium choice free, permanently |

### What actually unlocks product creation

Two things, and neither is the bank account:

1. **A payments profile** — name, address, tax. Legal identity only. The "How you
   get paid" / bank section can stay empty and unfinished.
2. **One build uploaded to a track** — internal testing counts. It has to contain
   the Billing library, because Play inspects the bundle before it turns on the
   billing pages. This app declares `com.android.vending.BILLING` and compiles
   `com.android.billingclient:billing:8.0.0`, so it qualifies.

Nothing else. Not production access, not the 12-tester rule, not a verified bank
account. If you are chasing production access because you believe products need
it, that is the trap: production is gated *behind* the testing requirement you
do not want to run, and the products were never gated behind production.

### Creating them

1. Play Console → **Monetise with Play → Products**. Newer consoles show **→
   Products → One-time products**; older ones say **→ In-app products**. Both
   are the same page.
2. **Create product** (or **Create one-time product**).
3. **Product ID**: paste the id from the table. Lower-case, underscores. It
   cannot be changed or reused after this, ever.
4. Title and description — what the player sees. Keep the title short: "Starter
   Pack", not "100 Coins for No Tide Back".
5. Price. Set one price and let Play convert the rest, or price per region.
6. On the new-product screen there is a **purchase option** (Buy, not Rent) and
   a **digital content or service** choice. Choose *digital content*.
7. **Activate.** This is the step that matters. A saved-but-not-active product
   is invisible to the app, and the store sheet will say there is nothing to buy.

Repeat for all four. `multimedia_pack` is the one people forget, and without it
the best-selling item in the game cannot be bought.

### Why the app may still say there is nothing to buy

Play will not serve products until a build has been uploaded to a track. So the
order is: upload a build (§4), *then* the catalogue appears. The store sheet says
"this build has no products on Google Play yet" until then, which is honest
rather than broken.

If the catalogue is still empty with a build uploaded and all four products
active, the usual causes are: a product left in draft instead of active, an id
that does not match the app's string exactly, or the uploading account not being
a licence tester. The payments profile's bank section is *not* one of them.

---

## 3. The licensing key — the one thing you copy into the build

Play signs every purchase. The app checks that signature to know the receipt is
genuine. For that it needs your app's **licensing key**.

1. Play Console → **Monetise with Play → Monetisation setup**.
2. Scroll to **Licensing**.
3. Copy the key. It looks like a long line of letters and numbers, sometimes
   with `-----BEGIN PUBLIC KEY-----` around it. Both forms work.

Then put it where the build can see it, in one of two places:

**On GitHub (for the CI builds):** repository → **Settings → Secrets and
variables → Actions → Variables → New repository variable**, name
`NTB_PLAY_LICENSING_KEY`, paste the key as **one line** (if the console gave it
to you across several lines, join them with no spaces).

Check it before you rely on it:

```bash
python3 tool/check_licensing_key.py
```

It prints `OK: RSA 2048-bit key` and a short fingerprint, or tells you what is
wrong. The build runs the same check and **fails** rather than producing a store
that cannot sell anything.

It is a *variable*, not a secret, deliberately: it is a public key. Publishing it
lets someone verify a purchase, not forge one. Treating it as a secret would make
the builds harder to read for no gain.

**On your own machine:**

```bash
export NTB_PLAY_LICENSING_KEY='<the key>'
tool/build.sh aab
```

**If it is missing, the store closes itself.** Release builds will not grant a
purchase they cannot verify, so the sheet says nothing will be charged rather
than taking money for a pack it must then refuse. That is on purpose — but it
also means a build without the key cannot sell anything. The CI build summary
prints whether the key was found; check it.

---

## 4. The first build, and the free way to test a payment

Never test a payment in a build you uploaded to production. Use licence testing.

### Upload to internal testing

1. Build the AAB: **Actions → Build Android APK → Run workflow**, `build_type:
   aab`. (Or `tool/build.sh aab` locally.)
2. It must be **signed with your release keystore** — Play refuses debug-signed
   bundles. The workflow prints `Signing: DEBUG` in its summary when the keystore
   secrets are missing; if you see that, fix the secrets first
   ([release-signing.md](release-signing.md)).
3. Play Console → **Test and release → Testing → Internal testing → Create new
   release**.
4. Upload the `.aab`, write a one-line release note, save, **review**, **roll
   out**.

### Add yourself as a licence tester

1. Play Console → **Settings → License testing**.
2. Add the Google account on your test phone. Your developer account is added
   automatically, but a *different* account on a second device is not.
3. Choose the response for test purchases: *Licensed* is the normal choice.

### Install and buy

1. On the internal testing page, copy the **opt-in link**, open it on the phone,
   accept, then install from Play.
2. Sign in with Google in the game — purchases are tied to the account.
3. Open the store. Prices should appear, and they should be Play's prices.
4. Buy a pack. The sheet will say it is a test purchase.

### What "success" looks like

Coins appear in the counter within a second or two, the balance survives closing
and reopening the game, and the store stops offering the Multimedia Package once
owned. If coins do not arrive, the purchase was **not** granted — the app leaves
the transaction unfinished on purpose and Play re-delivers it on the next
launch, so a retry does not charge twice.

---

## 5. The rest of the listing (not payments, but it blocks release)

Payments work and the app still cannot be published without these.

### Data safety — the form that needs a deletion route

Play Console → **Policy → App content → Data safety**. What this app actually
does:

| Data | Collected | Purpose | Shared |
| --- | --- | --- | --- |
| Name (Google display name) | Yes | Account management | No |
| Email address | Yes | Account management | No |
| Purchase history | Yes | App functionality | No |
| App activity — game progress | Yes | App functionality | No |

* Encrypted in transit: **yes**.
* Users can request deletion: **yes, in-app**. The path is in the player's own
  dossier, at the foot of the page: **Delete my account** → tick the box → type
  `delete`. It removes the saves, the chat, the coins, the purchase records, the
  profile and the Google sign-in itself.
* Crash reports carry a scene key and a thread id — never a name, an email or an
  account id. Worth saying so if the form asks what is in diagnostics.

### Privacy policy

A URL that opens **without signing in**. It can be a page on GitHub Pages, a
Notion page set to public, a Google Doc published to the web. It must name the
studio, say what is collected, say how to delete it, and give a contact address.

**The text is written: [`privacy-policy.md`](privacy-policy.md).** Two blanks to
fill before publishing — the date and a support email.

**Publish it on the studio site, not GitHub Pages.** `eyeswatching-games.pp.ua`
already exists and is already in the store listing as the developer website, so
putting the policy on the same domain means one consistent identity rather than
a `github.io` URL that looks like a different outfit. Any of these work:

* `https://eyeswatching-games.pp.ua/privacy.php` — matches the existing
  `game.php` / `games.php` pattern.
* `https://eyeswatching-games.pp.ua/privacy-policy.html` — static file.

**Status: both pages are live.** `privacy-policy.php` and `delete-account.php`
were deployed and verified reachable over HTTPS without sign-in. Paste:

* Privacy policy URL → `https://eyeswatching-games.pp.ua/privacy-policy.php`
* Deletion URL → `https://eyeswatching-games.pp.ua/delete-account.php`

The files that produced them live in `site/`. If the live pages ever drift from
`site/`, the live pages win — update `site/` from them, not the other way round.

**One page containing both is fine — but the deletion route has to exist as its
own URL.** A policy page that mentions deletion in a section does not satisfy
Play's *account deletion* requirement; the Data safety form has a **separate
field for a deletion URL**, and reviewers click it. A section anchor
(`privacy-policy.php#deletion`) may be accepted or may be rejected depending on
the reviewer, so the reliable option is a second PHP file that reuses the
policy's header and footer and contains only the deletion instructions.

If a second page is genuinely not possible, the anchor is worth trying — but
treat it as a coin flip, and know that a rejection there costs a review cycle,
not just an edit.

The in-app route is what earns "yes, in-app" on the form. The URL is what covers
the person who has already uninstalled, which is the case the form is really
probing.

Whatever you publish, open the URL in a private window before pasting it into
Console. A page behind a sign-in is the most common reason this field is
rejected — and check it over `https`, since the site must serve the policy over a
secure connection for Play to link it.

### Debug symbols

Play says this on upload and it is safe to ignore for now:

> This App Bundle contains native code, and you've not uploaded debug symbols.
> We recommend you upload a symbol file...

**What it means.** Most of the game's logic is Dart, compiled into `libapp.so` —
which is native code. When a release build is made, the *names* of functions and
line numbers are stripped out of the shipped binary to make it smaller. The
stripped names live in a separate symbol file. If you give Play that file, it can
turn a crash's raw memory addresses back into function names and line numbers.

**What it costs you to ignore it.** A crash that happens *inside* Flutter's
engine — rendering, the Dart VM itself — shows up in Play Console's Android
Vitals as addresses with no names. A crash in *game code* is a Dart exception,
and Dart exceptions go to Crashlytics with a real Dart stack trace, the scene
key and the thread id, symbols or no symbols. Since the game is Dart and the
engine is Google's, the unsymbolicated case is the rarer one and the less
actionable one.

**Why this project has none.** `android/app/build.gradle` sets
`ndk { debugSymbolLevel "none" }`, and `tool/build_aab.sh` knowingly tolerates
Flutter's upstream "failed to strip debug symbols" regression so that a valid
bundle is not thrown away over a post-build check. Turning symbols on means
changing `debugSymbolLevel` to `"symbol_table"` — which also changes what the
build script has to tolerate, so it is not a one-word change.

**When to do it.** Not before the closed test. Do it if Android Vitals starts
showing native crashes you cannot act on, and then as its own small change with a
build to prove it.

### Google sign-in: the SHA-1 that has to match

The item most likely to be missed, because **nothing in the build fails when it is
wrong**. Sign-in fails on the device with a `PlatformException` and looks like a
bug in the game.

`android/app/google-services.json` contains exactly **one** Android OAuth client,
bound to a single certificate fingerprint — currently `8aa5d6c6…`. Play only lets
an app sign in if the SHA-1 presented by the *installed* app matches a client in
the Firebase project. With Play App Signing, Google re-signs every install with
**Play's** key, so the certificate on a tester's phone is the Play app-signing
certificate, not the upload key in `ANDROID_KEYSTORE_BASE64`. If the config only
knows your upload key, the testers' sign-in fails.

The order that avoids it — the fingerprint cannot be copied until a bundle exists
in Console:

1. Create the app in Play Console with package `com.eyeswatchinggames.no_tide_back`
   and upload one bundle, so Play generates its app-signing key.
2. **Setup → App signing** → copy the **SHA-1 certificate fingerprint**.
3. Firebase console → project `no-tide-back` → Project settings → Your apps →
   the Android app → **Add fingerprint**. Add the upload-key SHA-1 too, so
   internal builds and Play-signed builds both work.
4. Download the refreshed `google-services.json` and replace
   `android/app/google-services.json`. **Commit it** — it is not a secret.
5. Rebuild. The Firebase plugin reads this file at build time, so the running app
   does not change until a new bundle is uploaded.

If you enable Play App Signing, the app-signing key cannot be changed later
without a support request — copy the fingerprint, do not guess it.

#### When sign-in still fails after adding the fingerprint

The message names the SHA-1, which is right for the symptom and misleading for
the cause. Four things have to be true, and they are not the same thing:

1. **The installed app must be signed by a fingerprint Firebase knows.** Check
   which install you are testing: the Play one, or an APK sideloaded from an
   earlier run. A sideloaded build carries the *upload* key, so it fails even
   when Play's fingerprint is registered. Uninstall both, install only from the
   closed-test link, and retry.
2. **The config must be in the build you installed.** `google-services.json` is
   read at build time. Editing it and uploading a bundle does nothing until a
   *new* bundle containing that edit is built and rolled out. Confirm the app
   version on the device is the one whose run used the new file.
3. **The Google Cloud OAuth client must still match.** Firebase's fingerprint
   entry drives the service config, but the sign-in itself is validated against
   the Android OAuth *client* in the Cloud project (`APIs & Services →
   Credentials`, project `no-tide-back`). If that client is restricted or was
   recreated, a correct fingerprint set still fails.
4. **Play may re-sign twice.** With Play App Signing there is an *app signing
   key* and, when you upload your own keys, a separate *upload key*. Copy the
   fingerprint from **Setup → App signing** — the one labelled app signing
   certificate — not from a certificate page that shows the upload key.

**Read the right block.** The App signing page has two certificate blocks with
near-identical buttons, and picking the wrong one produces a fingerprint that is
real, registered, and useless for verifying Play installs:

| Block | What it is | Needed for |
| --- | --- | --- |
| **App signing key** → Classical key | the current key Play signs with | Firebase (Android 13–16) |
| **App signing key** → Post-quantum key | ML-DSA-65 half of the pair | Firebase (Android 17+) |
| **Upload key** | *your* keystore | signing the bundle, and sideloaded builds only |

The **Upload key** block is the trap: it looks like the important one and its
fingerprints legitimately match a sideloaded build, which then signs in fine.
A sideload working proves nothing about Play.

Three further checks on that page:

* **Install base** under the app signing key is the share of *installs* Play has
  moved to that key. A new key shows `0.0%` for days; it is not the share of
  devices that can verify it. `Previous app signing keys` reveals how recently
  the current key took over.
* **Digital Asset Links JSON** further down contains the **SHA-256 of the app
  signing key**. That is a free, unambiguous way to identify which key is
  current: compare it with the SHA-256 the app prints.
* **Copy all certificate fingerprints** copies every one of them at once, which
  is a faster way to fill Firebase than copying four values by hand.

**Quantum-ready hybrid signing changes the count.** New apps are enrolled by
default, and then **Setup → App signing** lists a *classical* key and a
*post-quantum* key — and Play's own help says to register fingerprints for
**three** keys: the new classical key, the post-quantum key used on Android 17+,
and the older classical key that Android 16 and below still verify with. A user
report on a Play-installed build shows the *post-quantum* SHA-1 being the one the
device presents, which is why registering only the "classical key SHA-1" fails.

So with hybrid signing the list to register in Firebase is:

| Key | Where it comes from |
| --- | --- |
| Upload key (SHA-1, SHA-256) | your keystore — the one in the build summary |
| App signing key, classical | Play Console → App signing |
| App signing key, **post-quantum** | Play Console → App signing, second section |
| Deployment certificate, if offered | *Download certificates* on the same page |

**Download certificates** on that page gives a ZIP of three DER files:

| File | What it is |
| --- | --- |
| `hybrid_classical_cert.der` | classical half of the hybrid pair (Android 13–16) |
| `hybrid_pqc_cert.der` | post-quantum half (Android 17+), hence the larger file |
| `deployment_cert.der` | the certificate Play actually distributes with |

Each one's fingerprint is computed from the DER, not from a keystore. The
simplest route needs no computer: open the `.der` in a *certificate viewer* app
from Play (search "certificate viewer"), which shows the SHA-1 as
`AA:BB:CC:…`. Or, with a computer:

```sh
openssl x509 -inform der -in hybrid_pqc_cert.der -noout -fingerprint -sha1
openssl x509 -inform der -in hybrid_pqc_cert.der -noout -fingerprint -sha256
```

Certificates are public — they contain no private key — so sharing them is safe.
The reliable way to find the one your device actually uses: install from Play,
fail a sign-in, and read the certificate list the app now prints. It cannot be
guessed from the console, because which key verifies depends on the Android
version of the device.

Four fingerprints can legitimately be registered: upload key, Play app signing
key, and the debug key if a debug build is ever installed. Their base64 form (the
`client_id` line in a regenerated config) is what Firebase actually emits:

```
1bf655d74655825d0bed52529335c84d8e747c0b  ->  1CDZt7IpWaX1VmgVfJbHhDVDc2o=
8aa5d6c6f9cf525037c26f4af66e321cfe5fbe6b  ->  aPv5ouQBe4PrfCDzEm0PnuUKbw8=
```

**A fifth cause, and the one that survives the other four: the Google Sign-In
plugin version.** `pubspec.yaml` pins `google_sign_in: ^6.2.1`. From Google Play
Services 24.x, Google deprecated the legacy `requestIdToken` flow that plugin
version uses. The symptom is exactly this: `sign_in_failed` with status `10`, on
a correctly configured project, with the right fingerprints, on the right build.
Nothing about the app's configuration is wrong and no amount of fingerprint work
fixes it.

The check is one line in the log:

```
adb logcat | grep -iE "sign_in_failed|Auth.GOOGLE_SIGN_IN_API|12500|10:"
```

A message mentioning the legacy API, or `12500`, means the fix is a plugin
upgrade to `google_sign_in: ^7.x` — which changes the API (`GoogleSignIn.instance`,
`initialize()`, `attemptLightweightAuthentication()`), not just the version
number.

**That migration is done** (`game_store.dart`): singleton plus a once-only
`initialize()`, `authenticate()` instead of `signIn()`, a synchronous
`authentication.idToken`, and `GoogleAuthProvider.credential(idToken:)` without an
access token — v7 deliberately keeps the access token out of the authentication
result, and Firebase does not need one. Failures are mapped from
`GoogleSignInExceptionCode` instead of string-matching "10", because v7 replaced
platform codes with typed ones.

**One v7 requirement that is easy to miss:** Android's Credential Manager needs a
**web** OAuth client id as `serverClientId`, and it reads it from the
`oauth_client` entry with `client_type: 3` in `google-services.json`. This project
has exactly one such entry, so omitting the argument works. If that entry is ever
removed, sign-in fails with `clientConfigurationError` even though every SHA-1 is
registered.

### A fingerprint added in Firebase does not need a new build

`google-services.json` carries **OAuth client IDs, API keys and the hashes that
were registered when it was generated** — Play Services sends the *live* SHA-1 of
the installed APK to Google at sign-in time. Firebase's fingerprint list is read
server side. So:

* adding or fixing a fingerprint in Firebase → **no rebuild**, the same AAB works
  on the next launch;
* replacing `google-services.json` → **requires a rebuild**, because the client
  IDs are compiled in. If the file changed, the currently-installed build still
  contains the old IDs.

This is why "I added the fingerprint and it still fails" is usually the wrong
build being tested — not the fingerprint being wrong. Firebase does *not* rewrite
`google-services.json` when a fingerprint is added, so re-downloading it after a
fingerprint change returns a file with the same `certificate_hash` values.

If the app still reports the error after all of the above, capture the real
exception:
`adb logcat | grep -i "sign_in_failed"`. `GoogleSignIn` puts the underlying
Play Services failure in `error.details`, and the app's message deliberately
replaces it with advice — so the log is the only place the true code appears.

### The rest

* **Content rating** — horror themes, threat, no sexual content, no gambling.
* **App access** — the game needs a Google sign-in; say so and why.
* **Target audience** — the rating follows the questionnaire, so answer it as the
  game actually is, not as you would like it to be rated.
* **Screenshots** — `docs/store-graphics/`, `phone-1` first.
* **Say it is episodic** in the short description. Episode 1 is the whole of what
  ships; that is the format.

### The 12-tester rule — this is the gate

The account is **personal**, so this applies: Play will not publish the game
publicly until a **closed test has had 12 testers opted in for 14 continuous
days**, and a production application has been approved. There is no setting, no
track, and no console option that bypasses it. Production simply stays closed.

Do not try to solve it by converting to an organization account. That needs a
registered company, a D-U-N-S number, and a business account in the company's
name — none of which exist here — and it means a new payments profile and fresh
verification, so it is slower than 14 days, not faster.

**The only check worth doing first:** in Play Console, open **Dashboard**. If
there is no **Apply for production** button, the rule applies and is unmet. If
the button is there with the criteria met, the account predates the rule and the
gate is already open.

#### The 14 days are waiting, not work

| When | What happens |
| --- | --- |
| Day 0 | Finish app setup (data safety, privacy policy, content rating, screenshots, app access). A closed test cannot start before this. |
| Day 0 | Upload the release AAB to **closed testing**, publish, share the opt-in link. |
| Day 0–14 | Testers opt in, install from Play, open the game. 14 days are counted per tester, continuously. |
| Day ~7 | Ship a **version-code bump** with one real fix. The application asks what you changed, and "nothing" is a weak answer. |
| Day 14 | Everyone still opted in? Apply for production on the Dashboard. |
| +≤7 days | Google reviews the application and emails the account owner. |

So the fastest realistic path is **about three weeks**, most of it calendar time.
Nothing in the payments setup needs to wait for it — §2, §3 and §4 are all
independent of production access, so do them during the 14 days.

#### What counts, and what does not

* **Opted in, not invited.** Being on the tester email list does nothing. Each
  person opens the opt-in link and enrols. This is why "I told twelve people"
  fails and "twelve people clicked" passes.
* **Internal testers do not count.** Someone opted into internal testing is not
  eligible for a closed test until they opt out. Do not put the same people on
  both tracks.
* **Continuous, and measured when you apply.** Twelve who joined on day one and
  left on day ten fail. Someone who opts out and back in restarts their own 14
  days.
* **Engagement is reviewed.** "Testers were not engaged" is a named reason for
  refusal. Testers need to actually open the game, not just install it.
* **Real accounts, real devices.** Not emulators, not newly made accounts that
  exist only for this.

Recruit **more than 12** — one dropout on day 13 empties that slot. The rule
applies once per app, not per update. And it gates *production only*: the closed
track itself, the four products, and licence-tester purchases all work without
it, so the game can be fully exercised before the gate opens.

---

## 6. The order to do all of it

The bank account is **last**, not first. Everything below it works while the
payout route is still being sorted.

1. Release keystore secrets, then build and upload an AAB to internal testing
   (§4). Nothing else can start before a build exists.
2. Create the payments profile — legal name, address, tax. The bank account can
   wait; leaving it empty does not block the product pages.
3. Create and **activate** the four products (§2).
4. Copy the licensing key into the GitHub variable, rebuild (§3).
5. Licence testing + install from the opt-in link + one real test purchase (§4).
   Your own purchases are test purchases, so nothing is charged and nothing has
   to be paid out yet.
6. Firestore rules: `firebase deploy --only firestore:rules`. Rules are deployed
   to the Firebase project, not bundled in the APK. The checked-in rules permit
   the account-deletion sequence (clear content, delete `players/{uid}`, then
   clear `purchases` and `purchaseFailures`); deploy them before release.
7. Data safety, privacy policy, content rating, screenshots (§5).
8. Closed test: publish to **closed testing**, 12+ testers opted in, 14
   continuous days, ship one update mid-test (§5). Apply for production on day
   14; review usually answers within a week. This is the long pole — start the
   clock as early as the listing allows, and do steps 2–6 while it runs.
9. **The USD bank account**, whenever it exists. Add it, verify it, and payouts
   start with the next monthly cycle. Nothing already published has to change.

### Launching without payments

If the account is not ready when the game is, what follows applies to a launch
with nothing for sale — the free-app case. Google has confirmed that selling with
no payout method attached does **not** get the app removed, so this is a choice
about revenue, not a choice forced by risk.

**Selling is not the same gate as being paid.** A product that is active can be
bought with no payout method anywhere on the account: Google takes the money and
owes it to you on the profile. What the missing bank account blocks is the money
leaving Google, not the player being charged and not the purchase granting coins.

So in-app purchase **can ship before the $50 exists**, and the whole purchase
path can be proved for free with a licence tester (below) — a test purchase is
not charged, needs no payout method, and exercises the same code a real one does.

What it does not stay free of: Play requires a merchant developer to hold a
*verified* payment method, and it chases that. The failure to avoid is not "an
empty payout section", it is "a payout section with an account that cannot be
verified" — see *The one thing that puts the listing at risk*.

**Google was asked this directly and answered no removal**: the app is not
removed for lacking a payout method, the balance accumulates, and disbursement
waits until an Egyptian account is added and US$100 is reached. That is the
permission to launch and sell while the bank situation is unresolved — with the
caveat above, and with two rules that avoid the actual trigger:

* **Do not add the WorldFirst account.** Google has said it cannot be used, and
  entering it would create precisely the "added but unverifiable" state that
  triggers review.
* **Add nothing until an Egyptian account exists.** An empty section is safe by
  Google's answer. A rejected section is not.

The two honest options for a launch where nothing can be sold yet are:

* **Launch free and keep it free** until the USD account exists. Episode 1 is
  complete without purchases; the premium branches are the part that stays shut.
* **Launch free, then switch on the products** the day the account verifies.
  Products can be activated on an app that is already live, and the app asks
  Play for its catalogue every time the store sheet opens. Nothing needs
  re-uploading.

What it costs: the Multimedia Package and coin packs earn nothing until then.
What it does not cost: the listing, the review, the 14-day test, or a re-upload
later.

### Proving the purchase path for nothing

Before trusting any of the above, spend zero and find out. A licence tester's
purchase is not charged, so this whole sequence costs nothing and needs no payout
method:

1. Payments profile created, bank section empty.
2. Build uploaded to a track (internal is enough).
3. Four products created and **activated**.
4. Licensing key copied into `NTB_PLAY_LICENSING_KEY`, rebuilt. Without it the
   app refuses every purchase by design — that is the one genuinely required
   free step, and it is a clipboard, not a purchase.
5. Your account added under **Settings → License testing**.
6. Install from the opt-in link, tap a coin pack. The sheet should show a price,
   complete as a **test order**, and the coins should arrive.

If step 6 completes with no bank account attached — which it should — then
"in-app purchase without $50" is settled for your account, and the only thing
left on the money side is collecting it later.

### What a launch with nothing for sale does to the episode

If instead you ship with no active products, three nodes are coin-gated and
nothing else is, and the store has nothing to sell:

| Script | Node | Cost |
| --- | --- | --- |
| `episode_01_part_1.ntb` | `c006_prem` | 15 coins |
| `episode_01_part_2.ntb` | `c013_boost` | 10 coins |
| `episode_01_part_3.ntb` | `c024_prem` | 20 coins |

With no purchases possible, `canUnlockChoice` is false for all three and the
player is shown the store sheet when they pick one. The episode still finishes —
`test/episode_playthrough_test.dart` asserts a free run completes, files the
Multimedia sample, and is told the rest is locked — but those three branches are
dead ends for every player, forever.

**The thing to fix before shipping free:** do not advertise a catalogue that will
never exist. In a build with no licensing key the sheet already refuses to charge
and says so (`store_modal_sheet.dart`, the "this build cannot confirm a purchase"
notice), but the locked-choice notice still says *"needs N more coins"* and
*"owning the Multimedia Package makes every premium choice free"* — a pitch for
something nobody can buy. Pick one and make the copy match:

* **Keep it paid, later** — hide the store entry points and reword the locked
  notice to say the choice is unavailable in this version. Nothing is promised,
  nothing dangles.
* **Open it up** — treat the episode as free-to-play: the player already owns
  `multimediaUnlocked`, the three branches play, and there is nothing to sell
  until Episode 2. Decide this deliberately, because content given away once
  cannot be sold later.

---

## 7. When something is wrong

| What you see | What it means |
| --- | --- |
| Store says "no products on Google Play yet" | No build has been uploaded to a track yet, or the products are not **Activated**. |
| Prices show, but every buy button is disabled | The build has no licensing key. Rebuild with `NTB_PLAY_LICENSING_KEY` (§3). |
| "This copy came from … where purchases are not available" | The APK was sideloaded or installed from a store that is not Play. Install from the Play opt-in link. |
| Purchase sheet opens, payment completes, no coins | The receipt did not verify. Check the licensing key came from *this* app's Play entry, and check `logcat` for `PlayVerifier: refusing`. |
| "This copy has no catalogue" in the store header | Play has not returned the product catalogue. Products inactive, or the app version being tested is older than the products. |
| Account deletion says the server refused | Firestore rules are not deployed. Run step 6. |
| Account deletion asks you to sign in again | Google requires a recent sign-in to delete an account. Sign in, then delete again. |

## 8. If you later want server-side verification

Selling nothing that a forged receipt could hurt? Then the current setup is
enough, and this section can be ignored.

If sales become large enough that a cracked APK matters, the fix is to check
purchase tokens against Play's Developer API instead of the local signature. That
needs a Cloud Function, which needs the Firebase Blaze plan, which needs a card
that can take recurring USD charges from an Egyptian bank — not a prepaid or
virtual card, both of which Google refuses. The reasoning is written out in
[payments.md](payments.md). Nothing in the current code has to be thrown away to
do it later: the purchase object already carries the token, the raw JSON and the
signature a server would need.
