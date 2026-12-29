import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

const paint = 0xffee5522;
final brushes = LibraryBrush.parse(
  File('assets/brushes/android_presets.json').readAsStringSync(),
);

Sketch outline(
  Object tip,
  double size, {
  required bool open,
  bool round = true,
}) {
  final doc = Sketch(width: 256, height: 256)
    ..tool = DrawingTool.pen
    ..color = 0xff101010;
  if (tip is PixelTip) {
    doc.choosePixelTip(tip);
    doc.changeTipSize(size);
  } else {
    doc.libraryBrush = tip as LibraryBrush;
    doc.size = size;
  }
  // The intentional opening straddles the vertical tile seam. Draw using
  // the real engine, including separate strokes for straight pixel lines.
  if (round) {
    final skip = open ? 13 : 0;
    Offset point(int n) => Offset(
      128 + 92 * math.sin(n * math.pi / 180),
      128 - 92 * math.cos(n * math.pi / 180),
    );
    for (int i = skip; i < 360 - skip; i++) {
      if (tip == PixelTip.line || i == skip) doc.start(point(i), 1, 0, 0);
      doc.extend(point(i + 1), 1, 0, 0);
      if (tip == PixelTip.line || i == 359 - skip) doc.finish();
    }
  } else {
    final points = [
      Offset(open ? 152 : 128, 36),
      const Offset(220, 36),
      const Offset(220, 220),
      const Offset(36, 220),
      const Offset(36, 36),
      Offset(open ? 104 : 128, 36),
    ];
    for (var i = 1; i < points.length; i++) {
      doc.start(points[i - 1], 1, 0, 0);
      doc.extend(points[i], 1, 0, 0);
      doc.finish();
    }
  }
  doc.color = paint;
  return doc;
}

void checkArea(Sketch doc) {
  for (int y = 0; y < 256; y++)
    for (int x = 0; x < 256; x++) {
      final v = doc.read(x, y);
      if (v != paint && (x - 128) * (x - 128) + (y - 128) * (y - 128) < 3600)
        fail('missed $x,$y');
      if (v == paint && (x < 12 || y < 12 || x > 244 || y > 244))
        fail('leaked at $x,$y');
    }
}

void main() {
  for (final tip in [...brushes, ...PixelTip.values]) {
    final name = tip is PixelTip ? tip.label : (tip as LibraryBrush).name;
    for (final size
        in tip == PixelTip.dither
            ? [1.0, 2.0, 5.0]
            : [tip is PixelTip ? 1.0 : 18.0]) {
      test(
        '$name $size curved stroke distinguishes texture from a real gap',
        () async {
          for (final open in [false, true]) {
            final doc = outline(tip, size, open: open);
            final history = doc.undoToken;
            final plan = doc.prepareFill(
              128,
              128,
              paint,
              gap: doc.suggestedFillGap(128, 128),
            )!;
            var questions = 0;
            await plan.prepareDrop((_, rect) async {
              questions++;
              expect(rect.center.dx, closeTo(128, 12));
              expect(rect.center.dy, closeTo(36, 14));
              return false;
            });
            expect(questions, open ? 1 : 0);
            expect(plan.commit(), true);
            checkArea(doc);
            expect(doc.undoToken, isNot(same(history)));
            doc.undo();
            expect(doc.undoToken, same(history));
            expect(doc.read(128, 128), 0);
            if (!open) {
              expect(await doc.fillAt(128, 128, gap: 1), true);
              checkArea(doc);
            }
          }
        },
      );
    }
  }
  for (final tip in [
    ...brushes.where((b) => b.name.startsWith('Manga')),
    PixelTip.dither,
  ]) {
    final name = tip is PixelTip ? tip.label : (tip as LibraryBrush).name;
    final size = tip is PixelTip ? 1.0 : 18.0;
    test(
      '$name default closing seals repeated marks and review can cross a real opening',
      () async {
        final closed = outline(tip, size, open: false, round: false);
        expect(await closed.fillAt(128, 128, gap: 1), true);
        checkArea(closed);
        final open = outline(tip, size, open: true, round: false);
        final plan = open.prepareFill(
          128,
          128,
          paint,
          gap: open.suggestedFillGap(128, 128),
        )!;
        var questions = 0;
        await plan.prepareDrop((_, rect) async {
          questions++;
          expect(rect.center.dx, closeTo(128, 12));
          expect(rect.center.dy, closeTo(36, 14));
          return true;
        });
        expect(questions, 1);
        expect(plan.commit(), true);
        expect(open.read(1, 1), paint);
        expect(open.read(128, 128), paint);
      },
    );
  }
  test(
    'dither on the boundary stays transparent between dots and Off still leaks',
    () async {
      final doc = outline(PixelTip.dither, 1, open: false, round: false);
      expect(await doc.fillAt(128, 128, gap: 1), true);
      for (int x = 40; x < 216; x++)
        expect(doc.read(x, 36), x.isEven ? 0xff101010 : 0);
      doc.undo();
      expect(await doc.fillAt(128, 128, gap: 0), true);
      expect(doc.read(0, 0), paint);
    },
  );
  test(
    'two equal breaks in a solid divider remain separate questions',
    () async {
      final doc = Sketch(width: 128, height: 128)
        ..choosePixelTip(PixelTip.line)
        ..color = 0xff121212;
      for (final (x1, x2) in [(0, 54), (58, 66), (70, 127)]) {
        doc.start(Offset(x1.toDouble(), 64), 1, 0, 0);
        doc.extend(Offset(x2.toDouble(), 64), 1, 0, 0);
        doc.finish();
      }
      doc.color = paint;
      final plan = doc.prepareFill(
        20,
        40,
        paint,
        gap: doc.suggestedFillGap(20, 40),
      )!;
      final gaps = <Rect>[];
      await plan.prepareDrop((_, rect) async {
        gaps.add(rect);
        return false;
      });
      expect(gaps, hasLength(2));
      expect(plan.commit(), true);
      expect(doc.read(20, 90), 0);
    },
  );
}
