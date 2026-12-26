# Episode 2 localization — translation notes (DE / FR)

Transcreation of Episode 2 Parts 1–4 into German and French, shipped as
`assets/scripts/episode_02_part_N.de.ntb` / `.fr.ntb` beside the EN
canonicals, wired in `AppConfig.localizedEpisodeScripts` (episode 2) so
`allScriptsForLocale` serves them with per-episode EN fallback. Same
parser, same node ids; structural parity is gate-enforced by
`tool/script_parity.py` (CI job `script-parity`, currently green 16/16
files across Episodes 1–2).

How it was made: per-node worksheets (`locwork/de2_p1.py` …
`fr2_p4.py`, the transcreation record) applied with `locwork/tools.py`,
then parity-verified per part (P1 746/746, P2 684/684, P3 504/504,
P4 577/577 lines, DE and FR). Two `tools.py` generalizations were needed
and are part of this change: bare `@add_evidence ev2_…` refs (no
`id="…"`, no display text) pass through unchanged, and bare
`@audio file=…` refs (no `id`/`caption`) likewise pass through.

Voice bible applied from node one — including the corrected Beatrice
register (see below); no Ep2 line needed a post-hoc register patch.

## Glossary — reuse first, coinages logged

Reused exactly from Episode 1 (shipped terms, never re-coined):
mole = DE `Maulwurf` / FR `la taupe`; Sub-Level B = `Unterebene B` /
`sous-niveau B`; west column/pillar = `Westsäule` / `colonne ouest`;
relay = `RELAY` / `RELAIS`; coins = `Münzen` / `pièces`; pipes =
`die Rohre` / `les tuyaux`; locker = `Spind` / `casier`; dresser =
`Kommode` / `commode`; southwest inlet = `Südwestbucht` /
`anse sud-ouest`; south cove = `Südbucht` / `crique sud`;
Ep2 title = `Nebenwirkungen` / `Effets secondaires`;
hacking/decryption system copy unchanged (`HACKING-TOOL:` /
`OUTIL DE PIRATAGE :`).

New terms introduced by Episode 2 (consistent across all four parts):

| Concept | DE | FR |
|---|---|---|
| keycard log | `Schlüsselkarten-Log` / `Schlüsselkartenprotokoll` (thought) | `journal de la carte d'accès` |
| keycard ID / clone | `Karte 0417` / `Klon` | `carte 0417` / `clone` |
| genome match / report | `Genommuster-Treffer` / `Genommuster-Bericht` | `match génome` / `rapport de match génome` |
| crash file | `Unfalldatei` | `dossier de l'accident` |
| evidence wipe | `Beweis-Löschung` / `Löschung` | `effacement des preuves` / `effacement` |
| frame (verb/noun, the sting) | `Frame` / `framen`, `geframt` | `montage`, `piégée` |
| jammer / signal interference | `Jammer` / `Signalstörung` | `brouilleur` / `interférence de signal` |
| typing indicator | `Tipp-Anzeige` | `indicateur de frappe` |
| recorder / waveform | `Rekorder` / `Wellenform` | `enregistreur` / `onde` |
| harbour town / dock | `Hafenstadt` / `Steg` | `ville portuaire` / `quai` |
| service corridor/stairs/hall | `Dienstkorridor` / `Diensttreppe` / `Diensthalle` | `couloir de service` / `escalier de service` / `hall de service` |
| compound | `Gelände` | `complexe` |
| journal / notes (Jessica's) | `Tagebuch` / `Notizen` | `journal` / `notes` |
| voice note / recording | `Sprachnachricht` / `Aufnahme` | `note vocale` / `enregistrement` |
| connection lost | `Verbindung verloren` | `Connexion perdue` |

## Register map (per character, per language)

- **Beatrice** — informal scalpel, as corrected in Episode 1: du/tu,
  entirely lowercase, clipped declaratives, minimal punctuation,
  `jess` stays `jess`. Vocabulary stays clinical (marker order, file
  names, counts); the contempt/precision is in the brevity. No teen
  SMS abbrevs, no exclamation energy, no warmth — she must not
  converge on Chloe. Ep2 anchor: DE `labor-dateien legten das genom
  unter meinen namen, meine forschung, mein code, meine datei` /
  FR `les fichiers du labo ont mis le génome sous mon nom, ma
  recherche, mon code, mon fichier.`
- **Kathy** — flat protocol lowercase; apologetic run-ons when she
  confesses (`ep2_p2_m042`, `ep2_p3_m005–m006`); cut-offs truncate at
  the same beat as EN. Her Ep2 arc (protector turn, "i'm finding
  her") stays flat — resolve in cadence, not volume.
- **Kai** — laconic, subject-dropping, `u`/`ur` kept as du/tu
  brevity in DE/FR (`text mich jede stunde` / `je te texterai chaque
  heure`). Family beats (Leo) stay plain.
- **Maya** — soft/warm, understated; her Part 3 secret (parents'
  crash, B.H.) is told in full, quiet sentences — no melodrama added.
- **Abigail** — breathless lowercase run-ons, no sentence breaks
  added beyond EN; hallucination sequence (Part 2) keeps DE/FR
  fragments at the same beats.
- **Chloe (sister)** — real SMS register: DE lowercase + `??`, FR
  `stp`/`t'as`/`mdr`, never expanded or polished.
- **Mom** — warm full sentences (`Schatz` / `trésor`), the only
  character who writes complete, unhurried prose.
- **Jessica** (voice recording, quoted by Kathy) — fragments kept
  fragmented: DE `die tür ist nicht die tür` / FR `la porte n'est
  pas la porte`.
- **Player choices** — second-person SMS-plain (du/tu); FR avoids
  gendered participles for the player. System copy short and flat.

## Length audit

Lines >1.20× EN length (DE / FR), of 1,122 measured per language:
P1 135/164, P2 131/147, P3 75/107, P4 81/99. EN's telegraphic
lowercase style inflates most in DE/FR; worst outliers (>1.55×) were
trimmed in P3/P4 worksheets. No line was allowed to change meaning
for length; structural parity is unaffected by text length.

## Open decisions (do not block)

1. **Display names stay EN.** `@character name/status` and
   `@notification sender` ("Chloe (Sister)", "Mom") are not localized
   — the parity gate forbids drift outside display-text attrs.
   Localizing needs a gate relaxation for `sender` only.
2. **Episode title metadata stays EN.** `@metadata title="No Tide
   Back - Episode 2: Side Effects"` is identical in DE/FR files,
   under the same decision as (1). The in-engine end title *is*
   localized: DE `ENDE VON EPISODE 2: NEBENWIRKUNGEN` /
   FR `FIN DE L'ÉPISODE 2 : EFFETS SECONDAIRES`, and the achievement
   `ach_ep2_clear` follows the Ep1 pattern.
3. **FR caption/message times** use `22 h 15` style; EN numeric
   `@environment time=` anchors stay byte-identical (gate-enforced).
4. **No new voice question arose in Ep2** — the corrected bible
   covered every Ep2 speaker, including Mom's Part 4 interlude and
   the secret-relay scenes. Nothing was flagged mid-run.
