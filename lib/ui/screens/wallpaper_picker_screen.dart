import 'dart:async';
import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/app_localizations.dart';
import '../../models/phone_os.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/wallpaper_picker.dart';
import '../widgets/phone_wallpaper.dart';
import '../widgets/store_modal_sheet.dart';

/// The wallpaper picker (spec §1): a full-screen page on `#121212`, opened
/// by the Settings gear in the home grid (and by long-pressing the home
/// wallpaper).
///
/// * **My Photos** — one card into the device gallery (via
///   [WallpaperPicker.pickFromGallery], which copies the pick into app
///   storage). The custom photo sits under a 25% black overlay
///   (`Color(0x40000000)`) so the app icons stay readable over any picture.
/// * **Default Wallpapers** — a horizontal strip of the five bundled
///   defaults: three stills (Fog, Cliff, Ocean) and the two animated ones
///   (Moving fog, Tide neon), the animated pair carrying the 25 Coins tag
///   until bought.
///
/// Every choice is saved through `phoneOsProvider` (persisted to
/// SharedPreferences by the notifier), so the home screen behind this page
/// already shows the new wallpaper when the page closes — the background
/// updates the instant a thumb is tapped. The page stays open on selection
/// so defaults can be compared; the × at top-left (medium thud, like every
/// other exit in the OS) is the way out.
class WallpaperPickerScreen extends ConsumerWidget {
  const WallpaperPickerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final Color accent = os.accentColor;

    Future<void> choosePaid(WallpaperDef def) async {
      if (os.ownsWallpaper(def.id)) {
        ref.read(phoneOsProvider.notifier).markWallpaperOwned(def.id);
        return;
      }
      final bool? unlocked = await ref
          .read(economyProvider.notifier)
          .unlockPremiumAction(def.coinCost);
      if (!context.mounted) return;
      if (unlocked == true) {
        ref.read(phoneOsProvider.notifier).markWallpaperOwned(def.id);
        return;
      }
      if (unlocked == false) {
        await showStoreModalSheet(context, missingCoins: def.coinCost);
        return;
      }
      final PlayerEconomyState economy = ref.read(economyProvider);
      final String message = economy.lastErrorKey != null
          ? context.tr(economy.lastErrorKey!)
          : (economy.lastError ?? context.tr('economy.signin_reconnect'));
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }

    Future<void> chooseCustom() async {
      final String? path = await WallpaperPicker.pickFromGallery();
      if (path == null || !context.mounted) return;
      ref.read(phoneOsProvider.notifier).setCustomWallpaper(path);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 20, 0),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () {
                      unawaited(
                          ref.read(hapticsServiceProvider).closeThud());
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 22,
                      color: Color(0xFFE1E4E7),
                    ),
                  ),
                  Text(
                    context.tr('wallpaper_picker.title'),
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: <Widget>[
                  _SectionLabel(context.tr('wallpaper_picker.my_photos')),
                  const SizedBox(height: 12),
                  _GalleryCard(onTap: chooseCustom),
                  if (os.hasCustomWallpaper) ...<Widget>[
                    const SizedBox(height: 14),
                    _CurrentPhotoRow(
                      path: os.customWallpaperPath!,
                      accent: accent,
                      onRemove: () => ref
                          .read(phoneOsProvider.notifier)
                          .clearCustomWallpaper(),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      context.tr('wallpaper_picker.overlay_note'),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: Color(0xFF7A868F),
                      ),
                    ),
                  ],
                  const SizedBox(height: 30),
                  _SectionLabel(context.tr('wallpaper_picker.defaults')),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 198,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: WallpaperDef.catalogue.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const SizedBox(width: 14),
                      itemBuilder: (BuildContext context, int index) {
                        final WallpaperDef def =
                            WallpaperDef.catalogue[index];
                        return _WallpaperThumb(
                          def: def,
                          selected: !os.hasCustomWallpaper &&
                              os.wallpaperId == def.id,
                          owned: os.ownsWallpaper(def.id),
                          ownedFree:
                              economy.multimediaUnlocked && def.isPaid,
                          accent: accent,
                          onTap: () => def.isPaid
                              ? choosePaid(def)
                              : ref
                                  .read(phoneOsProvider.notifier)
                                  .selectWallpaper(def.id),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: 'JetBrainsMono',
        fontSize: 11,
        letterSpacing: 2,
        color: Color(0xFF8F9BA3),
      ),
    );
  }
}

/// The My Photos entry: one wide dark card into the device gallery.
class _GalleryCard extends StatelessWidget {
  const _GalleryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.photo_library_outlined,
                size: 22, color: Color(0xFFE1E4E7)),
            SizedBox(width: 14),
            Expanded(
              child: Text(
                context.tr('wallpaper_picker.choose_gallery'),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded,
                size: 14, color: Color(0xFF7A868F)),
          ],
        ),
      ),
    );
  }
}

/// The custom photo currently on the home screen, with its way out.
class _CurrentPhotoRow extends StatelessWidget {
  const _CurrentPhotoRow({
    required this.path,
    required this.accent,
    required this.onRemove,
  });

  final String path;
  final Color accent;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final bool exists = File(path).existsSync();
    return Row(
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 46,
            height: 58,
            color: const Color(0xFF232B32),
            child: exists
                ? (path.toLowerCase().endsWith('.gif')
                    ? ExtendedImage.file(
                        File(path),
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                      )
                    : Image.file(File(path), fit: BoxFit.cover))
                : const SizedBox.shrink(),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                context.tr('wallpaper_picker.your_photo'),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 2),
              Text(
                context.tr('wallpaper_picker.current'),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  color: Color(0xFF7A868F),
                ),
              ),
            ],
          ),
        ),
        Icon(Icons.check_circle_rounded, size: 20, color: accent),
        TextButton(
          onPressed: onRemove,
          child: const Text(
            'Remove',
            style: TextStyle(color: Color(0xFFE5484D)),
          ),
        ),
      ],
    );
  }
}

/// One bundled default in the strip: painting, label, and — for the two
/// animated defaults until bought — the 25 Coins tag.
class _WallpaperThumb extends StatelessWidget {
  const _WallpaperThumb({
    required this.def,
    required this.selected,
    required this.owned,
    required this.ownedFree,
    required this.accent,
    required this.onTap,
  });

  final WallpaperDef def;
  final bool selected;
  final bool owned;
  final bool ownedFree;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 112,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              height: 150,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? accent : Colors.white24,
                  width: selected ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    if (def.animatedKind != null)
                      _AnimatedThumb(kind: def.animatedKind ?? 'fog')
                    else if (def.asset != null)
                      Image.asset(def.asset!, fit: BoxFit.cover)
                    else
                      const ColoredBox(color: Color(0xFF232B32)),
                    if (def.isPaid && !owned)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                                color: const Color(0xFFFBC02D)),
                          ),
                          child: Text(
                            '${def.coinCost} Coins',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFFBC02D),
                            ),
                          ),
                        ),
                      ),
                    if (selected)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Icon(Icons.check_circle_rounded,
                            size: 18, color: accent),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.tr('wallpaper.${def.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? accent : const Color(0xFFE1E4E7),
              ),
            ),
            if (def.isPaid)
              Text(
                owned
                    ? (ownedFree
                        ? context.tr('choice.unlocked.free_pack')
                        : context.tr('wallpaper_picker.owned'))
                    : context.tr('wallpaper_picker.animated'),
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  color: Color(0xFF7A868F),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A living preview of an animated default, ticking on its own clock.
class _AnimatedThumb extends StatefulWidget {
  const _AnimatedThumb({required this.kind});

  final String kind;

  @override
  State<_AnimatedThumb> createState() => _AnimatedThumbState();
}

class _AnimatedThumbState extends State<_AnimatedThumb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) => CustomPaint(
        painter: AnimatedWallpaperPainter(
            kind: widget.kind, t: _controller.value),
        size: Size.infinite,
      ),
    );
  }
}
