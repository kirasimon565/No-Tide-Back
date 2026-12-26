import 'package:flutter/cupertino.dart'
    show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart'
    show DefaultMaterialLocalizations, MaterialLocalizations;
import 'package:flutter/widgets.dart';

/// The game's UI strings, per language (Phase 1 — UI chrome only; the
/// story script in `assets/scripts/` is deliberately untouched).
///
/// Strings live in `assets/translations/{en,de,fr}.json` as flat
/// `section.key` maps (the shipped source). The runtime reads the
/// generated const mirrors below instead of the assets: an async
/// asset load inside a LocalizationsDelegate stalls forever in
/// fake-async widget tests (MaterialApp never builds its home), so
/// [load] resolves synchronously from consts that
/// test/localization_test.dart parity-checks against the JSON.
/// A locale's map is merged over English, so a missing de/fr key
/// falls back to the English sentence, never the raw key.
///
/// No `intl`/`flutter_localizations` dependency on purpose: the pubspec
/// floor is Dart >=3.7, and the current `intl` needs ^3.9 while
/// `flutter_localizations` drags `intl` in with it. Three locales of
/// date/time/number formatting is a small table, so it lives here as
/// [_monthAbbrev] and friends — every date, time and number the UI
/// shows must go through these helpers, never a hardcoded string.
/// One timed subtitle cue: [text] appears at [t] seconds into the
/// clip and stays until the next cue. [speaker] is optional — set
/// only when the scene carries more than one voice, so the pill can
/// prefix the cue with the speaker's name.
class SubtitleCue {
  const SubtitleCue({required this.t, required this.text, this.speaker});

  /// Seconds into the clip at which this cue appears.
  final double t;

  /// The spoken line(s) for this cue (max ~2 typeset lines).
  final String text;

  /// Speaker name for multi-voice scenes; null for single-voice clips.
  final String? speaker;
}

class AppLocalizations {
  AppLocalizations(this.locale, this._strings);

  final Locale locale;
  final Map<String, String> _strings;

  /// Returned when no delegate is installed above a widget (bare test
  /// hosts). Lookups miss to the key itself, which keeps whatever is
  /// under test visible instead of silently English.
  static final AppLocalizations fallback =
      AppLocalizations(const Locale('en'), const <String, String>{});

  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('de'),
    Locale('fr'),
  ];

  // GENERATED from assets/translations/*.json — do not edit by hand.
  // The JSON files are the shipped source; these consts mirror them
  // so the delegate can resolve synchronously (asset IO stalls in
  // fake-async widget tests, which would leave MaterialApp dark).
  // test/localization_test.dart parity-checks consts against JSON.
  static const Map<String, String> stringsEn = <String, String>{
    'app.blue': 'Blue',
    'app.files': 'Files',
    'app.messages': 'Messages',
    'app.notes': 'Notes',
    'app.profile': 'Profile',
    'app.settings': 'Settings',
    'app.store': 'Store',
    'app.terminal': 'Terminal',
    'choice.unlocked.coins': '{cost} coins',
    'choice.unlocked.free_pack': 'free with the pack',
    'choice.unlocked.included': 'included',
    'common.close': 'Close',
    'common.continue': 'Continue',
    'common.start': 'Start',
    'common.start_game': 'Start Game',
    'common.tap_to_continue': 'tap to continue',
    'customize.color.body': 'drives your message bubbles and system accents.',
    'customize.color.title': 'Chat Bubble Color',
    'customize.frame.body': 'design the border and shape of your profile picture.',
    'customize.frame.glow': 'Glow',
    'customize.frame.shape': 'Shape',
    'customize.frame.thickness': 'Thickness',
    'customize.frame.title': 'Avatar Frame',
    'customize.interests.body': 'share a bit about yourself with the crew.',
    'customize.interests.love': 'One thing you love',
    'customize.interests.love_hint': 'e.g., Black coffee, rainy days...',
    'customize.interests.movies': 'Favorite movies',
    'customize.interests.movies_hint': 'e.g., Blade Runner, Alien...',
    'customize.interests.music': 'Favorite music',
    'customize.interests.music_hint': 'e.g., Synthwave, 80s pop...',
    'customize.interests.title': 'Your Interests',
    'customize.preview.live': 'your colour, live',
    'customize.preview.pick': 'pick a colour —',
    'customize.title': 'Customize',
    'doc.doc_genome_match.header': 'GENOME SEQUENCE COMPARISON — RUN 0417 — MATCH: 100%',
    'doc.doc_jessica_waveform.footer': 'RECORDED 22:15 — SUB-LEVEL B — INTERRUPTED',
    'episode.download.and_more': 'and {n} more',
    'episode.download.check_again': 'CHECK AGAIN',
    'episode.download.continue_anyway': 'CONTINUE ANYWAY',
    'episode.download.failed_empty': 'nothing to assemble',
    'episode.download.failed_missing': '{present} of {total} files · {missing} missing',
    'episode.download.failed_probe': 'could not read this installation',
    'episode.download.failed_scripts': '{count} script(s) will not load',
    'episode.download.failed_whole': '{present} of {total} files · {mb} MB',
    'episode.download.incomplete_title': 'This chapter is incomplete.',
    'episode.download.missing_body': '{missing} of {total} files it needs are not in this installation. Reinstalling or updating the app usually fixes it - your progress is not touched.',
    'episode.download.open': 'OPEN THE RELAY',
    'episode.download.status_assembled': 'Assembled · {total}/{total} files ({mb}MB)',
    'episode.download.status_downloading': 'Downloading assets... {shown}/{total} files ({mb}MB)',
    'episode.download.status_reading': 'Reading assets...',
    'episode.download.unreadable_body': 'The app could not open its own files this time. Checking again often clears it; if it does not, the chapter can still be opened and may be missing a file or two. Your progress is not touched.',
    'episode.download.unreadable_title': 'This chapter could not be read.',
    'format.of_total': '{a} of {b}',
    'inbox.empty.body': 'When someone writes to you, it will show up here.',
    'inbox.empty.title': 'No messages',
    'inbox.time.hours': '{n}h',
    'inbox.time.minutes': '{n}m',
    'inbox.time.now': 'now',
    'inbox.time.yesterday': 'Yesterday',
    'inbox.title': 'Messenger',
    'inbox.typing': '{name} is typing…',
    'inbox.typing.someone': 'someone',
    'notes.action.color': 'Change Color',
    'notes.action.delete': 'Delete Note',
    'notes.action.delete_short': 'Delete',
    'notes.action.export_png': 'Export to Device (.png)',
    'notes.action.export_txt': 'Export to Device (.txt)',
    'notes.action.pin': 'Pin to Top',
    'notes.action.unpin': 'Unpin',
    'notes.copied_snackbar': 'no share sheet here — note copied instead',
    'notes.count_many': '{count} notes',
    'notes.count_one': '{count} note',
    'notes.empty_body': 'Tap + and start writing. Names, times, who you do not believe — it saves as you type, on this phone only.',
    'notes.empty_title': 'No notes yet',
    'notes.export.card_error': 'the card could not be rendered',
    'notes.export.footer': 'NO TIDE BACK · exported from the phone',
    'notes.placeholder': 'Start writing…',
    'notes.saved': 'saved',
    'notes.saved_snackbar': 'saved on this phone — no share sheet here',
    'notes.tag.heading': 'TAG',
    'notes.tag.label': 'Colour tag',
    'notes.title': 'Notes',
    'notes.title.hint': 'Title',
    'notes.untitled': 'Untitled',
    'profile.about.empty': 'No interests added yet.',
    'profile.about.likes': 'LIKES',
    'profile.about.movies': 'MOVIES',
    'profile.about.music': 'MUSIC',
    'profile.account_id': 'Account ID · {id}',
    'profile.copied': 'Copied',
    'profile.customize.button': 'Customize',
    'profile.customize.subtitle': 'chat colour, avatar frame and interests',
    'profile.exports.empty': 'Nothing saved yet',
    'profile.exports.saved_body': 'clues and note pages you exported from this phone.',
    'profile.exports.saved_title': 'Saved to Device',
    'profile.field.bio_hint': 'Something true',
    'profile.field.bio_label': 'One line about you',
    'profile.field.name': 'Your name',
    'profile.field.name_label': 'Name the crew calls you',
    'profile.file_error': 'that file could not be opened',
    'profile.photo.error': 'That image could not be read. Try a different photo.',
    'profile.photo.gallery': 'Choose from gallery',
    'profile.photo.remove': 'Remove photo',
    'profile.photo.take': 'Take a photo',
    'profile.pronouns.he': 'he/him',
    'profile.pronouns.heading': 'Pronouns',
    'profile.pronouns.she': 'she/her',
    'profile.pronouns.they': 'they/them',
    'profile.share': 'Share',
    'settings.account.delete': 'Delete my account',
    'settings.account.sign_out': 'Sign out',
    'settings.delete.body_intro': 'Everything on this account is erased, on the phone and on the server:',
    'settings.delete.confirm': 'Delete everything',
    'settings.delete.hint': 'Type "delete" to confirm',
    'settings.delete.keep': 'Keep it',
    'settings.delete.line_chats': 'the conversations you have opened',
    'settings.delete.line_coins': 'any legacy coin balance or package entitlement',
    'settings.delete.line_dossier': 'your dossier and the portrait on it',
    'settings.delete.line_saves': 'your saves, so every episode starts again',
    'settings.delete.refund_note': 'This account deletion does not request a refund from Google Play. For refund questions, contact Google Play support.',
    'settings.delete.title': 'Delete this account?',
    'settings.delete.understand': 'I understand this deletes my progress and cannot be undone.',
    'settings.delete_failed.body': 'The account was not deleted. Check your connection and try again.',
    'settings.delete_failed.title': 'Deletion not completed',
    'settings.group.account': 'ACCOUNT',
    'settings.group.general': 'GENERAL',
    'settings.group.playback': 'PLAYBACK',
    'settings.group.sound': 'SOUND',
    'settings.group.wallpaper': 'WALLPAPER',
    'settings.language': 'Language',
    'settings.language_detail': 'interface language — changes instantly',
    'settings.playback.master_mute': 'Master mute',
    'settings.playback.master_mute_detail': 'silences all story audio',
    'settings.playback.pace': 'Message pace',
    'settings.playback.pace_detail': 'how fast messages arrive',
    'settings.playback.pace_sheet_title': 'Message pace',
    'settings.signout.body_free': 'Your profile and cloud saves stay on your Google account. Sign in again to pick them back up; premium story content is included.',
    'settings.signout.body_paid': 'Coins, the Multimedia Package and your saves stay on your Google account. Sign in again to pick them back up.',
    'settings.signout.busy': 'Another account action is in progress. Try again shortly.',
    'settings.signout.confirm': 'Sign out',
    'settings.signout.stay': 'Stay',
    'settings.signout.title': 'Sign out?',
    'settings.sound.key_sounds': 'Key and text sounds',
    'settings.sound.key_sounds_detail': 'the typing blips and scene effects',
    'settings.sound.music': 'Music',
    'settings.sound.music_detail': 'the score and the ambient bed',
    'settings.sound.subtitles': 'Subtitles',
    'settings.sound.subtitles_detail': 'captions for voice recordings, in your language',
    'settings.sound.vibration': 'Vibration',
    'settings.sound.vibration_detail': 'haptic feedback and system vibration',
    'settings.title': 'Settings',
    'settings.wallpaper': 'Wallpaper',
    'settings.wallpaper_detail': 'default wallpapers and your photos',
  };

  static const Map<String, String> stringsDe = <String, String>{
    'app.blue': 'Blue',
    'app.files': 'Dateien',
    'app.messages': 'Nachrichten',
    'app.notes': 'Notizen',
    'app.profile': 'Profil',
    'app.settings': 'Einstellungen',
    'app.store': 'Store',
    'app.terminal': 'Terminal',
    'choice.unlocked.coins': '{cost} Münzen',
    'choice.unlocked.free_pack': 'im Paket enthalten',
    'choice.unlocked.included': 'enthalten',
    'common.close': 'Schließen',
    'common.continue': 'Geschichte fortsetzen',
    'common.start': 'Starten',
    'common.start_game': 'Spiel starten',
    'common.tap_to_continue': 'Tippen, um fortzufahren',
    'customize.color.body': 'steuert deine Nachrichtenblasen und Systemakzente.',
    'customize.color.title': 'Farbe der Chat-Blasen',
    'customize.frame.body': 'gestalte Rahmen und Form deines Profilbilds.',
    'customize.frame.glow': 'Leuchten',
    'customize.frame.shape': 'Form',
    'customize.frame.thickness': 'Stärke',
    'customize.frame.title': 'Avatar-Rahmen',
    'customize.interests.body': 'teile ein wenig über dich mit der Crew.',
    'customize.interests.love': 'Eine Sache, die du liebst',
    'customize.interests.love_hint': 'z. B. schwarzer Kaffee, Regentage…',
    'customize.interests.movies': 'Lieblingsfilme',
    'customize.interests.movies_hint': 'z. B. Blade Runner, Alien…',
    'customize.interests.music': 'Lieblingsmusik',
    'customize.interests.music_hint': 'z. B. Synthwave, 80er-Pop…',
    'customize.interests.title': 'Deine Interessen',
    'customize.preview.live': 'deine Farbe, live',
    'customize.preview.pick': 'wähle eine Farbe —',
    'customize.title': 'Anpassen',
    'doc.doc_genome_match.header': 'GENOMSEQUENZVERGLEICH — LAUF 0417 — ÜBEREINSTIMMUNG: 100%',
    'doc.doc_jessica_waveform.footer': 'AUFGEZEICHNET 22:15 — UNTEREBENE B — UNTERBROCHEN',
    'episode.download.and_more': 'und {n} weitere',
    'episode.download.check_again': 'ERNEUT PRÜFEN',
    'episode.download.continue_anyway': 'TROTZDEM FORTFAHREN',
    'episode.download.failed_empty': 'nichts zusammenzustellen',
    'episode.download.failed_missing': '{present} von {total} Dateien · {missing} fehlen',
    'episode.download.failed_probe': 'Installation konnte nicht gelesen werden',
    'episode.download.failed_scripts': '{count} Skript(e) werden nicht geladen',
    'episode.download.failed_whole': '{present} von {total} Dateien · {mb} MB',
    'episode.download.incomplete_title': 'Dieses Kapitel ist unvollständig.',
    'episode.download.missing_body': '{missing} von {total} benötigten Dateien fehlen in dieser Installation. Neuinstallieren oder Aktualisieren behebt das meist — dein Fortschritt bleibt unberührt.',
    'episode.download.open': 'RELAY ÖFFNEN',
    'episode.download.status_assembled': 'Zusammengestellt · {total}/{total} Dateien ({mb} MB)',
    'episode.download.status_downloading': 'Dateien werden heruntergeladen… {shown}/{total} ({mb} MB)',
    'episode.download.status_reading': 'Dateien werden gelesen…',
    'episode.download.unreadable_body': 'Die App konnte ihre eigenen Dateien diesmal nicht öffnen. Erneutes Prüfen hilft oft; wenn nicht, kann das Kapitel trotzdem geöffnet werden und es kann sein, dass ein paar Dateien fehlen. Dein Fortschritt bleibt unberührt.',
    'episode.download.unreadable_title': 'Dieses Kapitel konnte nicht gelesen werden.',
    'format.of_total': '{a} von {b}',
    'inbox.empty.body': 'Wenn dir jemand schreibt, erscheint es hier.',
    'inbox.empty.title': 'Keine Nachrichten',
    'inbox.time.hours': '{n} Std.',
    'inbox.time.minutes': '{n} Min.',
    'inbox.time.now': 'jetzt',
    'inbox.time.yesterday': 'Gestern',
    'inbox.title': 'Messenger',
    'inbox.typing': '{name} tippt …',
    'inbox.typing.someone': 'jemand',
    'notes.action.color': 'Farbe ändern',
    'notes.action.delete': 'Notiz löschen',
    'notes.action.delete_short': 'Löschen',
    'notes.action.export_png': 'Auf Gerät exportieren (.png)',
    'notes.action.export_txt': 'Auf Gerät exportieren (.txt)',
    'notes.action.pin': 'Oben anpinnen',
    'notes.action.unpin': 'Loslösen',
    'notes.copied_snackbar': 'kein Teilen-Menü hier — stattdessen kopiert',
    'notes.count_many': '{count} Notizen',
    'notes.count_one': '{count} Notiz',
    'notes.empty_body': 'Tippe auf + und beginne zu schreiben. Namen, Zeiten, wem du nicht glaubst — es speichert beim Tippen, nur auf diesem Telefon.',
    'notes.empty_title': 'Noch keine Notizen',
    'notes.export.card_error': 'Die Karte konnte nicht dargestellt werden.',
    'notes.export.footer': 'NO TIDE BACK · vom Telefon exportiert',
    'notes.placeholder': 'Beginne zu schreiben…',
    'notes.saved': 'gespeichert',
    'notes.saved_snackbar': 'Auf diesem Telefon gespeichert — kein Teilen-Menü hier',
    'notes.tag.heading': 'TAG',
    'notes.tag.label': 'Farb-Tag',
    'notes.title': 'Notizen',
    'notes.title.hint': 'Titel',
    'notes.untitled': 'Ohne Titel',
    'profile.about.empty': 'Noch keine Interessen hinzugefügt.',
    'profile.about.likes': 'MAG ICH',
    'profile.about.movies': 'FILME',
    'profile.about.music': 'MUSIK',
    'profile.account_id': 'Konto-ID · {id}',
    'profile.copied': 'Kopiert',
    'profile.customize.button': 'Anpassen',
    'profile.customize.subtitle': 'Chat-Farbe, Avatar-Rahmen und Interessen',
    'profile.exports.empty': 'Noch nichts gespeichert',
    'profile.exports.saved_body': 'Hinweise und Notizseiten, die du von diesem Telefon exportiert hast.',
    'profile.exports.saved_title': 'Auf dem Gerät gespeichert',
    'profile.field.bio_hint': 'Etwas Wahres',
    'profile.field.bio_label': 'Eine Zeile über dich',
    'profile.field.name': 'Dein Name',
    'profile.field.name_label': 'Name, mit dem die Crew dich anspricht',
    'profile.file_error': 'Diese Datei konnte nicht geöffnet werden.',
    'profile.photo.error': 'Das Bild konnte nicht gelesen werden. Wähle ein anderes Foto.',
    'profile.photo.gallery': 'Aus der Galerie wählen',
    'profile.photo.remove': 'Foto entfernen',
    'profile.photo.take': 'Foto aufnehmen',
    'profile.pronouns.he': 'er/ihm',
    'profile.pronouns.heading': 'Pronomen',
    'profile.pronouns.she': 'sie/ihr',
    'profile.pronouns.they': 'they/them',
    'profile.share': 'Teilen',
    'settings.account.delete': 'Mein Konto löschen',
    'settings.account.sign_out': 'Abmelden',
    'settings.delete.body_intro': 'Alles auf diesem Konto wird gelöscht — auf dem Telefon und auf dem Server:',
    'settings.delete.confirm': 'Alles löschen',
    'settings.delete.hint': 'Tippe "delete" zur Bestätigung',
    'settings.delete.keep': 'Behalten',
    'settings.delete.line_chats': 'die Gespräche, die du geöffnet hast',
    'settings.delete.line_coins': 'jegliches altes Coin-Guthaben oder Paket-Recht',
    'settings.delete.line_dossier': 'deine Akte und das Porträt darin',
    'settings.delete.line_saves': 'deine Speicherstände, sodass jede Episode von vorne beginnt',
    'settings.delete.refund_note': 'Mit dieser Kontolöschung wird keine Rückerstattung von Google Play angefordert. Für Rückerstattungsfragen wende dich an den Google Play Support.',
    'settings.delete.title': 'Dieses Konto löschen?',
    'settings.delete.understand': 'Ich verstehe, dass dies meinen Fortschritt löscht und nicht rückgängig gemacht werden kann.',
    'settings.delete_failed.body': 'Das Konto wurde nicht gelöscht. Prüfe deine Verbindung und versuche es erneut.',
    'settings.delete_failed.title': 'Löschung nicht abgeschlossen',
    'settings.group.account': 'KONTO',
    'settings.group.general': 'ALLGEMEIN',
    'settings.group.playback': 'WIEDERGABE',
    'settings.group.sound': 'KLANG',
    'settings.group.wallpaper': 'HINTERGRUNDBILD',
    'settings.language': 'Sprache',
    'settings.language_detail': 'Oberflächensprache — ändert sich sofort',
    'settings.playback.master_mute': 'Stumm schalten',
    'settings.playback.master_mute_detail': 'Schaltet allen Story-Ton stumm',
    'settings.playback.pace': 'Nachrichtentempo',
    'settings.playback.pace_detail': 'Wie schnell Nachrichten ankommen',
    'settings.playback.pace_sheet_title': 'Nachrichtentempo',
    'settings.signout.body_free': 'Dein Profil und deine Cloud-Speicherstände bleiben auf deinem Google-Konto. Melde dich wieder an, um sie zurückzuholen; Premium-Inhalte sind enthalten.',
    'settings.signout.body_paid': 'Coins, das Multimedia-Paket und deine Speicherstände bleiben auf deinem Google-Konto. Melde dich wieder an, um sie zurückzuholen.',
    'settings.signout.busy': 'Eine andere Kontoaktion läuft gerade. Versuche es in Kürze erneut.',
    'settings.signout.confirm': 'Abmelden',
    'settings.signout.stay': 'Bleiben',
    'settings.signout.title': 'Abmelden?',
    'settings.sound.key_sounds': 'Tasten- und Textklänge',
    'settings.sound.key_sounds_detail': 'Das Tippgeräusch und die Szenengeräusche',
    'settings.sound.music': 'Musik',
    'settings.sound.music_detail': 'Die Musik und die Klangkulisse',
    'settings.sound.subtitles': 'Untertitel',
    'settings.sound.subtitles_detail': 'Untertitel für Sprachaufnahmen, in deiner Sprache',
    'settings.sound.vibration': 'Vibration',
    'settings.sound.vibration_detail': 'Haptische Rückmeldung und Systemvibration',
    'settings.title': 'Einstellungen',
    'settings.wallpaper': 'Hintergrundbild',
    'settings.wallpaper_detail': 'Standard-Hintergrundbilder und deine Fotos',
  };

  static const Map<String, String> stringsFr = <String, String>{
    'app.blue': 'Blue',
    'app.files': 'Fichiers',
    'app.messages': 'Messages',
    'app.notes': 'Notes',
    'app.profile': 'Profil',
    'app.settings': 'Réglages',
    'app.store': 'Boutique',
    'app.terminal': 'Terminal',
    'choice.unlocked.coins': '{cost} pièces',
    'choice.unlocked.free_pack': 'inclus dans le pack',
    'choice.unlocked.included': 'inclus',
    'common.close': 'Fermer',
    'common.continue': 'Continuer l\'histoire',
    'common.start': 'Démarrer',
    'common.start_game': 'Commencer',
    'common.tap_to_continue': 'toucher pour continuer',
    'customize.color.body': 'régit vos bulles de message et les accents du système.',
    'customize.color.title': 'Couleur des bulles de chat',
    'customize.frame.body': 'concevez la bordure et la forme de votre photo de profil.',
    'customize.frame.glow': 'Lueur',
    'customize.frame.shape': 'Forme',
    'customize.frame.thickness': 'Épaisseur',
    'customize.frame.title': 'Cadre d’avatar',
    'customize.interests.body': 'partagez un peu de vous avec l’équipage.',
    'customize.interests.love': 'Une chose que vous aimez',
    'customize.interests.love_hint': 'ex. : café serré, jours de pluie…',
    'customize.interests.movies': 'Films préférés',
    'customize.interests.movies_hint': 'ex. : Blade Runner, Alien…',
    'customize.interests.music': 'Musique préférée',
    'customize.interests.music_hint': 'ex. : synthwave, pop des années 80…',
    'customize.interests.title': 'Vos centres d’intérêt',
    'customize.preview.live': 'votre couleur, en direct',
    'customize.preview.pick': 'choisissez une couleur —',
    'customize.title': 'Personnaliser',
    'doc.doc_genome_match.header': 'COMPARAISON DES SÉQUENCES GÉNOMIQUES — RUN 0417 — CORRESPONDANCE : 100 %',
    'doc.doc_jessica_waveform.footer': 'ENREGISTRÉ À 22:15 — SOUS-NIVEAU B — INTERROMPU',
    'episode.download.and_more': 'et {n} de plus',
    'episode.download.check_again': 'REVÉRIFIER',
    'episode.download.continue_anyway': 'CONTINUER QUAND MÊME',
    'episode.download.failed_empty': 'rien à assembler',
    'episode.download.failed_missing': '{present} sur {total} fichiers · {missing} manquants',
    'episode.download.failed_probe': 'Impossible de lire cette installation',
    'episode.download.failed_scripts': '{count} script(s) ne se chargeront pas',
    'episode.download.failed_whole': '{present} sur {total} fichiers · {mb} Mo',
    'episode.download.incomplete_title': 'Ce chapitre est incomplet.',
    'episode.download.missing_body': '{missing} sur {total} fichiers nécessaires manquent dans cette installation. Réinstaller ou mettre à jour l’application règle le problème — votre progression n’est pas touchée.',
    'episode.download.open': 'OUVRIR LE RELAIS',
    'episode.download.status_assembled': 'Assemblé · {total}/{total} fichiers ({mb} Mo)',
    'episode.download.status_downloading': 'Téléchargement… {shown}/{total} fichiers ({mb} Mo)',
    'episode.download.status_reading': 'Lecture des fichiers…',
    'episode.download.unreadable_body': 'L’application n’a pas pu ouvrir ses propres fichiers cette fois. Réessayer suffit souvent ; sinon, le chapitre peut tout de même s’ouvrir et il peut manquer un fichier ou deux. Votre progression n’est pas touchée.',
    'episode.download.unreadable_title': 'Impossible de lire ce chapitre.',
    'format.of_total': '{a} sur {b}',
    'inbox.empty.body': 'Quand quelqu’un vous écrira, ce sera ici.',
    'inbox.empty.title': 'Aucun message',
    'inbox.time.hours': '{n} h',
    'inbox.time.minutes': '{n} min',
    'inbox.time.now': 'à l’instant',
    'inbox.time.yesterday': 'Hier',
    'inbox.title': 'Messagerie',
    'inbox.typing': '{name} est en train d’écrire…',
    'inbox.typing.someone': 'quelqu’un',
    'notes.action.color': 'Changer la couleur',
    'notes.action.delete': 'Supprimer la note',
    'notes.action.delete_short': 'Supprimer',
    'notes.action.export_png': 'Exporter sur l’appareil (.png)',
    'notes.action.export_txt': 'Exporter sur l’appareil (.txt)',
    'notes.action.pin': 'Épingler en haut',
    'notes.action.unpin': 'Désépingler',
    'notes.copied_snackbar': 'pas de menu de partage ici — note copiée à la place',
    'notes.count_many': '{count} notes',
    'notes.count_one': '{count} note',
    'notes.empty_body': 'Touche + et commence à écrire. Noms, heures, qui tu ne crois pas — ça s\'enregistre au fur et à mesure, sur ce téléphone uniquement.',
    'notes.empty_title': 'Aucune note pour l\'instant',
    'notes.export.card_error': 'Impossible d’afficher la carte.',
    'notes.export.footer': 'NO TIDE BACK · exporté depuis le téléphone',
    'notes.placeholder': 'Commence à écrire…',
    'notes.saved': 'enregistré',
    'notes.saved_snackbar': 'enregistré sur ce téléphone — pas de partage ici',
    'notes.tag.heading': 'ÉTIQUETTE',
    'notes.tag.label': 'Étiquette de couleur',
    'notes.title': 'Notes',
    'notes.title.hint': 'Titre',
    'notes.untitled': 'Sans titre',
    'profile.about.empty': 'Aucun centre d’intérêt pour le moment.',
    'profile.about.likes': 'J\'AIME',
    'profile.about.movies': 'FILMS',
    'profile.about.music': 'MUSIQUE',
    'profile.account_id': 'ID de compte · {id}',
    'profile.copied': 'Copié',
    'profile.customize.button': 'Personnaliser',
    'profile.customize.subtitle': 'Couleur du chat, cadre d’avatar et centres d’intérêt',
    'profile.exports.empty': 'Rien d’enregistré pour le moment',
    'profile.exports.saved_body': 'Indices et pages de notes exportés depuis ce téléphone.',
    'profile.exports.saved_title': 'Enregistré sur l’appareil',
    'profile.field.bio_hint': 'Quelque chose de vrai',
    'profile.field.bio_label': 'Une ligne sur vous',
    'profile.field.name': 'Votre nom',
    'profile.field.name_label': 'Le nom que l’équipage vous donne',
    'profile.file_error': 'Impossible d’ouvrir ce fichier.',
    'profile.photo.error': 'Impossible de lire cette image. Essayez une autre photo.',
    'profile.photo.gallery': 'Choisir dans la galerie',
    'profile.photo.remove': 'Supprimer la photo',
    'profile.photo.take': 'Prendre une photo',
    'profile.pronouns.he': 'il/lui',
    'profile.pronouns.heading': 'Pronoms',
    'profile.pronouns.she': 'elle/la',
    'profile.pronouns.they': 'iel/iel',
    'profile.share': 'Partager',
    'settings.account.delete': 'Supprimer mon compte',
    'settings.account.sign_out': 'Se déconnecter',
    'settings.delete.body_intro': 'Tout ce qui est sur ce compte est effacé — sur le téléphone et sur le serveur :',
    'settings.delete.confirm': 'Tout supprimer',
    'settings.delete.hint': 'Tape « delete » pour confirmer',
    'settings.delete.keep': 'Garder',
    'settings.delete.line_chats': 'les conversations que tu as ouvertes',
    'settings.delete.line_coins': 'tout solde de pièces hérité ou droit de pack',
    'settings.delete.line_dossier': 'ton dossier et le portrait qu\'il contient',
    'settings.delete.line_saves': 'tes sauvegardes, chaque épisode recommence à zéro',
    'settings.delete.refund_note': 'Cette suppression de compte ne demande aucun remboursement à Google Play. Pour les remboursements, contacte l\'assistance Google Play.',
    'settings.delete.title': 'Supprimer ce compte ?',
    'settings.delete.understand': 'Je comprends que ceci supprime ma progression et ne peut pas être annulé.',
    'settings.delete_failed.body': 'Le compte n\'a pas été supprimé. Vérifie ta connexion et réessaie.',
    'settings.delete_failed.title': 'Suppression non terminée',
    'settings.group.account': 'COMPTE',
    'settings.group.general': 'GÉNÉRAL',
    'settings.group.playback': 'LECTURE',
    'settings.group.sound': 'SON',
    'settings.group.wallpaper': 'FOND D\'ÉCRAN',
    'settings.language': 'Langue',
    'settings.language_detail': 'langue de l\'interface — appliquée immédiatement',
    'settings.playback.master_mute': 'Tout couper',
    'settings.playback.master_mute_detail': 'coupe tout le son de l\'histoire',
    'settings.playback.pace': 'Rythme des messages',
    'settings.playback.pace_detail': 'la vitesse d\'arrivée des messages',
    'settings.playback.pace_sheet_title': 'Rythme des messages',
    'settings.signout.body_free': 'Ton profil et tes sauvegardes cloud restent sur ton compte Google. Reconnecte-toi pour les retrouver ; le contenu premium est inclus.',
    'settings.signout.body_paid': 'Tes pièces, le pack multimédia et tes sauvegardes restent sur ton compte Google. Reconnecte-toi pour les retrouver.',
    'settings.signout.busy': 'Une autre action de compte est en cours. Réessaie dans un instant.',
    'settings.signout.confirm': 'Se déconnecter',
    'settings.signout.stay': 'Rester',
    'settings.signout.title': 'Se déconnecter ?',
    'settings.sound.key_sounds': 'Sons du clavier et du texte',
    'settings.sound.key_sounds_detail': 'les tapotements et les effets de scène',
    'settings.sound.music': 'Musique',
    'settings.sound.music_detail': 'la bande-son et l\'ambiance',
    'settings.sound.subtitles': 'Sous-titres',
    'settings.sound.subtitles_detail': 'les sous-titres des enregistrements vocaux, dans ta langue',
    'settings.sound.vibration': 'Vibration',
    'settings.sound.vibration_detail': 'retour haptique et vibration du système',
    'settings.title': 'Réglages',
    'settings.wallpaper': 'Fond d\'écran',
    'settings.wallpaper_detail': 'les fonds d\'écran par défaut et tes photos',
  };

  static const Map<String, List<SubtitleCue>> subtitleCuesEn =
      <String, List<SubtitleCue>>{
    'subtitle.ep2_jessica_voice_fragment': <SubtitleCue>[
      SubtitleCue(t: 0.0, text: '…the door… is not… the door. Look at… the pipes.'),
      SubtitleCue(t: 4.0, text: 'I\'m still… in the building…'),
    ],
    'subtitle.ep2_jessica_full_voice': <SubtitleCue>[
      SubtitleCue(t: 0.0, text: 'Whoever you are — if this reaches you, I\'m locked in Sub-Level B.'),
      SubtitleCue(t: 2.5, text: 'They dragged me through the pipes. I did not open that door.'),
      SubtitleCue(t: 5.0, text: 'I was never the mole. Stay away from the west column. Please —'),
      SubtitleCue(t: 7.5, text: 'find Abigail\'s brother. He\'s close. He\'s close to all of you.'),
    ],
  };
  static const Map<String, List<SubtitleCue>> subtitleCuesDe =
      <String, List<SubtitleCue>>{
    'subtitle.ep2_jessica_voice_fragment': <SubtitleCue>[
      SubtitleCue(t: 0.0, text: '…die Tür… ist nicht… die Tür. Schau auf… die Rohre.'),
      SubtitleCue(t: 4.0, text: 'Ich bin immer noch… im Gebäude…'),
    ],
    'subtitle.ep2_jessica_full_voice': <SubtitleCue>[
      SubtitleCue(t: 0.0, text: 'Wer immer du bist — wenn das dich erreicht,'),
      SubtitleCue(t: 1.7, text: 'ich bin in Unterebene B eingesperrt.'),
      SubtitleCue(t: 3.3, text: 'Sie haben mich durch die Rohre gezerrt.'),
      SubtitleCue(t: 5.0, text: 'Ich habe diese Tür nicht geöffnet. Ich war nie der Maulwurf.'),
      SubtitleCue(t: 6.7, text: 'Bleib weg von der Westsäule. Bitte — finde Abigails Bruder.'),
      SubtitleCue(t: 8.3, text: 'Er ist euch nah. Er ist direkt bei euch.'),
    ],
  };
  static const Map<String, List<SubtitleCue>> subtitleCuesFr =
      <String, List<SubtitleCue>>{
    'subtitle.ep2_jessica_voice_fragment': <SubtitleCue>[
      SubtitleCue(t: 0.0, text: '…la porte… n\'est pas… la porte. Regarde… les tuyaux.'),
      SubtitleCue(t: 4.0, text: 'Je suis toujours… dans le bâtiment…'),
    ],
    'subtitle.ep2_jessica_full_voice': <SubtitleCue>[
      SubtitleCue(t: 0.0, text: 'Qui que tu sois — si ce message te parvient,'),
      SubtitleCue(t: 1.7, text: 'je suis enfermé dans le sous-niveau B.'),
      SubtitleCue(t: 3.3, text: 'Ils m\'ont traînée par les tuyaux. Je n\'ai pas ouvert cette porte.'),
      SubtitleCue(t: 5.0, text: 'Je n\'ai jamais été la taupe. Reste loin de la colonne ouest.'),
      SubtitleCue(t: 6.7, text: 'S\'il te plaît — retrouve le frère d\'Abigail. Il est proche.'),
      SubtitleCue(t: 8.3, text: 'Il est tout près de vous.'),
    ],
  };

  static bool isSupported(Locale locale) => supportedLocales
      .any((Locale l) => l.languageCode == locale.languageCode);

  /// `English` / `Deutsch` / `Français` — the name a language wears in
  /// its own tongue, used for the Settings row value and sheet options
  /// in every locale.
  static String nativeName(Locale locale) => switch (locale.languageCode) {
        'de' => 'Deutsch',
        'fr' => 'Français',
        _ => 'English',
      };

  static AppLocalizations? of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations);

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// Every delegate a MaterialApp needs beside [delegate]: thin
  /// Material/Cupertino shells that claim en/de/fr by subclassing the
  /// defaults. Without them WidgetsApp asserts (debug/tests) that
  /// 'de'/'fr' have no Material/Cupertino delegate — the built-in
  /// defaults only support English. Built-in widget wording (picker
  /// labels, tooltips) therefore stays English; the game's own
  /// strings come from JSON, and no flutter_localizations/intl
  /// dependency is taken on (see class doc).
  static const List<LocalizationsDelegate<dynamic>> delegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    _AppMaterialLocalizationsDelegate(),
    _AppCupertinoLocalizationsDelegate(),
  ];

  /// The string for [key], or the key itself when it exists in no
  /// language — a loud, greppable failure instead of a silent hole.
  String t(String key) => _strings[key] ?? key;

  /// Timed cues for a voice-note file (`subtitle.<basename>`), in this
  /// locale with the English cue list underneath for missing locales.
  /// Empty when the clip has no subtitles in any language.
  List<SubtitleCue> cues(String key) {
    final Map<String, List<SubtitleCue>> own = switch (locale.languageCode) {
      'de' => subtitleCuesDe,
      'fr' => subtitleCuesFr,
      _ => subtitleCuesEn,
    };
    return own[key] ?? subtitleCuesEn[key] ?? const <SubtitleCue>[];
  }

  /// Cues ready to play against a clip of [clipDuration]: authored
  /// timed cues as-is; a legacy plain-string line (no cue array in
  /// the JSON) is split into even chunks across the clip instead.
  List<SubtitleCue> timedCues(String key, Duration clipDuration) {
    final List<SubtitleCue> authored = cues(key);
    if (authored.isNotEmpty) return authored;
    final String line = t(key);
    if (line == key || line.isEmpty) return const <SubtitleCue>[];
    return chunkCues(line, clipDuration);
  }

  /// Even fallback chunking for clips without authored cues: pack
  /// [line] into clause-sized pieces, breaking only after
  /// sentence/clause punctuation (. , —) so a cue never ends
  /// mid-phrase, each at most two rendered lines (~68 characters),
  /// timed evenly across [clipDuration]. A single clause longer
  /// than that is word-chunked as a last resort.
  static List<SubtitleCue> chunkCues(String line, Duration clipDuration) {
    const int maxChars = 68;
    final List<String> pieces = <String>[];
    for (final String segment in _clauseSegments(line)) {
      if (segment.isEmpty) continue;
      if (segment.length <= maxChars) {
        pieces.add(segment);
        continue;
      }
      String wordChunk = '';
      for (final String word in segment.split(' ')) {
        if (word.isEmpty) continue;
        if (wordChunk.isEmpty) {
          wordChunk = word;
        } else if (wordChunk.length + 1 + word.length <= maxChars) {
          wordChunk = '$wordChunk $word';
        } else {
          pieces.add(wordChunk);
          wordChunk = word;
        }
      }
      if (wordChunk.isNotEmpty) pieces.add(wordChunk);
    }
    final List<String> chunks = <String>[];
    String current = '';
    for (final String piece in pieces) {
      if (current.isEmpty) {
        current = piece;
      } else if (current.length + 1 + piece.length <= maxChars) {
        current = '$current $piece';
      } else {
        chunks.add(current);
        current = piece;
      }
    }
    if (current.isNotEmpty) chunks.add(current);
    if (chunks.isEmpty) return const <SubtitleCue>[];
    final double total = clipDuration.inMicroseconds / 1000000;
    return <SubtitleCue>[
      for (int i = 0; i < chunks.length; i++)
        SubtitleCue(
          t: total > 0 ? total * i / chunks.length : 0,
          text: chunks[i],
        ),
    ];
  }

  /// Split after sentence/clause punctuation followed by a space,
  /// keeping the punctuation with the segment it ends — 'One, two.
  /// Three — four' -> ['One,', 'two.', 'Three —', 'four'].
  static List<String> _clauseSegments(String text) {
    final List<String> out = <String>[];
    int start = 0;
    for (int i = 0; i < text.length - 1; i++) {
      final String ch = text[i];
      if ((ch == '.' || ch == ',' || ch == '—') && text[i + 1] == ' ') {
        out.add(text.substring(start, i + 1));
        start = i + 2;
      }
    }
    out.add(text.substring(start));
    return out;
  }

  /// [t] with `{placeholder}` substitution (counts, names).
  String tf(String key, Map<String, Object?> args) {
    String out = t(key);
    args.forEach((String name, Object? value) {
      out = out.replaceAll('{$name}', '$value');
    });
    return out;
  }

  bool get _isEnglish => locale.languageCode == 'en';
  bool get _isGerman => locale.languageCode == 'de';

  static const Map<String, List<String>> _monthAbbrev =
      <String, List<String>>{
    'en': <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ],
    'de': <String>[
      'Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun',
      'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
    ],
    'fr': <String>[
      'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
      'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
    ],
  };

  String _month(int month) =>
      _monthAbbrev[locale.languageCode]![month - 1];

  /// `5:57 PM` in English, `17:57` in German/French.
  String formatTimeOfDay(DateTime at) {
    final String mm = at.minute.toString().padLeft(2, '0');
    if (_isEnglish) {
      final int h12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
      final String suffix = at.hour < 12 ? 'AM' : 'PM';
      return '$h12:$mm $suffix';
    }
    final String hh = at.hour.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  /// `Dec 25` / `25. Dez` / `25 déc.`
  String formatShortDate(DateTime at) {
    if (_isEnglish) return '${_month(at.month)} ${at.day}';
    if (_isGerman) return '${at.day}. ${_month(at.month)}';
    return '${at.day} ${_month(at.month)}';
  }

  /// The notes stamp (`25 Dec · 17:57` was the old hardcoded shape,
  /// now native per locale).
  String formatDateTime(DateTime at) =>
      '${formatShortDate(at)} · ${formatTimeOfDay(at)}';

  /// [formatDateTime] for call sites that hold a [Locale] but no
  /// strings map (the notes stamp) — formatting needs only the
  /// locale tables, never the JSON.
  static String formatDateTimeFor(Locale locale, DateTime at) =>
      AppLocalizations(locale, const <String, String>{})
          .formatDateTime(at);

  /// Thousands separators: `1,234` / `1.234` / `1 234`.
  String formatNumber(int value) {
    final String sep = _isEnglish ? ',' : (_isGerman ? '.' : ' ');
    final String digits = value.abs().toString();
    final StringBuffer out = StringBuffer(value < 0 ? '-' : '');
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(sep);
      out.write(digits[i]);
    }
    return out.toString();
  }

  /// `47 of 47` / `47 von 47` / `47 sur 47` — via the `format.of_total`
  /// template so the wording, not just the digits, is the locale's.
  String formatOfTotal(int current, int total) => tf(
        'format.of_total',
        <String, Object?>{
          'a': formatNumber(current),
          'b': formatNumber(total),
        },
      );
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.isSupported(locale);

  @override
  Future<AppLocalizations> load(Locale locale) {
    // SynchronousFuture: resolves in the same frame pump, in tests
    // and in the app alike. English underneath (see class doc).
    final Map<String, String> strings = switch (locale.languageCode) {
      'de' => <String, String>{
          ...AppLocalizations.stringsEn,
          ...AppLocalizations.stringsDe,
        },
      'fr' => <String, String>{
          ...AppLocalizations.stringsEn,
          ...AppLocalizations.stringsFr,
        },
      _ => AppLocalizations.stringsEn,
    };
    return SynchronousFuture<AppLocalizations>(
      AppLocalizations(locale, strings),
    );
  }

  @override
  bool shouldReload(covariant _AppLocalizationsDelegate old) => false;
}

/// `context.tr('settings.language')` — the read-everywhere accessor.
extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n =>
      AppLocalizations.of(this) ?? AppLocalizations.fallback;

  String tr(String key) => l10n.t(key);
}

/// Material-locale shell: claims en/de/fr, renders the built-in
/// (English) MaterialLocalizations. Loads the default delegate's
/// instance rather than constructing one — DefaultMaterialLocalizations'
/// own constructor signature is not ours to lean on. See
/// [AppLocalizations.delegates].
class _AppMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _AppMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.isSupported(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      DefaultMaterialLocalizations.delegate.load(const Locale('en'));

  @override
  bool shouldReload(covariant _AppMaterialLocalizationsDelegate old) =>
      false;
}

/// Cupertino-locale shell, same reasoning as the Material one.
class _AppCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _AppCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.isSupported(locale);

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      DefaultCupertinoLocalizations.delegate.load(const Locale('en'));

  @override
  bool shouldReload(covariant _AppCupertinoLocalizationsDelegate old) =>
      false;
}
