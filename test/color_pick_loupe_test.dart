import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/color_pick_loupe.dart';

void main() {
  testWidgets(
    'the lens magnifies neighboring canvas pixels and clears the finger near each edge',
    (t) async {
      const area = Size(300, 300);
      const blue = Color(0xff0044cc), red = Color(0xffcc3300);
      final boundary = GlobalKey();
      for (final at in [const Offset(150, 240), const Offset(22, 14)]) {
        await t.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: boundary,
                child: SizedBox.fromSize(
                  size: area,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: blue),
                      Positioned(
                        left: at.dx + 2,
                        top: at.dy - 8,
                        width: 5,
                        height: 16,
                        child: const ColoredBox(color: red),
                      ),
                      ColorPickLoupe(area: area, at: at, color: blue),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final lens = find.byType(RawMagnifier);
        final rect = t.getRect(lens);
        expect((Offset.zero & area).contains(rect.topLeft), isTrue);
        expect((Offset.zero & area).contains(rect.bottomRight), isTrue);
        expect(rect.contains(at), isFalse);
        expect(rect.center.dy > at.dy, at.dy < 30);
        final recorded = await t.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int rgb(int dx, int dy) =>
                data.getUint32(
                  4 *
                      ((rect.center.dy.round() + dy) * image.width +
                          rect.center.dx.round() +
                          dx),
                ) >>>
                8;
            return [rgb(-16, 12), rgb(20, 12)];
          } finally {
            image.dispose();
          }
        });
        expect(recorded, [0x0044cc, 0xcc3300]);
      }
    },
  );
}
