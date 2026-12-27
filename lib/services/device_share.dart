import 'dart:async';
import 'dart:convert' as convert;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// "Share to device" (spec §6C, §4 Saved to Device).
///
/// Writes the artefact into app storage, then hands it to the native share
/// sheet through the `no_tide_back/share` channel (see `MainActivity`): the
/// player can file a note as a `.txt` in their real Files app, a note card as
/// a `.png` in their real Gallery, or a clue photograph straight to Photos.
///
/// Where the channel is absent (tests, desktop dev), the fallback copies the
/// text to the clipboard / reports the saved path rather than throwing — a
/// missing export must never look like a crashed editor.
abstract final class DeviceShare {
  static const MethodChannel _channel =
      MethodChannel('com.eyeswatchinggames.no_tide_back/share');

  static bool get _silent =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// Shares [filePath] with a chooser titled [chooserTitle].
  /// Returns true when the sheet opened (or the fallback handled it).
  static Future<bool> shareFile(
    String filePath, {
    required String mimeType,
    String chooserTitle = 'Export to device',
  }) async {
    if (_silent) return false;
    if (!File(filePath).existsSync()) return false;
    try {
      final bool? opened = await _channel.invokeMethod<bool>('shareFile', <String, Object>{
        'path': filePath,
        'mimeType': mimeType,
        'title': chooserTitle,
      });
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      debugPrint('DeviceShare.shareFile: $error');
      return false;
    }
  }

  /// Writes [contents] as a `.txt` export and opens the share sheet.
  static Future<bool> shareTextFile(
    String fileName,
    String contents, {
    String? chooserTitle,
  }) async {
    final File file = await _exportFile(fileName, utf8Bytes(contents));
    return shareFile(
      file.path,
      mimeType: 'text/plain',
      chooserTitle: chooserTitle ?? 'Export to device',
    );
  }

  /// Writes raw [bytes] (a clue photograph copied out of the asset bundle, or
  /// a rendered note card) and opens the share sheet.
  static Future<bool> shareBytes(
    String fileName,
    Uint8List bytes, {
    String mimeType = 'image/png',
    String? chooserTitle,
  }) async {
    final File file = await _exportFile(fileName, bytes);
    return shareFile(
      file.path,
      mimeType: mimeType,
      chooserTitle: chooserTitle ?? 'Export to device',
    );
  }

  /// Copies a bundled asset out to a real file so the OS sheet can take it.
  static Future<bool> shareAsset(String assetPath, String fileName) async {
    try {
      final ByteData data = await rootBundle.load(assetPath);
      final Uint8List bytes = data.buffer.asUint8List();
      final String mime = fileName.toLowerCase().endsWith('.png')
          ? 'image/png'
          : 'image/jpeg';
      final File file = await _exportFile(fileName, bytes);
      return await shareFile(file.path, mimeType: mime);
    } catch (error) {
      debugPrint('DeviceShare.shareAsset: $error');
      return false;
    }
  }

  static Uint8List utf8Bytes(String text) =>
      Uint8List.fromList(convert.utf8.encode(text));

  static Future<File> _exportFile(String fileName, Uint8List bytes) async {
    final Directory base = await getApplicationDocumentsDirectory();
    final Directory dir = Directory('${base.path}/exports');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final File file = File('${dir.path}/$safe');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Renders the widget under [boundaryKey] to PNG bytes (note → image).
  static Future<Uint8List?> captureBoundary(GlobalKey boundaryKey) async {
    try {
      final RenderRepaintBoundary? boundary =
          boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || boundary.debugNeedsPaint) return null;
      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (error) {
      debugPrint('DeviceShare.captureBoundary: $error');
      return null;
    }
  }

  /// Image files this device has produced under `exports/` (note cards,
  /// copied clue photographs), newest first. Drives the "Saved to Device"
  /// thumbnails on the player profile (spec §4). Local only.
  static Future<List<String>> deviceExportImages() async {
    if (kIsWeb) return const <String>[];
    try {
      final Directory base = await getApplicationDocumentsDirectory();
      final Directory dir = Directory('${base.path}/exports');
      if (!dir.existsSync()) return const <String>[];
      final List<File> files = <File>[];
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is! File) continue;
        final String path = entity.path.toLowerCase();
        if (path.endsWith('.png') || path.endsWith('.jpg') || path.endsWith('.jpeg')) {
          files.add(entity);
        }
      }
      files.sort((File a, File b) =>
          b.statSync().modified.compareTo(a.statSync().modified));
      return files.map((File f) => f.path).toList();
    } catch (error) {
      debugPrint('DeviceShare.deviceExportImages: $error');
      return const <String>[];
    }
  }

  /// Clipboard fallback used when no share sheet exists.
  static Future<void> copyTextFallback(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}
