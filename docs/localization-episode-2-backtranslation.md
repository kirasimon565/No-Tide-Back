# Episode 2 — back-translation audit (DE → EN / FR → EN)

Literal back-translations of a representative audit set, so semantic or
voice drift can be checked line by line. Where a back-translation reads
flat but the target line is idiomatic, the note says what was sacrificed
and what was gained. Node ids refer to the EN canonicals.

---

**1. `ep2_p4_m028` — Beatrice (the frame lands on her)**
EN: “lab files put the genome under my name my research my code my file”
DE: “labor-dateien legten das genom unter meinen namen, meine forschung, mein code, meine datei” → BT: “lab files put the genome under my name, my research, my code, my file.”
FR: “les fichiers du labo ont mis le génome sous mon nom, ma recherche, mon code, mon fichier.” → BT: “the lab files put the genome under my name, my research, my code, my file.”
Note: register matched to EN — lowercase, du/tu-implicit inventory, no heat. The list *is* the voice; both targets keep the four-beat cadence.

**2. `ep2_p2_m007` — Kathy (keycard clone reveal)**
EN: “the card that opened the door at 22:03 was jessica's”
DE: “die karte, die die tür um 22:03 geöffnet hat, war jessicas.” → BT: “the card that opened the door at 22:03 was jessica's.”
FR: “la carte qui a ouvert la porte à 22 h 03, c’était celle de jessica.”
Note: FR caption/message time `22 h 03` follows the Ep1 decision; `@environment` numeric anchors stay byte-identical in both.

**3. `ep2_p3_m005–m006` — Kathy (protector turn)**
EN: “i signed a contract did what i was told didn't ask questions / i'm done staying quiet i'm with you not with b.h.”
DE: “ich habe einen vertrag unterschrieben, getan, was man mir sagte, keine fragen gestellt / ich bin fertig mit schweigen, ich bin bei euch, nicht bei b.h.”
FR: “j’ai signé un contrat, fait ce qu’on m’a dit, posé aucune question / j’en ai fini avec le silence, je suis avec vous, pas avec b.h.”
Note: flat protocol kept flat in both; resolve lands in cadence, not volume. Nothing added.

**4. `ep2_p3_m027–m030` — Maya (her secret)**
EN: “my parents died in a car crash when i was fifteen … the crash wasnt an accident it was them”
DE: “meine eltern starben bei einem autounfall, als ich fünfzehn war … der unfall war kein unfall, sie waren es, sie haben es getan”
FR: “mes parents sont morts dans un accident de voiture quand j’avais quinze ans … l’accident c’était pas un accident, c’était eux, ils l’ont fait”
Note: Maya stays soft and unhurried; the accusation is not sharpened beyond EN.

**5. `ep2_p3_m114` — Kathy quoting Jessica's recording**
EN: “she says 'the door is not the door' she says 'look at the pipes' she says 'i'm still in the building'”
DE: “sie sagt 'die tür ist nicht die tür', sie sagt 'schaut auf die rohre', sie sagt 'ich bin noch im gebäude'” → BT: “she says 'the door is not the door', she says 'look at the pipes', she says 'i'm still in the building'”
FR: “elle dit « la porte n’est pas la porte », elle dit « regardez les tuyaux », elle dit « je suis toujours dans le bâtiment »” → BT: “she says ‘the door is not the door’, she says ‘look at the pipes’, she says ‘i'm still in the building’”
Note: Jessica's fragments kept fragmented; FR guillemets are the natural quote marks, no meaning change.

**6. `ep2_p4_m132` — Kathy (final answer)**
EN: “i'm not leaving her final answer tell the girls i'm staying”
DE: “ich lasse sie nicht, endgültige antwort, sag den mädchen, ich bleibe” → BT: “i'm not leaving her, final answer, tell the girls, i'm staying”
FR: “je la laisse pas, réponse finale, dis aux filles que je reste” → BT: “i'm not leaving her, final answer, tell the girls that i'm staying”
Note: clipped declaratives survive; `endgültige Antwort` / `réponse finale` give the beat without raising the voice.

**7. `ep2_p4_x1_m04` — Mom (Part 4 interlude)**
EN: “I am putting the kettle on. Come down and eat something. You sound thin through the phone.”
DE: “Ich stelle den Kessel auf. Komm runter und iss etwas. Du klingst dünn durchs Telefon.” → BT: “I'm putting the kettle on. Come down and eat something. You sound thin through the phone.”
FR: “Je mets la bouilloire. Descends manger quelque chose. T’as l’air maigre au téléphone.” → BT: “I'm putting the kettle on. Come down, eat something. You look thin on the phone.”
Note: Mom is the only full-sentence writer; both targets keep the unhurried warmth. FR `maigre` (thin) is the natural word for a voice that sounds underfed.

**8. `ep2_p4_m082` — Chloe (door scare)**
EN: “what is actually happening?? dont say okay dont say fine tell me”
DE: “was passiert wirklich?? sag nicht okay, sag nicht gut, sag es mir” → BT: “what's really happening?? don't say okay, don't say fine, tell me”
FR: “il se passe quoi vraiment ?? dis pas ok dis pas ça va dis-moi” → BT: “what's really going on ?? don't say ok don't say it's fine tell me”
Note: SMS register intact (`ok`, `ça va`); neither target polishes her into adulthood.

**9. Part 4 system copy (`SYS[10]`, `SYS[16]`)**
EN: “Signal interference detected — partial jammer active” / “Connection Lost”
DE: “Signalstörung erkannt — Teil-Jammer aktiv” / “Verbindung verloren” → BT: “Signal interference detected — partial jammer active” / “Connection lost”
FR: “Interférence de signal détectée — brouilleur partiel actif” / “Connexion perdue” → BT: “Signal interference detected — partial jammer active” / “Connection lost”
Note: system copy stays flat and short in both; `SYS[13–15]` typing-indicator freezes follow the same pattern (`Tipp-Anzeige eingefroren` / `indicateur de frappe figé`).

**10. Achievement + end title (`ach_ep2_clear`, `@end_scene`)**
EN: title “Side Effects”, description “Completed Episode 2.”; end title “END OF EPISODE 2: SIDE EFFECTS”
DE: “Nebenwirkungen” / “Episode 2: Nebenwirkungen abgeschlossen.”; end title “ENDE VON EPISODE 2: NEBENWIRKUNGEN”
FR: “Effets secondaires” / “Épisode 2 : Effets secondaires terminé.”; end title “FIN DE L’ÉPISODE 2 : EFFETS SECONDAIRES”
Note: follows the shipped Ep1 pattern exactly. `@metadata title` stays EN (see notes, open decision 2).

**11. `ep2_p4_m062_r1` — Maya (trust beat)**
EN: “i trust u too thats why im scared i dont wanna be wrong and accuse the wrong person”
DE: “ich vertraue dir auch, darum habe ich angst, ich will mich nicht irren und die falsche person beschuldigen”
FR: “je te fais confiance aussi, c’est pour ça que j’ai peur, je veux pas me tromper et accuser la mauvaise personne”
Note: soft register kept; `u` → du/tu brevity without SMS abbrevs (that register is Chloe's).

**12. `ep2_p3_m017` — Kai (boat plan)**
EN: “listen southwest inlet thats where ill be get them to the dock ill get them out”
DE: “hör zu, südwestbucht, da bin ich, bringt sie zum steg, ich bringe sie raus” → BT: “listen, southwest inlet, that's where i'll be, get them to the dock, i'll get them out”
FR: “écoute, anse sud-ouest, c’est là que je serai, amenez-les au quai, je les sors” → BT: “listen, southwest inlet, that's where i'll be, bring them to the dock, i'll get them out”
Note: laconic and subject-dropping in both; glossary terms reused, not re-coined.
