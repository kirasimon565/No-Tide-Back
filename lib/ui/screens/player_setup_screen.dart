import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_typography.dart';
import '../../models/player_profile.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../core/util/report.dart';
import 'phone_home_screen.dart';

/// Screen 3 — Device registration, presented as the release form itself.
///
/// A physical B.H. Holdings legal document the player signs: off-white paper
/// with a faint grain, serif contract text in ink, and handwriting reserved
/// for the one place a hand belongs — the signature line. Captures
/// {player_name} and {player_gender}, then seeds the pronoun map used by the
/// script interpolation (`{they}`, `{them}`, `{their}`, `{bro_sis}`).
///
/// The boot action is guarded end-to-end: every stage reports to the console
/// plate, nothing waits on the interpreter (which parks at the first `@choice`
/// by design), and a failure surfaces a retry instead of an endless spinner.
class PlayerSetupScreen extends ConsumerStatefulWidget {
  const PlayerSetupScreen({super.key});

  @override
  ConsumerState<PlayerSetupScreen> createState() => _PlayerSetupScreenState();
}

/// Paper, ink and stamp-red: the document's whole palette.
const Color _paper = Color(0xFFF2F0E9);
const Color _ink = Color(0xFF1A1A1A);
const Color _docGrey = Color(0xFF555555);
const Color _stampRed = Color(0xFFD32F2F);

const String _serif = 'Merriweather';
const String _mono = 'JetBrainsMono';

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
            const PhoneHomeScreen(firstLaunch: true),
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
      backgroundColor: _paper,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Paper grain over the flat off-white: a faint tooth to the sheet,
          // generated as a seamless tile so the page reads printed, not drawn.
          Image.asset(
            'assets/images/paper_grain.png',
            alignment: Alignment.topLeft,
            repeat: ImageRepeat.repeat,
            fit: BoxFit.none,
            errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                const SizedBox.shrink(),
          ),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(28, 20, 28, 44),
              children: <Widget>[
                // Letterhead: issuer top-left, classification stamp top-right.
                const Row(
                  children: <Widget>[
                    Flexible(
                      fit: FlexFit.loose,
                      child: Text(
                        'B.H. HOLDINGS',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTypography.inter,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2,
                          color: _ink,
                        ),
                      ),
                    ),
                    Spacer(),
                    Flexible(
                      fit: FlexFit.loose,
                      child: Text(
                        'CONFIDENTIAL',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: AppTypography.inter,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2,
                          color: _stampRed,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                const Text(
                  'RELEASE FORM',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: _serif,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Island Contract · Sector Four',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: _serif,
                    fontSize: 14,
                    color: _docGrey,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  height: 1,
                  color: _ink.withValues(alpha: 0.35),
                ),
                const SizedBox(height: 26),

                // The preamble, set like contract prose: justified serif,
                // with Beatrice's sentence picked out in heavy italic.
                Text.rich(
                  const TextSpan(
                    style: TextStyle(
                      fontFamily: _serif,
                      fontSize: 16,
                      height: 1.55,
                      color: _ink,
                    ),
                    children: <TextSpan>[
                      TextSpan(
                        text: 'Before we put a phone in your hand, read this. '
                            'Everyone on this island signed one of these. ',
                      ),
                      TextSpan(
                        text: 'Beatrice signed hers without reading it.',
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(text: ' Sign yours with your eyes open.'),
                    ],
                  ),
                  textAlign: TextAlign.justify,
                ),
                const SizedBox(height: 30),

                const _FormLabel('I sign as'),
                const SizedBox(height: 8),
                _SignatureField(
                  controller: _nameController,
                  focusNode: _nameFocus,
                  hint: 'Your name',
                  maxLength: 16,
                  onChanged: (_) => setState(() => _error = null),
                ),
                const SizedBox(height: 26),

                const _FormLabel('Call me'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 22,
                  runSpacing: 10,
                  children: <Widget>[
                    for (final PlayerGender gender in PlayerGender.values)
                      _PronounOption(
                        label: gender.shortPronouns,
                        selected: _gender == gender,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _gender = gender);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 30),

                // The terms, as a numbered clause list in the serif voice.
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

                const Text(
                  'Reference: How your name appears in system logs',
                  style: TextStyle(
                    fontFamily: AppTypography.inter,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0E0E0),
                    border: Border.all(color: const Color(0xFFCCCCCC)),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: ConsolePreview(
                    gender: _gender,
                    playerName: previewName,
                  ),
                ),
                const SizedBox(height: 24),

                if (_error != null) ...<Widget>[
                  _ErrorPlate(message: _error!),
                  const SizedBox(height: 16),
                ],

                _SignButton(
                  busy: _booting,
                  onPressed: _booting ? null : _boot,
                ),
                // The internal stage names (parsing, relay) are diagnostics,
                // not fiction — they stay a quiet line under the signature.
                if (_booting && _stage.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _stage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: _mono,
                      fontSize: 11,
                      color: Color(0xFF777777),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Your name is fixed once you sign.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTypography.inter,
                    fontSize: 12,
                    color: _stampRed,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A sample of the thread the name will appear in, typed on the reference
/// replica of a system log: monospace against the contract's serif, so the
/// two voices — the company, and the people — stay visibly different.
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
        const Text(
          'CHLOE · 06:03',
          style: TextStyle(
            fontFamily: _mono,
            fontSize: 11,
            letterSpacing: 0.4,
            color: _docGrey,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          resolve(named),
          style: const TextStyle(
            fontFamily: _mono,
            fontSize: 12,
            height: 1.5,
            color: _ink,
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'MAYA · 07:42',
          style: TextStyle(
            fontFamily: _mono,
            fontSize: 11,
            letterSpacing: 0.4,
            color: _docGrey,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          resolve(about),
          style: const TextStyle(
            fontFamily: _mono,
            fontSize: 12,
            height: 1.5,
            color: Color(0xFF333333),
          ),
        ),
      ],
    );
  }
}

/// One numbered clause of the release form, in the document's serif voice.
class _Clause extends StatelessWidget {
  const _Clause({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 26,
            child: Text(
              number,
              style: const TextStyle(
                fontFamily: _serif,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: _ink,
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontFamily: _serif,
                fontSize: 14,
                height: 1.5,
                color: _ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The execution button: a solid ink block, white serif caps — the print
/// equivalent of the stamp coming down.
class _SignButton extends StatelessWidget {
  const _SignButton({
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
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 56,
          width: double.infinity,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _ink,
            borderRadius: BorderRadius.circular(2),
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (busy) ...<Widget>[
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                const Text(
                  label,
                  style: TextStyle(
                    fontFamily: _serif,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The signature line: no box, no fill — a single ink rule to write on, with
/// the player's own hand as the input face.
class _SignatureField extends StatelessWidget {
  const _SignatureField({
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
      cursorColor: _ink,
      cursorWidth: 1.6,
      style: AppTypography.scriptInput.copyWith(
        fontSize: 28,
        height: 1.15,
        color: _ink,
      ),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        counterStyle: const TextStyle(
          fontFamily: AppTypography.inter,
          fontSize: 10,
          color: Color(0xFF777777),
        ),
        contentPadding: const EdgeInsets.only(top: 6, bottom: 10),
        hintText: hint,
        hintStyle: AppTypography.scriptInput.copyWith(
          fontSize: 24,
          color: _ink.withValues(alpha: 0.35),
        ),
        enabledBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: _ink, width: 1),
        ),
        focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: _ink, width: 1.5),
        ),
        border: const UnderlineInputBorder(
          borderSide: BorderSide(color: _ink, width: 1),
        ),
      ),
    );
  }
}

/// A small printed field label, in the document's one sans voice.
class _FormLabel extends StatelessWidget {
  const _FormLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontFamily: AppTypography.inter,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
          color: _ink,
        ),
      );
}

/// A selectable pronoun, set as underlined document text rather than a
/// control: the chosen one carries the ink underline.
class _PronounOption extends StatelessWidget {
  const _PronounOption({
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
              color: selected ? _ink : Colors.transparent,
              width: 1.5,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: _serif,
            fontSize: 16,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            color: selected ? _ink : _docGrey,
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
        color: _stampRed.withValues(alpha: 0.06),
        border: Border.all(
          color: _stampRed.withValues(alpha: 0.55),
          width: 0.8,
        ),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(Icons.error_outline_rounded, size: 15, color: _stampRed),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontFamily: AppTypography.inter,
                fontSize: 12.5,
                height: 1.45,
                color: _stampRed.withValues(alpha: 0.9),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
