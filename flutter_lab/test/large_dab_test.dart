import 'dart:io';
import 'dart:math' as math;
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
