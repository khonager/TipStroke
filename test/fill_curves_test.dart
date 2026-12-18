import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

const ink = 0xff232323;
Sketch oval({required bool open, double offset = 0}) {
  final brush = LibraryBrush.parse(
    File('assets/brushes/android_presets.json').readAsStringSync(),
  ).singleWhere((b) => b.name == 'Ink');
  final doc = Sketch(width: 384, height: 480)
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..color = ink
    ..size = 8;
  for (int i = 0; i <= 360; i++) {
    final t = i * math.pi / 180;
    final lift = open ? math.max(0.0, 1 - i / 55) : 0.0;
    final p = Offset(
      192 - 156 * math.sin(t) + offset * lift,
      240 - 190 * math.cos(t) - 44 * lift,
    );
    if (i == 0) {
      doc.start(p, 1, 0, 0);
    } else {
      doc.extend(p, 1, 0, 0);
    }
  }
  doc.finish();
  return doc;
}

void main() {
  for (final open in [true, false]) {
    for (final review in [true, false]) {
      test('Ink oval at 64 px, open=$open, review=$review', () async {
        final doc = oval(open: open);
        final before = doc.undoCount;
        // A manually closed, zero-gap fill is the reference everywhere
        // except the closing stroke itself.
        final reference = oval(open: open);
        if (open) {
          reference.start(const Offset(192, 6), 1, 0, 0);
          reference.extend(const Offset(192, 50), 1, 0, 0);
          reference.finish();
        }
        expect(await reference.fillAt(192, 240), true);
        if (review) {
          final plan = doc.prepareFill(192, 240, ink, gap: 64)!;
          final gaps = <Rect>[];
          await plan.prepareDrop((fill, rect) async {
            expect(doc.read(192, 240), 0);
            expect(fill.reviewBridge, isNotNull);
            gaps.add(rect);
            return false;
          });
          expect(gaps, hasLength(open ? 1 : 0));
          expect(plan.commit(), true);
        } else {
          expect(
            await doc.beginEditableFill(192, 240, gap: 64)!.finish(),
            true,
          );
        }
        // Check the whole curve, including the eight wedges that closing
        // used to leave between an otherwise solid fill and the outline.
        for (var y = 0; y < 480; y++)
          for (var x = 0; x < 384; x++) {
            final r =
                math.pow((x - 192) / 156, 2) + math.pow((y - 240) / 190, 2);
            if (r < 1 && doc.read(x, y) != ink) fail('missed $x,$y');
            if (open && y < 60 && (x - 192).abs() <= 10) continue;
            if (doc.read(x, y) != reference.read(x, y))
              fail('different edge at $x,$y');
          }
        if (open) {
          expect(doc.read(180, 30), ink);
          expect(doc.read(200, 30), 0);
        }
        expect(doc.undoCount, before + 1);
        doc.undo();
        expect(doc.read(192, 240), 0);
        expect(doc.read(192, 430), ink);
      });
    }
  }
  test(
    'offset tips can be crossed or closed without painting a permanent bridge',
    () async {
      final doc = oval(open: true, offset: 24);
      for (final cross in [false, true]) {
        final gap = doc.suggestedFillGap(192, 240);
        expect(gap, greaterThanOrEqualTo(44));
        final plan = doc.prepareFill(192, 240, ink, gap: gap)!;
        plan.previewWhileReviewing(() {});
        var count = 0;
        await plan.prepareDrop((fill, opening) async {
          count++;
          final visible = doc.compositeTile(1, showPhotoPreview: true)!;
          expect(visible[30 * 128 + 190 - 128], ink);
          expect(visible[30 * 128 + 230 - 128], 0);
          expect(doc.read(190, 30), 0);
          expect(opening.center.dx, closeTo(204, 6));
          expect(opening.center.dy, closeTo(28, 6));
          return cross;
        });
        expect(count, 1);
        expect(plan.commit(), true);
        expect(doc.read(190, 30), ink);
        expect(doc.read(230, 30), cross ? ink : 0);
        expect(doc.read(0, 0), cross ? ink : 0);
        doc.undo();
        expect(doc.read(190, 30), 0);
      }
    },
  );
}
