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
      // Invert the easing curve to sample the actual surface transition.
      double at(double blend) {
        double lo = 0, hi = 1;
        for (int i = 0; i < 16; i++) {
          final mid = (lo + hi) / 2;
          if (Curves.easeInOut.transform(mid) < blend) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        return 56 * (.70 + .17 * hi);
      }

      final steps = <double>[30, 38, at(.1), at(.5), 44, at(.9), 48.7, 49, 52, 55, 55.9];
      for (final dx in [...steps, 57.0, ...steps.reversed]) {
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
        if (dx < 48.72) {
          final tint = centerColor;
          if (dx <= 38) expect(tint, 0x789aaaff);
          if (dx > 38) expect(tint >> 24, inInclusiveRange(69, 119));
          // Once subpixel, the tether has no solid interior to sample.
          if (dx < 48) {
            expect(rgba(handle.centerLeft + Offset(right ? handle.width - .5 : .5, 0)),
                tint, reason: 'different neck and frame at pull $dx');
          }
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
        } else if (dx < 55) {
          final red = centerColor >> 24;
          expect(red, right ? inInclusiveRange(69, 254) : inInclusiveRange(1, 69));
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
        if (dx < 46 || dx >= 49) expect(colored(right ? 798 : 1, y), dx < 46);
        expect(colored(frame.center.dx.floor(), frame.center.dy.floor()), isTrue);
        if (dx < 46) {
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
