import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/size_camera.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  test('farthest corner, reversal, hysteresis and zoom limits', () {
    DiameterAssist start(Offset anchor) => DiameterAssist((
      tip: 'ink', width: 40.0, scale: 1.0, minimum: .08, maximum: 256.0,
      anchor: anchor, world: Offset.zero, bounds: const Rect.fromLTWH(0, 0, 360, 720),
      angle: .7,
    ));
    final a = start(const Offset(180, 360));
    expect(a.target(1), 12);
    expect(a.target(10), 1.2);
    expect(a.target(12), 1);
    expect(a.target(10), 1);
    expect(a.target(500), 1);
    expect(a.target(804), 1);
    expect(a.target(900), inExclusiveRange(.83, .85));
    expect(a.target(800), lessThan(1));
    expect(a.target(500), 1);
    expect(a.target(65536), .08);
    expect(a.target(.00001), 256);
    expect(start(const Offset(12, 12)).target(900), 1);
  });

  testWidgets('Pixel size rail follows a rotated anchor and stops on release', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256), inkGroup: true);
    await t.binding.setSurfaceSize(const Size(360, 720));
    await t.pumpAndSettle();
    final p = view.paper;
    final doc = p.widget.doc as Sketch;
    final double initial = p.zoom;
    await t.longPress(find.byKey(const ValueKey('tip-button-category:Inking')));
    await t.pumpAndSettle();
    expect(p.zoom, initial);
    p.rotation = .45;
    await t.binding.setSurfaceSize(const Size(360, 721));
    await t.pumpAndSettle();
    final Offset center = p.area.center(Offset.zero);
    final Offset anchor = p.logical(center);
    final rail = t.getRect(find.byKey(const ValueKey('tip-Size')));
    final finger = await t.startGesture(rail.center);
    await finger.moveBy(const Offset(-400, 0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 220));
    expect(doc.size, 1);
    expect(p.zoom, greaterThan(initial));
    expect((p.logical(center) - anchor).distance, lessThan(.001));
    expect(p.base * p.zoom, closeTo(12, .001));
    // CAPTURE_PIXEL
    await finger.moveBy(Offset(rail.width * .35, 0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 220));
    expect(p.zoom, closeTo(initial, .001));
    await finger.moveBy(const Offset(600, 0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 70));
    final double held = p.zoom;
    expect(held, lessThan(initial));
    await finger.up();
    await t.pumpAndSettle();
    expect(p.zoom, held);
    expect(doc.undoCount, 0);
    doc.tips.useScreenSize = true;
    final fixed = await t.startGesture(rail.center);
    await fixed.moveBy(const Offset(-400, 0));
    await t.pumpAndSettle();
    await fixed.cancel();
    expect(p.zoom, held);
    await view.close();
  });
}
