import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/asset_catalog.dart';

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
/// The scripts are the source of truth for what the game references, so this
/// walks them the same way the interpreter does.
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
  });

  test('every audio and image a script names is in the bundle', () {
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

  test('the title theme exists at its pinned path', () {
    // Pinned rather than resolved: [AssetCatalog.resolve] sends an
    // unrecognised .mp3 to the sound-effect folder, which would make the splash
    // silently silent if the file were ever misplaced.
    expect(AssetCatalog.titleTheme, startsWith(AssetCatalog.bgmDir));
    expect(File(AssetCatalog.titleTheme).existsSync(), isTrue,
        reason: 'the splash theme is missing from ${AssetCatalog.bgmDir}');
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
