import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_preview.dart';

void main() {
  for (final right in [false, true]) {
    testWidgets('diagonal pull stays joined and reverses on the ${right ? "right" : "left"}', (t) async {
      final boundary = GlobalKey();
      final sign = right ? -1.0 : 1.0;
      final bg = right ? Colors.black : Colors.white;
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: right),
          child: RepaintBoundary(
            key: boundary,
            child: ColoredBox(
              color: bg,
              child: PreviewWindow(
                aspectRatio: .6,
                ink: const Color(0xff789aaa),
                artwork: ColoredBox(color: right ? Colors.white : Colors.black),
                onRemove: () => fail('unexpected dismissal'),
              ),
            ),
          ),
        ),
      ));
      final window = find.byKey(const ValueKey('canvas-preview-window'));
      final forming = find.byKey(const ValueKey('canvas-preview-forming'));
      await t.drag(window, Offset(-sign * 820, 0));
      await t.pumpAndSettle();
      final handle = t.getRect(window);
      final drag = await t.startGesture(handle.center);
      for (final dx in [38, 44, 55, 57, 44]) {
        await drag.moveTo(handle.center + Offset(sign * dx, 86));
        await t.pumpAndSettle();
        final attached = dx < 56;
        expect(forming, attached ? findsOneWidget : findsNothing);
        if (attached) expect(t.getRect(window), handle);
        final frame = t.getRect(attached ? forming : window);
        final layer = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final pixels = await t.runAsync(() async {
          final image = await layer.toImage();
          try {
            return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
        bool colored(int x, int y) =>
            (pixels![4 * (800 * y + x)] - (right ? 0 : 255)).abs() > 12;
        final y = handle.center.dy.floor();
        if (dx != 55) expect(colored(right ? 798 : 1, y), attached);
        expect(colored(frame.center.dx.floor(), frame.center.dy.floor()), isTrue);
        if (attached && dx < 55) {
          // Follow the connected silhouette row by row through the diagonal
          // neck. A separate floating bead leaves an empty scanline here.
          for (var row = y; row <= frame.center.dy.floor(); row++) {
            expect(Iterable.generate(96).any((x) => colored(right ? 799 - x : x, row)),
                isTrue, reason: 'gap at row $row, pull $dx');
          }
        }
      }
      await drag.cancel();
      await t.pumpAndSettle();
      expect(t.getRect(window), handle);
    });
  }
}
