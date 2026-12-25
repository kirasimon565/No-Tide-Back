import 'dart:convert';

import 'package:flutter/cupertino.dart'
    show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/material.dart'
    show DefaultMaterialLocalizations, MaterialLocalizations;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

/// The game's UI strings, per language (Phase 1 — UI chrome only; the
/// story script in `assets/scripts/` is deliberately untouched).
///
/// Strings live in `assets/translations/{en,de,fr}.json` as flat
/// `section.key` maps. A locale's map is merged over English, so a key
/// missing from de/fr falls back to the English sentence rather than to
/// the raw key — the key only surfaces if the string exists nowhere.
///
/// No `intl`/`flutter_localizations` dependency on purpose: the pubspec
/// floor is Dart >=3.7, and the current `intl` needs ^3.9 while
/// `flutter_localizations` drags `intl` in with it. Three locales of
/// date/time/number formatting is a small table, so it lives here as
/// [_monthAbbrev] and friends — every date, time and number the UI
/// shows must go through these helpers, never a hardcoded string.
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
  Future<AppLocalizations> load(Locale locale) async {
    final Map<String, String> english = await _loadMap('en');
    if (locale.languageCode == 'en') {
      return AppLocalizations(locale, english);
    }
    final Map<String, String> local = await _loadMap(locale.languageCode);
    // English underneath: a missing de/fr key reads in English, never
    // as a raw `settings.sound.…` in front of the player.
    return AppLocalizations(locale, <String, String>{...english, ...local});
  }

  @override
  bool shouldReload(covariant _AppLocalizationsDelegate old) => false;

  Future<Map<String, String>> _loadMap(String code) async {
    try {
      final String raw =
          await rootBundle.loadString('assets/translations/$code.json');
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded.map(
          (String k, dynamic v) => MapEntry<String, String>(k, '$v'),
        );
      }
    } catch (_) {
      // A missing asset must never take the app down with it; the
      // merged-English fallback (or bare keys) carries the UI.
    }
    return const <String, String>{};
  }
}

/// `context.tr('settings.language')` — the read-everywhere accessor.
extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n =>
      AppLocalizations.of(this) ?? AppLocalizations.fallback;

  String tr(String key) => l10n.t(key);
}

/// Material-locale shell: claims en/de/fr, renders the default
/// MaterialLocalizations wording. See [AppLocalizations.delegates].
class _AppMaterialLocalizations extends DefaultMaterialLocalizations {
  _AppMaterialLocalizations(Locale locale) : super(locale: locale);
}

class _AppMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _AppMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.isSupported(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) async =>
      _AppMaterialLocalizations(locale);

  @override
  bool shouldReload(covariant _AppMaterialLocalizationsDelegate old) =>
      false;
}

/// Cupertino-locale shell, same reasoning as the Material one.
class _AppCupertinoLocalizations extends DefaultCupertinoLocalizations {
  _AppCupertinoLocalizations(Locale locale) : super(locale: locale);
}

class _AppCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _AppCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.isSupported(locale);

  @override
  Future<CupertinoLocalizations> load(Locale locale) async =>
      _AppCupertinoLocalizations(locale);

  @override
  bool shouldReload(covariant _AppCupertinoLocalizationsDelegate old) =>
      false;
}
