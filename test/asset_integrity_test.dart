import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/asset_catalog.dart';
import 'package:no_tide_back/core/constants/multimedia_bonus_archive.dart';

/// Every asset the game names must actually be in the bundle.
///
/// Two real failures would have been caught here:
///
///  * the title theme was dropped in as
///    `the_weight_of _the_tide.mp3` (a stray space), so the pinned path never
///    matched and the splash was silent with nothing but a debug line;
///  * `AssetSource` was handed a path that already starts with `assets/`, which
///    `audioplayers` prefixes again into `assets/assets/...`.
///
/// The scripts and package-owned archive are the source of truth for what the
/// game references, so this walks both the way the interpreter and vault do.
void main() {
  /// Bare file names referenced by `@sound` / `@music`, plus every image the
  /// scripts ask for.
  final Set<String> referenced = <String>{};

  setUpAll(() {
    final List<File> scripts = Directory('assets/scripts')
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.ntb'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));
    expect(scripts, isNotEmpty, reason: 'no .ntb scripts found');

    final RegExp attribute = RegExp(r'(?:file|image|photo)="([^"]+)"');
    for (final File script in scripts) {
      for (final RegExpMatch match
          in attribute.allMatches(script.readAsStringSync())) {
        final String value = match.group(1)!;
        if (value.isEmpty || value.contains('{')) continue; // interpolated
        referenced.add(value);
      }
    }
    // These package-owned archive exhibits deliberately live outside the story
    // scripts; they are part of the same bundle and still need the same checks.
    for (final item in MultimediaBonusArchive.episodeOneFiles()) {
      if (item.imageAsset != null) referenced.add(item.imageAsset!);
    }
  });

  test('every script or archive media file is in the bundle', () {
    final List<String> missing = <String>[];
    for (final String name in referenced) {
      final String resolved = AssetCatalog.resolve(name);
      if (!File(resolved).existsSync()) missing.add('$name -> $resolved');
    }
    expect(
      missing,
      isEmpty,
      reason: 'scripts reference assets that are not bundled:\n'
          '${missing.join('\n')}',
    );
  });

  test('asset paths are bundle-absolute, so the audio cache prefix is cleared',
      () {
    // `audioplayers` prepends its own `assets/` to an AssetSource path; a
    // catalog path that did not already start with `assets/` would mean the
    // service is relying on that prefix instead of clearing it.
    for (final String name in referenced) {
      expect(AssetCatalog.resolve(name), startsWith('assets/'),
          reason: '$name must resolve to a bundle-absolute path');
    }
  });

  test('every case-file image is reachable from a script or package archive', () {
    // Story images are named in `.ntb`; the legacy registry and escrow images
    // are intentionally listed in the Multimedia Package archive instead.
    // Either way, every bundled case-file image must have a player-facing path.
    final Directory art = Directory(AssetCatalog.casefileDir);
    if (!art.existsSync()) return; // the folder is optional
    final StringBuffer scripts = StringBuffer();
    for (final File file in Directory('assets/scripts')
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.ntb'))) {
      scripts.write(file.readAsStringSync());
    }
    final Set<String> archiveFiles = <String>{
      for (final item in MultimediaBonusArchive.episodeOneFiles())
        if (item.imageAsset != null) item.imageAsset!,
    };
    final List<String> orphaned = <String>[];
    for (final File image in art.listSync().whereType<File>()) {
      final String name = image.path.split('/').last;
      if (name.startsWith('.') || name.endsWith('.md')) continue;
      if (!scripts.toString().contains(name) && !archiveFiles.contains(name)) {
        orphaned.add(name);
      }
    }
    expect(
      orphaned,
      isEmpty,
      reason: 'case-file art with no script or package-archive path:\n'
          '${orphaned.join('\n')}',
    );
  });

  test('every referenced image is a real JPEG or PNG', () {
    // Three exhibits were uploaded as `.jpg` files that were really WebP — they
    // rendered in the browser and nowhere else, and `Image.asset` failed on
    // them with no useful message. The bytes are the only trustworthy answer.
    final List<String> wrong = <String>[];
    for (final String name in referenced) {
      final String resolved = AssetCatalog.resolve(name);
      final String lower = resolved.toLowerCase();
      final bool image = lower.endsWith('.jpg') || lower.endsWith('.jpeg') ||
          lower.endsWith('.png');
      if (!image || !File(resolved).existsSync()) continue;
      final List<int> head = File(resolved).readAsBytesSync().take(12).toList();
      final bool jpeg = head.length > 2 && head[0] == 0xFF && head[1] == 0xD8;
      final bool png = head.length > 8 &&
          head[0] == 0x89 &&
          head[1] == 0x50 &&
          head[2] == 0x4E &&
          head[3] == 0x47;
      final bool webp = head.length > 11 &&
          String.fromCharCodes(head.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(head.sublist(8, 12)) == 'WEBP';
      if (lower.endsWith('.png') ? !png : !jpeg) {
        wrong.add('$resolved is ${webp ? 'WebP' : 'not a JPEG'}');
      }
    }
    expect(wrong, isEmpty, reason: 'mis-typed image files:\n${wrong.join('\n')}');
  });

  test('every referenced asset sits in a directory the bundle declares', () {
    // `assets/casefile/` was on disk and not in `pubspec.yaml`, so the file was
    // never in the APK: the vault could name it and no build could show it.
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    final Set<String> declared = <String>{
      for (final RegExpMatch match
          in RegExp(r'^\s*-\s*(assets/[^\s]+)', multiLine: true)
              .allMatches(pubspec))
        match.group(1)!,
    };
    final List<String> unbundled = <String>[];
    for (final String name in referenced) {
      final String resolved = AssetCatalog.resolve(name);
      final String dir = resolved.substring(0, resolved.lastIndexOf('/') + 1);
      if (!declared.contains(dir)) unbundled.add('$name -> $dir');
    }
    expect(
      unbundled,
      isEmpty,
      reason: 'referenced assets outside the declared asset dirs:\n'
          '${unbundled.join('\n')}',
    );
  });

  test('the title theme exists at its pinned path', () {
    // Pinned rather than resolved: [AssetCatalog.resolve] sends an
    // unrecognised .mp3 to the sound-effect folder, which would make the splash
    // silently silent if the file were ever misplaced.
    expect(AssetCatalog.titleTheme, startsWith(AssetCatalog.bgmDir));
    expect(File(AssetCatalog.titleTheme).existsSync(), isTrue,
        reason: 'the splash theme is missing from ${AssetCatalog.bgmDir}');
  });

  test('the boot heartbeat exists and is a real audio file', () {
    // The studio intro plays this by bare name from Dart rather than from a
    // script, so the script walk above never sees it. If it goes missing the
    // reveal is silent with nothing but a swallowed error - which is how the
    // splash theme was silent for a release.
    final File beat = File('assets/audio/sfx/heartbeat_slow.mp3');
    expect(beat.existsSync(), isTrue,
        reason: 'the studio intro heartbeat is missing');
    final List<int> head = beat.readAsBytesSync().take(3).toList();
    expect(
      head[0] == 0xFF && (head[1] & 0xE0) == 0xE0,
      isTrue,
      reason: 'heartbeat_slow.mp3 is not an MP3 frame (first bytes: $head)',
    );
    expect(beat.lengthSync(), greaterThan(5000),
        reason: 'the heartbeat is too small to be a two-beat cue');
  });

  test('branding art the splash names is present', () {
    for (final String path in <String>[
      AssetCatalog.titleBackground,
      AssetCatalog.studioLogo,
      AssetCatalog.titleLogo,
    ]) {
      expect(File(path).existsSync(), isTrue, reason: 'missing $path');
    }
  });
}
