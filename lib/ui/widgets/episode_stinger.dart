import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// One title card of the "COMING SOON" stinger.
class StingerCard {
  const StingerCard({
    required this.text,
    required this.duration,
    this.isItalic = false,
    this.color,
  });

  final String text;

  /// Authored hold time (`@show_text duration=`), in seconds.
  final double duration;

  final bool isItalic;
  final Color? color;
}

/// The three cards the stinger shows, for a run that did not deliver its own.
///
/// This is the fallback used when the interpreter did not deliver the cards
/// (for example when the player resumes a completed save rather
/// than at the end of a live playthrough).
///
/// **Built from the season table, not written out.** It was four hardcoded strings
/// naming Episode 2, which meant the stinger for Episode 2 would still have
/// promised Episode 2 — and the player would be told the chapter they had just
/// finished was on its way. It now names whatever follows, or the finale.
List<StingerCard> stingerCardsFor(AppLocalizations l10n) {
  final EpisodeInfo? next = AppConfig.nextEpisode;
  return <StingerCard>[
    StingerCard(text: AppConfig.appName.toUpperCase(), duration: 3),
    StingerCard(text: (next == null
            ? AppConfig.episodeTitle.toUpperCase()
            : l10n
                .tf(
                  'stinger.episode_card',
                  <String, Object?>{'n': next.number, 'title': next.title},
                )
                .toUpperCase()),
        duration: 3),
    // "IN DEVELOPMENT" used to sit here. The next episode genuinely is in
    // development, which is the honest thing to say for an episodic game - but it
    // is a status, and the card before this one already names the chapter. So the
    // last card points forward instead: a title, not a build state. The date is not
    // promised; the next episode is. On the finale there is nothing to point at, so
    // it says so rather than promising a sixth chapter.
    StingerCard(
      text: next == null
          ? l10n.t('stinger.season_end')
          : l10n.tf(
              'stinger.next_on_way',
              <String, Object?>{'n': next.number},
            ),
      duration: 4,
      isItalic: true,
      color: AppColors.textSecondary,
    ),
  ];
}

/// The English cards: the fallback for headless/test callers. The
/// episode-end screen passes its own locale's strings instead.
List<StingerCard> get defaultStingerCards =>
    stingerCardsFor(AppLocalizations.forLocale(const Locale('en')));

/// Executes the end-of-episode stinger on a pure-black canvas.
///
/// Timeline (matches the script's directives):
///   `@autosave` / `@unlock_achievement` → achievement toast + cloud sync
///   `@fade_out duration="3"`            → 3 s fade to #000000
///   `@stop_music fade_out="2"`          → audio crossfade
///   `@music bgm_to_be_continued.mp3`
///   `@fade_in duration="2"`             → cards begin
///   `@show_text` × 4                    → one card each, authored hold time
///   `@fade_out duration="2"`            → out, then [onFinished]
class EpisodeStinger extends StatefulWidget {
  const EpisodeStinger({
    required this.cards,
    required this.onFinished,
    this.achievementTitle,
    this.achievementDescription,
    this.synced = false,
    this.showAchievementToast = true,
    this.fadeOutDuration = 3,
    this.cardsFadeInDuration = 2,
    this.finalFadeOutDuration = 2,
    super.key,
  });

  final List<StingerCard> cards;
  final VoidCallback onFinished;

  /// `@unlock_achievement title=` / `description=`.
  final String? achievementTitle;
  final String? achievementDescription;

  /// Drives the toast tick: flips to true once the cloud checkpoint commits.
  final bool synced;

  final bool showAchievementToast;

  /// `@fade_out duration=` before the cards.
  final double fadeOutDuration;

  /// `@fade_in duration=` before the first card.
  final double cardsFadeInDuration;

  /// `@fade_out duration=` after the last card.
  final double finalFadeOutDuration;

  @override
  State<EpisodeStinger> createState() => _EpisodeStingerState();
}

class _EpisodeStingerState extends State<EpisodeStinger>
    with TickerProviderStateMixin {
  /// Black veil: 0 = scene visible, 1 = pure black.
  late final AnimationController _veil = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (widget.fadeOutDuration * 1000).round()),
    value: 0,
  );

  /// Current card opacity.
  late final AnimationController _card = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    value: 0,
  );

  int _index = -1;
  bool _closing = false;
  bool _done = false;
  bool _toastVisible = false;
  Timer? _timers;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _later(Duration duration, VoidCallback action) {
    _timers = Timer(duration, () {
      if (mounted) action();
    });
  }

  Future<void> _run() async {
    // @unlock_achievement toast slides in immediately, over the last scene.
    if (widget.showAchievementToast) {
      _later(const Duration(milliseconds: 250), () {
        setState(() => _toastVisible = true);
      });
    }

    // @fade_out duration="3"
    await _veil.animateTo(1, curve: Curves.easeInOut);
    if (!mounted) return;

    // @fade_in duration="2" — a short beat of black before the wordmark.
    await Future<void>.delayed(
      Duration(milliseconds: (widget.cardsFadeInDuration * 1000).round()),
    );
    if (!mounted) return;

    for (int i = 0; i < widget.cards.length; i++) {
      if (!mounted) return;
      setState(() => _index = i);
      await _card.animateTo(1, duration: const Duration(milliseconds: 700));
      if (!mounted) return;

      final StingerCard card = widget.cards[i];
      // Authored duration is the full hold, so the fade-out eats the tail.
      final double hold = math.max(card.duration - 0.7, 0.6);
      await Future<void>.delayed(Duration(milliseconds: (hold * 1000).round()));
      if (!mounted) return;

      await _card.animateTo(0, duration: const Duration(milliseconds: 600));
      if (!mounted) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }

    if (!mounted) return;

    // @fade_out duration="2" → hand over to the waiting screen.
    setState(() => _closing = true);
    await Future<void>.delayed(
      Duration(milliseconds: (widget.finalFadeOutDuration * 1000).round()),
    );
    if (!mounted || _done) return;
    _done = true;
    widget.onFinished();
  }

  @override
  void didUpdateWidget(covariant EpisodeStinger oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The save commit flipped to "synced" — no restart needed, the toast just
    // re-renders with its check mark.
  }

  @override
  void dispose() {
    _timers?.cancel();
    _veil.dispose();
    _card.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final StingerCard? card =
        (_index >= 0 && _index < widget.cards.length) ? widget.cards[_index] : null;

    return ColoredBox(
      color: AppColors.bootBlack,
      child: Stack(
        children: <Widget>[
          // The authored "hold": the scene goes to black before the wordmark.
          //
          // This has to be painted *under* the cards. It used to sit at the end
          // of the Stack, which is the top of the paint order — so once it
          // reached full alpha it covered the cards and the achievement toast
          // with an opaque sheet. The sequence was running correctly the whole
          // time, behind a black rectangle: the reported "the achievement shows
          // and then it just goes black, no coming soon".
          Positioned.fill(
            key: const Key('stinger_veil'),
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _veil,
                builder: (BuildContext context, Widget? child) {
                  return ColoredBox(
                    color: AppColors.bootBlack.withValues(
                      alpha: _closing ? 1 : _veil.value.clamp(0.0, 1.0),
                    ),
                  );
                },
              ),
            ),
          ),

          // Ocean mist drifting over the black.
          const Positioned.fill(
            child: _MistField(opacity: 0.22),
          ),

          if (card != null)
            Positioned.fill(
              child: Center(
                child: AnimatedBuilder(
                  animation: _card,
                  builder: (BuildContext context, Widget? child) {
                    return Opacity(
                      opacity: _card.value.clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, (1 - _card.value) * 12),
                        child: child,
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 34),
                    child: _TitleCardView(
                      key: const Key('stinger_card'),
                      card: card,
                      isFirst: _index == 0,
                    ),
                  ),
                ),
              ),
            ),

          // Achievement toast (@unlock_achievement), sliding from the top.
          if (widget.showAchievementToast && widget.achievementTitle != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: AnimatedSlide(
                  offset: _toastVisible ? Offset.zero : const Offset(0, -1.4),
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _toastVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 380),
                    child: _AchievementToast(
                      title: widget.achievementTitle!,
                      description: widget.achievementDescription ?? '',
                      synced: widget.synced,
                    ),
                  ),
                ),
              ),
            ),

          // Final fade to black before the waiting screen takes over.
          if (_closing)
            const Positioned.fill(child: ColoredBox(color: AppColors.bootBlack)),

        ],
      ),
    );
  }
}

class _TitleCardView extends StatelessWidget {
  const _TitleCardView({
    required this.card,
    required this.isFirst,
    super.key,
  });

  final StingerCard card;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final bool isWordmark = isFirst;
    final Color color = card.color ?? AppColors.textPrimary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          card.text,
          textAlign: TextAlign.center,
          style: AppTypography.monoBase.copyWith(
            fontSize: isWordmark ? 30 : 19,
            height: 1.5,
            letterSpacing: isWordmark ? 7 : 4,
            fontWeight: isWordmark ? FontWeight.w700 : FontWeight.w500,
            fontStyle: card.isItalic ? FontStyle.italic : FontStyle.normal,
            color: color,
            shadows: card.isItalic
                ? <Shadow>[
                    // Faint tide glow behind the closing line.
                    Shadow(
                      color: AppColors.accentTide.withValues(alpha: 0.45),
                      blurRadius: 22,
                    ),
                  ]
                : null,
          ),
        ),
        if (isWordmark) ...<Widget>[
          const SizedBox(height: 18),
          Container(
            width: 54,
            height: 2,
            color: AppColors.accentCrimson.withValues(alpha: 0.75),
          ),
        ],
      ],
    );
  }
}

class _AchievementToast extends StatelessWidget {
  const _AchievementToast({
    required this.title,
    required this.description,
    required this.synced,
  });

  final String title;
  final String description;
  final bool synced;

  @override
  Widget build(BuildContext context) {
    // A note slid in over the closing cards, not a rounded notification card:
    // rounded corners, a 14px radius and a drop shadow belonged to the console
    // design the rest of the game has left behind.
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(
          color: AppColors.accentPremium.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.emoji_events_outlined,
            size: 18,
            color: AppColors.accentPremium,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  context.tr('stinger.achievement'),
                  style: const TextStyle(
                    fontFamily: AppTypography.inter,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.6,
                    color: AppColors.accentPremium,
                  ),
                ),
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: AppTypography.inter,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (description.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 1),
                  Text(
                    description,
                    style: const TextStyle(
                      fontFamily: AppTypography.inter,
                      fontSize: 13,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            synced ? Icons.cloud_done_rounded : Icons.cloud_upload_rounded,
            size: 16,
            color: synced ? AppColors.accentSuccess : AppColors.textMuted,
          ),
        ],
      ),
    );
  }
}

/// Slow-drifting vertical mist / static, so pure black never looks dead.
class _MistField extends StatefulWidget {
  const _MistField({required this.opacity});

  final double opacity;

  @override
  State<_MistField> createState() => _MistFieldState();
}

class _MistFieldState extends State<_MistField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? child) {
          return CustomPaint(
            painter: _MistPainter(
              progress: _controller.value,
              opacity: widget.opacity,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _MistPainter extends CustomPainter {
  _MistPainter({required this.progress, required this.opacity});

  final double progress;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Paint paint = Paint()..blendMode = BlendMode.plus;

    for (int band = 0; band < 7; band++) {
      final double phase = progress * 2 * math.pi + band * 0.9;
      final double y = size.height * ((band / 7) + 0.04 * math.sin(phase));
      final double alpha =
          (0.035 + 0.03 * (0.5 + 0.5 * math.sin(phase * 1.7))) * opacity * 4;
      paint.color = AppColors.accentTide.withValues(alpha: alpha.clamp(0.0, 0.09));
      canvas.drawRect(
        Rect.fromLTWH(-20, y, size.width + 40, 1.2 + band * 0.25),
        paint,
      );
    }

    // A few drifting specks for the "static" read.
    for (int i = 0; i < 26; i++) {
      final double seed = i * 7.31;
      final double x = (size.width * ((seed % 97) / 97) +
              progress * size.width * 0.06) %
          size.width;
      final double y = size.height * (((seed * 3.7) % 100) / 100 + progress * 0.08) %
          size.height;
      paint.color = Colors.white.withValues(alpha: 0.05 * opacity * 3);
      canvas.drawCircle(Offset(x, y), 0.9, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MistPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.opacity != opacity;
}
