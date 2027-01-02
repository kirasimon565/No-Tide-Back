import 'dart:async';
import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/asset_catalog.dart';

/// Music bed + one-shot SFX. Asset paths come from [AssetCatalog] so script
/// references (`hack_success.mp3`) resolve to their bundled location.
class AudioService {
  AudioService();

  // Players are `late`: constructing an AudioPlayer reaches a method
  // channel (its `init` call), so building them eagerly made merely
  // *reading* audioServiceProvider explode under `flutter test` on a real
  // async zone (the store-screenshot renderer). Every entry point below
  // checks `_silent` before touching a player, so first construction only
  // ever happens on a real device path.
  late final AudioPlayer _music = AudioPlayer(playerId: 'ntb.music')
    ..setReleaseMode(ReleaseMode.loop);

  late final List<AudioPlayer> _sfxPool = <AudioPlayer>[
    AudioPlayer(playerId: 'ntb.sfx.0'),
    AudioPlayer(playerId: 'ntb.sfx.1'),
    AudioPlayer(playerId: 'ntb.sfx.2'),
  ];
  int _sfxCursor = 0;

  String? _currentMusicFile;

  /// Sound effects, including the typing bed. This is the switch players asked
  /// for after a few hours of blips: the cue is a *presence* indicator, and a
  /// constant presence stops being information.
  bool _sfxMuted = false;

  /// The music bed, separately. Some players want the score and not the
  /// keyboard; some the reverse. One switch for both meant turning off music
  /// also killed scene cues, so they are two.
  bool _musicMuted = false;

  /// Bumped by every play and every stop. A fade-out awaits six volume steps
  /// across the navigation that started it; without this, a scene bed that
  /// begins during the fade gets its volume stepped to zero and then *stopped*
  /// by the outgoing screen's late `stop()`.
  int _musicGeneration = 0;

  /// The `volume` multiplier the current bed was started with, so a fade steps
  /// down from where it actually is rather than from full volume.
  double _bedVolume = 1;

  bool get isMuted => _sfxMuted && _musicMuted;
  bool get sfxMuted => _sfxMuted;
  bool get musicMuted => _musicMuted;

  /// True when the platform has suspended the app.
  ///
  /// Android does not stop an `audioplayers` player when the process goes to
  /// the background — the typing bed is a loop, so it kept murmuring under
  /// whatever the player switched to. Nothing may start while this is set, and
  /// whatever was playing is stopped.
  bool _backgrounded = false;

  bool get isBackgrounded => _backgrounded;
  String? get currentMusicFile => _currentMusicFile;

  static const double _musicVolume = 0.42;

  /// Every path in [AssetCatalog] is already bundle-absolute
  /// (`assets/audio/bgm/...`).
  ///
  /// `audioplayers` resolves an asset against `AudioCache.prefix`, which
  /// defaults to `'assets/'`, so a fully-qualified path was being requested as
  /// `assets/assets/audio/...`. That never resolves, and because the play calls
  /// below swallow their errors — deliberately, so a missing bed cannot break a
  /// screen — every cue in the game was silent, including the title theme.
  /// Clearing the prefix makes the catalog path the real one. It is done before
  /// every play rather than once in [init], because [init] is async and the
  /// title screen plays immediately.
  void _prepareCache(AudioPlayer player) {
    if (player.audioCache.prefix.isEmpty) return;
    player.audioCache.prefix = '';
  }

  /// True when there is no platform audio channel — i.e. under `flutter test`.
  ///
  /// `audioplayers` talks to the platform over a method channel that the test
  /// binding never answers, so every call throws MissingPluginException. The
  /// handlers here catch their own errors, but an unawaited one still surfaces
  /// on a later frame and fails an unrelated widget test. The test runner sets
  /// FLUTTER_TEST; a real device never does.
  static bool get _silent =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// False under `flutter test`, where even *constructing* an [AudioPlayer]
  /// reaches a method channel the test binding never answers.
  ///
  /// Callers that only want to change a mute flag must ask this first: the
  /// flags themselves are harmless, but reading the provider would build the
  /// service and its players.
  static bool get canUsePlatform => !_silent;

  Future<void> init() async {
    if (_silent) return;
    for (final AudioPlayer player in _everyPlayer) {
      _prepareCache(player);
    }
    await _music.setVolume(_musicVolume);
  }

  /// Every player this service owns.
  ///
  /// The typing blip used to be missing from this set, so its player kept
  /// `audioplayers`' default `assets/` prefix and asked for
  /// `assets/assets/audio/sfx/...` — a file that does not exist. The failure was
  /// swallowed like every other cue, so the blip was simply never audible. One
  /// list means a new player cannot repeat that.
  List<AudioPlayer> get _everyPlayer => <AudioPlayer>[
        _music,
        _typingPlayer,
        _loopPlayer,
        _loopPlayer2,
        ..._sfxPool,
      ];



  /// Mutes both channels. Kept because the chat composer's speaker button is a
  /// one-tap silence, and one tap should be enough.
  void setMuted(bool value) {
    setSfxMuted(value);
    setMusicMuted(value);
  }

  void setSfxMuted(bool value) {
    if (_sfxMuted == value) return;
    _sfxMuted = value;
    if (_silent) return;
    // The typing bed is the thing that outlives a screen; muting effects must
    // silence it or the switch is a lie.
    if (value) stopTyping();
  }

  void setMusicMuted(bool value) {
    if (_musicMuted == value) return;
    _musicMuted = value;
    if (_silent) return;
    if (value) {
      unawaited(_music.pause().catchError((Object _) {}));
    } else if (!_backgrounded && _currentMusicFile != null) {
      unawaited(_music.resume().catchError((Object _) {}));
    }
  }

  /// Called when the app leaves / returns to the foreground.
  ///
  /// `paused` stops everything; `resumed` only restarts the bed, because a
  /// sound effect is a moment and replaying it on return would be a second,
  /// wrong one.
  Future<void> handleLifecycle(bool background) async {
    if (_backgrounded == background) return;
    _backgrounded = background;
    if (_silent) return;
    if (background) {
      stopTyping();
      unawaited(stopLoop());
      unawaited(stopLoop2());
      if (_sfxMuted) return;
      try {
        await _music.pause();
      } catch (error) {
        debugPrint('AudioService.handleLifecycle(pause): $error');
      }
    } else if (!_musicMuted && _currentMusicFile != null) {
      try {
        await _music.resume();
      } catch (error) {
        debugPrint('AudioService.handleLifecycle(resume): $error');
      }
    }
  }

  Future<void> playMusic(String file, {bool loop = true, double volume = 0.5}) async {
    if (_silent || _musicMuted || _backgrounded || file.isEmpty) return;
    _prepareCache(_music);
    final String asset = AssetCatalog.audio(file);
    if (_currentMusicFile == file && _music.state == PlayerState.playing) return;

    _musicGeneration++;
    _bedVolume = volume;
    _currentMusicFile = file;
    try {
      await _music.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.release);
      await _music.setVolume((volume * _musicVolume).clamp(0.0, 1.0));
      await _music.play(AssetSource(asset));
    } catch (error) {
      debugPrint('AudioService.playMusic($file): $error');
    }
  }

  /// Plays a bed whose asset path is already fully qualified.
  ///
  /// Used by the title screen, whose theme is not a script reference — running
  /// it through [AssetCatalog.resolve] would send an unrecognised `.mp3` to the
  /// sound-effects folder.
  Future<void> playMusicAsset(
    String assetPath, {
    bool loop = true,
    double volume = 0.5,
  }) async {
    if (_silent || _musicMuted || _backgrounded || assetPath.isEmpty) return;
    _prepareCache(_music);
    if (_currentMusicFile == assetPath && _music.state == PlayerState.playing) {
      return;
    }
    _musicGeneration++;
    _bedVolume = volume;
    _currentMusicFile = assetPath;
    try {
      await _music.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.release);
      await _music.setVolume((volume * _musicVolume).clamp(0.0, 1.0));
      await _music.play(AssetSource(assetPath));
    } catch (error) {
      // A missing file must not break the first screen; the title screen simply
      // stays silent until the asset is dropped in.
      debugPrint('AudioService.playMusicAsset($assetPath): $error');
    }
  }

  Future<void> stopMusic({double fadeOut = 1}) async {
    _currentMusicFile = null;
    if (_silent) return;
    final int generation = ++_musicGeneration;
    try {
      if (fadeOut > 0) {
        // Simple fade via volume steps — audioplayers' native fade support
        // differs per platform. Step down from the bed's own level, and abandon
        // the fade the moment anything else takes the player over.
        const int steps = 6;
        final double from = (_bedVolume * _musicVolume).clamp(0.0, 1.0);
        for (int i = steps; i >= 0; i--) {
          if (generation != _musicGeneration) return;
          await _music.setVolume(from * (i / steps));
          if (i == 0) break;
          await Future<void>.delayed(
            Duration(milliseconds: (fadeOut * 1000 / steps).round()),
          );
        }
      }
      if (generation != _musicGeneration) return;
      await _music.stop();
      _bedVolume = 1;
    } catch (error) {
      debugPrint('AudioService.stopMusic: $error');
    }
  }

  Future<void> playSfx(String file, {double volume = 1.0}) async {
    if (_silent || _sfxMuted || _backgrounded || file.isEmpty) return;
    final String asset = AssetCatalog.audio(file);
    final AudioPlayer player = _sfxPool[_sfxCursor % _sfxPool.length];
    _sfxCursor++;
    _prepareCache(player);
    try {
      await player.stop();
      await player.setReleaseMode(ReleaseMode.release);
      await player.play(AssetSource(asset), volume: volume.clamp(0.0, 1.0).toDouble());
    } catch (error) {
      debugPrint('AudioService.playSfx($file): $error');
    }
  }

  /// Second loop bed (the tuner runs static *and* tone at once).
  late final AudioPlayer _loopPlayer2 = AudioPlayer(playerId: 'ntb.sfx.loopbed2');
  String? _loop2File;

  Future<void> playLoop2(String file, {double volume = 0.5}) async {
    if (_silent || _sfxMuted || _backgrounded || file.isEmpty) return;
    try {
      _prepareCache(_loopPlayer2);
      if (_loop2File == file) {
        await _loopPlayer2.setVolume(volume.clamp(0.0, 1.0).toDouble());
        return;
      }
      _loop2File = file;
      await _loopPlayer2.stop();
      await _loopPlayer2.setReleaseMode(ReleaseMode.loop);
      await _loopPlayer2.play(
        AssetSource(AssetCatalog.audio(file)),
        volume: volume.clamp(0.0, 1.0).toDouble(),
      );
    } catch (error) {
      debugPrint('AudioService.playLoop2($file): $error');
    }
  }

  Future<void> setLoop2Volume(double volume) async {
    if (_silent || _loop2File == null) return;
    try {
      await _loopPlayer2.setVolume(volume.clamp(0.0, 1.0).toDouble());
    } catch (error) {
      debugPrint('AudioService.setLoop2Volume: $error');
    }
  }

  Future<void> stopLoop2() async {
    if (_silent || _loop2File == null) return;
    _loop2File = null;
    try {
      await _loopPlayer2.stop();
    } catch (error) {
      debugPrint('AudioService.stopLoop2: $error');
    }
  }

  /// A looping bed on its own player (tinnitus, tuner static/tone).
  ///
  /// Dedicated players per bed so stopping one never touches the typing bed
  /// or the music. Volume is settable live — the signal tuner's whole
  /// feedback loop is "static down, tone up as the waves converge".
  late final AudioPlayer _loopPlayer = AudioPlayer(playerId: 'ntb.sfx.loopbed');
  String? _loopFile;

  Future<void> playLoop(String file, {double volume = 0.5}) async {
    if (_silent || _sfxMuted || _backgrounded || file.isEmpty) return;
    try {
      _prepareCache(_loopPlayer);
      if (_loopFile == file) {
        await _loopPlayer.setVolume(volume.clamp(0.0, 1.0).toDouble());
        return;
      }
      _loopFile = file;
      await _loopPlayer.stop();
      await _loopPlayer.setReleaseMode(ReleaseMode.loop);
      await _loopPlayer.play(
        AssetSource(AssetCatalog.audio(file)),
        volume: volume.clamp(0.0, 1.0).toDouble(),
      );
    } catch (error) {
      debugPrint('AudioService.playLoop($file): $error');
    }
  }

  Future<void> setLoopVolume(double volume) async {
    if (_silent || _loopFile == null) return;
    try {
      await _loopPlayer.setVolume(volume.clamp(0.0, 1.0).toDouble());
    } catch (error) {
      debugPrint('AudioService.setLoopVolume: $error');
    }
  }

  Future<void> stopLoop() async {
    if (_silent || _loopFile == null) return;
    _loopFile = null;
    try {
      await _loopPlayer.stop();
    } catch (error) {
      debugPrint('AudioService.stopLoop: $error');
    }
  }

  /// The hallucination ring (spec §7): generated 14kHz sine, very low.
  Future<void> playTinnitus() => playLoop('tinnitus_14k.wav', volume: 0.35);

  Future<void> stopTinnitus() {
    if (_loopFile == 'tinnitus_14k.wav') return stopLoop();
    return Future<void>.value();
  }

  /// Faint mechanical key click for the notes editor (spec §6B).
  Future<void> keyClick() => playSfx('key_click.wav', volume: 0.35);

  /// The sound of someone typing in the thread the player is reading.
  ///
  /// `typing_indictor.mp3` is a presence bed rather than a click — eight seconds
  /// of someone working — and the script emits a beat every one to three
  /// seconds, so restarting the cue on each beat would stutter it. It starts
  /// once, sits under the indicator at a volume that is felt more than heard, and
  /// stops shortly after the beats stop.
  ///
  /// Only the open thread calls this, so a group scene does not murmur while the
  /// player is reading a DM.
  void noteTyping({String threadId = ''}) {
    if (_silent || _sfxMuted || _backgrounded) return;
    _typingStopTimer?.cancel();
    _typingStopTimer = Timer(_typingHold, stopTyping);
    if (_typingPlaying) return;

    _typingPlaying = true;
    // debugPrint is compiled to a no-op in release, so this costs nothing
    // shipped and everything when the typing bed is the thing that broke.
    assert(() {
      debugPrint('AudioService.noteTyping: bed up in $threadId');
      return true;
    }());
    final AudioPlayer player = _typingPlayer;
    unawaited(() async {
      try {
        _prepareCache(player);
        await player.setReleaseMode(ReleaseMode.loop);
        await player.stop();
        await player.play(
          AssetSource(AssetCatalog.audio(typingCue)),
          volume: _typingBlipVolume,
        );
      } catch (error) {
        _typingPlaying = false;
        debugPrint('AudioService.noteTyping: $error');
      }
    }());
  }

  /// Ends the typing bed. Safe to call when it is not playing.
  void stopTyping() {
    _typingStopTimer?.cancel();
    _typingStopTimer = null;
    if (!_typingPlaying) return;
    _typingPlaying = false;
    if (_silent) return;
    unawaited(() async {
      try {
        await _typingPlayer.stop();
      } catch (error) {
        debugPrint('AudioService.stopTyping: $error');
      }
    }());
  }

  /// How long the bed survives after the last beat. Beats are one to three
  /// seconds apart, so this must be long enough not to gap and short enough that
  /// the sound stops when the character does.
  static const Duration _typingHold = Duration(milliseconds: 1600);

  /// Its own player: a typing beat must never cut a cue the script asked for.
  late final AudioPlayer _typingPlayer = AudioPlayer(playerId: 'ntb.sfx.typing');
  Timer? _typingStopTimer;
  bool _typingPlaying = false;
  static const double _typingBlipVolume = 0.22;

  /// The typing cue. It existed in `assets/audio/sfx/` all along and was never
  /// used: the blip borrowed `static_glitch.mp3`, which is a scene sound the
  /// script also plays deliberately, so the two meanings collided.
  static const String typingCue = 'typing_indictor.mp3';

  Future<void> dispose() async {
    _typingStopTimer?.cancel();
    _typingStopTimer = null;
    if (_silent) return;
    await _music.dispose();
    await _typingPlayer.dispose();
    await _loopPlayer.dispose();
    await _loopPlayer2.dispose();
    for (final AudioPlayer player in _sfxPool) {
      await player.dispose();
    }
  }
}
