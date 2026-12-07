// Generates the Google Play store graphics from the app's own widgets.
//
// Not a test: it asserts nothing about behaviour. It is a *renderer*, run
// deliberately from a workflow (`.github/workflows/store-assets.yml`) because
// the machine that builds the APK is the only one with Flutter, the bundled
// fonts and the real scripts. Running it locally needs `flutter test` plus the
// `--update-goldens` flag; see docs/store-graphics.md.
//
// Why this exists at all: a screenshot taken by hand off a phone is the wrong
// shape for Play. Modern Android phones shoot 1080x2400 (2.22:1) and Play
// rejects anything longer than 2:1, so the picture has to be composed at
// 1080x1920 rather than cropped to it. Composing it here also means the store
// images are pixel-identical to the widgets the player actually gets, instead
// of a mockup that drifts as the UI changes.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:no_tide_back/core/theme/app_colors.dart';
import 'package:no_tide_back/core/theme/app_typography.dart';

/// Play's phone-screenshot size: 1080x1920 is 9:16 (1.78:1), inside the 2:1
/// cap and at the 1080px floor for recommendation eligibility.
///
/// The UI is laid out at 360x640 logical pixels — the app's real proportions on
/// a 1080p phone — and rasterised at pixelRatio 3. Laying out at 1080 logical
/// instead would render 15px body text as 15 pixels in a 1080px-wide image,
/// which is a quarter of the size the player actually sees.
const Size _logical = Size(360, 640);
const double _pixelRatio = 3.0;
const Size _raster = Size(1080, 1920);


const String _outDir = 'store_assets/generated';

/// The test host has no fonts: every family falls back to a placeholder that
/// draws each glyph as an empty box. Loading the bundled TTFs is what makes the
/// captures look like the app instead of like a wireframe.
Future<void> _loadFonts() async {
  const Map<String, List<String>> families = <String, List<String>>{
    'Michroma': <String>['assets/fonts/Michroma-Regular.ttf'],
    'Inter': <String>[
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-Medium.ttf',
      'assets/fonts/Inter-SemiBold.ttf',
      'assets/fonts/Inter-Bold.ttf',
      'assets/fonts/Inter-Italic.ttf',
    ],
    'Caveat': <String>['assets/fonts/Caveat-Variable.ttf'],
  };
  for (final MapEntry<String, List<String>> entry in families.entries) {
    final FontLoader loader = FontLoader(entry.key);
    for (final String path in entry.value) {
      final File file = File(path);
      if (!file.existsSync()) {
        fail('missing bundled font $path - the captures would be blank boxes');
      }
      loader.addFont(
        Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await loader.load();
  }
}

/// Attachment art, decoded once on the real event loop.
///
/// `Image.file` resolves its bytes through the image cache asynchronously, and
/// inside testWidgets that never completes - the widget paints nothing and no
/// error is raised, so the frame looks merely "missing its photo". Decoding here
/// and painting with RawImage is synchronous at paint time.
final Map<String, ui.Image> _art = <String, ui.Image>{};

Future<void> _loadArt(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final String file in <String>[
      'doc_kathy_rules_sheet.jpg',
      'img_abigail_wristband_red.jpg',
    ]) {
      // The art is split across asset folders (documents/, evidence/), so
      // resolve by filename rather than assuming one directory.
      final File source = <String>[
        'assets/images/documents/$file',
        'assets/images/evidence/$file',
        'assets/images/chat/$file',
      ].map((String path) => File(path)).firstWhere(
            (File candidate) => candidate.existsSync(),
            orElse: () => fail('attachment art not found: $file'),
          );
      final Uint8List bytes = source.readAsBytesSync();
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      _art[file] = frame.image;
    }
  });
}

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('render store screenshots', (WidgetTester tester) async {
    // runAsync is mandatory for anything that resolves on the real event loop.
    // Inside testWidgets the clock is faked, and an engine future awaited
    // without it simply never completes - which reads as a 10-minute timeout
    // with no error at all.
    await tester.runAsync(_loadFonts);
    await _loadArt(tester);
    tester.view.physicalSize = _raster;
    tester.view.devicePixelRatio = _pixelRatio;
    addTearDown(tester.view.reset);

    Directory(_outDir).createSync(recursive: true);

    for (final _Shot shot in _shots) {
      final GlobalKey key = GlobalKey();
      // No MaterialApp here on purpose: the frame supplies its own chrome, so
      // the capture is the screen and not a scaffold around it. That means
      // Directionality has to be provided explicitly - Text throws without it,
      // and it is the one piece of ambient state a bare widget tree lacks.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
          data: const MediaQueryData(
            size: _logical,
            devicePixelRatio: _pixelRatio,
          ),
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: _logical.width,
              height: _logical.height,
              child: shot.build(),
            ),
          ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));

      final RenderRepaintBoundary boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;

      // The raster has to happen on the real event loop: toImage completes
      // through the engine, so inside the fake-async zone of testWidgets it
      // would hang rather than throw.
      final Uint8List? png = await tester.runAsync<Uint8List?>(() async {
        final ui.Image image = await boundary.toImage(pixelRatio: _pixelRatio);
        expect(image.width, 1080, reason: 'Play wants 1080px wide');
        expect(image.height, 1920, reason: 'Play wants 1920px tall (9:16)');
        final ByteData? data =
            await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return data?.buffer.asUint8List();
      });
      expect(png, isNotNull, reason: 'could not encode ${shot.file}');
      File('$_outDir/${shot.file}.png').writeAsBytesSync(png!, flush: true);
    }
  });
}

// ---------------------------------------------------------------------------
// The frames
// ---------------------------------------------------------------------------

class _Shot {
  const _Shot(this.file, this.build);
  final String file;
  final Widget Function() build;
}

/// A phone-shaped canvas in the app's own canvas colour, so the capture has no
/// alpha channel (Play rejects transparency) and no rounded corners.
class _Screen extends StatelessWidget {
  const _Screen({
    required this.children,
    this.header,
    this.statusBar = true,
  });
  final List<Widget> children;

  /// Pinned above the scroll area. A thread runs past the fold, so if the header
  /// scrolled with the messages it would be off-frame in every capture and the
  /// store would show bubbles with no app chrome around them.
  final Widget? header;
  final bool statusBar;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.slateBackground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (statusBar) const _StatusBar(),
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: header,
            ),
          // Flexible, never fixed: a reverse:true scroll view anchors short
          // content to the bottom of the viewport and lets long content scroll,
          // so this cannot overflow whatever the frames contain. An earlier
          // attempt at a hand-computed height overflowed by 9.7px the moment the
          // header grew by a line.
          Expanded(
            child: SingleChildScrollView(
              reverse: true,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              // Declared oldest-first, top to bottom. reverse:true already
              // anchors the viewport to the bottom of the content; reversing the
              // children as well flipped the whole conversation, so the newest
              // line sat at the top like a news feed instead of a chat.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Play's reviewer-facing rule: a clean status bar (full battery, signal, no
/// notification icons). Drawn, not captured, so it is always clean.
class _StatusBar extends StatelessWidget {
  const _StatusBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: AppColors.slateHeader,
      child: Row(
        children: <Widget>[
          Text(
            '02:44',
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 9,
              color: AppColors.textSecondary,
            ),
          ),
          const Spacer(),
          Container(width: 2, height: 4, color: AppColors.textSecondary),
          const SizedBox(width: 2),
          Container(width: 2, height: 6, color: AppColors.textSecondary),
          const SizedBox(width: 2),
          Container(width: 2, height: 8, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Container(
            width: 16,
            height: 8,
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.textSecondary, width: 0.9),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 11,
                height: 5,
                margin: const EdgeInsets.only(left: 0.8),
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thread header: sender, presence, and the dossier affordance.
class _ThreadHeader extends StatelessWidget {
  const _ThreadHeader({
    required this.title,
    required this.subtitle,
    required this.accent,
    this.group = false,
  });

  final String title;
  final String subtitle;
  final Color accent;
  final bool group;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border(
          left: BorderSide(color: accent, width: 3),
          bottom: const BorderSide(color: AppColors.divider, width: 0.7),
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              border: Border.all(color: accent.withValues(alpha: 0.55)),
            ),
            alignment: Alignment.center,
            child: Text(
              group ? '#' : title.substring(0, 1),
              style: AppTypography.sectionTitle.copyWith(
                color: accent,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  title,
                  style: AppTypography.sectionTitle.copyWith(fontSize: 12),
                ),
                const SizedBox(height: 1),
                Row(
                  children: <Widget>[
                    Container(width: 4, height: 4, color: AppColors.accentSuccess),
                    const SizedBox(width: 4),
                    Text(
                      subtitle,
                      style: AppTypography.scriptCaption.copyWith(fontSize: 8.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The delivered/read double tick, painted rather than set in an icon font.
///
/// `Icons.done_all` is a glyph from MaterialIcons, and the test host swaps every
/// font — icon fonts included — for a placeholder that draws a box. Two lines
/// cost less than debugging a screenshot full of boxes.
class _ReadReceipt extends StatelessWidget {
  const _ReadReceipt();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(11, 7),
      painter: _CheckPainter(AppColors.accentTide.withValues(alpha: 0.85)),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final double dx in <double>[0, size.width * 0.36]) {
      final Path path = Path()
        ..moveTo(dx, size.height * 0.55)
        ..lineTo(dx + size.width * 0.22, size.height * 0.92)
        ..lineTo(dx + size.width * 0.62, size.height * 0.16);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CheckPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// One incoming bubble, matching MessageBubble's geometry: 3px radius, 0.7px
/// divider edge, sender name only in group threads, timestamp under the text.
/// An image attachment: the same bubble, with the episode's own evidence art
/// above the caption. Rendered from the real asset file, so what the store
/// shows is what the episode delivers.
class _Attachment extends StatelessWidget {
  const _Attachment({
    required this.sender,
    required this.file,
    required this.caption,
    required this.accent,
    this.timestamp = '02:43',
  });

  final String sender;
  final String file;
  final String caption;
  final Color accent;
  final String timestamp;

  @override
  Widget build(BuildContext context) {
    return _Incoming(
      sender: sender,
      text: caption,
      accent: accent,
      timestamp: timestamp,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Builder(
              builder: (BuildContext context) {
                final ui.Image? image = _art[file];
                if (image == null) {
                  return Container(
                    width: 196,
                    height: 118,
                    color: AppColors.surfaceInset,
                    alignment: Alignment.center,
                    child: Text(
                      'art missing: $file',
                      style: AppTypography.scriptCaption.copyWith(fontSize: 7),
                    ),
                  );
                }
                return RawImage(
                  image: image,
                  width: 196,
                  height: 118,
                  fit: BoxFit.cover,
                );
              },
            ),
          ),
          const SizedBox(height: 5),
          Text(caption, style: AppTypography.body),
        ],
      ),
    );
  }
}

class _Incoming extends StatelessWidget {
  const _Incoming({
    required this.sender,
    required this.text,
    required this.accent,
    this.showName = true,
    this.timestamp = '02:43',
    this.child,
  });

  final String sender;
  final String text;
  final Color accent;
  final bool showName;
  final String timestamp;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, right: 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (showName)
            Padding(
              padding: const EdgeInsets.only(left: 1, bottom: 2.5),
              child: Text(
                sender,
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 8.5,
                  color: accent,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
            decoration: BoxDecoration(
              color: AppColors.bubbleIncoming,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(
                color: AppColors.divider.withValues(alpha: 0.85),
                width: 0.7,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                child ??
                    Text(
                      text,
                      style: AppTypography.body,
                    ),
                const SizedBox(height: 3),
                Text(
                  timestamp,
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 7.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The player's own line: right-aligned, tinted, with read receipt.
class _Outgoing extends StatelessWidget {
  const _Outgoing({required this.text, this.timestamp = '02:44'});
  final String text;
  final String timestamp;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 40),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
          decoration: BoxDecoration(
            color: AppColors.bubbleOutgoing,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: AppColors.accentTide.withValues(alpha: 0.22),
              width: 0.7,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(text, style: AppTypography.body),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    timestamp,
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 7.5,
                      color: AppColors.accentTide.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(width: 3),
                  const _ReadReceipt(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The six frames
//
// Chosen to show six different systems in one carousel: the group thread, a
// one-to-one DM, the outsider who reports from the water, the scientist, the
// family thread, and the horror beat. Each line is real script text, so the
// store listing cannot claim an experience the episode does not deliver.
// ---------------------------------------------------------------------------

final Color _abigail = AppColors.forCharacter('abigail');
final Color _beatrice = AppColors.forCharacter('beatrice');
final Color _jessica = AppColors.forCharacter('jessica');
final Color _maya = AppColors.forCharacter('maya');
final Color _kai = AppColors.forCharacter('kai');
final Color _sister = AppColors.forCharacter('sister');

final List<_Shot> _shots = <_Shot>[
  _Shot('01_group_thread', () => _Screen(
        header: const _ThreadHeader(
          title: 'ISLAND GROUP',
          subtitle: '6 online',
          accent: AppColors.accentTide,
          group: true,
        ),
        children: <Widget>[
        _Incoming(
          sender: 'ABIGAIL',
          text: "there were two guys in hazmat gear. wheeling a metal gurney "
              "toward Sub-Level B",
          accent: _abigail,
        ),
        _Incoming(
          sender: 'ABIGAIL',
          text: "someone was strapped to it",
          accent: _abigail,
        ),
        _Outgoing(text: 'send me the clip, Abi'),
        _Incoming(
          sender: 'BEATRICE',
          text: 'Abi, slow down. Are you sure it said Sub-Level B?',
          accent: _beatrice,
        ),
        _Incoming(
          sender: 'MAYA',
          text: "ok that's a little creepy",
          accent: _maya,
        ),
        _Incoming(
          sender: 'JESSICA',
          text: 'the vents in Wing B are leaking gas',
          accent: _jessica,
        ),
        _Attachment(
          sender: 'ABIGAIL',
          file: 'doc_kathy_rules_sheet.jpg',
          caption: 'this is the rules sheet she handed us. look at the handwritten '
              'line at the bottom',
          accent: _abigail,
        ),
        _Incoming(
          sender: 'ABIGAIL',
          text: "East Wing. she wrote that herself",
          accent: _abigail,
        ),
        _Incoming(
          sender: 'BEATRICE',
          text: 'She told me the same thing. In person. She looked at the door '
              'when she said it.',
          accent: _beatrice,
        ),
        _Outgoing(text: 'keep that sheet. both of you'),
      ])),

  _Shot('02_private_dm', () => _Screen(
        header: const _ThreadHeader(
          title: 'ABIGAIL',
          subtitle: 'online',
          accent: Color(0xFFD98BA6),
        ),
        children: <Widget>[
        _Incoming(
          sender: 'Abigail',
          showName: false,
          text: 'I snuck out to the east treeline with my big lens',
          accent: _abigail,
        ),
        _Incoming(
          sender: 'Abigail',
          showName: false,
          text: 'I wanted to photograph owls at night. that\'s all',
          accent: _abigail,
        ),
        _Incoming(
          sender: 'Abigail',
          showName: false,
          text: 'I wanted owls. I got nightmares',
          accent: _abigail,
        ),
        _Outgoing(text: "Abi. you're scaring yourself"),
        _Incoming(
          sender: 'Abigail',
          showName: false,
          text: 'and then something moved behind the fence',
          accent: _abigail,
        ),
        _Incoming(
          sender: 'Abigail',
          showName: false,
          text: 'it looked like a dog. except totally hairless. huge',
          accent: _abigail,
        ),
        _Attachment(
          sender: 'Abigail',
          file: 'img_abigail_wristband_red.jpg',
          caption: "and my wristband just went red. I didn't touch it",
          accent: _abigail,
        ),
        _Outgoing(text: "don't go outside. don't open your door"),
        _Incoming(
          sender: 'Abigail',
          showName: false,
          text: "ok. ok. I'm under the desk. the door is locked",
          accent: _abigail,
        ),
        _Outgoing(text: "good. stay on the phone with me"),
        _Incoming(
          sender: 'Abigail',
          showName: false,
          text: "it's buzzing again",
          accent: _abigail,
        ),
      ])),

  _Shot('03_captain_kai', () => _Screen(
        header: const _ThreadHeader(
          title: 'CAPTAIN KAI',
          subtitle: 'online · south cove',
          accent: Color(0xFF6FBBAE),
        ),
        children: <Widget>[
        _Incoming(
          sender: 'Captain Kai',
          showName: false,
          text: "I'm looking at the island through my binoculars. All the "
              'lights just went out',
          accent: _kai,
        ),
        _Incoming(
          sender: 'Captain Kai',
          showName: false,
          text: 'Not one room. All of them.',
          accent: _kai,
        ),
        _Incoming(
          sender: 'Captain Kai',
          showName: false,
          text: "Two armed guards just walked down to the main pier and "
              "chained the gate",
          accent: _kai,
        ),
        _Outgoing(text: "so they're keeping people in. not out"),
        _Incoming(
          sender: 'Captain Kai',
          showName: false,
          text: "There's an old rocky inlet on the southwest shore. I can get "
              'a dinghy in there. It\'s tight, but I can do it',
          accent: _kai,
        ),
        _Incoming(
          sender: 'Captain Kai',
          showName: false,
          text: "I've been on the water my whole life. I've never heard an "
              'animal make that sound',
          accent: _kai,
        ),
        _Incoming(
          sender: 'Captain Kai',
          showName: false,
          text: "I'm looking at the island through my binoculars. All the "
              'lights just went out',
          accent: _kai,
        ),
        _Outgoing(text: "don't move the boat. I'll tell them about the inlet"),
        _Incoming(
          sender: 'Captain Kai',
          showName: false,
          text: 'And one more thing. The guards at the dock had rifles. Not '
              'pistols. Rifles.',
          accent: _kai,
        ),
      ])),

  _Shot('04_evidence', () => _Screen(
        header: const _ThreadHeader(
          title: 'BEATRICE',
          subtitle: 'online',
          accent: Color(0xFF9C8FD6),
        ),
        children: <Widget>[
        _Incoming(
          sender: 'Beatrice',
          showName: false,
          text: 'Before dinner I was in Wing A to log inventory',
          accent: _beatrice,
        ),
        _Incoming(
          sender: 'Beatrice',
          showName: false,
          text: "They said biohazard. Not 'sample.' Not 'reagent.' Biohazard.",
          accent: _beatrice,
        ),
        _Outgoing(text: "Bea. don't put this in the group. not yet"),
        _Incoming(
          sender: 'Beatrice',
          showName: false,
          text: 'Aerosol chemicals. Cell mutagens. The kind of thing that gets '
              'you shut down by three agencies',
          accent: _beatrice,
        ),
        _Incoming(
          sender: 'Beatrice',
          showName: false,
          text: 'I know what I\'m looking at. I taught a course on this',
          accent: _beatrice,
        ),
        _Incoming(
          sender: 'Beatrice',
          showName: false,
          text: 'I showed my students the safety sheets. Same chemicals.',
          accent: _beatrice,
        ),
        _Incoming(
          sender: 'Beatrice',
          showName: false,
          text: 'And they were just sitting there. Like lunch boxes.',
          accent: _beatrice,
        ),
        _Outgoing(text: 'did you touch them'),
        _Incoming(
          sender: 'Beatrice',
          showName: false,
          text: 'No. I photographed the labels and walked out. I am not '
              'stupid, {player_name}.',
          accent: _beatrice,
        ),
      ])),

  _Shot('05_family', () => _Screen(
        header: const _ThreadHeader(
          title: 'CHLOE',
          subtitle: 'online',
          accent: Color(0xFFD9C27A),
        ),
        children: <Widget>[
        _Incoming(
          sender: 'Chloe',
          showName: false,
          text: "I looked up B.H. on an offshore company registry",
          accent: _sister,
        ),
        _Incoming(
          sender: 'Chloe',
          showName: false,
          text: 'three of their board members used to run defense shell '
              'companies',
          accent: _sister,
        ),
        _Outgoing(text: 'screenshot all of it. now. before it moves'),
        _Incoming(
          sender: 'Chloe',
          showName: false,
          text: 'the page is gone',
          accent: _sister,
        ),
        _Incoming(
          sender: 'Chloe',
          showName: false,
          text: 'like 404 gone',
          accent: _sister,
        ),
        _Incoming(
          sender: 'Chloe',
          showName: false,
          text: 'they are scrubbing the site while I\'m looking at it',
          accent: _sister,
        ),
        _Incoming(
          sender: 'Chloe',
          showName: false,
          text: 'I took a screenshot of the deletion log',
          accent: _sister,
        ),
        _Outgoing(text: 'send it to me. then close the laptop'),
        _Incoming(
          sender: 'Chloe',
          showName: false,
          text: 'sent. I love you. be careful',
          accent: _sister,
        ),
        _Outgoing(text: 'lock your door tonight'),
      ])),

  _Shot('06_lockdown', () => _Screen(
        header: const _ThreadHeader(
          title: 'ISLAND GROUP',
          subtitle: '6 online · lockdown',
          accent: AppColors.accentCrimson,
          group: true,
        ),
        children: <Widget>[
        _Incoming(
          sender: 'MAYA',
          text: 'the door just locked!!',
          accent: _maya,
        ),
        _Incoming(
          sender: 'MAYA',
          text: "it's locked from the outside",
          accent: _maya,
        ),
        _Outgoing(text: "Maya. step back from the door"),
        _Incoming(
          sender: 'MAYA',
          text: "Kathy what's happening?? someone's screaming downstairs",
          accent: _maya,
        ),
        _Incoming(
          sender: 'ABIGAIL',
          text: "I hear it too. it's faint but it's there",
          accent: _abigail,
        ),
        _Incoming(
          sender: 'BEATRICE',
          text: 'Do not go downstairs. Maya. Abi. Don\'t move.',
          accent: _beatrice,
        ),
        _Outgoing(text: 'nobody moves. I mean it'),
        _Incoming(
          sender: 'MAYA',
          text: 'the handle just turned',
          accent: _maya,
        ),
        _Incoming(
          sender: 'ABIGAIL',
          text: 'that is not Kathy',
          accent: _abigail,
        ),
      ])),
];
