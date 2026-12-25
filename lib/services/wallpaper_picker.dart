import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Custom home-screen wallpaper (spec §1): picked from the device gallery and
/// copied into app storage, because a picker URI/cache path is the OS's to
/// delete — a wallpaper that vanishes when the cache clears is worse than
/// none. Same contract as [ProfilePhoto].
///
/// The pick goes through file_picker, NOT image_picker: image_picker's
/// Android pipeline recompresses picks (maxWidth/imageQuality) into a single
/// JPEG frame, which silently flattened animated GIFs to stills — and the old
/// target name hard-coded `.jpg` on top of that. file_picker hands over the
/// picked file untouched; the bytes are copied verbatim below (never
/// decode-and-re-encode), and the original extension rides along, so a `.gif`
/// reaches the renderer still a `.gif`.
abstract final class WallpaperPicker {
  static Future<String?> pickFromGallery() async {
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      if (result == null || result.files.isEmpty) return null;
      final PlatformFile picked = result.files.first;
      final String? sourcePath = picked.path;
      if (sourcePath == null || sourcePath.isEmpty) return null;

      final String extension = _extensionFor(picked);
      final Directory dir = await getApplicationSupportDirectory();
      final Directory wallpapers = Directory('${dir.path}/wallpapers');
      if (!wallpapers.existsSync()) wallpapers.createSync(recursive: true);
      final String target =
          '${wallpapers.path}/home_${DateTime.now().millisecondsSinceEpoch}'
          '.$extension';
      // Verbatim byte copy: no decode, no re-encode, no format conversion.
      final Uint8List bytes = await File(sourcePath).readAsBytes();
      await File(target).writeAsBytes(bytes, flush: true);
      return target;
    } catch (error) {
      debugPrint('WallpaperPicker.pickFromGallery: $error');
      return null;
    }
  }

  /// The picked file's own extension — file_picker reports it from the
  /// display name even when its cache path drops it — sanitized to a short
  /// lowercase token. `jpg` is only the fallback for a pick that genuinely
  /// carries no extension.
  static String _extensionFor(PlatformFile picked) {
    String raw = (picked.extension ?? '').toLowerCase();
    if (raw.isEmpty) {
      final String name = picked.name.toLowerCase();
      final int dot = name.lastIndexOf('.');
      raw = dot >= 0 && dot < name.length - 1 ? name.substring(dot + 1) : '';
    }
    final String clean = raw.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (clean.isEmpty || clean.length > 5) return 'jpg';
    return clean;
  }

  static bool exists(String? path) {
    if (path == null || path.isEmpty) return false;
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }
}
