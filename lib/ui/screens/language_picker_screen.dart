import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/language_provider.dart';
import '../widgets/common_widgets.dart';

/// First-launch language picker, shown between the studio intro and the
/// splash — but only when no language preference has ever been saved
/// (see `languagePreferenceProvider`; the root router owns that gate).
///
/// A non-English player finds their language immediately, in its own
/// name, instead of hunting through an English Settings screen. The
/// pre-selected row is the device default the language provider already
/// resolved (EN/DE/FR device, else English), so the screen renders in
/// the player's language before they touch anything.
///
/// Confirming writes the preference first (`LanguageNotifier.setLanguage`
/// awaits the write, then marks the choice made) and only then calls
/// [onConfirmed]: the splash mounts afterwards, under a `MaterialApp`
/// already speaking the chosen language, so splash, home and chat are
/// in it from their first frame.
class LanguagePickerScreen extends ConsumerStatefulWidget {
  const LanguagePickerScreen({this.onConfirmed, super.key});

  /// Called after the choice is written. The root router does not need
  /// it (the preference provider's flip rebuilds the router by itself);
  /// it exists for hosts/tests that mount the picker standalone.
  final VoidCallback? onConfirmed;

  @override
  ConsumerState<LanguagePickerScreen> createState() =>
      _LanguagePickerScreenState();
}

/// Row order: English, Français, Deutsch — the order the languages are
/// named in the brief, not the locale table's.
const List<Locale> _pickerLocales = <Locale>[
  Locale('en'),
  Locale('fr'),
  Locale('de'),
];

/// The English gloss under each native name, so nobody has to guess
/// which row is theirs. These stay English in every locale on purpose:
/// they are labels *about* the languages, not UI copy.
const Map<String, String> _englishGloss = <String, String>{
  'en': 'English',
  'fr': 'French',
  'de': 'German',
};

class _LanguagePickerScreenState extends ConsumerState<LanguagePickerScreen> {
  late Locale _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // No preference is saved when this screen shows, so the provider's
    // current value is exactly the device-detected default (or English
    // when the device language is not one we ship).
    _selected = ref.read(languageProvider);
  }

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    await ref.read(languageProvider.notifier).setLanguage(_selected);
    if (!mounted) return;
    widget.onConfirmed?.call();
  }

  @override
  Widget build(BuildContext context) {
    // Material (not ColoredBox) as the root: the language rows are
    // InkWells, and an InkWell without a Material ancestor throws on
    // its first build — the picker has no Scaffold of its own.
    return Material(
      color: AppColors.bootBlack,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
          child: Column(
            children: <Widget>[
              const SizedBox(height: 56),
              Text(
                context.tr('picker.eyebrow'),
                textAlign: TextAlign.center,
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 21,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 26),
              // The instruction in all three shipped languages at once:
              // whichever one the player reads is theirs, before any
              // choice is made.
              const Text(
                'Choose your language',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTypography.inter,
                  fontSize: 13.5,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 3),
              const Text(
                'Choisissez votre langue',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTypography.inter,
                  fontSize: 13.5,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 3),
              const Text(
                'Wählen Sie Ihre Sprache',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTypography.inter,
                  fontSize: 13.5,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 36),
              for (final Locale option in _pickerLocales) ...<Widget>[
                _LanguageRow(
                  locale: option,
                  selected: option.languageCode == _selected.languageCode,
                  onTap: _busy
                      ? null
                      : () => setState(() => _selected = option),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 16),
              // The same filled amber plate as the store's purchase CTA:
              // the one primary action of this screen wears the app's
              // one purchase-action colour.
              ConsoleButton(
                label: context.tr('picker.confirm'),
                premium: true,
                height: 54,
                busy: _busy,
                onPressed: _busy ? null : () => unawaited(_confirm()),
              ),
              const Spacer(),
              Text(
                context.tr('picker.footer'),
                textAlign: TextAlign.center,
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 17,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tappable language row: the native name in the console voice, the
/// English gloss small beneath it, a check on the pre-selected row.
class _LanguageRow extends StatelessWidget {
  const _LanguageRow({
    required this.locale,
    required this.selected,
    required this.onTap,
  });

  final Locale locale;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 13, 14, 13),
        decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: selected ? AppColors.accentTide : AppColors.slateBorder,
            width: selected ? 1 : 0.8,
          ),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    AppLocalizations.nativeName(locale),
                    style: AppTypography.displayBase.copyWith(
                      fontSize: 16,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _englishGloss[locale.languageCode] ?? '',
                    style: const TextStyle(
                      fontFamily: AppTypography.inter,
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_rounded,
                size: 20,
                color: AppColors.accentTide,
              ),
          ],
        ),
      ),
    );
  }
}
