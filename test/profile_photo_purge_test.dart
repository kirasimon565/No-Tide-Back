import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/profile_photo.dart';

/// The avatar is a file in the support directory, and account deletion used to
/// wipe only SharedPreferences and Isar — so the player's photo outlived the
/// account it belonged to. These cover the third wipe.
void main() {
  late Directory root;
  late Directory avatars;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ntb_support_');
    avatars = Directory('${root.path}/avatars')..createSync(recursive: true);
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('every stored avatar is removed, including earlier picks', () async {
    File('${avatars.path}/player_avatar_1.jpg').writeAsBytesSync(<int>[1]);
    File('${avatars.path}/player_avatar_2.jpg').writeAsBytesSync(<int>[2]);

    await ProfilePhoto.purgeDirectory(avatars);

    expect(avatars.existsSync(), isFalse,
        reason: 'the avatar directory outlived the purge');
  });

  test('a purge with no avatar directory does not throw', () async {
    // Account deletion runs on devices that never picked a photo, and the
    // directory is only created by the first pick.
    final Directory missing = Directory('${root.path}/never_created');
    expect(missing.existsSync(), isFalse);
    await expectLater(ProfilePhoto.purgeDirectory(missing), completes);
  });

  test('the purge does not reach outside the avatar directory', () async {
    final File keeper = File('${root.path}/keep_me.txt')
      ..writeAsStringSync('not an avatar');

    await ProfilePhoto.purgeDirectory(avatars);

    expect(keeper.existsSync(), isTrue,
        reason: 'the purge widened beyond the avatar directory');
  });
}
