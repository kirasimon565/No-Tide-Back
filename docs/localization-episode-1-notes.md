# Episode 1 localization — translation notes (DE / FR)

Transcreation of Episode 1 Parts 1–4 into German and French, shipped as
`assets/scripts/episode_01_part_N.de.ntb` / `.fr.ntb` beside the EN
canonicals. Same parser, same node ids; a locale episode falls back to EN
per-episode until localized (Episode 2 is EN-only for now, by design —
localization resumes after voice-bible approval).

How it was made: per-node worksheets (`locwork/de_p1.py` … `fr_p4.py`)
applied programmatically to the EN files with `locwork/tools.py`, then
verified by `tool/script_parity.py` (now a CI job). Three passes per file:
translate with source visible → redraft source-hidden → read-aloud trim.

Structural parity (gate-enforced, currently green 8/8 files): identical
node ids/order, speakers, delays, choice graph, costs, trust deltas,
flags, media refs. Only display text differs. Numeric `@environment
time=` anchors (e.g. `11:24 PM`, caption times `21:47`/`22:03`) are
byte-identical; prose time labels are localized.

## Glossary — reuse first, coinages logged

Reused exactly from shipped UI/subtitle strings (never re-coined):
mole = DE `Maulwurf` / FR `la taupe`; Sub-Level B = `Unterebene B` /
`sous-niveau B`; west pillar = `Westsäule` / `colonne ouest`; relay =
`RELAY` / `RELAIS`; coins = `Münzen` / `pièces`; pipes = `die Rohre` /
`les tuyaux`; multimedia package = `Multimedia-Paket` / `pack multimédia`;
sector four = `Sektor Vier` / `Secteur quatre`.

New coinages introduced by these scripts (consistent across all four parts;
please ratify or replace before Episode 2):

| Concept | DE | FR |
|---|---|---|
| hacking tool | `HACKING-TOOL` | `OUTIL DE PIRATAGE` |
| decryption tool | `Entschlüsselungstool` | `outil de déchiffrement` (system copy) |
| frame (video frame) | `Frame` (loanword) | `image` |
| corruption (file) | `korrupt` / `beschädigt` | `corrompu` |
| gurney | `Trage` | `brancard` |
| southwest inlet | `Südwestbucht` | `anse sud-ouest` |
| south cove | `Südbucht` | `crique sud` |
| main gate | `Haupttor` | `portail principal` |
| chained | `angekettet` | `enchaîné` |
| locker | `Spind` | `casier` |
| dresser | `Kommode` | `commode` |
| desk log | `Empfangsprotokoll` | `journal de l'accueil` |
| keypad/code door | `Codetür` | `porte à code` |
| wristband (red) | `Armband` | `bracelet` |
| voicemail | `Mailbox` | `messagerie` |
| the contract (Ep1 title) | `Der Vertrag` | `Le Contrat` |
| side effects (Ep2 title, stinger) | `Nebenwirkungen` | `Effets secondaires` |

## Register map (per character, per language)

- **Beatrice** — informal, matched to EN (corrected after first review):
  du/tu, entirely lowercase, clipped declaratives, minimal punctuation,
  "jess" stays "jess" (`ein röhrchen jess. vor sechs monaten.
  lieferantenetikett, nicht meins.` / `un flacon jess. y a six mois.
  étiquette fournisseur, pas la mienne.`). Vocabulary stays clinical —
  exact counts, labels, citations — because the contempt is in the
  brevity, not in slang. She must not converge on Chloe: no teen SMS
  abbrevs (no `stp`/`gn8`), no exclamation energy, no warmth. Beatrice is
  a scalpel with the caps lock off; Chloe is the enthusiastic teenager.
  Numbered precision kept verbatim (`Zwölf. Nicht klein.`).
- **Jessica** — exact numbers and mid-sentence correction preserved in both
  languages; fragment rhythm intact (`Zuletzt zwölf Röhrchen zu wenig.
  Zwölf.` / `…douze flacons en moins. Douze.`).
- **Abigail** — breathless lowercase run-ons, no sentence breaks added;
  DE dropped articles, FR dropped words (`j’ai vu ce que j’ai vu par la
  fente de la porte je te jure…`).
- **Maya** — soft, warm, understated; deadpan kept dry in both languages
  (`ladegerät ist hier handy nicht` / `le chargeur est là le téléphone non`).
- **Kai** — laconic: subject dropped in DE (`nur lichter maya hab
  niemanden gesehen`), FR clipped to `que des lumières… j’ai vu personne`.
- **Kathy** — flat protocol voice; long apologetic run-ons stay run-ons;
  cut-off final text (`…ich schreibe der sicherh—` / `…je textote à la
  sécu—`) truncates at the same beat as EN.
- **Chloe** (`sister`) — real SMS register, never expanded: DE lowercase,
  dropped articles, `??` clusters; FR `stp`, `t’as`, `mdr`, dropped words.
  DE swears where EN swears (`Scheiß verschwommen` for "blurry as hell");
  FR `péter un câble` for Jessica "snapping".
- **Mom** — full sentences, warm capitals (`Sag Bea, sie soll bitte etwas
  essen.` / `Dis à Bea de manger quelque chose s’il vous plaît.`); DE
  `Schatz`, FR `ma puce`.
- **Player choices** — second-person, SMS-plain (DE du / FR tu), no
  third-person instructions. FR player-address avoids gendered participles
  where the player's gender is unknown (reconstructions like `ta tête a
  l’air vraiment fatiguée`, `…que t’es debout…`); DE needs no such
  workaround.
- **System/tool copy** — DE caps tool tag `HACKING-TOOL:`; FR `OUTIL DE
  PIRATAGE :` (French colon spacing). Package notices localized per part.

Calibration example (from the brief): EN "Keep Maya out of it for now."
→ DE `Maya bleibt vorerst außen vor.` — no calque, same function.

## Idiom / joke substitutions (selected, with why)

- "blurry as hell" → DE `Scheiß verschwommen`, FR `Flou à mort` — intensity
  matched with native swearing, not sanitized, not amplified.
- "jess snaps over tiny details" → DE `Jessica rastet über Kleinigkeiten
  aus`, FR `Jessica pète un câble pour des détails minuscules` — native
  idiom for losing it; literal renders would be translationese.
- "punched-in"/keypad door → DE `Codetür`, FR `porte à code` — concept
  coined once, reused everywhere.
- "desk log" → DE `Empfangsprotokoll`, FR `journal de l’accueil` — avoids
  calquing "desk".
- Caption pattern `<Place> — <detail>` kept (`Kathys Schreibtisch —
  Schlüssel und eine Tasse Tee`); times inside captions (`21:47`, `22:03`)
  stay numeric in DE, localized spacing in FR (`21 h 47`) — flagging this
  one: FR caption times use French format; tell me if byte-identical times
  are required there too.

## Length deviations

Cap was ~+20% over EN per line. After the Beatrice register correction
(du/tu, lowercase), the Part 1 Sie/vous growth cleared almost entirely:
audit counts (>1.20×) are now near-uniform across parts — P1 DE 26/341,
FR 29/341; P2 DE 26, FR 27; P3 DE 26, FR 28; P4 DE 26, FR 26 (the residual
flags are mostly DE compounds on very short lines, where ratios inflate).
No line was allowed to grow into a sentence where EN is a jab.

## Open decisions (not yet localized — need your call)

1. **Display names**: `@character name/status` and `@notification sender`
   (e.g. "Chloe (Sister)", "Mom") are currently identical to EN in the
   locale files — the parity gate forbids sender drift. Localizing them
   (e.g. DE `Mama`, FR `Maman`) means relaxing the gate for `sender` only.
   Left untouched pending decision.
2. **FR caption times** (`21 h 47` vs byte-identical `21:47`) — see above.
3. ~~Kathy's cut-off `la sécu—`~~ — resolved: FR now reads
   `je textote à la séc—`, matching EN's truncation point unambiguously.

## Coverage

Episode 1: DE 4/4 parts, FR 4/4 parts, parity green. Episode 2: EN only
(fallback), awaiting approval of this voice bible before transcreation.
