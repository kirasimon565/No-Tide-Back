import 'dart:async';
import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/theme/app_colors.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/language_provider.dart';
import 'localized_image_overlay.dart';

/// Full-screen pinch-to-zoom viewer for evidence art and file notes.
Future<void> showMediaViewer(
  BuildContext context, {
  required String imagePath,
  required String title,
  String? description,
  String? tag,
  /// The bare file name, when the caller has one. It decides whether the
  /// artefact is a photograph, a clip or a voice note — `.jpg` extensions lie,
  /// and `Image.asset` shows nothing but a broken-image glyph for a video.
  String? fileName,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondary) =>
          _MediaViewerPage(
        imagePath: imagePath,
        fileName: fileName,
        title: title,
        description: description,
        tag: tag,
      ),
      transitionsBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondary, Widget child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _MediaViewerPage extends StatelessWidget {
  const _MediaViewerPage({
    required this.imagePath,
    required this.title,
    this.description,
    this.tag,
    this.fileName,
  });

  final String imagePath;
  final String? fileName;
  final String title;
  final String? description;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: <Widget>[
                  if (tag != null)
                    // The tag arrives from the caller as an uppercase console
                    // chip; it is written here like every other label.
                    Text(
                      tag!.toLowerCase(),
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 14,
                        color: AppColors.accentTide,
                      ),
                    ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    color: AppColors.textPrimary,
                  ),
                ],
              ),
            ),
            Expanded(
              child: _ViewerArtifact(
                path: imagePath,
                fileName: fileName,
                title: title,
              ),
            ),
            if (description != null || title.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[Colors.transparent, Color(0xEE070B0E)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: AppTypography.scriptHeading.copyWith(
                        fontSize: 22,
                        letterSpacing: 0,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (description != null && description!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(description!, style: AppTypography.bodySmall.copyWith(height: 1.6)),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The artefact behind the viewer.
///
/// A clip used to be handed to `Image.asset`, so opening a video from the case
/// file or from a chat bubble showed "this file is not on the phone" for a file
/// that was right there. The extension of the real file decides now.
class _ViewerArtifact extends StatelessWidget {
  const _ViewerArtifact({required this.path, required this.title, this.fileName});

  final String path;
  final String title;
  final String? fileName;

  static bool _isVideo(String value) {
    final String lower = value.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv');
  }

  @override
  Widget build(BuildContext context) {
    final String subject = (fileName == null || fileName!.isEmpty) ? path : fileName!;
    // A written lead has no photograph. The viewer used to open onto the VHS
    // static overlay, which reads as a corrupted image rather than as "there is
    // nothing to look at here".
    if (!_isVideo(subject) && subject == AssetCatalog.vhsOverlay) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppTypography.scriptHeading.copyWith(
                  fontSize: 26,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'this find came as a written note. there was no photograph '
                'with it.',
                textAlign: TextAlign.center,
                style: AppTypography.scriptBody.copyWith(
                  fontSize: 17,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_isVideo(subject)) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(
          child: InlineVideoPlayer(assetPath: path, autoplay: true),
        ),
      );
    }
    return InteractiveViewer(
      minScale: 0.8,
      maxScale: 5,
      child: Center(
        // Phase 4: known baked-text documents get their line covered
        // and re-set in the active language (non-English only).
        child: LocalizedImageOverlay(
          imagePath: path,
          child: Image.asset(
            path,
            fit: BoxFit.contain,
            errorBuilder:
                (BuildContext context, Object error, StackTrace? stack) =>
                    _MissingAsset(path: path),
          ),
        ),
      ),
    );
  }
}

class _MissingAsset extends StatelessWidget {
  const _MissingAsset({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.accentCrimson.withValues(alpha: 0.4)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.broken_image_outlined, color: AppColors.accentCrimson),
            const SizedBox(height: 10),
            Text(
              'This file is not on the phone.\n$path',
              textAlign: TextAlign.center,
              style: AppTypography.scriptCaption.copyWith(fontSize: 14),
            ),
          ],
        ),
      );
}

/// Inline video player for `@video` attachments (encrypted clips included).
class InlineVideoPlayer extends StatefulWidget {
  const InlineVideoPlayer({
    required this.assetPath,
    this.autoplay = false,
    this.accent = AppColors.accentTide,
    super.key,
  });

  final String assetPath;
  final bool autoplay;

  /// Scrubber + play glyph colour: the player's accent in chat
  /// (master prompt §2C), tide elsewhere.
  final Color accent;

  @override
  State<InlineVideoPlayer> createState() => _InlineVideoPlayerState();
}

class _InlineVideoPlayerState extends State<InlineVideoPlayer> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final VideoPlayerController controller =
          VideoPlayerController.asset(widget.assetPath);
      await controller.initialize();
      await controller.setLooping(false);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      if (widget.autoplay) {
        await controller.play();
        if (mounted) setState(() => _playing = true);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _toggle(BuildContext context) async {
    final VideoPlayerController? controller = _controller;
    if (controller == null) return;
    if (_playing) {
      // A decrypted clip is evidence: stopping it leaves the frame you needed
      // on screen, and play starts it again from the top.
      await controller.pause();
      await controller.seekTo(Duration.zero);
      if (mounted) setState(() => _playing = false);
      return;
    }
    // The first tap is also when the sound comes up: a clip that starts
    // talking while the phone is in a pocket is worse than one that does not.
    await controller.setVolume(1);
    await controller.play();
    if (mounted) setState(() => _playing = true);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Container(
        height: 150,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          'this video will not play',
          style: AppTypography.scriptCaption.copyWith(fontSize: 15),
        ),
      );
    }
    final VideoPlayerController? controller = _controller;
    if (controller == null) {
      return Container(
        height: 150,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AspectRatio(
        aspectRatio: controller.value.aspectRatio == 0
            ? 16 / 9
            : controller.value.aspectRatio,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            VideoPlayer(controller),
            // Bespoke minimal controls (spec §3): a hairline progress rule
            // and the centre play/pause glyph — no OS chrome anywhere.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double width = constraints.maxWidth;
                  void seek(double dx) {
                    final Duration total = controller.value.duration;
                    if (total.inMilliseconds <= 0 || width <= 0) return;
                    final double fraction = (dx / width).clamp(0.0, 1.0);
                    unawaited(controller.seekTo(Duration(
                      milliseconds:
                          (fraction * total.inMilliseconds).round(),
                    )));
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (TapDownDetails d) => seek(d.localPosition.dx),
                    onHorizontalDragUpdate: (DragUpdateDetails d) =>
                        seek(d.localPosition.dx),
                    child: Container(
                      height: 16,
                      alignment: Alignment.bottomLeft,
                      color: Colors.transparent,
                      child: ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: controller,
                        builder:
                            (BuildContext context, VideoPlayerValue v, Widget? child) {
                          final double total =
                              v.duration.inMilliseconds.toDouble();
                          final double done = total <= 0
                              ? 0
                              : v.position.inMilliseconds / total;
                          return Container(
                            height: 3,
                            color: Colors.black.withValues(alpha: 0.45),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: done.clamp(0.0, 1.0).toDouble(),
                              child: Container(color: widget.accent),
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggle(context),
              child: AnimatedOpacity(
                opacity: _playing ? 0 : 1,
                duration: const Duration(milliseconds: 180),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.bgVoid.withValues(alpha: 0.6),
                    border: Border.all(color: widget.accent),
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: widget.accent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Simple waveform player for `@audio` voice notes.
class AudioWaveformBubble extends ConsumerStatefulWidget {
  const AudioWaveformBubble({
    required this.assetPath,
    required this.duration,
    this.caption,
    this.accent = AppColors.accentTide,
    super.key,
  });

  final String assetPath;
  final String duration;
  final String? caption;
  final Color accent;

  @override
  ConsumerState<AudioWaveformBubble> createState() =>
      _AudioWaveformBubbleState();
}

class _AudioWaveformBubbleState extends ConsumerState<AudioWaveformBubble> {
  bool _playing = false;
  bool _failed = false;
  bool _loading = false;

  /// A real player. This bubble used to flip its own icon and nothing else: the
  /// play button was decoration, so the reported "I click it and there is no
  /// sound at all" was literal — no audio was ever requested.
  ///
  /// Lazy for a reason: constructing an AudioPlayer subscribes to the
  /// plugin's global event channel, and in environments without the
  /// plugin (widget tests, the capture harness) that activation must
  /// never happen — silent bubbles never build one at all.
  AudioPlayer? _player;

  AudioPlayer get _audio =>
      _player ??= AudioPlayer(playerId: 'ntb.voice.bubble');
  final List<StreamSubscription<Object?>> _subs = <StreamSubscription<Object?>>[];

  /// Caption clock. On device the cues advance off the player's
  /// position stream; in widget tests there is no audio channel, so
  /// a periodic timer advances a simulated position instead — the
  /// cue wiring under test is identical either way.
  Timer? _clock;
  double _position = 0;
  String? _clipKey;

  /// Set when playback falls back to the simulated clock because the
  /// platform has no audioplayers implementation behind its
  /// messenger (the store-capture harness): captions still advance,
  /// only the sound is absent — same degradation as widget tests.
  bool _simulated = false;

  /// Cached in initState: `ref` must not be touched in dispose
  /// (Riverpod asserts once the element deactivates), but dispose
  /// still owes the caption pill a hideIf.
  late final SubtitleCaptionNotifier _captions;

  /// The widget test binding never answers the audio channel, so every call
  /// would throw. Tests assert on the wiring instead.
  static bool get _silent =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _captions = ref.read(subtitleCaptionProvider.notifier);
    if (_silent) return;
    // audioplayers resolves an asset against `AudioCache.prefix`, which defaults
    // to `assets/`. The catalog path is already bundle-absolute, so leaving the
    // prefix in place asks for `assets/assets/audio/...` and nothing plays.
    _audio.audioCache.prefix = '';
    _subs.add(_audio.onPlayerComplete
        .listen((_) {
      _endCaptions();
      _position = _durationSeconds(widget.duration);
      if (mounted) setState(() => _playing = false);
      // Channel-activation failures (no plugin behind this
      // messenger) must never surface as unhandled stream errors.
    }, onError: (Object _, StackTrace _) {}));
    // Captions ride the audio clock: every position event (play,
    // pause-resume, seek in the media viewer) re-picks the cue.
    _subs.add(_audio.onPositionChanged.listen((Duration pos) {
      if (!mounted || !_playing) return;
      _position = pos.inMicroseconds / 1000000;
      _captions.advanceTo(_position);
      setState(() {});
    }, onError: (Object _, StackTrace _) {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    // Leaving the screen stops this clip's captions with it. Posted,
    // not called inline: dispose runs while the tree is finalizing,
    // where modifying a provider throws "modify a provider while
    // building". Freeze the key now; the callback fires after the
    // frame settles. hideIf still no-ops a different clip's captions.
    final String? clipKey = _clipKey;
    _clipKey = null;
    if (clipKey != null) {
      final SubtitleCaptionNotifier captions = _captions;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        captions.hideIf(clipKey);
      });
    }
    for (final StreamSubscription<Object?> sub in _subs) {
      sub.cancel();
    }
    // Fire-and-forget with the platform failure swallowed: a dispose
    // error must never surface as an unhandled async exception.
    final AudioPlayer? player = _player;
    if (player != null) {
      unawaited(player.dispose().onError((Object _, StackTrace _) {}));
    }
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      if (!_silent && !_simulated) {
        try {
          await _audio.pause();
        } on MissingPluginException {
          // Already-degraded playback: nothing to pause.
        }
      }
      _endCaptions();
      if (mounted) setState(() => _playing = false);
      return;
    }
    if (widget.assetPath.isEmpty) {
      setState(() => _failed = true);
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      // Widget tests never answer the audio channel, so the platform
      // calls are skipped there — the caption wiring below runs in
      // tests too, only the sound does not.
      if (!_silent) {
        try {
          await _audio.setReleaseMode(ReleaseMode.stop);
          await _audio.play(AssetSource(widget.assetPath));
          // play() starts at zero; a tap-seek or pause-resume keeps
          // its playhead instead. (At/past the end is a replay:
          // leave the player at zero.)
          final double total = _durationSeconds(widget.duration);
          if (_position > 0.05 && (total <= 0 || _position < total)) {
            await _audio.seek(
              Duration(milliseconds: (_position * 1000).round()),
            );
          }
        } on MissingPluginException {
          // No audioplayers behind this messenger (capture harness):
          // degrade to the simulated caption clock instead of
          // marking the recording failed.
          _simulated = true;
        }
      }
      if (mounted) setState(() => _playing = true);
      _beginCaptions();
    } catch (error) {
      debugPrint('AudioWaveformBubble(${widget.assetPath}): $error');
      if (mounted) {
        setState(() {
          _playing = false;
          _failed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Phase 3: while this recording plays, the caption pill (hosted
  /// by `NtbOverlayHost`, gated on the Subtitles setting) shows this
  /// file's timed cues in the active language from
  /// `assets/translations/*.json`, advancing with the audio clock.
  /// The audio itself stays the original English track. A file with
  /// no `subtitle.<base>` cues simply plays uncaptioned.
  void _beginCaptions() {
    final String base = widget.assetPath
        .split('/')
        .last
        .replaceAll(RegExp(r'\.[^.]+$', caseSensitive: false), '');
    final AppLocalizations? l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    final String key = 'subtitle.$base';
    final double total = _durationSeconds(widget.duration);
    final List<SubtitleCue> cues = l10n.timedCues(
      key,
      Duration(microseconds: (total * 1000000).round()),
    );
    if (cues.isEmpty) return;
    _clipKey = key;
    // A fresh play — or a replay after completion, when the
    // playhead sits at the end — starts at zero; resuming after a
    // pause or a tap-seek keeps the playhead where it was.
    if (total > 0 && _position >= total) _position = 0;
    _captions.start(key, cues, widget.accent);
    _captions.advanceTo(_position);
    if (_silent || _simulated) {
      _clock?.cancel();
      _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
        _position += 0.1;
        if (!mounted) return;
        setState(() {});
        if (total > 0 && _position >= total) {
          _endCaptions();
          setState(() => _playing = false);
          return;
        }
        _captions.advanceTo(_position);
      });
    }
  }

  /// Stop this clip's captions (pause / complete / skip-away). Only
  /// clears the pill if it is still showing this clip's cues.
  void _endCaptions() {
    _clock?.cancel();
    _clock = null;
    final String? key = _clipKey;
    if (key != null) {
      _captions.hideIf(key);
      _clipKey = null;
    }
  }

  /// The bubble's display duration ('0:10', '00:06') in seconds —
  /// the fallback-chunking span for clips without authored cues.
  static double _durationSeconds(String label) {
    final List<String> parts = label.split(':');
    if (parts.length == 2) {
      final double? m = double.tryParse(parts[0]);
      final double? sec = double.tryParse(parts[1]);
      if (m != null && sec != null) return m * 60 + sec;
    }
    return double.tryParse(label) ?? 0;
  }

  /// Waveform bar heights seeded by clip path: every voice
  /// message wears a distinct, stable pattern (the same file
  /// always renders the same shape) instead of one shared
  /// silhouette. Real peaks would need decoding the audio; a
  /// per-clip seed gives the same "unique fingerprint" read.
  late final List<double> _bars = _seedBars(widget.assetPath);

  static List<double> _seedBars(String seed) {
    int h = 2166136261;
    for (final int c in seed.codeUnits) {
      h ^= c;
      h = (h * 16777619) & 0xFFFFFFFF;
    }
    int x = h == 0 ? 0x9E3779B9 : h;
    int next() {
      x ^= (x << 13) & 0xFFFFFFFF;
      x ^= x >> 17;
      x ^= (x << 5) & 0xFFFFFFFF;
      x &= 0xFFFFFFFF;
      return x;
    }

    return List<double>.generate(
      20,
      (_) => 0.25 + (next() % 1000) / 1000 * 0.75,
    );
  }

  /// '0:04' for [seconds] — minutes unpadded, seconds zero-padded.
  static String _formatClock(double seconds) {
    final int s = seconds < 0 ? 0 : seconds.floor();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// Tap-to-seek on the waveform: move the playhead — and, while
  /// playing, the captions — to the tapped fraction of the clip.
  void _seekToFraction(double fraction) {
    final double total = _durationSeconds(widget.duration);
    if (total <= 0) return;
    _position = (fraction * total).clamp(0.0, total).toDouble();
    if (_playing) _captions.advanceTo(_position);
    final AudioPlayer? player = _player;
    if (player != null && !_silent && !_simulated) {
      unawaited(
        player
            .seek(Duration(milliseconds: (_position * 1000).round()))
            .onError((Object _, StackTrace _) {}),
      );
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            InkWell(
              onTap: _toggle,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.accent.withValues(alpha: 0.14),
                  border: Border.all(color: widget.accent.withValues(alpha: 0.5)),
                ),
                child: _loading
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: widget.accent,
                        ),
                      )
                    : Icon(
                        _failed
                            ? Icons.error_outline_rounded
                            : _playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                        size: 18,
                        color: widget.accent,
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double total = _durationSeconds(widget.duration);
                  final double played = total > 0
                      ? (_position / total).clamp(0.0, 1.0).toDouble()
                      : 0.0;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (TapDownDetails details) {
                      if (constraints.maxWidth > 0) {
                        _seekToFraction(
                          details.localPosition.dx / constraints.maxWidth,
                        );
                      }
                    },
                    child: SizedBox(
                      height: 30,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          for (int i = 0; i < _bars.length; i++)
                            Expanded(
                              child: Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 1),
                                height: 6 + _bars[i] * 22,
                                decoration: BoxDecoration(
                                  // The waveform is the progress bar:
                                  // played bars wear the accent, the
                                  // rest waits in dim grey.
                                  color: (i + 0.5) / _bars.length <= played
                                      ? widget.accent
                                      : const Color(0xFF3A3A3A),
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${_formatClock(_position)} / '
              '${_formatClock(_durationSeconds(widget.duration))}',
              style: AppTypography.scriptCaption.copyWith(fontSize: 14),
            ),
          ],
        ),
        if (_failed) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            'This recording would not play.',
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 13,
              color: AppColors.accentCrimson,
            ),
          ),
        ],
        if (widget.caption != null && widget.caption!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            widget.caption!,
            style: AppTypography.bodySmall.copyWith(fontSize: 12, height: 1.5),
          ),
        ],
      ],
    );
  }
}
