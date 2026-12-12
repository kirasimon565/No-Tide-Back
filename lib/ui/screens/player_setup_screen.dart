import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/player_profile.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import 'phone_inbox_screen.dart';
import '../../core/util/report.dart';

/// Screen 3 — Device registration.
///
/// Captures {player_name} and {player_gender}, then seeds the pronoun map used
/// by the script interpolation (`{they}`, `{them}`, `{their}`, `{bro_sis}`).
///
/// The boot action is guarded end-to-end: every stage reports to the console
/// plate, nothing waits on the interpreter (which parks at the first `@choice`
/// by design), and a failure surfaces a retry instead of an endless spinner.
class PlayerSetupScreen extends ConsumerStatefulWidget {
  const PlayerSetupScreen({super.key});

  @override
  ConsumerState<PlayerSetupScreen> createState() => _PlayerSetupScreenState();
}

class _PlayerSetupScreenState extends ConsumerState<PlayerSetupScreen> {
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  PlayerGender _gender = PlayerGender.neutral;
  bool _booting = false;
  String _stage = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    final PlayerProfile existing = ref.read(gameStateProvider.notifier).profile;
    _nameController.text = existing.playerName == 'Player' ? '' : existing.playerName;
    _gender = existing.gender;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    if (_booting) return;
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a first name to register this device.');
      _nameFocus.requestFocus();
      return;
    }
    if (name.length > 16) {
      setState(() => _error = 'Keep it to 16 characters or less.');
      return;
    }
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();

    setState(() {
      _booting = true;
      _error = null;
      _stage = 'REGISTERING DEVICE...';
    });

    final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
    try {
      // Keep everything else on the profile: registration writes the name and
      // pronouns, and must not wipe a restored bio, notes or portrait.
      final PlayerProfile profile = notifier.profile.copyWith(
        playerName: name,
        gender: _gender,
      );
      await notifier.saveProfile(profile);

      setState(() => _stage = 'PARSING EPISODE...');
      // `.future` is already resolved after Screen 0's boot controller, so this
      // is instant on a warm start and ~300 ms on a cold one. The timeout makes
      // a broken asset bundle a visible error instead of a hang.
      final parsed = await ref
          .read(ntbProgramProvider.future)
          .timeout(const Duration(seconds: 20));

      setState(() => _stage = 'OPENING RELAY...');
      // Returns as soon as the first scene is on screen (it must — the
      // interpreter parks at the first @choice and awaiting it deadlocks).
      await notifier
          .startNewGame(program: parsed.program)
          .timeout(const Duration(seconds: 20));

      if (!mounted) return;
      setState(() {
        _booting = false;
        _stage = '';
      });
      _goToPhone();
    } on TimeoutException {
      _fail('The relay did not answer. Try again in a moment.');
    } catch (error) {
      // Was `_fail('$error')`: the registration plate printed the raw Dart
      // exception, stack type and all, in the middle of a horror game.
      _fail(Report.fault(
        'PlayerSetupScreen.register',
        error,
        playerMessage: 'This device could not register. Try again - if it '
            'keeps happening, reopen the app.',
      ));
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _booting = false;
      _stage = '';
      _error = message;
    });
    ref.read(gameStateProvider.notifier).clearBootError();
  }

  void _goToPhone() {
    // The phone replaces the whole stack. There is no hub behind it any more,
    // and leaving the run must not drop the player back on registration: the
    // splash (the app root) is the only thing they should see behind them.
    Navigator.of(context).pushAndRemoveUntil(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 380),
        pageBuilder: (BuildContext c, Animation<double> a, Animation<double> b) =>
            const PhoneInboxScreen(firstLaunch: true),
        settings: const RouteSettings(name: 'phone'),
        transitionsBuilder: (
          BuildContext c,
          Animation<double> a,
          Animation<double> b,
          Widget child,
        ) =>
            FadeTransition(opacity: a, child: child),
      ),
      // The splash is the app root and must stay first in the stack, so the
      // only route removed is registration itself.
      (Route<dynamic> route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    final String name = _nameController.text.trim();
    // Preview in the player's own casing: the sample thread is showing them
    // what the characters will call them, so it should read like a name.
    final String previewName = name.isEmpty ? 'you' : name;

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // Deliberately the same masthead as the player profile: this page
              // is the same kind of object — a written sheet about you — and the
              // hand-written voice has to carry from one to the other.
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: 'Release Form',
                  pronouns: 'B.H. · Island Contract',
                  // The disc is the player's, so it fills in as they sign: the
                  // page stops looking like a form and starts looking like
                  // theirs.
                  initials: name.isEmpty ? '?' : name[0].toUpperCase(),
                  avatarSize: 96,
                  bandHeight: 140,
                  trailing: IconButton(
                    onPressed: _booting ? null : () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(26, 6, 26, 44),
                  children: <Widget>[
                    Text(
                      'B.H. HOLDINGS · CONFIDENTIAL',
                      style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Before we put a phone in your hand',
                      style: AppTypography.scriptHeading.copyWith(fontSize: 30),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Everyone on this island signed one of these. Beatrice signed '
                      'hers without reading it. Sign yours with your eyes open.',
                      style: AppTypography.scriptBody.copyWith(
                        fontSize: 17,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 26),

                    _ScriptLabel('I sign as'),
                    _UnderlinedField(
                      controller: _nameController,
                      focusNode: _nameFocus,
                      hint: 'Your name',
                      maxLength: 16,
                      onChanged: (_) => setState(() => _error = null),
                    ),
                    const SizedBox(height: 24),

                    _ScriptLabel('Call me'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 18,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final PlayerGender gender in PlayerGender.values)
                          _PronounLink(
                            label: gender.shortPronouns,
                            selected: _gender == gender,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _gender = gender);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // The fiction of the form: a short clause list, written by
                    // hand, that says what the terms actually are.
                    const _Clause(
                      number: '1.',
                      text: 'You are here by invitation. The invitation can be '
                          'withdrawn. You will not be told when.',
                    ),
                    const _Clause(
                      number: '2.',
                      text: 'You will not discuss what you see, hear, or are sent '
                          'while on the island.',
                    ),
                    const _Clause(
                      number: '3.',
                      text: 'B.H. is not responsible for anything that happens '
                          'after the tide turns.',
                    ),
                    const SizedBox(height: 14),

                    _ScriptLabel('Where your name shows up'),
                    const SizedBox(height: 8),
                    ConsolePreview(gender: _gender, playerName: previewName),
                    const SizedBox(height: 24),

                    if (_error != null) ...<Widget>[
                      _ErrorPlate(message: _error!),
                      const SizedBox(height: 16),
                    ],

                    _SignPlate(
                      busy: _booting,
                      onPressed: _booting ? null : _boot,
                    ),
                    // The internal stage names (parsing, relay) are diagnostics,
                    // not fiction — they stay a quiet line under the signature.
                    if (_booting && _stage.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        _stage,
                        textAlign: TextAlign.center,
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Your name is fixed once you sign.',
                      textAlign: TextAlign.center,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 15,
                        color: AppColors.accentCrimson.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sample of the thread the name will appear in — the page's proof that the
/// form is about a real character, not a settings screen.
class ConsolePreview extends StatelessWidget {
  const ConsolePreview({
    required this.gender,
    required this.playerName,
    super.key,
  });

  final PlayerGender gender;
  final String playerName;

  @override
  Widget build(BuildContext context) {
    final Map<String, String> tokens = PlayerProfile(
      playerName: playerName,
      gender: gender,
    ).interpolationTokens;

    String resolve(String raw) {
      String out = raw;
      tokens.forEach((String k, String v) => out = out.replaceAll('{$k}', v));
      return out;
    }

    // The line that carries the name is the one in the accent colour — that is
    // the whole point of the sample: seeing the name arrive in someone's mouth.
    const String named = 'hey {player_name}! did {they} get home ok? night {bro_sis}';
    const String about = 'give {them} 5 min abi, not everyone wakes up at 6am';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Chloe · 06:03',
          style: AppTypography.scriptCaption.copyWith(
            fontSize: 14,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          resolve(named),
          style: AppTypography.scriptBody.copyWith(
            fontSize: 17,
            height: 1.35,
            color: AppColors.accentTide,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Maya · 07:42',
          style: AppTypography.scriptCaption.copyWith(
            fontSize: 14,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          resolve(about),
          style: AppTypography.scriptBody.copyWith(
            fontSize: 17,
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// One hand-written clause of the release form.
class _Clause extends StatelessWidget {
  const _Clause({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 24,
            child: Text(
              number,
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 16,
                color: AppColors.textMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: AppTypography.scriptBody.copyWith(
                fontSize: 16,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The signature line, drawn as a pen stroke rather than a console button.
class _SignPlate extends StatelessWidget {
  const _SignPlate({
    required this.busy,
    required this.onPressed,
  });

  /// The word on the signature line never changes: this is a form being signed,
  /// and a form that relabels itself mid-signature reads like a broken app.
  static const String label = 'SIGN & BEGIN';

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !busy;
    final Color ink = enabled ? AppColors.accentTide : AppColors.textMuted;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  // A signature field, not a button: the pen mark, the word in
                  // the player's own hand, the rule to write on.
                  Text(
                    'X',
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 20,
                      color: ink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      style: AppTypography.scriptHeading.copyWith(
                        fontSize: 26,
                        letterSpacing: 0.8,
                        color: ink,
                      ),
                    ),
                  ),
                  if (busy)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SizedBox(
                        height: 14,
                        width: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.3,
                          valueColor: AlwaysStoppedAnimation<Color>(ink),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                height: 1,
                color: AppColors.accentTide.withValues(alpha: enabled ? 0.45 : 0.18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A ruled line with hand-written text over it, matching the profile.
class _UnderlinedField extends StatelessWidget {
  const _UnderlinedField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.maxLength,
    this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final int maxLength;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      maxLength: maxLength,
      onChanged: onChanged,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.deny(RegExp('[<>]')),
      ],
      cursorColor: AppColors.accentTide,
      cursorWidth: 1.4,
      style: AppTypography.scriptInput,
      decoration: InputDecoration(
        isDense: true,
        counterStyle: AppTypography.scriptCaption.copyWith(fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        hintText: hint,
        hintStyle: AppTypography.scriptInput.copyWith(
          color: AppColors.textMuted.withValues(alpha: 0.55),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(
            color: AppColors.divider.withValues(alpha: 0.7),
            width: 0.8,
          ),
        ),
        focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: AppColors.accentTide, width: 1),
        ),
        border: const UnderlineInputBorder(),
      ),
    );
  }
}

/// Hand-written label, matching the profile screen's headings.
class _ScriptLabel extends StatelessWidget {
  const _ScriptLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: AppTypography.scriptCaption.copyWith(fontSize: 16),
      );
}

/// A selectable pronoun, written rather than boxed.
class _PronounLink extends StatelessWidget {
  const _PronounLink({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.only(bottom: 3),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppColors.accentTide : Colors.transparent,
              width: 1.6,
            ),
          ),
        ),
        child: Text(
          label,
          style: AppTypography.scriptCaption.copyWith(
            fontSize: 19,
            color: selected ? AppColors.accentTide : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

class _ErrorPlate extends StatelessWidget {
  const _ErrorPlate({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.accentCrimson.withValues(alpha: 0.09),
        border: Border.all(
          color: AppColors.accentCrimson.withValues(alpha: 0.55),
          width: 0.8,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(Icons.error_outline_rounded, size: 15, color: AppColors.accentCrimson),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTypography.bodySmall.copyWith(
                fontSize: 12,
                height: 1.5,
                color: AppColors.accentCrimson.withValues(alpha: 0.95),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
