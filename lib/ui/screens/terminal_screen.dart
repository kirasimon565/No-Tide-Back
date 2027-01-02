import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/store_skus.dart';
import '../../core/i18n/app_localizations.dart';
import '../../models/signal_tuner_math.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/language_provider.dart';
import '../../services/audio_service.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/store_modal_sheet.dart';

/// The unified Terminal app: one Linux-style shell hosting both tools.
///
/// Replaces the old Signal Tuner + Hacking Tool screens. The shell is a real
/// terminal (Termux/Kali flavour): `#050505` canvas, `#1A1A1A` header bar,
/// strict JetBrainsMono, a `{player}@relay:~$` prompt whose name comes from
/// the Profile, dynamic time/signal readouts, and a fixed diegetic battery
/// level. Gameplay and
/// outcome wiring are intentionally unchanged from the screens it replaces:
/// Episode 1's easy carrier grid runs as `decrypt_tool.sh` (with a scrolling
/// hex-dump backdrop and block progress), Episode 2's dual-axis tuner runs
/// as `signal_tuner.sh` (oscilloscope + block-bar sliders instead of stick
/// pads). Medium/hard difficulties and every `ep2_*` puzzle still route to
/// the tuner; `forceTool` overrides for manual launches.
enum TerminalTool { decrypt, tuner }

const Color _termBg = Color(0xFF050505);
const Color _termHeaderBg = Color(0xFF1A1A1A);
const Color _termGreen = Color(0xFF00FF41);
const Color _termAmber = Color(0xFFFFB340);
const Color _termRed = Color(0xFFFF5252);
const Color _termTargetRed = Color(0xFFFF3B30);
const Color _termCyan = Color(0xFF00E5FF);
const Color _termSoftCyan = Color(0xFF69D2E7);
const Color _termText = Color(0xFFD8D8D8);
const Color _termGrey = Color(0xFF8A8A8A);
const Color _termDim = Color(0xFF5A5A5A);
const Color _termLine = Color(0xFF2A2A2A);

TextStyle _ts(
  Color color, {
  double size = 13,
  FontWeight weight = FontWeight.normal,
  double height = 1.35,
}) =>
    TextStyle(
      fontFamily: 'JetBrainsMono',
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
    );

class TerminalScreen extends StatelessWidget {
  const TerminalScreen({
    required this.puzzleId,
    required this.difficulty,
    required this.targetFile,
    this.manual = false,
    this.forceTool,
    this.menu = false,
    super.key,
  });

  /// The Home-screen entry: the `ls -l` directory listing.
  const TerminalScreen.menu({super.key})
      : puzzleId = 'manual_terminal',
        difficulty = 'easy',
        targetFile = '',
        manual = true,
        forceTool = null,
        menu = true;

  final String puzzleId;
  final String difficulty;
  final String targetFile;

  /// Manual runs (Home grid, chat attachments) never resume the script.
  final bool manual;

  /// Forces a tool instead of the difficulty/`ep2_` auto-routing.
  final TerminalTool? forceTool;

  /// Opens on the directory listing instead of a running tool.
  final bool menu;

  TerminalTool get _autoTool =>
      difficulty.toLowerCase() == 'medium' ||
              difficulty.toLowerCase() == 'hard' ||
              puzzleId.startsWith('ep2_')
          ? TerminalTool.tuner
          : TerminalTool.decrypt;

  @override
  Widget build(BuildContext context) {
    if (menu) return const _TerminalMenu();
    final TerminalTool tool = forceTool ?? _autoTool;
    return switch (tool) {
      TerminalTool.tuner => _SignalTunerTool(
          puzzleId: puzzleId,
          difficulty: difficulty,
          targetFile: targetFile,
          manual: manual,
        ),
      TerminalTool.decrypt => _DecryptTool(
          puzzleId: puzzleId,
          difficulty: difficulty,
          targetFile: targetFile,
          manual: manual,
        ),
    };
  }
}

/// Header SIG level from the live network environment: offline reads
/// empty, a jammer/lockdown holds one red bar, interference two amber
/// bars, and anything else follows the raw signal strength. The header
/// watches the same state the interpreter's `@environment network=`
/// drives, so a story jammer visibly drops the relay's signal.
({int lit, Color color}) _sigLevel(String networkStatus, int signalStrength) {
  final String net = networkStatus.toUpperCase();
  if (net.contains('OFFLINE') || net.contains('NO SERVICE')) {
    return (lit: 0, color: _termRed);
  }
  if (net.contains('JAM') ||
      net.contains('LOCKDOWN') ||
      net.contains('TIMEOUT')) {
    return (lit: 1, color: _termRed);
  }
  if (net.contains('INTERFERENCE') || signalStrength <= 2) {
    return (lit: 2, color: _termAmber);
  }
  return (lit: signalStrength.clamp(3, 4).toInt(), color: _termGreen);
}

/// The shell's title bar: prompt left, device status right, close at the
/// far edge. Shared by the menu and both tools.
class _TermHeader extends ConsumerWidget {
  const _TermHeader({required this.game, required this.onClose});

  final GameScreenState game;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String rawName =
        ref.watch(gameStateProvider.select(
          (GameScreenState s) => s.profile.playerName,
        ));
    final String user = rawName.trim().isEmpty
        ? 'player'
        : rawName.trim().toLowerCase();
    // Fixed diegetic battery: reading the real device charge would break
    // the fiction (and the jammer ending), so the relay always reports
    // the same level.
    const int battery = 87;
    final ({int lit, Color color}) sig = _sigLevel(
      game.networkStatus,
      game.signalStrength,
    );
    final String bars = '█' * sig.lit + '░' * (4 - sig.lit);
    final String clock = AppLocalizations.formatStoryClock(
      Localizations.localeOf(context),
      game.environmentTime,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: const BoxDecoration(
        color: _termHeaderBg,
        border: Border(bottom: BorderSide(color: _termLine, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '$user@relay:~\$',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _ts(_termGreen, size: 13, weight: FontWeight.bold),
            ),
          ),
          Text(clock, style: _ts(_termGrey, size: 12)),
          const SizedBox(width: 10),
          Text('SIG $bars', style: _ts(sig.color, size: 11)),
          const SizedBox(width: 10),
          Text(
            '$battery%',
            style: _ts(_termGrey, size: 12),
          ),
          GestureDetector(
            onTap: onClose,
            behavior: HitTestBehavior.opaque,
            child: const Padding(
              padding: EdgeInsets.fromLTRB(10, 2, 4, 2),
              child: Text('✕', style: TextStyle(color: _termGrey, fontSize: 14)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scrollback. Old log lines arrive prefixed with `>` (and `>!` for
/// warnings); the terminal strips the marker and colours by line kind.
class _TermLog extends StatelessWidget {
  const _TermLog({required this.lines});

  final List<String> lines;

  Color _colorFor(String line) {
    if (line.startsWith('>!')) return _termRed;
    if (line.startsWith('[INIT]')) return _termGreen;
    if (line.startsWith('[PHASE]')) return _termAmber;
    if (line.startsWith('[DECRYPT]')) return _termSoftCyan;
    if (line.startsWith('[BRUTE-FORCE]')) return _termDim;
    return const Color(0xFF9A9A9A);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 132),
      child: ListView.builder(
        reverse: true,
        padding: EdgeInsets.zero,
        itemCount: lines.length,
        itemBuilder: (BuildContext context, int index) {
          final String line = lines[lines.length - 1 - index];
          final String text =
              line.replaceFirst(RegExp(r'^>!?\s*>?\s*'), '').trim();
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(text, style: _ts(_colorFor(line), size: 12)),
          );
        },
      ),
    );
  }
}

/// A shell-command style action row: `> label`, tappable the full width.
class _TermLinkRow extends StatelessWidget {
  const _TermLinkRow({
    required this.label,
    required this.onTap,
    this.color = _termSoftCyan,
  });

  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: _termLine, width: 0.8)),
        ),
        child: Row(
          children: <Widget>[
            Text('> ', style: _ts(_termGreen, size: 13)),
            Expanded(child: Text(label, style: _ts(color, size: 13))),
            Text('>>', style: _ts(_termDim, size: 13)),
          ],
        ),
      ),
    );
  }
}

/// The one big amber-on-black action button (`[ EXECUTE ]` /
/// `[ RUN TRANSMISSION ]`).
class _TermBigButton extends StatelessWidget {
  const _TermBigButton({required this.label, required this.onTap, this.armed = true});

  final String label;
  final VoidCallback onTap;
  final bool armed;

  @override
  Widget build(BuildContext context) {
    final Color ink = armed ? _termAmber : _termRed;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.black,
          border: Border.all(color: ink, width: 1),
        ),
        child: Text(
          label,
          style: _ts(ink, size: 14, weight: FontWeight.bold),
        ),
      ),
    );
  }
}

/// Block-character progress: `██████░░░░░░`.
String _blocks(double fraction, int cells) {
  final int filled = (fraction.clamp(0.0, 1.0) * cells).round();
  return '█' * filled + '░' * (cells - filled);
}

/// A labelled block-bar slider (`[FREQ] │████░░░░░░│ 2.45Hz`). Drag or tap
/// anywhere along the bar; the value is a plain 0..1 fraction.
class _TermSlider extends StatelessWidget {
  const _TermSlider({
    required this.label,
    required this.labelColor,
    required this.fraction,
    required this.valueText,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final Color labelColor;
  final double fraction;
  final String valueText;
  final bool enabled;
  final ValueChanged<double> onChanged;

  void _seek(Offset local, double width) {
    if (!enabled || width <= 0) return;
    onChanged((local.dx / width).clamp(0.0, 1.0).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final Color ink = enabled ? labelColor : _termRed;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Text(label, style: _ts(ink, size: 12, weight: FontWeight.bold)),
        const SizedBox(width: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double width = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (TapDownDetails d) => _seek(d.localPosition, width),
                onHorizontalDragStart: (DragStartDetails d) =>
                    _seek(d.localPosition, width),
                onHorizontalDragUpdate: (DragUpdateDetails d) =>
                    _seek(d.localPosition, width),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '│${_blocks(fraction, 22)}│',
                    maxLines: 1,
                    style: _ts(ink, size: 15, height: 1),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        Text(valueText, style: _ts(_termText, size: 12)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Menu: the `ls -l` directory listing.
// ---------------------------------------------------------------------------

class _TerminalMenu extends ConsumerStatefulWidget {
  const _TerminalMenu({super.key});

  @override
  ConsumerState<_TerminalMenu> createState() => _TerminalMenuState();
}

/// The relay shell prompt: an `ls -l` listing you read, a command line you
/// type, and filenames you tap to *insert* (never to run). Typing
/// `./decrypt_tool.sh` / `./signal_tuner.sh` launches the live script for
/// the current episode; the other is locked on this relay. First launch
/// auto-runs `cat readme.txt` behind a one-time guided hint.
class _TerminalMenuState extends ConsumerState<_TerminalMenu>
    with SingleTickerProviderStateMixin {
  static const String _tutorialFlag = 'terminal_tutorial_seen';
  static const List<String> _tutorialKeys = <String>[
    'term.tutorial_1',
    'term.tutorial_2',
    'term.tutorial_3',
  ];

  final TextEditingController _input = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scroll = ScrollController();
  final List<Widget> _out = <Widget>[];

  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 530),
  )..repeat(reverse: true);

  bool _booted = false;
  bool _tutorialSeen = false;
  int _tutorialStep = 0;
  TerminalTool? _launched;

  AppLocalizations get _l10n =>
      AppLocalizations.forLocale(ref.read(languageProvider));

  String get _user {
    final String name =
        ref.read(gameStateProvider).profile.playerName.trim();
    return name.isEmpty ? 'player' : name.toLowerCase();
  }

  /// The episode the player is actually in; drives which script is live.
  /// Exactly one tool is ever live: decrypt in Episode 1, tuner in Episode 2.
  int get _episode => ref.read(gameStateProvider.notifier).playerEpisode;

  bool _toolLive(TerminalTool tool) => _episode >= 2
      ? tool == TerminalTool.tuner
      : tool == TerminalTool.decrypt;

  bool get _tutorialActive => _booted && !_tutorialSeen;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onPromptChange);
    _input.addListener(_onPromptChange);
    unawaited(_boot());
  }

  void _onPromptChange() {
    if (mounted) setState(() {});
  }

  Future<void> _boot() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    _tutorialSeen = prefs.getBool(_tutorialFlag) ?? false;
    final AppLocalizations l10n = _l10n;
    setState(() {
      if (!_tutorialSeen) {
        _out.add(_echoLine(l10n, 'cat readme.txt'));
        _out.add(_readmeBlock(l10n));
      }
      _out.add(_listingBlock(l10n));
      _booted = true;
    });
  }

  @override
  void dispose() {
    _input.removeListener(_onPromptChange);
    _focusNode.removeListener(_onPromptChange);
    _input.dispose();
    _focusNode.dispose();
    _scroll.dispose();
    _blink.dispose();
    super.dispose();
  }

  void _append(Widget block) {
    setState(() => _out.add(block));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Widget _echoLine(AppLocalizations l10n, String cmd) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          style: _ts(_termText, size: 13),
          children: <InlineSpan>[
            TextSpan(
              text: '$_user@relay:~\$ ',
              style: const TextStyle(
                fontFamily: 'JetBrainsMono',
                fontSize: 13,
                color: _termGreen,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextSpan(text: cmd),
          ],
        ),
      ),
    );
  }

  Widget _readmeBlock(AppLocalizations l10n) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0A),
        border: Border.all(color: _termLine, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            l10n.t('term.readme_title'),
            style: _ts(_termAmber, size: 12, weight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(l10n.t('term.readme_l1'), style: _ts(_termGrey, size: 12)),
          const SizedBox(height: 6),
          Text(l10n.t('term.readme_l2'), style: _ts(_termGrey, size: 12)),
          const SizedBox(height: 6),
          Text(l10n.t('term.readme_l3'), style: _ts(_termGrey, size: 12)),
        ],
      ),
    );
  }

  Widget _listingBlock(AppLocalizations l10n) {
    final String stamp = AppLocalizations.formatStoryClock(
      Localizations.localeOf(context),
      ref.read(gameStateProvider).environmentTime,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        RichText(
          text: TextSpan(
            style: _ts(_termText, size: 13),
            children: <InlineSpan>[
              const TextSpan(
                text: '\$ ',
                style: TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 13,
                  color: _termGreen,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const TextSpan(text: 'ls -l ~'),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text('total 12', style: _ts(_termDim, size: 12)),
        const SizedBox(height: 4),
        _row(
          perm: 'drwxr-xr-x',
          size: '4096',
          stamp: stamp,
          name: '.',
          nameColor: _termGreen,
          onTap: () {},
        ),
        _row(
          perm: 'drwxr-xr-x',
          size: '4096',
          stamp: stamp,
          name: '..',
          nameColor: _termGreen,
          onTap: () {},
        ),
        _row(
          perm: '-rwxr-xr-x',
          size: '18452',
          stamp: stamp,
          name: './signal_tuner.sh',
          nameColor: _toolLive(TerminalTool.tuner) ? _termText : _termDim,
          locked: !_toolLive(TerminalTool.tuner),
          onTap: () => _insert('./signal_tuner.sh'),
        ),
        _row(
          perm: '-rwxr-xr-x',
          size: '16384',
          stamp: stamp,
          name: './decrypt_tool.sh',
          nameColor: _toolLive(TerminalTool.decrypt) ? _termText : _termDim,
          locked: !_toolLive(TerminalTool.decrypt),
          onTap: () => _insert('./decrypt_tool.sh'),
        ),
        _row(
          perm: '-rw-r--r--',
          size: '2412',
          stamp: stamp,
          name: './readme.txt',
          nameColor: _termSoftCyan,
          onTap: () => _insert('cat readme.txt'),
        ),
        const SizedBox(height: 16),
        Text(l10n.t('term.menu_run_hint'), style: _ts(_termDim, size: 11)),
        const SizedBox(height: 3),
        Text(
          l10n.t('term.menu_readme_hint'),
          style: _ts(_termDim, size: 11),
        ),
      ],
    );
  }

  Widget _row({
    required String perm,
    required String size,
    required String stamp,
    required String name,
    required Color nameColor,
    required VoidCallback onTap,
    bool locked = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: RichText(
          text: TextSpan(
            style: _ts(_termText, size: 12),
            children: <InlineSpan>[
              TextSpan(text: perm, style: _ts(_termDim, size: 12)),
              TextSpan(text: '  $size  $stamp  '),
              TextSpan(
                text: name,
                style: _ts(nameColor, size: 12, weight: FontWeight.bold),
              ),
              if (locked)
                TextSpan(
                  text: '  ${_l10n.t('term.locked_tag')}',
                  style: _ts(_termRed, size: 12),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tap-to-insert: puts the command on the prompt line with the cursor
  /// after it. Nothing runs until the player presses enter.
  void _insert(String cmd) {
    _input.text = cmd;
    _input.selection = TextSelection.collapsed(offset: cmd.length);
    _focusNode.requestFocus();
    if (_tutorialActive && _tutorialStep == 2) _advanceTutorial();
  }

  void _execute(String raw) {
    final String cmd = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    final AppLocalizations l10n = _l10n;
    _append(_echoLine(l10n, cmd));
    _input.clear();
    if (cmd.isEmpty) return;
    if (cmd == 'ls' || cmd == 'ls -l') {
      if (_tutorialActive && _tutorialStep == 0) _advanceTutorial();
      _append(_listingBlock(l10n));
      return;
    }
    if (cmd == 'cat readme.txt') {
      _append(_readmeBlock(l10n));
      return;
    }
    if (cmd == './decrypt_tool.sh' || cmd == './signal_tuner.sh') {
      if (_tutorialActive && _tutorialStep == 1) _advanceTutorial();
      final TerminalTool tool = cmd == './decrypt_tool.sh'
          ? TerminalTool.decrypt
          : TerminalTool.tuner;
      if (!_toolLive(tool)) {
        _append(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              l10n.tf(
                'term.tool_unavailable',
                <String, Object?>{'file': cmd},
              ),
              style: _ts(_termAmber, size: 13),
            ),
          ),
        );
        return;
      }
      setState(() => _launched = tool);
      return;
    }
    _append(
      Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Text(
          'command not found: $cmd',
          style: _ts(_termRed, size: 13),
        ),
      ),
    );
    _append(
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(l10n.t('term.cmd_hint'), style: _ts(_termDim, size: 12)),
      ),
    );
  }

  void _advanceTutorial() {
    if (!_tutorialActive) return;
    if (_tutorialStep < _tutorialKeys.length - 1) {
      setState(() => _tutorialStep++);
      return;
    }
    setState(() => _tutorialSeen = true);
    unawaited(
      SharedPreferences.getInstance().then(
        (SharedPreferences prefs) => prefs.setBool(_tutorialFlag, true),
      ),
    );
  }

  void _returnToPrompt() {
    if (!mounted) return;
    setState(() => _launched = null);
  }

  Widget _launchedTool() {
    return switch (_launched!) {
      TerminalTool.tuner => _SignalTunerTool(
          puzzleId: 'manual_relay_probe',
          difficulty: 'medium',
          targetFile: 'vid_abigail_corrupted_01.mp4',
          manual: true,
          onReturnToPrompt: _returnToPrompt,
        ),
      TerminalTool.decrypt => _DecryptTool(
          puzzleId: 'manual_decrypt_home',
          difficulty: 'easy',
          targetFile: '',
          manual: true,
          onReturnToPrompt: _returnToPrompt,
        ),
    };
  }

  Widget _tutorialCard() {
    final AppLocalizations l10n = _l10n;
    final bool last = _tutorialStep == _tutorialKeys.length - 1;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0A),
        border: Border.all(
          color: _termAmber.withValues(alpha: 0.55),
          width: 0.8,
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              l10n.t(_tutorialKeys[_tutorialStep]),
              style: _ts(_termGrey, size: 12),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: _advanceTutorial,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                last
                    ? l10n.t('term.tutorial_done')
                    : l10n.t('term.tutorial_next'),
                style: _ts(_termGreen, size: 12, weight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, String insert, {bool locked = false}) {
    return GestureDetector(
      onTap: () => _insert(insert),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF0A0A0A),
          border: Border.all(color: _termLine, width: 0.8),
        ),
        child: RichText(
          text: TextSpan(
            style: _ts(locked ? _termDim : _termSoftCyan, size: 12),
            children: <InlineSpan>[
              TextSpan(text: label),
              if (locked)
                TextSpan(
                  text: ' ${_l10n.t('term.locked_tag')}',
                  style: _ts(_termRed, size: 12),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chipsBar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: <Widget>[
          _chip(
            './signal_tuner.sh',
            './signal_tuner.sh',
            locked: !_toolLive(TerminalTool.tuner),
          ),
          const SizedBox(width: 8),
          _chip(
            './decrypt_tool.sh',
            './decrypt_tool.sh',
            locked: !_toolLive(TerminalTool.decrypt),
          ),
          const SizedBox(width: 8),
          _chip('cat readme.txt', 'cat readme.txt'),
          const SizedBox(width: 8),
          _chip('ls', 'ls'),
        ],
      ),
    );
  }

  Widget _promptBar() {
    final bool showBlock = !_focusNode.hasFocus && _input.text.isEmpty;
    return GestureDetector(
      onTap: () => _focusNode.requestFocus(),
      behavior: HitTestBehavior.opaque,
      child: Container(
        decoration: const BoxDecoration(
          color: _termHeaderBg,
          border: Border(top: BorderSide(color: _termLine, width: 1)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Row(
          children: <Widget>[
            Text(
              '$_user@relay:~\$ ',
              style: _ts(_termGreen, size: 13, weight: FontWeight.bold),
            ),
            Expanded(
              child: Stack(
                children: <Widget>[
                  TextField(
                    controller: _input,
                    focusNode: _focusNode,
                    style: _ts(_termText, size: 13),
                    cursorColor: _termGreen,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onSubmitted: _execute,
                  ),
                  if (showBlock)
                    Positioned(
                      left: 0,
                      top: 0,
                      child: AnimatedBuilder(
                        animation: _blink,
                        builder: (BuildContext context, Widget? child) {
                          return Opacity(
                            opacity: _blink.value > 0.5 ? 1 : 0,
                            child: Text(
                              '▮',
                              style: _ts(_termGreen, size: 13),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_launched != null) return _launchedTool();
    final GameScreenState game = ref.watch(gameStateProvider);
    return Scaffold(
      backgroundColor: _termBg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _TermHeader(
              game: game,
              onClose: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                children: _booted ? List<Widget>.of(_out) : const <Widget>[],
              ),
            ),
            if (_tutorialActive) _tutorialCard(),
            _chipsBar(),
            _promptBar(),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Decrypt tool (formerly the Episode 1 easy carrier grid).
// ---------------------------------------------------------------------------

class _DecryptTool extends ConsumerStatefulWidget {
  const _DecryptTool({
    required this.puzzleId,
    required this.difficulty,
    required this.targetFile,
    required this.manual,
    this.onReturnToPrompt,
  });

  final String puzzleId;
  final String difficulty;
  final String targetFile;
  final bool manual;

  /// Set when launched from the shell prompt: leaving returns to the
  /// prompt instead of popping the terminal route.
  final VoidCallback? onReturnToPrompt;

  @override
  ConsumerState<_DecryptTool> createState() => _DecryptToolState();
}

class _DecryptToolState extends ConsumerState<_DecryptTool>
    with WidgetsBindingObserver {
  final List<String> _log = <String>[];
  final math.Random _random = math.Random();

  int _nodes = 6;
  int _matched = 0;
  int _secondsLeft = 45;
  Timer? _timer;
  bool _finished = false;
  bool _succeeded = false;
  bool _bypassed = false;
  double _progress = 0;

  /// Band half-width per level: 9 units at easy, 6 at medium, 4 at hard.
  double _tolerance = 9;
  static const int _attemptAllowance = 10;

  String _level = 'easy';

  int _attemptsLeft = _attemptAllowance;

  bool _charging = false;
  bool _left = false;

  /// The hidden frequency (fixed for the run) and the player's carrier (0..100).
  double _target = 50;
  double _offset = 0;

  /// Scrolls the hex-dump backdrop and paces the ambient brute-force lines.
  int _hexTick = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _configureForDifficulty();
    _seedLog();
    _startTimer();
    unawaited(_restoreResolved());
  }

  /// QA item 9: a finished puzzle must not come back as a fresh one. Manual
  /// entries (the archive) record their outcome the first time they resolve;
  /// re-entering replays the resolved panel instead of re-dealing the grid.
  Future<void> _restoreResolved() async {
    if (!widget.manual) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!mounted || _finished) return;
    final String? outcome =
        prefs.getString('hack.resolved.${widget.puzzleId}');
    if (outcome == null) return;
    _timer?.cancel();
    setState(() {
      _finished = true;
      _succeeded = outcome != 'fail';
      _bypassed = outcome == 'bypass';
    });
  }

  void _configureForDifficulty() {
    _level = widget.difficulty.toLowerCase();
    switch (_level) {
      case 'hard':
        _nodes = 7;
        _secondsLeft = 45;
        _tolerance = 4;
        break;
      case 'medium':
        _nodes = 6;
        _secondsLeft = 50;
        _tolerance = 6;
        break;
      default:
        _nodes = 5;
        _secondsLeft = 55;
        _tolerance = 9;
    }
    _attemptsLeft = _attemptAllowance;
    _target = 22 + _random.nextDouble() * 56;
    _offset = _random.nextDouble() * 100;
    if ((_offset - _target).abs() <= _tolerance) {
      _offset = (_target + 30) % 100;
    }
  }

  void _seedLog() {
    // initState cannot touch inherited widgets, so the seed lines resolve
    // through the language provider rather than the context.
    final AppLocalizations l10n =
        AppLocalizations.forLocale(ref.read(languageProvider));
    _log.addAll(<String>[
      l10n.tf('tool.log_target', <String, Object?>{
        'file': widget.targetFile.isEmpty ? 'unknown.bin' : widget.targetFile,
      }),
      l10n.tf('hack.log_noise', <String, Object?>{
        'pct': 70 + _random.nextInt(20),
      }),
      l10n.t('hack.log_frame02'),
      l10n.t('hack.log_carrier_clear'),
    ]);
  }

  void _pushAmbientLog() {
    final String key =
        _random.nextInt(0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
    _log.add(context.l10n.tf(
      'term.decrypt_attempt',
      <String, Object?>{'key': key},
    ));
    if (_hexTick % 10 == 0) {
      _log.add(context.tr('term.decrypt_bypass_line'));
    }
    if (_log.length > 48) {
      _log.removeRange(0, _log.length - 48);
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted || _finished) return;
      // A bypass charge in flight holds the clock (and the drift) until it
      // settles, so a completed spend is never swallowed by a timeout.
      if (_charging) return;
      _drift();
      setState(() {
        _secondsLeft--;
        _hexTick++;
        if (_hexTick % 2 == 0) _pushAmbientLog();
      });
      // Finish outside the setState: _finish sets state and reports the
      // outcome to the script, and nesting it inside another setState
      // callback is a frame-timing accident waiting to happen.
      if (_secondsLeft <= 0) {
        _finish(success: false);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  /// The countdown is a real wall clock: backgrounding the app must not burn
  /// the run down unseen, and a run must never resolve itself (SFX, haptics,
  /// story branch) while nobody is looking at it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState appState) {
    switch (appState) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        _timer?.cancel();
        _timer = null;
      case AppLifecycleState.resumed:
        if (!_finished && _timer == null) _startTimer();
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Leaves the tool exactly once: back to the shell prompt when launched
  /// from it, otherwise out of the terminal route (story contract).
  void _leaveOnce() {
    if (_left || !mounted) return;
    _left = true;
    final VoidCallback? back = widget.onReturnToPrompt;
    if (back != null) {
      back();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _finish({
    required bool success,
    bool bypass = false,
    bool abandoned = false,
  }) {
    // While a bypass charge is in flight, abandon is ignored until it
    // settles; otherwise the spend lands on an abandoned puzzle.
    if (abandoned && _charging) return;
    if (_finished) {
      // The close affordance is also available on the result screen. Leaving
      // there must exit once without reporting a second puzzle outcome.
      if (abandoned) _leaveOnce();
      return;
    }
    setState(() {
      _finished = true;
      _succeeded = success;
      _bypassed = bypass;
    });
    _timer?.cancel();

    if (!abandoned) {
      // Remember manual outcomes so re-entry replays the result (QA item 9).
      if (widget.manual) {
        unawaited(
          SharedPreferences.getInstance().then(
            (SharedPreferences prefs) => prefs.setString(
              'hack.resolved.${widget.puzzleId}',
              bypass ? 'bypass' : (success ? 'success' : 'fail'),
            ),
          ),
        );
      }
      if (success) {
        ref.read(audioServiceProvider).playSfx('hack_success.mp3');
        ref.read(hapticsServiceProvider).vibrate('double');
      } else {
        ref.read(audioServiceProvider).playSfx('hack_fail.mp3');
        ref.read(hapticsServiceProvider).vibrate('error');
      }
    }

    if (!widget.manual) {
      final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
      if (abandoned) {
        notifier.abandonPuzzle();
      } else {
        notifier.resolvePuzzle(success ? 'success' : 'fail');
      }
    }

    if (abandoned) {
      // Nothing to read: the player already asked to leave.
      _leaveOnce();
      return;
    }

    // The screen stays open on the result panel until the player leaves;
    // system back resolves once `_finished` lets the route pop.
  }

  /// Re-frequencies the carrier after a lock.
  void _moveCarrier({double atLeast = 0}) {
    final double minStep = math.max(atLeast, _tolerance * 2.2);
    double next = 8 + _random.nextDouble() * 84;
    int guard = 0;
    while ((next - _target).abs() < minStep && guard++ < 12) {
      next = 8 + _random.nextDouble() * 84;
    }
    _target = next;
  }

  /// The carrier drifts while you aim on hard, so a lock is a timing job as
  /// well as a pointing one.
  void _drift() {
    if (_level != 'hard' || _finished) return;
    final double step = (_random.nextDouble() - 0.5) * 3.2;
    final double next = (_target + step).clamp(8.0, 92.0).toDouble();
    if (next != _target) setState(() => _target = next);
  }

  /// One lock attempt. A miss measures the error out loud and costs time,
  /// but never takes back a frame that is already reconstructed.
  void _tryMatch() {
    if (_finished) return;
    final double delta = (_offset - _target).abs();
    if (delta <= _tolerance) {
      bool won = false;
      setState(() {
        _matched++;
        _progress = _matched / _nodes;
        _attemptsLeft = _attemptAllowance;
        _log.add(context.l10n.tf('hack.log_locked', <String, Object?>{
          'n': _frameFor(_matched),
          'pct': (_progress * 100).round(),
        }));
        if (_matched >= _nodes) {
          won = true;
        } else {
          final double carrierAt = _offset;
          _moveCarrier();
          _log.add(context.tr(
            _target < carrierAt ? 'hack.log_jumped_left' : 'hack.log_jumped_right',
          ));
        }
      });
      if (won) {
        _finish(success: true);
      } else {
        unawaited(ref.read(hapticsServiceProvider).vibrate('light'));
      }
      return;
    }

    bool exhausted = false;
    setState(() {
      _attemptsLeft = math.max(0, _attemptsLeft - 1);
      _secondsLeft = math.max(1, _secondsLeft - 2);
      final int off = (delta.round()).clamp(1, 100);
      // '>!' marks a warning line: the log styles it by the marker.
      _log.add(off > 30
          ? '>!${context.tr('hack.log_no_carrier')}'
          : '>!${context.l10n.tf('hack.log_close', <String, Object?>{'off': off})}');
      exhausted = _attemptsLeft == 0;
    });
    if (exhausted) {
      _finish(success: false);
    } else {
      unawaited(ref.read(hapticsServiceProvider).vibrate('short'));
    }
  }

  /// Frame 03 is the one being rebuilt, against however many the level asks
  /// for: "frame 03 of 05" at medium, "frame 03 of 04" at easy.
  String _frameFor(int index) =>
      '03 of ${_nodes.toString().padLeft(2, '0')}';

  Future<void> _autoBypass() async {
    if (_charging || _finished) return;
    // _charging is held only across the spend itself: the timer and
    // abandon paths defer to it, so coins are never taken for a puzzle that
    // has already failed, timed out, or been left. The store sheet (shown
    // when the balance is short and nothing was spent) runs outside it.
    _charging = true;
    bool? unlocked;
    try {
      // The unlock is checked by unlockPremiumAction itself; asking again here
      // is what let an already-entitled player be charged for a second grant.
      unlocked =
          await ref.read(economyProvider.notifier).unlockPremiumAction(10);
    } finally {
      _charging = false;
    }
    if (!mounted || _finished) return;
    if (unlocked == true) {
      _finish(success: true, bypass: true);
      return;
    }
    if (unlocked == null) {
      final PlayerEconomyState economy = ref.read(economyProvider);
      final String message = economy.lastErrorKey != null
          ? context.tr(economy.lastErrorKey!)
          : (economy.lastError ?? context.tr('economy.signin_reconnect'));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      return;
    }
    await showStoreModalSheet(context, missingCoins: 10);
    if (!mounted) return;
    // Opening the store does not grant the bypass. If coins were bought the
    // player taps again and this runs from the top, charging exactly once.
    if (ref.read(economyProvider).coins >= 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('tool.topped_up')),
        ),
      );
    }
  }

  Widget _cmdLine(String text) {
    return RichText(
      text: TextSpan(
        style: _ts(_termText, size: 13),
        children: <InlineSpan>[
          const TextSpan(
            text: '> ',
            style: TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: 13,
              color: _termGreen,
              fontWeight: FontWeight.bold,
            ),
          ),
          TextSpan(text: text),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final String autoBypassLabel = economy.multimediaUnlocked
        ? (StoreSkus.paidEconomyEnabled
            ? context.tr('tool.auto_free')
            : context.tr('tool.auto_included'))
        : context.tr('tool.auto_coins');
    final String displayFile =
        widget.targetFile.isEmpty ? 'unknown.bin' : widget.targetFile;
    final double delta = (_offset - _target).abs();
    final bool aligned = delta <= _tolerance;
    final int pct = (_progress * 100).round();

    return PopScope(
      // While the puzzle is open, leaving by any route has to report an
      // answer or the story stays paused. Once a result is visible, let the
      // route pop normally.
      canPop: _finished,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _finish(success: false, abandoned: true);
      },
      child: Scaffold(
        backgroundColor: _termBg,
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(painter: _HexDumpPainter(tick: _hexTick)),
            ),
            SafeArea(
              child: Column(
                children: <Widget>[
                  _TermHeader(
                    game: ref.watch(gameStateProvider),
                    onClose: () {
                      unawaited(
                          ref.read(hapticsServiceProvider).closeThud());
                      _finish(success: false, abandoned: true);
                    },
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                      children: <Widget>[
                        _cmdLine(context.l10n.tf(
                          'term.run_line_decrypt',
                          <String, Object?>{'file': displayFile},
                        ).replaceFirst('> ', '')),
                        const SizedBox(height: 12),
                        if (!_finished) ...<Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  context.l10n.tf(
                                    'term.frames_locked',
                                    <String, Object?>{
                                      'a': '$_matched',
                                      'b': '$_nodes',
                                    },
                                  ),
                                  style: _ts(_termGrey, size: 12),
                                ),
                              ),
                              Text(
                                context.l10n.tf(
                                  'term.countdown',
                                  <String, Object?>{'s': '$_secondsLeft'},
                                ),
                                style: _ts(
                                  _secondsLeft <= 10 ? _termRed : _termDim,
                                  size: 12,
                                  weight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '[${_blocks(_progress, 10)}] $pct%',
                            style: _ts(
                              _succeeded ? _termGreen : _termGreen,
                              size: 16,
                              weight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.tr('hack.relay_alignment'),
                            style: _ts(_termText, size: 13, weight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            context.tr('hack.instructions'),
                            style: _ts(_termGrey, size: 12),
                          ),
                          const SizedBox(height: 10),
                          _DecryptGrid(
                            nodes: _nodes,
                            matched: _matched,
                            offset: _offset,
                            target: _target,
                            tolerance: _tolerance,
                            onChanged: (double value) =>
                                setState(() => _offset = value),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            aligned
                                ? context.tr('hack.carrier_found')
                                : context.tr('hack.drag_carrier'),
                            style: _ts(
                              aligned ? _termGreen : _termDim,
                              size: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.l10n.tf('hack.attempts_left', <String, Object?>{
                              'a': _attemptsLeft,
                              's': _secondsLeft,
                            }),
                            style: _ts(
                              _attemptsLeft <= 3 ? _termRed : _termGrey,
                              size: 12,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _TermBigButton(
                            label: context.tr('term.execute'),
                            armed: aligned,
                            onTap: _tryMatch,
                          ),
                          const SizedBox(height: 12),
                          _TermLog(lines: _log),
                          const SizedBox(height: 8),
                          _TermLinkRow(
                            label: autoBypassLabel,
                            color: _termAmber,
                            onTap: _autoBypass,
                          ),
                          const SizedBox(height: 4),
                          Center(
                            child: GestureDetector(
                              // Ignored while a bypass charge is settling, so
                              // the spend is never taken for an aborted puzzle.
                              onTap: () {
                                if (!_charging) _finish(success: false);
                              },
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 6),
                                child: Text(
                                  context.tr('tool.abort'),
                                  style: _ts(_termDim, size: 12),
                                ),
                              ),
                            ),
                          ),
                        ] else ...<Widget>[
                          _DecryptResult(
                            success: _succeeded,
                            frames: _nodes,
                            bypassed: _bypassed,
                            onReveal: _succeeded
                                ? () => showMediaViewer(
                                      context,
                                      fileName: 'img_hack1_decrypted_frame.jpg',
                                      imagePath: AssetCatalog.resolve(
                                        'img_hack1_decrypted_frame.jpg',
                                      ),
                                      title: context.tr('hack.decrypted_frame'),
                                      description:
                                          context.tr('hack.frame_caption'),
                                      tag: context.tr('hack.evidence'),
                                    )
                                : null,
                            onReturn: _leaveOnce,
                          ),
                          const SizedBox(height: 14),
                          _TermLog(lines: _log),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The alignment control: one wide, visible target you drag. Tallies are
/// block characters now; the waveform math and seek geometry are unchanged.
class _DecryptGrid extends StatefulWidget {
  const _DecryptGrid({
    required this.nodes,
    required this.matched,
    required this.offset,
    required this.target,
    required this.tolerance,
    required this.onChanged,
  });

  final int nodes;
  final int matched;
  final double offset;
  final double target;
  final double tolerance;
  final ValueChanged<double> onChanged;

  @override
  State<_DecryptGrid> createState() => _DecryptGridState();
}

class _DecryptGridState extends State<_DecryptGrid> {
  bool _dragging = false;

  void _seek(Offset local, double width) {
    final double usable = math.max(width - 32, 1);
    widget.onChanged(
      ((local.dx - 16) / usable * 100).clamp(0.0, 100.0).toDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double delta = (widget.offset - widget.target).abs();
    final bool aligned = delta <= widget.tolerance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RichText(
          textAlign: TextAlign.center,
          text: TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: '█' * widget.matched,
                style: _ts(_termGreen, size: 13, height: 1),
              ),
              TextSpan(
                text: '░' * (widget.nodes - widget.matched),
                style: _ts(_termDim, size: 13, height: 1),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (TapDownDetails d) {
                setState(() => _dragging = true);
                _seek(d.localPosition, width);
              },
              onTapUp: (_) => setState(() => _dragging = false),
              onHorizontalDragStart: (DragStartDetails d) {
                setState(() => _dragging = true);
                _seek(d.localPosition, width);
              },
              onHorizontalDragUpdate: (DragUpdateDetails d) =>
                  _seek(d.localPosition, width),
              onHorizontalDragEnd: (_) => setState(() => _dragging = false),
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: _termLine, width: 0.8),
                ),
                child: SizedBox(
                  height: 72,
                  child: CustomPaint(
                    painter: _TerminalWaveformPainter(
                      target: widget.target,
                      offset: widget.offset,
                      aligned: aligned,
                      dragging: _dragging,
                      tolerance: widget.tolerance,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

}

class _TerminalWaveformPainter extends CustomPainter {
  _TerminalWaveformPainter({
    required this.target,
    required this.offset,
    required this.aligned,
    required this.dragging,
    required this.tolerance,
  });

  final double target;
  final double offset;
  final bool aligned;
  final bool dragging;
  final double tolerance;

  /// Where the player's carrier sits, in pixels, inset so the handle is
  /// never clipped at either end.
  double _xFor(double pct, Size size) =>
      16 + (size.width - 32) * (pct.clamp(0.0, 100.0) / 100);

  @override
  void paint(Canvas canvas, Size size) {
    final double mid = size.height / 2;
    final double carrierX = _xFor(offset, size);
    final double windowWidth = (size.width - 32) * (tolerance * 2 / 100);

    // Faint green oscilloscope grid.
    final Paint grid = Paint()
      ..color = _termGreen.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    for (double x = 24; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 24; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    // The target window: the band the carrier has to be inside.
    final Rect window = Rect.fromLTRB(
      _xFor(target - tolerance, size),
      mid - 22,
      _xFor(target + tolerance, size),
      mid + 22,
    );
    canvas.drawRect(
      window,
      Paint()
        ..color = (aligned ? _termGreen : _termTargetRed)
            .withValues(alpha: aligned ? 0.10 : 0.06),
    );
    final Paint edge = Paint()
      ..color = (aligned ? _termGreen : _termTargetRed)
          .withValues(alpha: 0.45)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(window.left, mid - 22), Offset(window.left, mid + 22), edge);
    canvas.drawLine(Offset(window.right, mid - 22), Offset(window.right, mid + 22), edge);

    // The signal: flat when far from the window, full when inside it.
    final double error = (offset - target).abs();
    final double reach = tolerance * 1.15;
    final double nearness =
        (1 - (error / (reach * 3)).clamp(0.0, 1.0)).toDouble();
    final double shaped = math.pow(nearness, 0.55).toDouble();
    final Path path = Path();
    for (double x = 16; x <= size.width - 16; x += 2) {
      final double phase =
          ((x - 16) / math.max(size.width - 32, 1)) * math.pi * 10;
      final double spread =
          (1 - ((x - carrierX).abs() / (windowWidth * 0.9 + 24)).clamp(0.0, 1.0))
              .toDouble();
      final double amplitude = 2.5 + 23 * shaped * spread;
      final double y = mid + math.sin(phase) * amplitude;
      if (x == 16) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = (aligned ? _termGreen : _termCyan).withValues(alpha: 0.9),
    );

    // The carrier grip: a square block, no round knobs in the terminal.
    final Paint grip = Paint()
      ..color = aligned ? _termGreen : _termCyan;
    canvas.drawLine(
      Offset(carrierX, mid - 26),
      Offset(carrierX, mid + 26),
      grip
        ..strokeWidth = dragging ? 3.2 : 2.4
        ..strokeCap = StrokeCap.square,
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(carrierX, mid),
        width: dragging ? 14 : 11,
        height: dragging ? 14 : 11,
      ),
      grip,
    );
  }

  @override
  bool shouldRepaint(_TerminalWaveformPainter oldDelegate) =>
      oldDelegate.offset != offset ||
      oldDelegate.target != target ||
      oldDelegate.aligned != aligned ||
      oldDelegate.dragging != dragging ||
      oldDelegate.tolerance != tolerance;
}

/// Scrolling hex-dump backdrop for the decrypt tool: deterministic rows of
/// addresses and bytes, green/grey, drifting one line per tick.
final List<String> _hexLines = _buildHexLines();

List<String> _buildHexLines() {
  final math.Random rng = math.Random(0x5EED);
  final List<String> lines = <String>[];
  for (int i = 0; i < 48; i++) {
    final String addr = (i * 16).toRadixString(16).padLeft(8, '0');
    final StringBuffer bytes = StringBuffer();
    for (int b = 0; b < 8; b++) {
      if (b > 0) bytes.write(' ');
      bytes.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    lines.add('0x$addr  $bytes');
  }
  return lines;
}

class _HexDumpPainter extends CustomPainter {
  const _HexDumpPainter({required this.tick});

  final int tick;

  @override
  void paint(Canvas canvas, Size size) {
    const double lineH = 15;
    final double offset = (tick * lineH) % (_hexLines.length * lineH);
    final TextPainter tp = TextPainter(textDirection: TextDirection.ltr);
    for (int i = 0; i < _hexLines.length; i++) {
      final double y = i * lineH - offset;
      if (y < -lineH || y > size.height) continue;
      final bool bright = i % 7 == 0;
      tp.text = TextSpan(
        text: _hexLines[i],
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontSize: 10.5,
          color: bright
              ? _termGreen.withValues(alpha: 0.16)
              : const Color(0xFF6A6A6A).withValues(alpha: 0.35),
        ),
      );
      tp.layout(maxWidth: size.width);
      tp.paint(canvas, Offset(8, y));
    }
  }

  @override
  bool shouldRepaint(_HexDumpPainter old) => old.tick != tick;
}

class _DecryptResult extends StatelessWidget {
  const _DecryptResult({
    required this.success,
    required this.frames,
    required this.onReturn,
    this.onReveal,
    this.bypassed = false,
  });

  final bool success;
  final bool bypassed;
  final int frames;
  final VoidCallback onReturn;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final Color accent = success ? _termGreen : _termRed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          bypassed
              ? context.tr('term.exit_forced')
              : success
                  ? context.tr('term.exit_ok')
                  : context.tr('term.exit_fail'),
          style: _ts(accent, size: 13, weight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          bypassed
              ? context.tr('hack.forced_open')
              : success
                  ? context.l10n.tf('hack.frame_recovered', <String, Object?>{
                      'n': frames.toString().padLeft(2, '0'),
                    })
                  : context.tr('hack.partial_fix'),
          style: _ts(accent, size: 16, weight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          bypassed
              ? context.tr('hack.outcome_forced')
              : success
                  ? context.tr('hack.outcome_partial')
                  : context.tr('hack.outcome_failed'),
          style: _ts(_termGrey, size: 13),
        ),
        const SizedBox(height: 12),
        if (onReveal != null)
          _TermLinkRow(
            label: context.tr('hack.look_at_frame'),
            color: _termGreen,
            onTap: onReveal!,
          ),
        _TermLinkRow(
          label: context.tr('common.back_to_conversation'),
          color: _termSoftCyan,
          onTap: onReturn,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Signal tuner (Episode 2 dual-axis phase lock), as `signal_tuner.sh`.
// ---------------------------------------------------------------------------

class _SignalTunerTool extends ConsumerStatefulWidget {
  const _SignalTunerTool({
    required this.puzzleId,
    required this.difficulty,
    required this.targetFile,
    required this.manual,
    this.onReturnToPrompt,
  });

  final String puzzleId;
  final String difficulty;
  final String targetFile;
  final bool manual;

  /// Set when launched from the shell prompt: leaving returns to the
  /// prompt instead of popping the terminal route.
  final VoidCallback? onReturnToPrompt;

  @override
  ConsumerState<_SignalTunerTool> createState() => _SignalTunerToolState();
}

class _SignalTunerToolState extends ConsumerState<_SignalTunerTool>
    with SingleTickerProviderStateMixin {
  final math.Random _random = math.Random();
  final List<String> _log = <String>[];

  late final double _tolerance = SignalTunerMath.toleranceFor(widget.difficulty);
  late final double _drift = SignalTunerMath.driftFor(widget.difficulty);

  double _targetFrequency = 2.2;
  double _targetAmplitude = 0.6;
  double _playerPhase = 0;
  double _targetPhase = 0;

  Offset _leftStick = const Offset(-0.7, 0.1);
  Offset _rightStick = const Offset(0.3, -0.4);

  double _holdSeconds = 0;
  double _error = 1;
  double _elapsed = 0;
  int _secondsLeft = 90;
  int _fails = 0;
  double _lockoutLeft = 0;
  bool _finished = false;
  bool _succeeded = false;
  bool _bypassed = false;
  bool _charging = false;
  bool _abandonLeft = false;
  double _lastAudioAt = 0;

  // Captured in initState: `ref` is not safe to read inside dispose().
  late final AudioService _audio;
  late final AnimationController _ticker = AnimationController(
    vsync: this,
    duration: const Duration(days: 1),
  );

  Duration _lastTick = Duration.zero;

  double get _playerFrequency => SignalTunerMath.frequencyForStickX(_leftStick.dx);
  double get _playerAmplitude => SignalTunerMath.amplitudeForStickY(_rightStick.dy);
  bool get _locked => _lockoutLeft > 0;
  double get _clarity => SignalTunerMath.clarity(_error, _tolerance);
  Color get _waveColor => _error <= _tolerance ? _termGreen : _termCyan;

  @override
  void initState() {
    super.initState();
    _secondsLeft = SignalTunerMath.secondsFor(widget.difficulty);
    _targetFrequency =
        SignalTunerMath.minFrequency + _random.nextDouble() * 2.0;
    _targetAmplitude =
        SignalTunerMath.minAmplitude + _random.nextDouble() * 0.6;
    _targetPhase = _random.nextDouble() * math.pi * 2;
    _playerPhase = _targetPhase + 1.8; // never start aligned
    // initState cannot touch inherited widgets, so the seed lines resolve
    // through the language provider rather than the context.
    final AppLocalizations l10n =
        AppLocalizations.forLocale(ref.read(languageProvider));
    _log.addAll(<String>[
      l10n.tf('term.status_init', <String, Object?>{
        'file': widget.targetFile.isEmpty ? 'unknown.bin' : widget.targetFile,
      }),
      l10n.t('term.phase_line'),
      l10n.t('sig.log_match'),
      l10n.t('sig.log_nudge'),
      l10n.t('sig.log_lockout'),
    ]);
    _audio = ref.read(audioServiceProvider);
    _ticker.addListener(_onTick);
    _ticker.repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateAudio(force: true));
  }

  @override
  void dispose() {
    _ticker.removeListener(_onTick);
    _ticker.dispose();
    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop());
      unawaited(_audio.stopLoop2());
    }
    super.dispose();
  }

  void _onTick() {
    final Duration now = _ticker.lastElapsedDuration ?? Duration.zero;
    final double dt = (now - _lastTick).inMicroseconds / 1e6;
    _lastTick = now;
    if (dt <= 0 || dt > 0.25) return;
    if (!mounted || _finished) return;

    _elapsed += dt;
    // The clock runs through lockouts (only the controls are frozen), so
    // the readout and the timeout derive from _elapsed every tick. A
    // bypass charge in flight defers the timeout until it settles, so a
    // completed spend is never swallowed by an already-finished puzzle.
    _secondsLeft = math.max(
      0,
      SignalTunerMath.secondsFor(widget.difficulty) - _elapsed.floor(),
    );
    if (_secondsLeft <= 0 && !_charging) {
      _finish(success: false);
      return;
    }
    if (_locked) {
      _lockoutLeft = math.max(0, _lockoutLeft - dt);
      if (_lockoutLeft == 0) {
        setState(() => _log.add(context.tr('sig.log_unlocked')));
      }
    }

    // Phase advance is proportional to frequency (see SignalTunerMath):
    // equal frequencies freeze the offset, a nudge walks it.
    const double baseRate = 2.1;
    _targetPhase += (_targetFrequency * baseRate +
            _drift * math.sin(_elapsed * 0.7)) *
        dt;
    _playerPhase += _playerFrequency * baseRate * dt;

    _error = SignalTunerMath.error(
      targetFrequency: _targetFrequency,
      playerFrequency: _playerFrequency,
      targetAmplitude: _targetAmplitude,
      playerAmplitude: _playerAmplitude,
      targetPhase: _targetPhase,
      playerPhase: _playerPhase,
    );

    if (!_locked && _error <= _tolerance) {
      _holdSeconds += dt;
      if (_holdSeconds >= SignalTunerMath.holdSecondsToWin) {
        _finish(success: true);
        return;
      }
    } else {
      _holdSeconds = 0;
    }

    _updateAudio();
    setState(() {});
  }

  /// Static down / tone up as clarity rises. The spec's "faint voice" has
  /// no voice asset in the Ep2 bundle, so the tone carries that role.
  void _updateAudio({bool force = false}) {
    if (!AudioService.canUsePlatform) return;
    if (!force && _elapsed - _lastAudioAt < 0.12) return;
    _lastAudioAt = _elapsed;
    final AudioService audio = ref.read(audioServiceProvider);
    final double clarity = _clarity;
    unawaited(audio.playLoop('static_glitch.mp3', volume: (1 - clarity) * 0.75));
    unawaited(audio.playLoop2('tuner_tone.wav', volume: clarity * 0.5));
  }

  void _transmit() {
    if (_finished || _locked) return;
    if (_error <= _tolerance) {
      setState(() => _log.add(context.tr('sig.log_locked_hold')));
      unawaited(ref.read(hapticsServiceProvider).vibrate('double'));
      return;
    }
    unawaited(ref.read(audioServiceProvider).playSfx('hack_fail.mp3'));
    unawaited(ref.read(hapticsServiceProvider).vibrate('error'));
    setState(() {
      _fails++;
      // '>!' marks a warning line for the log's styling.
      _log.add(
        '>!${context.l10n.tf('sig.log_bad_transmit', <String, Object?>{'a': _fails, 'b': SignalTunerMath.failsBeforeLockout, 'pct': (_error * 100).round()})}',
      );
      if (_fails >= SignalTunerMath.failsBeforeLockout) {
        _fails = 0;
        _lockoutLeft = SignalTunerMath.lockoutSeconds;
        _holdSeconds = 0;
        _log.add('>!${context.tr('sig.log_connection_lost')}');
      }
    });
  }

  void _finish({required bool success, bool bypass = false, bool abandoned = false}) {
    // While a bypass charge is in flight, abandon is ignored until it
    // settles; otherwise the spend lands on an abandoned puzzle.
    if (abandoned && _charging) return;
    if (_finished) {
      // A finished puzzle can still be left via abandon (e.g. the header
      // close on the result screen), but only ever pop once.
      if (abandoned) _leaveOnce();
      return;
    }
    setState(() {
      _finished = true;
      _succeeded = success;
      _bypassed = bypass;
    });
    _ticker.stop();
    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop());
      unawaited(_audio.stopLoop2());
    }
    if (!abandoned) {
      if (success) {
        unawaited(_audio.playSfx('hack_success.mp3'));
        unawaited(ref.read(hapticsServiceProvider).vibrate('double'));
      } else {
        unawaited(_audio.playSfx('hack_fail.mp3'));
        unawaited(ref.read(hapticsServiceProvider).vibrate('error'));
      }
    }
    if (!widget.manual) {
      final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
      if (abandoned) {
        notifier.abandonPuzzle();
      } else {
        notifier.resolvePuzzle(success ? 'success' : 'fail');
      }
    }
    if (abandoned) _leaveOnce();
  }

  /// Leaves the tool exactly once: back to the shell prompt when launched
  /// from it, otherwise out of the terminal route (story contract).
  void _leaveOnce() {
    if (_abandonLeft || !mounted) return;
    _abandonLeft = true;
    final VoidCallback? back = widget.onReturnToPrompt;
    if (back != null) {
      back();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _autoBypass() async {
    if (_charging || _finished) return;
    // _charging is held only across the spend itself: the timeout and
    // abandon paths defer to it, so coins are never taken for a puzzle that
    // has already failed, timed out, or been left. The store sheet (shown
    // when the balance is short and nothing was spent) runs outside it.
    _charging = true;
    bool? unlocked;
    try {
      unlocked =
          await ref.read(economyProvider.notifier).unlockPremiumAction(10);
    } finally {
      _charging = false;
    }
    if (!mounted || _finished) return;
    if (unlocked == true) {
      _finish(success: true, bypass: true);
      return;
    }
    if (unlocked == null) {
      final PlayerEconomyState economy = ref.read(economyProvider);
      final String message = economy.lastErrorKey != null
          ? context.tr(economy.lastErrorKey!)
          : (economy.lastError ?? context.tr('economy.signin_reconnect'));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    await showStoreModalSheet(context, missingCoins: 10);
  }

  Widget _cmdLine(String text) {
    return RichText(
      text: TextSpan(
        style: _ts(_termText, size: 13),
        children: <InlineSpan>[
          const TextSpan(
            text: '> ',
            style: TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: 13,
              color: _termGreen,
              fontWeight: FontWeight.bold,
            ),
          ),
          TextSpan(text: text),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final String autoLabel = economy.multimediaUnlocked
        ? (StoreSkus.paidEconomyEnabled
            ? context.tr('tool.auto_free')
            : context.tr('tool.auto_included'))
        : context.tr('tool.auto_coins');
    final String displayFile =
        widget.targetFile.isEmpty ? 'unknown.bin' : widget.targetFile;

    return PopScope(
      canPop: _finished,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _finish(success: false, abandoned: true);
      },
      child: Scaffold(
        backgroundColor: _termBg,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              _TermHeader(
                game: ref.watch(gameStateProvider),
                onClose: () {
                  unawaited(ref.read(hapticsServiceProvider).closeThud());
                  _finish(success: false, abandoned: true);
                },
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: <Widget>[
                    _cmdLine(context.l10n.tf(
                      'term.run_line_tuner',
                      <String, Object?>{'file': displayFile},
                    ).replaceFirst('> ', '')),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            _log.isEmpty
                                ? ''
                                : _log.first
                                    .replaceFirst(RegExp(r'^>!?\s*>?\s*'), '')
                                    .trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _ts(_termGrey, size: 12),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            unawaited(ref.read(hapticsServiceProvider).closeThud());
                            _finish(success: false, abandoned: true);
                          },
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: Text(
                              context.tr('sig.abandon'),
                              style: _ts(_termDim, size: 11),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (!_finished) ...<Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _locked
                                ? Text(
                                    context.tr('signal.relay_locked'),
                                    style: _ts(_termRed, size: 13, weight: FontWeight.bold),
                                  )
                                : _error <= _tolerance
                                    ? Text(
                                        context.l10n.tf(
                                          'signal.hold',
                                          <String, Object?>{
                                            'held': context.l10n.formatDecimal(_holdSeconds, 1),
                                            'total': context.l10n.formatDecimal(3.0, 1),
                                          },
                                        ),
                                        style: _ts(_termGreen, size: 13, weight: FontWeight.bold),
                                      )
                                    : Row(
                                        children: <Widget>[
                                          Expanded(
                                            child: Text(
                                              context.tr('term.sweeping'),
                                              style: _ts(_termGrey, size: 13),
                                            ),
                                          ),
                                          Text(
                                            context.l10n.tf(
                                              'term.error_pct',
                                              <String, Object?>{
                                                'pct': (_error * 100).round(),
                                              },
                                            ),
                                            style: _ts(_termRed, size: 13, weight: FontWeight.bold),
                                          ),
                                        ],
                                      ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$_secondsLeft s',
                            style: _ts(
                              _secondsLeft <= 10 ? _termRed : _termDim,
                              size: 12,
                              weight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Text(
                            context.tr('term.hold_label'),
                            style: _ts(_termDim, size: 11),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _blocks(
                                _holdSeconds / SignalTunerMath.holdSecondsToWin,
                                18,
                              ),
                              maxLines: 1,
                              style: _ts(
                                _holdSeconds > 0 ? _termGreen : _termDim,
                                size: 13,
                                height: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        height: 190,
                        decoration: BoxDecoration(
                          color: _termBg,
                          border: Border.all(color: _termLine, width: 0.8),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            CustomPaint(
                              painter: _TerminalDualWavePainter(
                                targetFrequency: _targetFrequency,
                                targetAmplitude: _targetAmplitude,
                                targetPhase: _targetPhase,
                                playerFrequency: _playerFrequency,
                                playerAmplitude: _playerAmplitude,
                                playerPhase: _playerPhase,
                                errorValue: _error,
                                waveColor: _waveColor,
                                timeSeed: (_elapsed * 24).floor(),
                                locked: _locked,
                              ),
                            ),
                            if (_locked)
                              Center(
                                child: Text(
                                  '${context.tr('term.static')}\n${_lockoutLeft.ceil()}s',
                                  textAlign: TextAlign.center,
                                  style: _ts(_termRed, size: 16, weight: FontWeight.bold),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr('sig.hint_target'),
                        style: _ts(_termDim, size: 11),
                      ),
                      const SizedBox(height: 14),
                      _TermSlider(
                        label: context.tr('term.freq'),
                        labelColor: _termGreen,
                        fraction: (_leftStick.dx + 1) / 2,
                        valueText: '${_playerFrequency.toStringAsFixed(2)}Hz',
                        enabled: !_locked,
                        onChanged: (double f) => setState(
                          () => _leftStick = Offset(f * 2 - 1, _leftStick.dy),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _TermSlider(
                        label: context.tr('term.amp'),
                        labelColor: _termCyan,
                        fraction: (1 - _rightStick.dy) / 2,
                        valueText: _playerAmplitude.toStringAsFixed(2),
                        enabled: !_locked,
                        onChanged: (double f) => setState(
                          () => _rightStick = Offset(_rightStick.dx, 1 - f * 2),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _TermBigButton(
                        label: _locked
                            ? context.tr('signal.relay_locked')
                            : context.tr('term.run_transmission'),
                        armed: !_locked,
                        onTap: _transmit,
                      ),
                      const SizedBox(height: 12),
                      _TermLog(lines: _log),
                      const SizedBox(height: 8),
                      _TermLinkRow(
                        label: autoLabel,
                        color: _termAmber,
                        onTap: _autoBypass,
                      ),
                      const SizedBox(height: 4),
                      Center(
                        child: GestureDetector(
                          // Ignored while a bypass charge is settling, so
                          // the spend is never taken for an aborted puzzle.
                          onTap: () {
                            if (!_charging) _finish(success: false);
                          },
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              context.tr('tool.abort'),
                              style: _ts(_termDim, size: 12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr('term.comment_controls'),
                        style: _ts(_termDim, size: 11),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        context.tr('term.comment_hold'),
                        style: _ts(_termDim, size: 11),
                      ),
                    ] else ...<Widget>[
                      _TunerResult(
                        success: _succeeded,
                        bypassed: _bypassed,
                        onReveal: _succeeded && widget.targetFile.isNotEmpty
                            ? () => showMediaViewer(
                                  context,
                                  fileName: widget.targetFile,
                                  imagePath: AssetCatalog.resolve(widget.targetFile),
                                  title: context.tr('sig.decrypted_packet'),
                                  tag: context.tr('hack.evidence'),
                                )
                            : null,
                        onReturn: _leaveOnce,
                      ),
                      const SizedBox(height: 14),
                      _TermLog(lines: _log),
                    ],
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

class _TerminalDualWavePainter extends CustomPainter {
  const _TerminalDualWavePainter({
    required this.targetFrequency,
    required this.targetAmplitude,
    required this.targetPhase,
    required this.playerFrequency,
    required this.playerAmplitude,
    required this.playerPhase,
    required this.errorValue,
    required this.waveColor,
    required this.timeSeed,
    required this.locked,
  });

  final double targetFrequency;
  final double targetAmplitude;
  final double targetPhase;
  final double playerFrequency;
  final double playerAmplitude;
  final double playerPhase;
  final double errorValue;
  final Color waveColor;
  final int timeSeed;
  final bool locked;

  Path _wave(Size size, double frequency, double amplitude, double phase,
      {double jagged = 0}) {
    final double mid = size.height / 2;
    final double ampPx = amplitude * (size.height / 2 - 10);
    final math.Random rng = math.Random(timeSeed * 7919 + frequency.hashCode);
    final Path path = Path();
    bool first = true;
    for (double x = 0; x <= size.width; x += 3) {
      final double nx = x / size.width;
      double y = mid +
          math.sin(2 * math.pi * frequency * nx + phase) * ampPx;
      if (jagged > 0) {
        y += (rng.nextDouble() - 0.5) * 2 * jagged * errorValue * 22;
      }
      if (first) {
        path.moveTo(x, y);
        first = false;
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Faint green oscilloscope grid.
    final Paint grid = Paint()
      ..color = _termGreen.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (double x = 24; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 24; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // Centre rule.
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      Paint()
        ..color = _termGreen.withValues(alpha: 0.22)
        ..strokeWidth = 1,
    );
    // Target: static red shape.
    canvas.drawPath(
      _wave(size, targetFrequency, targetAmplitude, targetPhase),
      Paint()
        ..color = _termTargetRed.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    // Player: cyan, jagged while the error is large.
    canvas.drawPath(
      _wave(size, playerFrequency, playerAmplitude, playerPhase,
          jagged: locked ? 1.6 : 1),
      Paint()
        ..color = waveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1,
    );
  }

  @override
  bool shouldRepaint(_TerminalDualWavePainter old) =>
      old.targetPhase != targetPhase ||
      old.playerPhase != playerPhase ||
      old.playerFrequency != playerFrequency ||
      old.playerAmplitude != playerAmplitude ||
      old.targetFrequency != targetFrequency ||
      old.targetAmplitude != targetAmplitude ||
      old.waveColor != waveColor ||
      old.timeSeed != timeSeed ||
      old.locked != locked;
}

class _TunerResult extends StatelessWidget {
  const _TunerResult({
    required this.success,
    required this.bypassed,
    required this.onReturn,
    this.onReveal,
  });

  final bool success;
  final bool bypassed;
  final VoidCallback onReturn;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final Color accent = success ? _termGreen : _termRed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          bypassed
              ? context.tr('term.exit_forced')
              : success
                  ? context.tr('term.exit_ok')
                  : context.tr('term.exit_fail'),
          style: _ts(accent, size: 13, weight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          bypassed
              ? context.tr('sig.forced_open')
              : success
                  ? context.tr('sig.outcome_locked')
                  : context.tr('sig.outcome_degraded'),
          style: _ts(accent, size: 16, weight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          bypassed
              ? context.tr('sig.prose_forced')
              : success
                  ? context.tr('sig.prose_success')
                  : context.tr('sig.prose_failed'),
          style: _ts(_termGrey, size: 13),
        ),
        const SizedBox(height: 12),
        if (onReveal != null)
          _TermLinkRow(
            label: context.tr('sig.look_at_packet'),
            color: _termGreen,
            onTap: onReveal!,
          ),
        _TermLinkRow(
          label: context.tr('common.back_to_conversation'),
          color: _termSoftCyan,
          onTap: onReturn,
        ),
      ],
    );
  }
}
