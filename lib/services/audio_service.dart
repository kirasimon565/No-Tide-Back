import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/asset_catalog.dart';

/// Music bed + one-shot SFX. Asset paths come from [AssetCatalog] so script
/// references (`hack_success.mp3`) resolve to their bundled location.
class AudioService {
  AudioService();

  final AudioPlayer _music = AudioPlayer(playerId: 'ntb.music')
    ..setReleaseMode(ReleaseMode.loop);

  final List<AudioPlayer> _sfxPool = <AudioPlayer>[
    AudioPlayer(playerId: 'ntb.sfx.0'),
    AudioPlayer(playerId: 'ntb.sfx.1'),
    AudioPlayer(playerId: 'ntb.sfx.2'),
  ];
  int _sfxCursor = 0;

  String? _currentMusicFile;
  bool _muted = false;

  bool get isMuted => _muted;
  String? get currentMusicFile => _currentMusicFile;

  static const double _musicVolume = 0.42;

  /// True when there is no platform audio channel — i.e. under `flutter test`.
  ///
  /// `audioplayers` talks to the platform over a method channel that the test
  /// binding never answers, so every call throws MissingPluginException. The
  /// handlers here catch their own errors, but an unawaited one still surfaces
  /// on a later frame and fails an unrelated widget test. The test runner sets
  /// FLUTTER_TEST; a real device never does.
  static bool get _silent =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> init() async {
    if (_silent) return;
    await _music.setVolume(_musicVolume);
  }

  void setMuted(bool value) {
    _muted = value;
    if (_silent) return;
    if (value) {
      _music.pause();
    } else if (_currentMusicFile != null) {
      _music.resume();
    }
  }

  Future<void> playMusic(String file, {bool loop = true, double volume = 0.5}) async {
    if (_silent || _muted || file.isEmpty) return;
    final String asset = AssetCatalog.audio(file);
    if (_currentMusicFile == file && _music.state == PlayerState.playing) return;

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
    if (_silent || _muted || assetPath.isEmpty) return;
    if (_currentMusicFile == assetPath && _music.state == PlayerState.playing) {
      return;
    }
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
    try {
      if (fadeOut > 0) {
        // Simple fade via volume steps — audioplayers' native fade support
        // differs per platform.
        const int steps = 6;
        for (int i = steps; i >= 0; i--) {
          await _music.setVolume(_musicVolume * (i / steps));
          await Future<void>.delayed(
            Duration(milliseconds: (fadeOut * 1000 / steps).round()),
          );
        }
      }
      await _music.stop();
    } catch (error) {
      debugPrint('AudioService.stopMusic: $error');
    }
  }

  Future<void> playSfx(String file) async {
    if (_silent || _muted || file.isEmpty) return;
    final String asset = AssetCatalog.audio(file);
    final AudioPlayer player = _sfxPool[_sfxCursor % _sfxPool.length];
    _sfxCursor++;
    try {
      await player.stop();
      await player.setReleaseMode(ReleaseMode.release);
      await player.play(AssetSource(asset), volume: 1.0);
    } catch (error) {
      debugPrint('AudioService.playSfx($file): $error');
    }
  }

  Future<void> dispose() async {
    if (_silent) return;
    await _music.dispose();
    for (final AudioPlayer player in _sfxPool) {
      await player.dispose();
    }
  }
}
