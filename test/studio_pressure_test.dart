import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

const color = 0xff883c65;
List<int> pixels(Sketch s) =>
    List.generate(256 * 256, (i) => s.read(i % 256, i ~/ 256));
int diff(List<int> a, List<int> b) {
  var count = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) count++;
  }
  return count;
}

Future<void> stylusTap(WidgetTester t, Offset p, double pressure) async {
  await t.sendEventToBinding(
    PointerDownEvent(
      pointer: 51,
      position: p,
      kind: ui.PointerDeviceKind.stylus,
      pressure: pressure,
      pressureMin: 0,
      pressureMax: 1,
    ),
  );
  await t.sendEventToBinding(
    PointerUpEvent(
      pointer: 51,
      position: p,
      kind: ui.PointerDeviceKind.stylus,
      timeStamp: const Duration(milliseconds: 20),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  for (final pressure in [.01, .5]) {
    testWidgets(
      'Studio pad matches wet brush on canvas at normalized pressure $pressure',
      (t) async {
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetDevicePixelRatio);
        final b = (await t.runAsync(paintTip))!
          ..size = 192
          ..minWidth = .01
          ..minOpacity = .01;
        List<int> ref(double p) {
          final s = Sketch(width: 256, height: 256)
            ..tool = DrawingTool.pen
            ..libraryBrush = b
            ..size = b.size
            ..color = color;
          s.start(const Offset(128, 128), p, 0, 0);
          if (b.stabilizationMs > 0) s.extend(const Offset(128, 128), p, 0, 0);
          s.finish();
          return pixels(s);
        }

        final low = ref(pressure), high = ref(pressure.clamp(.02, 1.0));
        if (pressure < .02) expect(diff(low, high), greaterThan(0));
        final v = CanvasSnapshot(t);
        await v.open(Sketch(width: 256, height: 256));
        final Sketch doc = v.paper.widget.doc;
        doc
          ..tool = DrawingTool.pen
          ..libraryBrush = b
          ..size = b.size
          ..color = color;
        await stylusTap(t, v.screen(128, 128), pressure);
        await v.settleInk();
        final editor = pixels(doc);
        await v.close();
        await t.pumpWidget(
          MaterialApp(
            home: Material(
              child: Center(
                child: SizedBox(
                  width: 256,
                  height: 304,
                  child: BrushTestPad(brush: b, revision: 1, color: color),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await stylusTap(t, t.getCenter(find.byType(StudioSurface)), pressure);
        final pad = pixels(
          t.widget<StudioSurface>(find.byType(StudioSurface)).doc,
        );
        expect(diff(editor, high), 0);
        expect(diff(pad, editor), 0);
      },
    );
  }
}
