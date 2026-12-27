import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/i18n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/phone_os.dart' show HsvAccent;
import '../../models/player_profile.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../providers/interests_provider.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/gesture_bar.dart';
import '../widgets/ntb_status_bar.dart';

/// Customize (round 14): the personalization sub-screen under the Profile
/// modal — chat colour, the avatar frame designer and personal interests.
///
/// Reached from the Profile's Customize button; the back chevron (and the
/// edge swipe) returns to the Profile. Every control writes straight to
/// [phoneOsProvider] (or prefs for the interests), so the Messenger
/// bubbles, the Home disc, the gesture bar and the modal avatar all
/// repaint in the same frame the slider moves.
class CustomizeScreen extends ConsumerStatefulWidget {
  const CustomizeScreen({super.key});

  @override
  ConsumerState<CustomizeScreen> createState() => _CustomizeScreenState();
}

class _CustomizeScreenState extends ConsumerState<CustomizeScreen> {
  final TextEditingController _moviesController = TextEditingController();
  final TextEditingController _musicController = TextEditingController();
  final TextEditingController _loveController = TextEditingController();

  /// Interests are device-local personalization text, written to plain
  /// prefs (the `accent_hex` precedent) — no profile-schema change.
  static const String _kMovies = kInterestsMoviesKey;
  static const String _kMusic = kInterestsMusicKey;
  static const String _kLove = kInterestsLoveKey;

  Timer? _interestDebounce;
  Future<SharedPreferences>? _prefs;

  @override
  void initState() {
    super.initState();
    _prefs = SharedPreferences.getInstance();
    unawaited(_prefs!.then((SharedPreferences prefs) {
      if (!mounted) return;
      setState(() {
        _moviesController.text = prefs.getString(_kMovies) ?? '';
        _musicController.text = prefs.getString(_kMusic) ?? '';
        _loveController.text = prefs.getString(_kLove) ?? '';
      });
      // Seed the shared interests notifier: the Profile's About block reads
      // the same values from it. Whichever load lands first wins — both
      // read the same prefs keys, so they agree.
      ref.read(interestsProvider.notifier).seedInitial(
            InterestsState(
              movies: _moviesController.text,
              music: _musicController.text,
              love: _loveController.text,
            ),
          );
    }));
  }

  @override
  void dispose() {
    _interestDebounce?.cancel();
    _moviesController.dispose();
    _musicController.dispose();
    _loveController.dispose();
    super.dispose();
  }

  /// Wheel/slider input: repaint the whole OS through
  /// `phoneOsProvider.setAccent` and mirror the hex into prefs.
  void _applyAccent(HsvAccent next) {
    ref.read(phoneOsProvider.notifier).setAccent(next);
    _prefs ??= SharedPreferences.getInstance();
    unawaited(_prefs!.then((SharedPreferences prefs) {
      unawaited(prefs.setString(
        'accent_hex',
        next.toColor().toARGB32().toRadixString(16),
      ));
    }));
  }

  /// Interests save 400 ms after typing stops (the bio's rhythm).
  void _scheduleInterestsSave() {
    _interestDebounce?.cancel();
    _interestDebounce = Timer(const Duration(milliseconds: 400), () {
      final String movies = _moviesController.text;
      final String music = _musicController.text;
      final String love = _loveController.text;
      // Through the shared notifier, which persists to the same prefs
      // keys and republishes state in the same frame — the Profile's
      // About block is watching it.
      unawaited(ref.read(interestsProvider.notifier).save(
            movies: movies,
            music: music,
            love: love,
          ));
    });
  }

  Widget _interestField(
    TextEditingController controller,
    String hint,
    Color accent,
  ) {
    return TextField(
      controller: controller,
      onChanged: (_) => _scheduleInterestsSave(),
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 16,
        color: Color(0xFFFFFFFF),
      ),
      cursorColor: accent,
      decoration: _interestDecoration(hint: hint),
    );
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final Color accent = os.accentColor;
    final PhoneOsNotifier notifier = ref.read(phoneOsProvider.notifier);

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
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () =>
                              Navigator.of(context).maybePop(),
                          tooltip: context.tr('common.back'),
                          icon: const Icon(
                            Icons.chevron_left,
                            size: 28,
                            color: Color(0xFFFFFFFF),
                          ),
                        ),
                        Text(
                          context.tr('customize.title'),
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFFFFFFF),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
                      children: <Widget>[
                        // ------------------------------------ A: colour
                        _SectionHeader(context.tr('customize.color.title')),
                        const SizedBox(height: 4),
                        _SectionSubtitle(context.tr('customize.color.body')),
                        const SizedBox(height: 16),
                        _ColourWheel(onAccent: _applyAccent),
                        const SizedBox(height: 16),
                        _BubblePreview(accent: accent),
                        const SizedBox(height: 28),

                        // ------------------------------------- B: frame
                        _SectionHeader(context.tr('customize.frame.title')),
                        const SizedBox(height: 4),
                        _SectionSubtitle(context.tr('customize.frame.body')),
                        const SizedBox(height: 18),
                        _FramePreview(os: os, profile: game.profile),
                        const SizedBox(height: 22),
                        _SliderRow(
                          label: context.tr('customize.frame.shape'),
                          valueText: '${(os.frameShape * 100).round()}%',
                          slider: _DesignerSlider(
                            key: const ValueKey('frame-shape-slider'),
                            fraction: os.frameShape,
                            accent: accent,
                            onFraction: notifier.setFrameShape,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _SliderRow(
                          label: context.tr('customize.frame.thickness'),
                          valueText: context.l10n.tf('format.px', <String, Object?>{'n': context.l10n.formatDecimal(os.frameThickness, 1)}),
                          slider: _DesignerSlider(
                            key: const ValueKey('frame-thickness-slider'),
                            fraction: os.frameThickness / 4,
                            accent: accent,
                            onFraction: (double f) => notifier
                                .setFrameThickness((f * 40).round() / 10),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _SliderRow(
                          label: context.tr('customize.frame.glow'),
                          valueText: context.l10n.tf('format.px', <String, Object?>{'n': context.l10n.formatNumber(os.frameGlowBlur.round())}),
                          slider: _DesignerSlider(
                            key: const ValueKey('frame-glow-slider'),
                            fraction: os.frameGlowBlur / 15,
                            accent: accent,
                            onFraction: (double f) => notifier
                                .setFrameGlowBlur((f * 15).round().toDouble()),
                          ),
                        ),
                        const SizedBox(height: 28),

                        // ---------------------------------- C: interests
                        _SectionHeader(context.tr('customize.interests.title')),
                        const SizedBox(height: 4),
                        _SectionSubtitle(context.tr('customize.interests.body')),
                        const SizedBox(height: 16),
                        _FieldLabel(context.tr('customize.interests.movies')),
                        const SizedBox(height: 10),
                        _interestField(
                          _moviesController,
                          context.tr('customize.interests.movies_hint'),
                          accent,
                        ),
                        const SizedBox(height: 18),
                        _FieldLabel(context.tr('customize.interests.music')),
                        const SizedBox(height: 10),
                        _interestField(
                          _musicController,
                          context.tr('customize.interests.music_hint'),
                          accent,
                        ),
                        const SizedBox(height: 18),
                        _FieldLabel(context.tr('customize.interests.love')),
                        const SizedBox(height: 10),
                        _interestField(
                          _loveController,
                          context.tr('customize.interests.love_hint'),
                          accent,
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
                onHome: () => Navigator.of(context)
                    .popUntil((Route<dynamic> r) => r.isFirst),
                onBack: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _interestDecoration({required String hint}) {
  final OutlineInputBorder border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: Color(0xFF333333)),
  );
  return InputDecoration(
    filled: true,
    fillColor: const Color(0xFF1C1C1E),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    hintText: hint,
    hintStyle: const TextStyle(
      fontFamily: 'Inter',
      fontSize: 16,
      color: Color(0xFF8E8E93),
    ),
    border: border,
    enabledBorder: border,
    focusedBorder: border,
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Color(0xFFFFFFFF),
        ),
      );
}

class _SectionSubtitle extends StatelessWidget {
  const _SectionSubtitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontStyle: FontStyle.italic,
          color: Color(0xFF6E6E73),
        ),
      );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          color: Color(0xFF8E8E93),
        ),
      );
}

/// The Section-A live preview: a mock thread where the player's own
/// bubble wears the accent as its 2px border — the exact chrome the
/// Messenger app paints, so the studio preview and the chat never drift.
class _BubblePreview extends StatelessWidget {
  const _BubblePreview({required this.accent});

  final Color accent;

  Widget _bubble(Color background, Color? border, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border:
            border == null ? null : Border.all(color: border, width: 2),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          color: color,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2C2C2E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: _bubble(
              const Color(0xFF2A2A2E),
              null,
              context.tr('customize.preview.pick'),
              const Color(0xFFD7D7DC),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: _bubble(
              const Color(0xFF1E1E1E),
              accent,
              context.tr('customize.preview.live'),
              const Color(0xFFFFFFFF),
            ),
          ),
        ],
      ),
    );
  }
}

/// The designer's large live avatar: the player's photo (or initial)
/// inside the very decoration the Home disc and Profile modal wear.
class _FramePreview extends StatelessWidget {
  const _FramePreview({required this.os, required this.profile});

  final PhoneOsState os;
  final PlayerProfile profile;

  @override
  Widget build(BuildContext context) {
    const double side = 120;
    final bool hasPhoto = profile.photoPath != null &&
        profile.photoPath!.isNotEmpty &&
        File(profile.photoPath!).existsSync();
    final String initial = profile.playerName.isEmpty
        ? '?'
        : profile.playerName.substring(0, 1).toUpperCase();
    return Center(
      child: Container(
        width: side,
        height: side,
        decoration: avatarFrameDecoration(os: os, side: side),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(os.radiusForSide(side)),
          child: hasPhoto
              ? Image.file(File(profile.photoPath!), fit: BoxFit.cover)
              : Container(
                  color: const Color(0xFF232B32),
                  alignment: Alignment.center,
                  child: Text(
                    initial,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 52,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFFFFFFF),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// One designer slider row: label + mono readout, then the track.
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.slider,
  });

  final String label;
  final String valueText;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFFFFFFFF),
              ),
            ),
            const Spacer(),
            Text(
              valueText,
              style: const TextStyle(
                fontFamily: 'JetBrainsMono',
                fontSize: 13,
                color: Color(0xFF8E8E93),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        slider,
      ],
    );
  }
}

/// A designer track (round 14): the brightness slider's geometry —
/// 10px track, white-ringed thumb — with the filled portion in the
/// accent. [fraction] is 0…1 of the available width.
class _DesignerSlider extends StatelessWidget {
  const _DesignerSlider({
    required this.fraction,
    required this.accent,
    required this.onFraction,
    super.key,
  });

  final double fraction;
  final Color accent;
  final ValueChanged<double> onFraction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double w = constraints.maxWidth;
        void seek(Offset local) {
          onFraction((local.dx / w).clamp(0.0, 1.0).toDouble());
        }

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (PointerDownEvent e) => seek(e.localPosition),
          onPointerMove: (PointerMoveEvent e) => seek(e.localPosition),
          child: SizedBox(
            width: w,
            height: 28,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned(
                  left: 0,
                  right: 0,
                  top: 9,
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2C2C2E),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 9,
                  child: Container(
                    width: (fraction * w).clamp(0.0, w),
                    height: 10,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
                Positioned(
                  left: (fraction * w - 9).clamp(0.0, w - 18).toDouble(),
                  top: 5,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------ accent wheel

/// The HSV accent wheel (160px): hue around the ring, saturation out
/// from the centre, brightness on the slider to its right. Every change
/// calls [onAccent], which repaints the whole OS live.
class _ColourWheel extends ConsumerStatefulWidget {
  const _ColourWheel({required this.onAccent});

  final ValueChanged<HsvAccent> onAccent;

  @override
  ConsumerState<_ColourWheel> createState() => _ColourWheelState();
}

class _ColourWheelState extends ConsumerState<_ColourWheel> {
  int _lastApplyMicros = 0;

  void _apply(HsvAccent next) {
    final int now = DateTime.now().microsecondsSinceEpoch;
    if (now - _lastApplyMicros < 60000) return; // 60ms throttle while dragging
    _lastApplyMicros = now;
    widget.onAccent(next);
  }

  void _seekWheel(Offset local, Size size, HsvAccent current) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final Offset d = local - center;
    final double radius = math.min(size.width, size.height) / 2;
    if (radius <= 0) return;
    final double hue =
        (math.atan2(d.dy, d.dx) * 180 / math.pi + 360) % 360;
    final double saturation = (d.distance / radius).clamp(0.0, 1.0).toDouble();
    _apply(current.copyWith(hue: hue, saturation: saturation));
  }

  @override
  Widget build(BuildContext context) {
    final HsvAccent accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accent));
    final Color color = accent.toColor();
    final String hex =
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
    const Size wheelSize = Size(160, 160);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (PointerDownEvent e) =>
              _seekWheel(e.localPosition, wheelSize, accent),
          onPointerMove: (PointerMoveEvent e) =>
              _seekWheel(e.localPosition, wheelSize, accent),
          child: CustomPaint(
            size: wheelSize,
            painter: _HsvWheelPainter(
              hue: accent.hue,
              saturation: accent.saturation,
              value: accent.value,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  // 180px where the phone allows it; narrower phones give
                  // the slider whatever the wheel leaves them.
                  final double w = math.min(180.0, constraints.maxWidth);
                  void seek(Offset local) {
                    _apply(accent.copyWith(
                      value: (local.dx / w).clamp(0.02, 1.0).toDouble(),
                    ));
                  }

                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (PointerDownEvent e) => seek(e.localPosition),
                    onPointerMove: (PointerMoveEvent e) => seek(e.localPosition),
                    child: SizedBox(
                      width: w,
                      height: 28,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 9,
                            child: Container(
                              height: 10,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: <Color>[
                                    HSVColor.fromAHSV(
                                            1, accent.hue, accent.saturation, 0)
                                        .toColor(),
                                    HSVColor.fromAHSV(
                                            1, accent.hue, accent.saturation, 1)
                                        .toColor(),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                          Positioned(
                            left: (accent.value * w - 9).clamp(0.0, w - 18).toDouble(),
                            top: 5,
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: color,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(color: const Color(0xFF333333)),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hex,
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 14,
                  color: Color(0xFF8E8E93),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HsvWheelPainter extends CustomPainter {
  const _HsvWheelPainter({
    required this.hue,
    required this.saturation,
    required this.value,
  });

  final double hue;
  final double saturation;
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 4;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);
    // Hue ring segments (angle matches the drag mapping: atan2 in canvas
    // coordinates, so hue climbs clockwise).
    for (int step = 0; step < 120; step++) {
      final double startDeg = step * 3.0;
      final Color c = HSVColor.fromAHSV(1, startDeg, 1, value).toColor();
      canvas.drawArc(
        rect,
        startDeg * math.pi / 180,
        3.4 * math.pi / 180,
        false,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.42
          ..strokeCap = StrokeCap.butt,
      );
    }
    // Thumb: angle = hue, distance = saturation.
    final double rad = hue * math.pi / 180;
    final Offset thumb = center +
        Offset(math.cos(rad), math.sin(rad)) * radius * 0.79 * saturation;
    final Color current =
        HSVColor.fromAHSV(1, hue, saturation, value).toColor();
    canvas.drawCircle(
      thumb,
      11,
      Paint()
        ..color = current
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      thumb,
      11,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawCircle(center, 2.5, Paint()..color = Colors.white24);
  }

  @override
  bool shouldRepaint(_HsvWheelPainter old) =>
      old.hue != hue || old.saturation != saturation || old.value != value;
}
