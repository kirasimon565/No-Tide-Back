import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Custom home-screen wallpaper (spec §1): picked from the device gallery and
/// copied into app storage, because a picker URI/cache path is the OS's to
/// delete — a wallpaper that vanishes when the cache clears is worse than
/// none. Same contract as [ProfilePhoto].
abstract final class WallpaperPicker {
  static Future<String?> pickFromGallery() async {
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1440,
        maxHeight: 2560,
        imageQuality: 85,
      );
      if (file == null) return null;
      final Directory dir = await getApplicationSupportDirectory();
      final Directory wallpapers = Directory('${dir.path}/wallpapers');
      if (!wallpapers.existsSync()) wallpapers.createSync(recursive: true);
      final String target =
          '${wallpapers.path}/home_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(file.path).copy(target);
      return target;
    } catch (error) {
      debugPrint('WallpaperPicker.pickFromGallery: $error');
      return null;
    }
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
