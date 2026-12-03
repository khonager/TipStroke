import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'sketch.dart';

/// Reads the frozen historical Android brush format in the embedded Android app.
class AndroidProgress {
  AndroidProgress._(
    this.path,
    this.width,
    this.height,
    this.count,
    this.bytes,
    this.note,
  );
  static const _host = MethodChannel('dev.tipstroke/media');
  final String path;
  final int width, height, count, bytes;
  final String? note;

  static Future<AndroidProgress?> open(Directory retained) async {
    Exception? failure;
    AndroidProgress? empty;
    for (final name in ['process.tsr', 'process-portable.tsr']) {
      final file = File('${retained.path}/$name');
      if (!await file.exists()) continue;
      try {
        final recording = await _openFile(file.path);
        if (recording.count > 0) return recording;
        empty ??= recording;
      } on Exception catch (e) {
        failure = e;
      }
    }
    if (empty != null) return empty;
    if (failure != null) throw failure;
    return null;
  }

  static Future<AndroidProgress> _openFile(String path) async {
    final info = await _host.invokeMapMethod<String, dynamic>(
      'legacyReplayInfo',
      {'path': path},
    );
    if (info case {
      'width': final int w,
      'height': final int h,
      'count': final int n,
      'bytes': final int b,
    }) {
      final note = info['note'];
      return AndroidProgress._(
        path,
        w,
        h,
        n,
        b,
        note is String && note.isNotEmpty ? note : null,
      );
    }
    throw const FormatException('Invalid Android drawing progress.');
  }

  Future<void> close() =>
      _host.invokeMethod<void>('closeLegacyReplay', {'path': path});

  Future<ui.Image> image(int index, int edge, {int? width, int? height}) async {
    final png = await _host.invokeMethod<Uint8List>('legacyReplayFrame', {
      'path': path,
      'index': index,
      'edge': edge,
    });
    if (png == null)
      throw const FormatException('Missing Android replay frame.');
    final codec = await ui.instantiateImageCodec(
      png,
      targetWidth: width,
      targetHeight: height,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<Uint8List> rgba(int index, int w, int h) async {
    final rendered = await image(index, math.max(w, h), width: w, height: h);
    try {
      final data = await rendered.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null)
        throw const FormatException('Could not read Android replay pixels.');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      rendered.dispose();
    }
  }

  Future<Sketch> frame(int index) async {
    final pixels = ByteData.sublistView(await rgba(index, width, height));
    final sketch = Sketch(width: width, height: height);
    final tiles = <int, Uint32List>{};
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final word = pixels.getUint32(4 * (y * width + x));
        if (word == 0xffffffff) continue;
        final key =
            (y ~/ Sketch.tileSize) * sketch.columns + x ~/ Sketch.tileSize;
        final tile = tiles.putIfAbsent(
          key,
          () => Uint32List(Sketch.tilePixels),
        );
        tile[(y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize] =
            (word >>> 8) | (word << 24);
      }
    }
    sketch.addImportedTiles(0, tiles);
    return sketch;
  }
}
