import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

Sketch canvas(TipStyle style) {
  final tips = decodeBrushFile(
    File('assets/brushes/Experimental.tipbrushpack').readAsBytesSync(),
  ).brushes;
  return Sketch(width: 256, height: 196)
    ..tool = DrawingTool.pen
    ..libraryBrush = (tips.singleWhere(
      (b) =>
          b.id ==
          (style == TipStyle.glass
              ? 'experimental-liquid-glass-v1'
              : 'experimental-bubbles-v1'),
    )..changeStyle(style))
    ..color = 0xffffffff
    ..size = 54;
}

void main() {
  test(
    'open contour closes on lift, follows a concave edge and undoes once',
    () {
      final doc = canvas(TipStyle.bubble);
      void trace() {
        doc.start(const Offset(30, 30), 1, 0, 0);
        for (final point in const [
          Offset(215, 30),
          Offset(215, 80),
          Offset(120, 80),
          Offset(120, 165),
          Offset(30, 165),
        ]) {
          doc.extend(point, 1, 0, 0);
        }
      }

      trace();
      doc.cancel();
      expect(doc.read(80, 30), 0);
      trace();
      expect(doc.finish(), isTrue);
      expect(doc.read(185, 120), 0);
      expect(doc.read(80, 60) >>> 24, inInclusiveRange(1, 20));
      expect(doc.read(33, 90) >>> 24, greaterThan(80));
      expect(doc.read(212, 60) >>> 24, greaterThan(80));
      expect(doc.read(28, 85), 0);
      doc.undo();
      expect(doc.tiles.expand((t) => t).any((p) => p != 0), isFalse);
      doc.redo();
      expect(doc.read(33, 90), isNonZero);
    },
  );
  test('Bubbles paints immediately and never joins an open stroke', () {
    final doc = canvas(TipStyle.soap);
    doc.start(const Offset(35, 40), 1, 0, 0);
    expect(doc.read(56, 40) >>> 24, greaterThan(60));
    doc.extend(const Offset(210, 40), 1, 0, 0);
    doc.extend(const Offset(210, 165), 1, 0, 0);
    final rim = doc.read(120, 65);
    expect(rim >>> 24, greaterThan(90));
    expect(doc.read(120, 40) >>> 24, lessThan(10));
    doc.finish();
    expect(doc.read(120, 65), rim);
    expect(doc.read(123, 103), 0);
    doc.undo();
    expect(doc.read(120, 65), 0);
  });
  test('glass ribbon has clear middle without internal end caps', () {
    final doc = canvas(TipStyle.glass);
    doc.start(const Offset(36, 80), 1, 0, 0);
    for (int x = 40; x <= 215; x += 5) {
      doc.extend(Offset(x.toDouble(), 80), 1, 0, 0);
    }
    doc.finish();
    for (var x = 36; x < 210; x++) {
      expect(doc.read(x, 80) >>> 24, lessThan(15));
      expect(doc.read(x, 101) >>> 24, greaterThan(90));
    }
  });
  test('a tap on either tip makes a round drop', () {
    for (final style in [TipStyle.bubble, TipStyle.glass]) {
      final doc = canvas(style);
      doc.start(const Offset(100, 100), 1, 0, 0);
      doc.finish();
      expect(doc.read(121, 100) >>> 24, greaterThan(110));
      expect(doc.read(130, 100), 0);
    }
  });
}
