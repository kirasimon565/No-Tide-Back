import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/store_skus.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/util/report.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../providers/language_provider.dart';
import '../../providers/vibration_provider.dart';
import '../../services/account_deletion.dart';
import '../../services/reward_ad_service.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/gesture_bar.dart';
import '../widgets/ntb_status_bar.dart';
import 'wallpaper_picker_screen.dart';

/// The Settings app (round 13): device behaviour, not identity.
///
/// Four groups in cards on `#0F0F0F` — Sound (key/text sounds, music),
/// Playback (master mute, message pace — the relocated 1x/2x/4x/6x
/// selector), Wallpaper (the existing picker, untouched) and Account
/// (sign out, delete account). No coins; the small version footer is
/// the hidden developer-jump gesture (seven taps — see `_onVersionTap`). Every
/// toggle writes through the game-state provider to prefs and the live
/// audio bus; pace writes the same delivery-speed variable the chat
/// reads.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busy = false;

  int _versionTaps = 0;

  /// UMP privacy-options entry point, shown only where Google requires
  /// one (EEA/UK). Resolved asynchronously when Settings opens; stays
  /// hidden everywhere else and on any consent-runtime failure.
  bool _privacyOptionsRequired = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrivacyOptionsRequirement());
  }

  Future<void> _loadPrivacyOptionsRequirement() async {
    final bool required = await RewardAdService.isPrivacyOptionsRequired();
    if (mounted && required) {
      setState(() => _privacyOptionsRequired = true);
    }
  }

  Future<void> _confirmSignOut() async {
    if (_busy) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          dialog.tr('settings.signout.title'),
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFFFFFFFF),
          ),
        ),
        content: Text(
          StoreSkus.paidEconomyEnabled
              ? dialog.tr('settings.signout.body_paid')
              : dialog.tr('settings.signout.body_free'),
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: Color(0xFF8E8E93),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(
              dialog.tr('settings.signout.stay'),
              style: const TextStyle(fontFamily: 'Inter', color: Color(0xFF8E8E93)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(
              dialog.tr('settings.signout.confirm'),
              style: const TextStyle(fontFamily: 'Inter', color: Color(0xFFFF3B30)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    final bool signedOut =
        await ref.read(economyProvider.notifier).signOut();
    if (!mounted) return;
    if (!signedOut) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('settings.signout.busy'))),
      );
      return;
    }
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  /// Deletes the account (moved here from the profile modal, round 13).
  ///
  /// Two gates, because this cannot be undone: a dialog that says exactly
  /// what is lost, then a typed word. The order is remote-then-local (see
  /// `GameStore.deleteAccount`), so a network failure leaves the player's
  /// game exactly as it was and the dialog says so.
  Future<void> _confirmDeleteAccount() async {
    if (_busy) return;
    setState(() => _busy = true);
    bool deleted = false;
    try {
      final bool? typed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialog) => const _DeleteAccountDialog(),
      );
      if (typed != true || !mounted) return;

      await ref.read(economyProvider.notifier).deleteAccount();
      deleted = true;
      if (!mounted) return;
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    } on AccountDeletionException catch (error) {
      Report.log('deleteAccount: ${error.message}');
      if (mounted) await _showDeleteFailed(error.message);
    } catch (error) {
      Report.log('deleteAccount: $error');
      if (mounted) {
        await _showDeleteFailed(
          context.tr('settings.delete_failed.body'),
        );
      }
    } finally {
      if (mounted && !deleted) setState(() => _busy = false);
    }
  }

  Future<void> _showDeleteFailed(String message) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          dialog.tr('settings.delete_failed.title'),
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFFFFFFFF),
          ),
        ),
        content: Text(
          message,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: Color(0xFF8E8E93),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(
              dialog.tr('common.close'),
              style: const TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF)),
            ),
          ),
        ],
      ),
    );
  }

  void _showPaceSheet(double pace) {
    final Color accent =
        ref.read(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  sheet.tr('settings.playback.pace_sheet_title'),
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFFFFFF),
                  ),
                ),
              ),
            ),
            for (final double option in const <double>[1, 2, 4, 6])
              SizedBox(
                height: 54,
                child: ListTile(
                  title: Text(
                    '${context.l10n.formatDecimal(option, 0)}x',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      color: Color(0xFFFFFFFF),
                    ),
                  ),
                  trailing: option == pace
                      ? Icon(Icons.check, color: accent, size: 20)
                      : null,
                  onTap: () {
                    ref
                        .read(gameStateProvider.notifier)
                        .setPace(option);
                    Navigator.of(sheet).pop();
                  },
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Phase 1: pick the interface language. Same sheet shape as the
  /// pace picker; the options wear their own names in every locale
  /// (English / Deutsch / Français), and the check follows the
  /// notifier, so the choice reads back correctly after a change.
  /// The change itself is instant — the app rebuilds in place.
  void _showLanguageSheet(Locale current) {
    final Color accent =
        ref.read(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  sheet.tr('settings.language'),
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFFFFFF),
                  ),
                ),
              ),
            ),
            for (final Locale option in AppLocalizations.supportedLocales)
              SizedBox(
                height: 54,
                child: ListTile(
                  title: Text(
                    AppLocalizations.nativeName(option),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      color: Color(0xFFFFFFFF),
                    ),
                  ),
                  trailing: option == current
                      ? Icon(Icons.check, color: accent, size: 20)
                      : null,
                  onTap: () {
                    unawaited(ref
                        .read(languageProvider.notifier)
                        .setLanguage(option));
                    Navigator.of(sheet).pop();
                  },
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Seven taps on the version footer open the developer jumps. Hidden from
  /// players — nothing in the UI says this exists — and every jump is a fresh
  /// run start through the same code as replaying a chapter, so it can never
  /// strand the player in a state the shipped flows cannot produce. It exists
  /// so verifying a late scene never means replaying the season from the top.
  void _onVersionTap() {
    _versionTaps++;
    if (_versionTaps >= 7) {
      _versionTaps = 0;
      _showDevJumpSheet();
    }
  }

  void _showDevJumpSheet() {
    final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Developer jumps',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFFFFFF),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Starts a fresh run at the chosen episode or part — chats, '
                  'evidence and progress are replaced. Episode openings show '
                  'the arrival screen; part jumps go straight in.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: Color(0xFF98989F),
                  ),
                ),
                const SizedBox(height: 12),
                for (
                  final int episode in AppConfig.episodeScripts.keys
                ) ...<Widget>[
                  _devJumpRow(
                    sheetContext,
                    'Episode $episode — opening',
                    () => notifier.startEpisode(episodeNumber: episode),
                  ),
                  for (
                    int k = 2;
                    k <= AppConfig.episodeScripts[episode]!.length;
                    k++
                  )
                    _devJumpRow(
                      sheetContext,
                      'Episode $episode — Part $k',
                      () => notifier.debugJumpToPart(
                        AppConfig.startPartIn(
                              AppConfig.episodeScripts,
                              episode,
                            ) +
                            k -
                            1,
                      ),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _devJumpRow(
    BuildContext sheetContext,
    String label,
    Future<void> Function() jump,
  ) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        label,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          color: Color(0xFFFFFFFF),
        ),
      ),
      trailing: const Icon(Icons.chevron_right, color: Color(0xFF636366)),
      onTap: () async {
        final NavigatorState sheetNavigator = Navigator.of(sheetContext);
        final bool? go = await showDialog<bool>(
          context: sheetContext,
          builder: (BuildContext dialogContext) => AlertDialog(
            backgroundColor: const Color(0xFF1C1C1E),
            title: Text(
              'Jump to $label?',
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 16,
                color: Color(0xFFFFFFFF),
              ),
            ),
            content: const Text(
              'Starts a fresh run there. The current run's chats and '
              'progress will be replaced and cannot be recovered.',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: Color(0xFF98989F),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Jump'),
              ),
            ],
          ),
        );
        if (go != true) return;
        sheetNavigator.pop();
        await jump();
        if (mounted) Navigator.of(context).maybePop();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final Color accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
    final bool vibrationOn = ref.watch(vibrationEnabledProvider);
    final Locale language = ref.watch(languageProvider);
    final bool subtitlesOn = ref.watch(subtitlesEnabledProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F0F),
      body: EdgeSwipeBack(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            SafeArea(
              bottom: false,
              child: Column(
                children: <Widget>[
                  NtbStatusBar(game: game),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 32),
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
                          child: Text(
                            context.tr('settings.title'),
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        ),
                        _SettingsGroup(
                          header: context.tr('settings.group.sound'),
                          rows: <Widget>[
                            _ToggleRow(
                              label: context.tr('settings.sound.key_sounds'),
                              detail: context.tr('settings.sound.key_sounds_detail'),
                              value: !game.sfxMuted,
                              accent: accent,
                              onChanged: (bool on) =>
                                  notifier.setSoundEnabled(sfx: on),
                            ),
                            _ToggleRow(
                              label: context.tr('settings.sound.music'),
                              detail: context.tr('settings.sound.music_detail'),
                              value: !game.musicMuted,
                              accent: accent,
                              onChanged: (bool on) =>
                                  notifier.setSoundEnabled(music: on),
                            ),
                            _ToggleRow(
                              label: context.tr('settings.sound.vibration'),
                              detail: context.tr('settings.sound.vibration_detail'),
                              value: vibrationOn,
                              accent: accent,
                              onChanged: (bool on) => ref
                                  .read(vibrationEnabledProvider.notifier)
                                  .setEnabled(on),
                            ),
                            _ToggleRow(
                              label: context.tr('settings.sound.subtitles'),
                              detail: context.tr('settings.sound.subtitles_detail'),
                              value: subtitlesOn,
                              accent: accent,
                              onChanged: (bool on) => ref
                                  .read(subtitlesEnabledProvider.notifier)
                                  .setEnabled(on),
                            ),
                          ],
                        ),
                        const SizedBox(height: 28),
                        _SettingsGroup(
                          header: context.tr('settings.group.playback'),
                          rows: <Widget>[
                            _ToggleRow(
                              label: context.tr('settings.playback.master_mute'),
                              detail: context.tr('settings.playback.master_mute_detail'),
                              // ON = muted: the switch reads with its label.
                              value: game.isMuted,
                              accent: accent,
                              onChanged: (bool on) {
                                if (on != game.isMuted) notifier.toggleMute();
                              },
                            ),
                            _NavRow(
                              label: context.tr('settings.playback.pace'),
                              detail: context.tr('settings.playback.pace_detail'),
                              value: '${context.l10n.formatDecimal(game.paceMultiplier, 0)}x',
                              onTap: () => _showPaceSheet(game.paceMultiplier),
                            ),
                          ],
                        ),
                        const SizedBox(height: 28),
                        _SettingsGroup(
                          header: context.tr('settings.group.wallpaper'),
                          rows: <Widget>[
                            _NavRow(
                              label: context.tr('settings.wallpaper'),
                              detail: context.tr('settings.wallpaper_detail'),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext _) =>
                                      const WallpaperPickerScreen(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 28),
                        _SettingsGroup(
                          header: context.tr('settings.group.general'),
                          rows: <Widget>[
                            _NavRow(
                              label: context.tr('settings.language'),
                              detail: context.tr('settings.language_detail'),
                              value: AppLocalizations.nativeName(language),
                              onTap: () => _showLanguageSheet(language),
                            ),
                            if (_privacyOptionsRequired)
                              _NavRow(
                                label: context.tr('settings.manage_ad_consent'),
                                onTap: RewardAdService.showPrivacyOptionsForm,
                              ),
                          ],
                        ),
                        if (economy.isSignedIn) ...<Widget>[
                          const SizedBox(height: 28),
                          _SettingsGroup(
                            header: context.tr('settings.group.account'),
                            rows: <Widget>[
                              _ActionRow(
                                label: context.tr('settings.account.sign_out'),
                                onTap: _busy ? null : _confirmSignOut,
                              ),
                              _ActionRow(
                                label: context.tr('settings.account.delete'),
                                onTap: _busy ? null : _confirmDeleteAccount,
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 28),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _onVersionTap,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 10,
                            ),
                            child: Center(
                              child: Text(
                                'v${AppConfig.version}',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  color: Color(0xFF636366),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: GestureBar(
                edgeBack: false,
                onHome: () => goToPhoneHome(context),
                onBack: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One settings group: a 13px grey uppercase header over a `#1C1C1E`
/// card (14px radius, 1px `#2C2C2E` border, 16px side margins), rows
/// 54px with separators inset 16px from the left.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.header, required this.rows});

  final String header;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            header,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              color: Color(0xFF8E8E93),
            ),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF2C2C2E)),
          ),
          child: Column(
            children: <Widget>[
              for (int i = 0; i < rows.length; i++) ...<Widget>[
                if (i > 0)
                  Container(
                    height: 1,
                    margin: const EdgeInsets.only(left: 16),
                    color: const Color(0xFF2C2C2E),
                  ),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.detail,
    required this.value,
    required this.accent,
    required this.onChanged,
  });

  final String label;
  final String detail;
  final bool value;
  final Color accent;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // minHeight, not height: a longer translation wraps the label
    // onto a second line and the row grows with it (Phase 2).
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 54),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      color: Color(0xFFFFFFFF),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Color(0xFF6E6E73),
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeTrackColor: accent,
              activeThumbColor: const Color(0xFFFFFFFF),
              inactiveTrackColor: const Color(0xFF2C2C2E),
              inactiveThumbColor: const Color(0xFF8E8E93),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.label,
    this.detail,
    required this.onTap,
    this.value,
  });

  final String label;
  final String? detail;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        color: Color(0xFFFFFFFF),
                      ),
                    ),
                    if (detail != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        detail!,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: Color(0xFF6E6E73),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (value != null)
                Text(
                  value!,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: Color(0xFF8E8E93),
                  ),
                ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: Color(0xFF8E8E93),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A destructive-red text row (account actions): 54px, red label.
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 16,
                color: onTap == null
                    ? const Color(0xFF8E8E93)
                    : const Color(0xFFFF3B30),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The last gate before an account is deleted (moved from the profile
/// modal, round 13; restyled sans). Everything this app sells is a coin
/// balance or an unlock on the account — the dialog names them out loud.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  static const String _word = 'delete';

  final TextEditingController _controller = TextEditingController();
  bool _understood = false;

  bool get _canDelete =>
      _understood && _controller.text.trim().toLowerCase() == _word;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1C1C1E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(
        context.tr('settings.delete.title'),
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Color(0xFFFFFFFF),
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              context.tr('settings.delete.body_intro'),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                color: Color(0xFF8E8E93),
              ),
            ),
            const SizedBox(height: 10),
            for (final String line in <String>[
              context.tr('settings.delete.line_coins'),
              context.tr('settings.delete.line_saves'),
              context.tr('settings.delete.line_chats'),
              context.tr('settings.delete.line_dossier'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '·  $line',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: Color(0xFF8E8E93),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              context.tr('settings.delete.refund_note'),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: Color(0xFF6E6E73),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Checkbox(
                  value: _understood,
                  onChanged: (bool? value) =>
                      setState(() => _understood = value ?? false),
                  side: const BorderSide(color: Color(0xFF2C2C2E)),
                  activeColor: const Color(0xFFFF3B30),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      context.tr('settings.delete.understand'),
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: Color(0xFFFFFFFF),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              onChanged: (_) => setState(() {}),
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 16,
                color: Color(0xFFFFFFFF),
              ),
              decoration: InputDecoration(
                hintText: context.tr('settings.delete.hint'),
                hintStyle: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  color: Color(0xFF8E8E93),
                ),
                enabledBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: Color(0xFF2C2C2E)),
                ),
                focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: Color(0xFFFF3B30)),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            context.tr('settings.delete.keep'),
            style: const TextStyle(fontFamily: 'Inter', color: Color(0xFF8E8E93)),
          ),
        ),
        TextButton(
          onPressed: _canDelete ? () => Navigator.of(context).pop(true) : null,
          child: Text(
            context.tr('settings.delete.confirm'),
            style: TextStyle(
              fontFamily: 'Inter',
              color: _canDelete
                  ? const Color(0xFFFF3B30)
                  : const Color(0xFF8E8E93),
            ),
          ),
        ),
      ],
    );
  }
}
