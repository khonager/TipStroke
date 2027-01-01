import 'dart:math' as math;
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
      for (final dx in [30, 38, 44, 55, 57, 44, 38, 30]) {
        await drag.moveTo(handle.center + Offset(sign * dx, 86));
        await t.pumpAndSettle();
        final attached = dx < 56;
        expect(forming, attached ? findsOneWidget : findsNothing);
        if (attached) expect(t.getRect(window), handle);
        final frame = t.getRect(attached ? forming : window);
        final layer = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
        // Sample the actual composited result at fractional physical scale.
        const dpr = 2.625;
        final crop = Rect.fromLTWH(right ? 680 : 0, handle.center.dy - 32, 120, 192);
        final rgba = await t.runAsync(() async {
          final shot = await (layer.debugLayer! as OffsetLayer)
              .toImage(crop, pixelRatio: dpr);
          try {
            final stride = shot.width;
            final data = await shot.toByteData(format: ui.ImageByteFormat.rawRgba);
            return (Offset p) {
              final local = (p - crop.topLeft) * dpr;
              return data!.getUint32(4 * (local.dy.floor() * stride + local.dx.floor()));
            };
          } finally {
            shot.dispose();
          }
        });
        final centerColor = rgba!(frame.center);
        if (dx <= 38) {
          const tint = 0x789aaaff;
          expect(centerColor, tint);
          expect(rgba(handle.centerLeft + Offset(right ? handle.width - 2 : 2, 0)), tint);
          // Exercise both flanks, the rounded cap and intermediate arcs.
          final radius = (7 + math.sin(math.pi * (frame.width - 14) / 50) * 24)
              .clamp(0.0, frame.shortestSide / 2);
          final interior = RRect.fromRectAndRadius(frame, Radius.circular(radius)).deflate(1.5);
          for (var y = frame.top; y < frame.bottom; y += .5) {
            for (var x = frame.left; x < frame.right; x += .5) {
              final p = Offset(x, y);
              if (interior.contains(p) && rgba(p) != tint) {
                fail('Interior seam at $p, pull $dx: ${rgba(p).toRadixString(16)}');
              }
            }
          }
        } else if (dx == 44) {
          final red = centerColor >> 24;
          expect(red, right ? inExclusiveRange(120, 255) : inExclusiveRange(0, 120));
        } else {
          expect(centerColor, right ? 0xffffffff : 0x000000ff);
        }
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
