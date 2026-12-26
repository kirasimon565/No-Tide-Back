# Episode 1 — back-translation audit (DE → EN / FR → EN)

Literal back-translations of a representative audit set, so semantic or
voice drift can be checked line by line. Where a back-translation reads
flat but the target line is idiomatic, the note says what was sacrificed
and what was gained. Node ids refer to the EN canonicals.

---

**1. `m046a_13` — Jessica (the vial dispute)**
EN: “Last time, twelve vials off. Twelve. That's not small.”
DE: “Zuletzt zwölf Röhrchen zu wenig. Zwölf. Nicht klein.” → BT: “Lately twelve little tubes too few. Twelve. Not small.”
FR: “La dernière fois, douze flacons en moins. Douze. C’est pas rien.” → BT: “Last time, twelve flasks fewer. Twelve. It's not nothing.”
Note: BT reads fine but not identical — “Röhrchen/flacons” are the natural lab-container words in each language (no shipped term existed). Gained: the repeated number and fragment rhythm, which *are* Jessica's voice, survive intact in both.

**2. `m046a_14` — Beatrice replies**
EN: “one vial jess six months ago supplier label not mine”
DE: “Ein Röhrchen, Jessica. Vor sechs Monaten. Lieferantenetikett, nicht meins.” → BT: “One little tube, Jessica. Six months ago. Supplier label, not mine.”
FR: “Un flacon, Jessica. Il y a six mois. Étiquette du fournisseur, pas la mienne.” → BT: “A flask, Jessica. Six months ago. Supplier's label, not mine.”
Note: **drift, deliberate.** EN Beatrice writes SMS-casual here (“jess”, no caps). DE/FR render her in full formal register per the voice bible (Sie/vous even with crew). Sacrificed: EN's faux-casual contempt. Gained: a colder, more procedural chill — arguably more Beatrice. Flagged for approval.

**3. `m016_4` — Beatrice**
EN: “i know i saw u sign the paperwork”
DE: “Ich weiß. Ich sah Ihre Unterschrift.” → BT: “I know. I saw your (formal) signature.”
FR: “Je sais. J’ai vu votre signature sur les papiers.” → BT: “I know. I saw your signature on the papers.”
Note: both targets are *shorter* than EN. BT loses the casual “u”; in target the clipped declaratives land as menace. Nothing sacrificed; the jab stays a jab.

**4. Part 2 system copy (`SYS[2]`)**
EN: “HACKING TOOL: frame 02 is gone. frame 03 might live”
DE: “HACKING-TOOL: Frame 02 weg. Frame 03 lebt vielleicht noch” → BT: “HACKING TOOL: Frame 02 gone. Frame 03 maybe still lives.”
FR: “OUTIL DE PIRATAGE : image 02 perdue. l’image 03 peut-être encore là” → BT: “HACKING TOOL: image 02 lost. image 03 maybe still there.”
Note: FR “image” for video-frame is standard French tech usage; “vit encore” would be a calque. DE keeps the loanword “Frame”, standard in German tech speech.

**5. Part 2 thought (`THOUGHT[3]`)**
EN: “She wasn't making it up. That's a person on that gurney. And their hand moved.”
DE: “Sie hat sich das nicht ausgedacht. Da liegt eine Person auf der Trage. Und ihre Hand hat sich bewegt.” → BT: “She didn't make it up. There's a person lying on that stretcher. And her hand moved.”
FR: “Elle n’inventait pas. Il y a une personne sur ce brancard. Et sa main a bougé.” → BT: “She wasn't inventing it. There's a person on that stretcher. And their hand moved.”
Note: EN keeps the gurney person's gender open (“their”). DE possessive “ihre” grammatically agrees with “die Person” (feminine noun) and reads neutral; FR “sa” is neutral. No pronoun decision is forced on the player. Gained (FR): “n’inventait pas” keeps the doubt-denial beat softer than EN.

**6. `hp1_m1` — Abigail**
EN: “did u get it?? please say u got the clip”
DE: “hast du ihn?? bitte sag du hast den clip” → BT: “have you got it?? please say you've got the clip”
FR: “tu l’as eu ?? dis-moi que t’as le clip stp” → BT: “did you get it?? tell me you've got the clip please”
Note: FR keeps the SMS abbreviation “stp” unexpanded, per bible. Nothing lost.

**7. `hp1_m3` — Abigail**
EN: “i saw what i saw through the door crack i swear i didnt imagine it”
DE: “ich hab gesehen was ich gesehen hab durch den türspalt ich schwör ich habs mir nicht eingebildet” → BT: “I saw what I saw through the door crack I swear I didn't imagine it”
FR: “j’ai vu ce que j’ai vu par la fente de la porte je te jure je l’ai pas imaginé” → BT: “I saw what I saw through the door crack I swear to you I didn't imagine it”
Note: near-literal in both — this line needed almost no transcreation. The breathless no-punctuation run-on is preserved, which is where the meaning lives.

**8. `m095_4` — Chloe**
EN: “u look tired like really tired”
DE: “du siehst müde aus richtig müde” → BT: “you look tired really tired”
FR: “ta tête a l’air vraiment fatiguée” → BT: “your head looks really tired”
Note: **BT reads flat; target is idiomatic.** The player's gender is unknown, so FR cannot use “t’as l’air fatigué(e)”. Sacrificed: literal subject (“you”) — BT sounds odd (“your head looks tired”). Gained: a natural, gender-safe French sentence a native would actually type. Classic transcreation trade.

**9. `m097_4` — Chloe**
EN: “dont do that calm voice im worried now”
DE: “mach nicht diesen ruhigen ton ich mach mir sorgen” → BT: “don't do that calm tone I'm worried”
FR: “arrête ton ton calme je m’inquiète là” → BT: “stop your calm tone I'm worried now”
Note: FR “ton ton” (your tone) reads clumsy in BT but is unremarkable French. Nothing sacrificed.

**10. `m111_18` — Maya**
EN: “bed is made she didnt sleep here”
DE: “bett ist gemacht sie hat hier nicht geschlafen” → BT: “bed is made she didn't sleep here”
FR: “le lit est fait elle a pas dormi ici” → BT: “the bed is made she didn't sleep here”
Note: flat in all three languages — that flatness is Maya's quiet register doing its job. No drift.

**11. `m117_3` — Beatrice**
EN: “shed hate us going through her things”
DE: “Sie würde es hassen, wenn wir in ihren Sachen wühlen.” → BT: “She would hate it if we rummaged through her things.”
FR: “Elle détesterait qu’on fouille dans ses affaires.” → BT: “She would detest that we search through her affairs.”
Note: DE “wühlen” / FR “fouiller” are stronger than EN “going through” — deliberate intensity match (Beatrice is scolding). Sacrificed: a degree of literal neutrality. Gained: the rebuke lands at EN's temperature.

**12. `m120_7` — Kai**
EN: “lights only maya didnt see anyone”
DE: “nur lichter maya hab niemanden gesehen” → BT: “only lights maya saw nobody”
FR: “que des lumières maya j’ai vu personne” → BT: “only lights maya I saw no one”
Note: DE drops the subject entirely (authentic laconic SMS); FR must keep “j’ai vu”, so it runs one notch fuller. Acceptable — Kai still the sparsest voice in the group chat.

**13. `m151_4` — Beatrice on Jessica**
EN: “jess snaps over tiny details shes not a thief”
DE: “Jessica rastet über Kleinigkeiten aus. Sie ist keine Diebin.” → BT: “Jessica loses it over trifles. She is no thief.”
FR: “Jessica pète un câble pour des détails minuscules. Ce n’est pas une voleuse.” → BT: “Jessica blows a cable over tiny details. She is not a thief (fem.).”
Note: **BT reads flat/odd (“blows a cable”); target is the standard idiom.** DE “rastet aus” / FR “pète un câble” are the native ways to say “freaks out”. Sacrificed: word-level transparency. Gained: native intensity, zero translationese.

**14. `m153_6` — Kathy's cut-off final text**
EN: “at the desk locked side i'm texting secur—”
DE: “am empfang abgeschlossene seite ich schreibe der sicherh—” → BT: “at reception locked side I'm texting the secur—”
FR: “à l’accueil côté verrouillé je textote à la sécu—” → BT: “at reception locked side I'm texting the sec—”
Note: both truncate at the same narrative beat. Risk flagged: FR “sécu” primarily reads as “social security”; the locked-side context pulls it toward “security”. DE “der sicherh—” (Sicherheit) is unambiguous. If you want zero risk, FR could become “je textote à la séc—” — your call at approval.

**15. `m151_2` — Kathy**
EN: “i didn't take this it was sent to me i'm at the desk honestly scared”
DE: “ich hab das nicht gemacht es wurde an mich geschickt ich bin am empfang ich schwöre ich hab angst” → BT: “I didn't make this it was sent to me I'm at reception I swear I'm scared”
FR: “je l’ai pas prise elle m’a été envoyée je suis à l’accueil je te jure j’ai peur” → BT: “I didn't take it it was sent to me I'm at reception I swear I'm scared”
Note: EN “honestly” becomes “ich schwöre / je te jure” (I swear) in both — the word changes, the pressure doesn't. Kathy's lowercase panic run-on survives in both languages.
