import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';

int pixelHash(Sketch doc) {
  int hash = 0x811c9dc5;
  for (int y = 0; y < doc.height; ++y) {
    for (int x = 0; x < doc.width; ++x) {
      final argb = doc.read(x, y);
      for (int shift = 0; shift < 32; shift += 8) {
        hash = ((hash ^ ((argb >>> shift) & 255)) * 0x01000193).toUnsigned(32);
      }
    }
  }
  return hash;
}

void swipe(Sketch doc, double offset, {bool cancel = false}) {
  doc.start(Offset(-4.25 + offset, 103.5), .83, .4, math.pi / 5);
  doc.extend(Offset(127.5, 120.125 + offset), .46, .8, -.23);
  doc.extend(Offset(248.875 + offset, 151.5), .97, .5, 1.27);
  if (cancel) {
    doc.cancel();
  } else {
    doc.finish();
  }
}

void main() {
  test('wide Pencil matches per-pixel grain over clear and painted tiles', () {
    final pencil = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ).singleWhere((brush) => brush.id == 'pencil-v1');
    final fast = Sketch(width: 333, height: 227);
    // A full-canvas selection forces the general pixel loop.
    final reference = Sketch(width: 333, height: 227)
      ..region = PixelSelection.rectangle(const Rect.fromLTWH(0, 0, 333, 227));
    for (final (size, color, angle) in [
      (380.0, 0x9835af29, -.7),
      (1178.0, 0xff743126, .4),
    ]) {
      for (final doc in [fast, reference]) {
        doc
          ..tool = DrawingTool.pen
          ..libraryBrush = pencil
          ..size = size
          ..color = color;
        doc.start(const Offset(15.3, 60.8), .9, .25, angle);
        doc.extend(const Offset(168.6, 125.1), .65, .95, angle);
        doc.extend(const Offset(292.8, 205.5), 1, 1.1, angle);
        doc.finish();
      }
      for (var y = 0; y < fast.height; y++) {
        expect(
          List.generate(fast.width, (x) => fast.read(x, y)),
          List.generate(fast.width, (x) => reference.read(x, y)),
          reason: 'row $y at size $size',
        );
      }
    }
  });

  test('legacy airbrush opacity builds between strokes and stays bounded within a stroke', () {
    final library = LibraryBrush.parse(File('assets/brushes/android_presets.json').readAsStringSync());
    for (final name in ['Airbrush', 'Hard airbrush']) {
      final brush = library.singleWhere((b) => b.name == name);
      final doc = Sketch(width: 128, height: 128)
        ..tool = DrawingTool.pen
        ..libraryBrush = brush
        ..color = 0xff000000
        ..size = 32;
      void pass() {
        doc.start(const Offset(20, 64), 1, 0, 0);
        doc.extend(const Offset(100, 64), 1, 0, 0);
        doc.extend(const Offset(20, 64), 1, 0, 0);
        doc.finish();
      }
      pass();
      final first = doc.read(60, 64) >>> 24;
      expect(first, inInclusiveRange(60, (255 * brush.opacity).round()));
      pass();
      expect(doc.read(60, 64) >>> 24, greaterThan(first));
      doc.undo();
      expect(doc.read(60, 64) >>> 24, first);
    }
  });

  test('tilted library Pencil keeps its grain when a stroke retraces itself', () {
    final library = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
    final doc = Sketch(width: 128, height: 128)
      ..tool = DrawingTool.pen
      ..libraryBrush = library.singleWhere((brush) => brush.name == 'Pencil')
      ..size = 32;
    const start = Offset(20, 64), end = Offset(108, 64);
    void draw() {
      doc.start(start, .8, 1.2, 0);
      doc.extend(end, .8, 1.2, 0);
    }
    draw();
    final first = doc.read(64, 64) >>> 24;
    expect(first, inInclusiveRange(1, 200));
    doc.extend(start, .8, 1.2, 0);
    doc.finish();
    final retraced = doc.read(64, 64) >>> 24;
    expect(retraced, closeTo(first, 3));
    draw();
    doc.finish();
    expect(doc.read(64, 64) >>> 24, greaterThan(retraced));
    doc.undo();
    expect(doc.read(64, 64) >>> 24, retraced);
  });

  test('wide stock Ink matches the per-pixel renderer on mixed paint', () {
    final ink = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ).singleWhere((brush) => brush.name == 'Ink');
    final fast = Sketch(width: 350, height: 190);
    final reference = Sketch(width: 350, height: 190)
      ..selection = const Rect.fromLTWH(0, 0, 350, 190);
    for (final doc in [fast, reference]) {
      final tile = Uint32List(Sketch.tilePixels);
      for (int i = 0; i < tile.length; i++) {
        tile[i] = ((i & 255) << 24) | (i.isEven ? 0x214578 : 0xeec00a);
      }
      doc.addImportedTiles(0, {0: tile});
      doc.tool = DrawingTool.pen;
      doc.libraryBrush = ink;
      doc.color = 0xff214578;
      doc.size = 177;
      swipe(doc, 0);
      doc.start(const Offset(135, 80), 1, 0, 0);
      doc.extend(const Offset(275, 80), 1, 0, 0);
      doc.finish();
    }
    expect(pixelHash(fast), pixelHash(reference));
    fast.undo();
    reference.undo();
    expect(pixelHash(fast), pixelHash(reference));
  });

  test('opaque round ink spans match individual pixels through edges and undo', () {
    final library = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
    final round = library.singleWhere((brush) => brush.id == 'jetpack-round-v1');
    final unrestricted = Sketch(width: 267, height: 199);
    final reference = Sketch(width: 267, height: 199)
      ..selection = const Rect.fromLTWH(0, 0, 267, 199);
    for (final doc in [unrestricted, reference]) {
      doc.tool = DrawingTool.pen;
      doc.libraryBrush = round;
      doc.size = 177;
      doc.color = 0xff335b71;
      swipe(doc, 0);
      doc.color = 0xffd34151;
      swipe(doc, 21);
      swipe(doc, -48, cancel: true);
    }
    void compare() {
      expect(pixelHash(unrestricted), pixelHash(reference));
      expect(unrestricted.allocatedTileCount, reference.allocatedTileCount);
    }
    compare();
    unrestricted.undo();
    reference.undo();
    compare();
    unrestricted.redo();
    reference.redo();
    compare();
  });

  test(
    'large dabs retain the seventh release’s saved pixels and undo history',
    () {
      final doc = Sketch(width: 267, height: 199);
      final states = <int>[];
      void step(double offset) {
        swipe(doc, offset);
        states.add(pixelHash(doc));
      }

      doc.tool = DrawingTool.pen;
      doc.nib = InkNib.direct;
      doc.color = 0xff335b71;
      doc.size = 177;
      step(0);
      doc.nib = InkNib.pressure;
      doc.color = 0xffd34151;
      doc.size = 112;
      step(28);
      doc.tool = DrawingTool.eraser;
      doc.size = 83;
      step(-38);
      doc.tipOpacity = .4;
      doc.size = 131;
      step(44);
      doc.tool = DrawingTool.pencil;
      doc.tipOpacity = .72;
      doc.size = 91;
      step(-24);
      doc.tool = DrawingTool.smudge;
      doc.size = 165;
      step(22);
      doc.tool = DrawingTool.pen;
      doc.nib = InkNib.chisel;
      doc.size = 84;
      doc.color = 0xc4812b48;
      step(-37);
      final library = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      doc.libraryBrush = library.firstWhere((b) => b.id == 'manga-lines-v1');
      step(1);
      doc.libraryBrush = null;
      doc.nib = InkNib.direct;
      doc.color = 0xff904d49;
      doc.region = PixelSelection.rectangle(
        const Rect.fromLTWH(89, 42, 105, 97),
      );
      step(14);
      doc.region = null;
      doc.setAlphaLocked(0, true);
      step(40);
      final last = states.last;
      swipe(doc, 33, cancel: true);
      expect(pixelHash(doc), last);
      doc.undo();
      expect(pixelHash(doc), states[states.length - 2]);
      doc.redo();
      expect(pixelHash(doc), last);
      // Full layer ARGB checksums from the published .7 source, 79ddc02.
      expect(states, [
        4127645672,
        1310474726,
        2344286614,
        1877724771,
        2696655406,
        3618707993,
        3959023112,
        659671933,
        3412139116,
        2836962511,
      ]);
    },
  );

  test(
    'round runs match per-pixel coverage on existing semi-transparent paint',
    () {
      final fast = Sketch(width: 263, height: 193);
      final reference = Sketch(
        width: 263,
        height: 193,
      )..region = PixelSelection.rectangle(const Rect.fromLTWH(0, 0, 263, 193));
      for (final (width, color, opacity) in [
        (86.25, 0x908144a3, .56),
        (233.0, 0xffc7a845, .27),
        (157.5, 0xff214734, 1.0),
      ]) {
        for (final doc in [fast, reference]) {
          doc.tool = DrawingTool.pen;
          doc.nib = InkNib.pressure;
          doc.size = width;
          doc.color = color;
          doc.tipOpacity = opacity;
          swipe(doc, width / 4);
        }
        for (int y = 0; y < fast.height; y++) {
          expect(
            List.generate(fast.width, (x) => fast.read(x, y)),
            List.generate(fast.width, (x) => reference.read(x, y)),
            reason: 'row $y at $opacity',
          );
        }
      }
    },
  );

  test(
    'wide graphite matches the per-pixel path through pressure and pigment changes',
    () {
      final fast = Sketch(width: 256, height: 256);
      final reference = Sketch(width: 256, height: 256);
      final mask = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xffffffff);
      reference.addImportedTiles(0, {for (int i = 0; i < 4; i++) i: mask});
      reference.setReferenceLayer(0, true);
      reference.addLayer();
      for (final doc in [fast, reference]) {
        final mixed = Uint32List(Sketch.tilePixels);
        for (int i = 0; i < mixed.length; i++) {
          mixed[i] = (i % 256) << 24 | (i.isEven ? 0x133755 : 0xff00aa);
        }
        doc.addImportedTiles(doc.activeLayer, {0: mixed});
        doc.tool = DrawingTool.pencil;
        doc.size = 450;
        doc.color = 0xa9133755;
        doc.start(const Offset(65, 53), .8, .25, .7);
        doc.extend(const Offset(90, 82), .94, .55, -.4);
        doc.extend(const Offset(126, 90), .94, .55, -.4);
        doc.color = 0x7f133755;
        doc.extend(const Offset(150, 98), .94, .55, -.4);
        doc.finish();
      }
      for (int y = 0; y < 256; y++) {
        expect(
          [for (int x = 0; x < 256; x++) fast.read(x, y)],
          [for (int x = 0; x < 256; x++) reference.read(x, y)],
          reason: 'row $y',
        );
      }
    },
  );
  test(
    'fully covered opaque ink and empty erasing create no extra undo step',
    () {
      final doc = Sketch(width: 128, height: 128)
        ..tool = DrawingTool.eraser
        ..size = 400;
      doc.start(const Offset(64, 64), 1, 0, 0);
      expect(doc.finish(), isFalse);
      expect(doc.allocatedTileCount, 0);
      doc.tool = DrawingTool.pen;
      doc.nib = InkNib.direct;
      doc.start(const Offset(64, 64), 1, 0, 0);
      expect(doc.finish(), isTrue);
      doc.start(const Offset(64, 64), 1, 0, 0);
      expect(doc.finish(), isFalse);
      doc.undo();
      expect(doc.allocatedTileCount, 0);
    },
  );
}
