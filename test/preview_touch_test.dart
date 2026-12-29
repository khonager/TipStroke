import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets(
    'phone preview pinch and corner drags stay separate from the camera',
    (t) async {
      final view = CanvasSnapshot(t);
      final seed = Sketch(width: 256, height: 256);
      await view.open(seed);
      const phone = Size(360, 780);
      await t.binding.setSurfaceSize(phone);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      final item = find.text('Canvas preview');
      await t.ensureVisible(item);
      await t.tap(item);
      await t.pumpAndSettle();
      final window = find.byKey(const ValueKey('canvas-preview-window'));
      Rect rect() => t.getRect(window);
      final zoom = view.paper.zoom as double;
      final origin = view.paper.origin as Offset;
      final doc = view.paper.widget.doc as Sketch;
      final history = doc.undoCount;
      final first = rect();
      final corner = await t.startGesture(
        first.bottomRight - const Offset(22, 22),
      );
      await corner.moveBy(const Offset(9, 0));
      await t.pumpAndSettle();
      expect(rect().width, closeTo(first.width + 9, .01));
      await corner.moveBy(const Offset(450, 0));
      await corner.up();
      await t.pumpAndSettle();
      final full = rect();
      expect(full.width, 336);
      final hold = await t.startGesture(full.center);
      await t.pump(const Duration(seconds: 2));
      await hold.up();
      await t.pumpAndSettle();
      expect(rect(), full);
      final slide = await t.startGesture(full.center);
      await slide.moveBy(const Offset(24, 70));
      await slide.up();
      await t.pumpAndSettle();
      expect(rect().width, full.width);
      expect(rect().top, greaterThan(full.top));
      final center = rect().center;
      final a = await t.startGesture(center - const Offset(100, 0));
      final b = await t.startGesture(center + const Offset(100, 0));
      await a.moveBy(const Offset(50, 0));
      await b.moveBy(const Offset(-50, 0));
      await t.pumpAndSettle();
      expect(rect().width, closeTo(full.width / 2, .01));
      await a.moveBy(const Offset(-25, 0));
      await t.pumpAndSettle();
      final grown = rect();
      expect(grown.width, closeTo(full.width * .625, .01));
      await a.up();
      await b.moveBy(const Offset(300, 0));
      await b.up();
      await t.pumpAndSettle();
      expect(rect(), grown);
      await t.drag(window, const Offset(-32, 50));
      await t.pumpAndSettle();
      expect(rect().left, lessThan(grown.left));
      expect(view.paper.zoom, zoom);
      expect(view.paper.origin, origin);
      expect(doc.undoCount, history);
      await t.drag(window, const Offset(-250, 0));
      await t.pumpAndSettle();
      final tab = rect();
      expect(tab.width, 64);
      final pull = await t.startGesture(tab.center);
      await pull.moveBy(const Offset(140, 0));
      await t.pumpAndSettle();
      final chosen = rect();
      expect(chosen.width, inExclusiveRange(120, 200));
      await pull.up();
      await t.pumpAndSettle();
      expect(rect(), chosen);
      final left = await t.startGesture(chosen.center - const Offset(30, 0));
      final right = await t.startGesture(chosen.center + const Offset(30, 0));
      await right.moveBy(const Offset(145, 0));
      await t.pumpAndSettle();
      final maximum = rect();
      expect(maximum.width, full.width);
      await right.up();
      await t.pump(const Duration(seconds: 1));
      await left.moveBy(const Offset(-12, 1));
      await left.up();
      await t.pumpAndSettle();
      expect(rect(), maximum);
      await t.drag(window, const Offset(-90, 0));
      await t.pumpAndSettle();
      expect(rect().width, tab.width);
      await t.drag(window, const Offset(140, 0));
      await t.pumpAndSettle();
      expect(rect().width, chosen.width);
      final restored = rect();
      final c = await t.startGesture(const Offset(120, 510));
      final d = await t.startGesture(const Offset(230, 510));
      await c.moveBy(const Offset(-45, 0));
      await d.moveBy(const Offset(45, 0));
      await t.pump(const Duration(milliseconds: 350));
      await c.up();
      await d.up();
      await t.pumpAndSettle();
      expect(view.paper.zoom, greaterThan(zoom));
      expect(rect(), restored);
      expect(doc.undoCount, history);
      for (final size in [
        const Size(780, 360),
        const Size(1024, 768),
        const Size(768, 1024),
        phone,
      ]) {
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        expect(rect().intersect(Offset.zero & size), rect());
        expect(window.hitTestable(at: const Alignment(.9, .9)), findsOneWidget);
        expect(
          window.hitTestable(at: const Alignment(-.9, -.9)),
          findsOneWidget,
        );
      }
      await view.close();
    },
  );
}
