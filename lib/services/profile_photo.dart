import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Picking and storing the player's own profile photo.
///
/// The image is *copied* into app storage rather than referenced where it was
/// picked from: Android's picker hands back a content:// URI or a cache file
/// that the OS is free to delete, and a profile that loses its photo every time
/// the cache is cleared is worse than no photo at all.
abstract final class ProfilePhoto {
  static const String _prefix = 'player_avatar';
  static const int _maxSide = 720;

  /// Opens the device picker. Returns the stored path, or null when the player
  /// backed out (which is not an error and must not be reported as one).
  static Future<String?> pick({required ImageSource source}) async {
    final ImagePicker picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: source,
      maxWidth: _maxSide.toDouble(),
      maxHeight: _maxSide.toDouble(),
      imageQuality: 82,
    );
    if (file == null) return null;
    return _store(File(file.path));
  }

  static Future<String> _store(File source) async {
    final Directory dir = await getApplicationSupportDirectory();
    final Directory avatars = Directory('${dir.path}/avatars');
    if (!avatars.existsSync()) avatars.createSync(recursive: true);

    // A new name every time: overwriting the old file leaves Flutter's image
    // cache showing the previous photo, which looks like the pick did nothing.
    final String target =
        '${avatars.path}/${_prefix}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await source.copy(target);
    return target;
  }

  /// Deletes a previous photo once a new one is in place. Best effort: a failed
  /// delete must never lose the profile.
  static Future<void> discard(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final File file = File(path);
      if (file.existsSync()) await file.delete();
    } catch (error) {
      debugPrint('ProfilePhoto.discard: $error');
    }
  }

  /// True when the path still points at a readable file. Guards the UI against
  /// a photo that was removed from outside the app.
  static bool exists(String? path) {
    if (path == null || path.isEmpty) return false;
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }
}
