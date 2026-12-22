// flutter test tool/large_brush_benchmark_test.dart -r expanded
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/brush_catalog.dart';

int timeStroke(Sketch doc, {bool changingContact = false}) {
  final start = Offset(doc.width / 2 - 60, doc.height / 2);
  final clock = Stopwatch()..start();
  doc.start(start, 1, 0, 0);
  for (int i = 1; i <= 20; i++) {
    if (changingContact) {
      doc.extend(start + Offset(6.17 * i, .19 * i), .75 + i / 100, .4, -.6);
    } else {
      doc.extend(start + Offset(6.0 * i, 0), 1, 0, 0);
    }
  }
  doc.finish();
  return clock.elapsedMicroseconds;
}

void main() {
  test('large brush processing on the same 20 pointer updates', () {
    int draw(int side, int width, DrawingTool tool) {
      final doc = Sketch(width: side, height: side)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct;
      final center = Offset(side / 2, side / 2);
      if (tool == DrawingTool.eraser || tool == DrawingTool.smudge) {
        doc.size = width.toDouble();
        doc.start(center, 1, 0, 0);
        doc.finish();
      }
      doc.tool = tool;
      doc.size = width.toDouble();
      return timeStroke(doc);
    }

    for (final side in [1024, 4096]) {
      for (final width in [64, 256, 512]) {
        for (final tool in [
          DrawingTool.pen,
          DrawingTool.pencil,
          DrawingTool.eraser,
          DrawingTool.smudge,
        ]) {
          draw(side, width, tool);
          final times = List.generate(5, (_) => draw(side, width, tool))
            ..sort();
          print('${side}x$side, ${width}px, ${tool.name}: ${times[2]} µs');
        }
      }
    }
  });

  test('wide Round across tile boundaries', () {
    final brush = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ).singleWhere((tip) => tip.id == 'jetpack-round-v1');
    for (final diameter in [256, 512, 1032]) {
      final times = <int>[];
      for (var pass = 0; pass <= 6; pass++) {
        final doc = Sketch(width: 2816, height: 2816)
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = diameter.toDouble();
        final elapsed = timeStroke(doc);
        expect(doc.read(1408, 1408), doc.color);
        if (pass > 0) times.add(elapsed);
      }
      times.sort();
      print('${diameter}px Round, 20 moves: ${times[times.length ~/ 2]} µs');
    }
  });

  test('wide stock brush strokes retain the reference ARGB output', () {
    final tips = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
    const expected = {
      // Ink and Airbrush now sweep the entire segment between contacts.
      'Ink': 2432744256,
      'Calligraphy': 212073192,
      // Pencil includes the native paper grain and quantized contact opacity.
      'Pencil': 75848784,
      // The legacy airbrush deposits its pressure-dependent opacity once per stroke.
      'Airbrush': 2001240832,
      'Manga dots 10%': 1507426608,
    };
    for (final entry in expected.entries) {
      final brush = tips.singleWhere((tip) => tip.name == entry.key);
      final times = <int>[];
      for (var attempt = 0; attempt < 7; attempt++) {
        final doc = Sketch(width: 1024, height: 1024)
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = 256
          ..color = 0xff223388;
        final clock = Stopwatch()..start();
        doc.start(const Offset(385, 511), .85, .5, .37);
        for (var j = 1; j <= 20; j++) {
          doc.extend(Offset(385 + j * 6, 511 + (j % 3) * .51), .85, .5, .37);
        }
        doc.finish();
        clock.stop();
        if (attempt != 0) times.add(clock.elapsedMicroseconds);
        if (attempt == 1) {
          var digest = 0;
          for (final tile in doc.tiles) {
            for (final pixel in tile) {
              digest = ((digest * 16777619) ^ pixel) & 0xffffffff;
            }
          }
          expect(digest, entry.value, reason: entry.key);
        }
      }
      times.sort();
      print('256px ${entry.key}, 20 updates: ${times[times.length ~/ 2]} µs');
    }
  });

  test('stationary 512 px smudge over dense paint', () {
    final doc = Sketch(width: 1024, height: 1024);
    final tile = Uint32List.fromList(List.generate(Sketch.tilePixels,
        (i) => 0xff000000 | ((i * 0x7f4a7c15) & 0xffffff)));
    doc.addImportedTiles(0, {for (var i = 0; i < doc.tileCount; i++) i: tile});
    doc.tool = DrawingTool.smudge;
    doc.size = 512;
    final samples = <int>[];
    for (var pass = 0; pass < 15; pass++) {
      final watch = Stopwatch()..start();
      doc.start(const Offset(512, 512), 1, 0, 0);
      doc.extend(const Offset(512.2, 512.1), 1, 0, 0);
      final changed = doc.finish();
      final elapsed = watch.elapsedMicroseconds;
      expect(changed, isFalse);
      if (pass > 2) samples.add(elapsed);
    }
    samples.sort();
    print('512 px smudge contact and subpixel movement: ${samples[samples.length ~/ 2]} µs');
  });

  test('large smudge over fully painted multicolor tiles', () {
    const side = 4096;
    const tileStride = side ~/ Sketch.tileSize;
    final tiles = <int, Uint32List>{};
    for (var y = 12; y < 20; y++) {
      for (var x = 12; x < 20; x++) {
        final index = y * tileStride + x;
        final pixels = Uint32List(Sketch.tilePixels);
        for (var i = 0; i < pixels.length; i++) {
          pixels[i] =
              0xff000000 | ((i * 0x7f4a7c15 + index * 0x342ab29f) & 0xffffff);
        }
        tiles[index] = pixels;
      }
    }
    // Keep the final artwork identical to the .12 renderer for this workload.
    const expected = {256: 1090706178, 512: 2949767687};
    for (final (diameter, changingContact) in [
      for (final size in expected.keys) (size, false),
      (512, true),
    ]) {
      final times = <int>[];
      for (var attempt = 0; attempt < 6; attempt++) {
        final doc = Sketch(width: side, height: side)
          ..addImportedTiles(0, tiles)
          ..tool = DrawingTool.smudge
          ..size = diameter.toDouble();
        final elapsed = timeStroke(doc, changingContact: changingContact);
        if (attempt > 0) times.add(elapsed);
        var digest = 0;
        for (final tile in doc.tiles) {
          for (final pixel in tile) {
            digest = ((digest * 16777619) ^ pixel) & 0xffffffff;
          }
        }
        expect(digest, changingContact ? 2238438346 : expected[diameter]);
      }
      times.sort();
      final kind = changingContact ? 'smudge with changing contact' : 'smudge';
      print('${side}x$side dense paint, ${diameter}px, $kind: ${times[2]} µs');
    }
  });
}
