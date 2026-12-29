import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stroke_filter.dart';

import 'support/canvas_snapshot.dart';

void main() {
  test('tilt history resets on contact and rejects invalid angles', () {
    final filter = PencilTiltFilter();
    expect(filter.start(1), 0);
    expect(filter.sample(1), 0);
    expect(filter.sample(1), 1);
    expect(filter.start(1), 0);
    for (final angle in [double.nan, double.infinity, 2.0, -1.0]) {
      expect(filter.sample(angle), 0);
      expect(filter.sample(1), 0);
      expect(filter.sample(1), 0);
    }
    expect(filter.sample(1), 1);
    expect(filter.sample(.02), .02);
  });


  testWidgets('Pencil rejects brief tilt spikes but sustained tilt shades', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 128));
    final pencil = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ).singleWhere((b) => b.id == 'pencil-v1')..stabilization = 0;
    final doc = view.paper.widget.doc as Sketch;
    doc
      ..tool = DrawingTool.pen
      ..libraryBrush = pencil
      ..changeTipSize(24);
    const kind = PointerDeviceKind.stylus;
    const id = 51;
    await t.sendEventToBinding(
      PointerDownEvent(
        pointer: id,
        kind: kind,
        tilt: 1.3,
        position: view.screen(30, 64),
      ),
    );
    var tick = 0;
    Future<void> move(double x, double tilt) async {
      await t.sendEventToBinding(
        PointerMoveEvent(
          pointer: id,
          kind: kind,
          tilt: tilt,
          position: view.screen(x, 64),
          timeStamp: Duration(milliseconds: ++tick * 8),
        ),
      );
    }

    await move(40, .04);
    await move(55, .05);
    await move(70, 1.3);
    await move(80, 1.1);
    await move(90, .03);
    await move(110, .04);
    await move(122, 1.1);
    await move(134, 1.1);
    await move(146, 1.1);
    await move(165, 1.1);
    await move(180, .03);
    await move(210, .04);
    await t.sendEventToBinding(
      PointerUpEvent(pointer: id, kind: kind, position: view.screen(210, 64)),
    );
    await t.pump();
    int span(int x) => [
      for (int y = 0; y < 128; y++)
        if (doc.read(x, y) >>> 24 != 0) y,
    ].length;
    expect(span(30), inInclusiveRange(1, 6), reason: 'contact spike');
    expect(span(75), inInclusiveRange(1, 6), reason: 'two bad samples');
    expect(span(155), greaterThan(15), reason: 'deliberate shading');
    expect(span(205), inInclusiveRange(1, 6), reason: 'back on the point');
    await view.close();
  });
}
