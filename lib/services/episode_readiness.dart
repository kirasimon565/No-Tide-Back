import 'dart:typed_data' show ByteData;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;

import '../core/constants/app_config.dart';
import '../core/constants/asset_catalog.dart';

/// Whether an installed episode is actually *whole*, and how much of it is here.
///
/// Moonvale and Duskwood put a download in front of every episode. They are not
/// being coy: an episode is hundreds of megabytes of voice, video and images, and
/// it arrives with a Play update or not at all. What the screen buys them is a place
/// to ask the device, once, whether everything the episode needs is on it — before
/// the script starts and half the media turns out to be missing in the middle of a
/// scene.
///
/// This app is smaller than theirs (the whole of Episode 1 is 41 MB, because the art
/// is stylised and the audio is a soundtrack rather than a full voice cast), so the
/// honest question is not "how many megabytes are left". It is **"is every file this
/// episode names actually in the bundle"** — the same question
/// `test/asset_integrity_test.dart` asks in CI, asked on the device instead of
/// assumed from a green build.
///
/// The progress bar is therefore a count of files, not bytes. It moves, it finishes,
/// and it tells the truth: an episode is assembled when the last file it needs is
/// present.
///
/// **Present means present in the bundle, not present on disk.** This first asked
/// `dart:io` whether the path existed, which is true on a developer's machine and never
/// true on a phone: a release asset lives inside the APK, where there is no path to
/// stat. The check would have passed every test in CI and failed every player, telling
/// them their installation was missing every file of the chapter — and on a screen whose
/// only button is "check again". It asks `rootBundle` now, which is the same bundle the
/// rest of the game reads its images and audio from.
class EpisodeReadiness {
  const EpisodeReadiness({
    required this.episodeNumber,
    required this.files,
    required this.missing,
    required this.bytes,
    this.unreadable = const <String>[],
    this.probeBroken = false,
  });

  final int episodeNumber;

  /// Every asset the episode's scripts name, in a stable order.
  final List<String> files;

  /// The subset of [files] that is not in the bundle.
  final List<String> missing;

  /// Scripts the episode declares that would not load at all.
  ///
  /// Separate from [missing] because a script is not an asset to check for — it is
  /// the thing being checked *with*. A chapter whose script will not load cannot be
  /// opened no matter how many of its files are present, and treating that as
  /// "nothing missing, all good" was a real hole in the first version of this.
  final List<String> unreadable;

  /// True when the *bundle itself* could not be read, as distinct from a file being
  /// absent from it.
  ///
  /// The two look identical from the screen and must not be treated as identical. A
  /// missing file is the player's installation and "check again" is honest advice. A
  /// bundle that will not answer is this app's problem, and no amount of checking
  /// will fix it — so the screen has to be able to let the player through rather than
  /// strand them, which is what a gate with one honest button otherwise does.
  final bool probeBroken;

  /// Total size of the files that *are* here, which only ever appears in the
  /// small print. It is not the download, it is the episode.
  final int bytes;

  int get total => files.length;
  int get present => total - missing.length;
  /// Whole means *verified* whole. A bundle that would not answer has proved nothing,
  /// so it cannot be reported as assembled — that was the bug the screen's failure path
  /// hangs off: `probeBroken` with every file "present" read as a finished chapter.
  bool get isWhole =>
      total > 0 && missing.isEmpty && unreadable.isEmpty && !probeBroken;
  bool get isEmpty => total == 0;

  double get fraction => total == 0 ? 0 : present / total;

  int get percent => (fraction * 100).round();

  /// Whole megabytes, for the "41 MB" line.
  int get megabytes => (bytes / (1024 * 1024)).round();

  /// The line the screen shows above the bar.
  String get label {
    if (unreadable.isNotEmpty) {
      return '${unreadable.length} script(s) will not load';
    }
    if (probeBroken) return 'could not read this installation';
    if (isEmpty) return 'nothing to assemble';
    if (isWhole) return '$present of $total files · ${megabytes} MB';
    return '$present of $total files · ${missing.length} missing';
  }

  /// Reads every file the episode's scripts reference.
  ///
  /// [load] exists so a test can hand in script text instead of touching the
  /// bundle; the default reads the real one.
  /// [load] and [readAsset] exist so a test can hand in script text and file bytes
  /// instead of touching the bundle; the defaults read the real one.
  ///
  /// [readAsset] returning **null** means "the bundle would not answer", which is a
  /// different report from throwing: a throw is what `rootBundle` does for a path that
  /// is genuinely not there, and that is a missing file.
  static Future<EpisodeReadiness> inspect(
    int episodeNumber, {
    Future<String> Function(String path)? load,
    Future<List<int>?> Function(String path)? readAsset,
  }) async {
    final List<String> scripts =
        AppConfig.episodeScripts[episodeNumber] ?? const <String>[];
    final Future<String> Function(String) read =
        load ?? (String path) => rootBundle.loadString(path);

    final Set<String> referenced = <String>{};
    final List<String> unreadable = <String>[];
    for (final String script in scripts) {
      try {
        referenced.addAll(referencesIn(<String>[await read(script)]));
      } catch (error) {
        // A script that will not load means the episode cannot open, whatever its
        // assets say. Recorded on its own rather than smuggled into the file list:
        // a script is not a file to check for, it is the thing being checked with.
        debugPrint('EpisodeReadiness: $script would not load: $error');
        unreadable.add(script);
      }
    }

    final List<String> files = referenced.toList()..sort();
    final List<String> missing = <String>[];
    final Future<List<int>?> Function(String) probe =
        readAsset ?? (String path) => rootBundle.load(path).then(
              (ByteData data) =>
                  data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
    int bytes = 0;
    int unreadableAssets = 0;
    for (final String file in files) {
      final List<int>? contents;
      try {
        contents = await probe(file);
      } catch (error) {
        // The bundle answered, and the answer was that this path is not in it.
        debugPrint('EpisodeReadiness: $file is not in the bundle: $error');
        missing.add(file);
        continue;
      }
      if (contents == null) {
        // Not a verdict about the file — the *bundle* could not be read at all, which
        // is this app's problem and not the player's installation. Counting it as
        // missing would put a hundred-file "reinstall the app" list in front of
        // someone whose app is fine.
        unreadableAssets++;
        continue;
      }
      bytes += contents.length;
    }
    return EpisodeReadiness(
      episodeNumber: episodeNumber,
      files: List<String>.unmodifiable(files),
      missing: List<String>.unmodifiable(missing),
      bytes: bytes,
      unreadable: List<String>.unmodifiable(unreadable),
      probeBroken: unreadableAssets > 0,
    );
  }

  /// The bundled asset paths named by one `.ntb` source.
  ///
  /// Deliberately conservative: only quoted values that look like a media name are
  /// kept (`avatar_*`, `doc_*`, `casefile_*`, `img_*`, `bgm_*`, a media extension,
  /// or an already-qualified `assets/…` path). Everything else in a script is prose,
  /// and counting prose as a file would make the bar meaningless.
  static Set<String> referencesIn(Iterable<String> sources) {
    final Set<String> found = <String>{};
    final RegExp quoted = RegExp(r'=\s*"([^"]+)"');
    final RegExp mediaName =
        RegExp(r'\.(mp3|wav|ogg|opus|m4a|mp4|webm|mov|mkv|png|jpg|jpeg|gif|webp)$');
    for (final String source in sources) {
      for (final RegExpMatch match in quoted.allMatches(source)) {
        final String value = match.group(1)!.trim();
        // Interpolated and empty values are not files this build can check.
        if (value.isEmpty || value.contains('{') || value.contains('}')) {
          continue;
        }
        final String lower = value.toLowerCase();
        // The prefixes `AssetCatalog.resolve` routes on, plus anything with a media
        // extension. A name it would fall through to `assets/images/…` is prose or a
        // typo, and counting it would make the bar meaningless.
        final bool looksLikeMedia = value.startsWith('assets/') ||
            lower.startsWith('avatar_') ||
            lower.startsWith('doc_') ||
            lower.startsWith('casefile_') ||
            lower.startsWith('img_') ||
            lower.startsWith('bgm_') ||
            lower.startsWith('aud_') ||
            lower.startsWith('overlay_') ||
            lower.startsWith('bg_gi') ||
            lower.startsWith('bg_chat') ||
            lower.startsWith('bg_hacking') ||
            mediaName.hasMatch(lower);
        if (looksLikeMedia) found.add(AssetCatalog.resolve(value));
      }
    }
    return found;
  }
}
