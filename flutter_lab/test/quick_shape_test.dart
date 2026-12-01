import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/quick_shape.dart';
import 'package:ink_lab/shape_hold.dart';
import 'package:ink_lab/sketch.dart';

List<Offset> path(List<Offset> vertices) => [
  for (var i = 1; i < vertices.length; i++)
    for (var j = 0; j < 30; j++)
      Offset.lerp(vertices[i - 1], vertices[i], j / 30)!,
  vertices.last,
];
RevealPoint sample(Offset p, int i) => (
  point: p,
  pressure: .2 + i * .001,
  tilt: i * .001,
  direction: i * .002,
  speed: i.toDouble(),
  micros: i * 5000,
);

void main() {
  test('native recognition covers open, closed and rotated outlines', () {
    const a = Offset.zero, b = Offset(100, 0);
    expect(QuickShape.recognize(path([a, b]))!.kind, ShapeKind.line);
    expect(QuickShape.recognize(path([a, const Offset(50, 100), b])), isNull);
    expect(QuickShape.recognize(List.filled(100, a)), isNull);
    expect(
      QuickShape.recognize(
        path([a, b, const Offset(73, -20), b, const Offset(73, 20)]),
      )!.kind,
      ShapeKind.arrow,
    );
    expect(
      QuickShape.recognize(path([a, b, const Offset(50, 70), a]))!.kind,
      ShapeKind.triangle,
    );
    final square = QuickShape.recognize(
      path([a, b, const Offset(100, 95), const Offset(0, 95), a]),
    )!;
    expect(square.kind, ShapeKind.square);
    final exact = QuickShape.bounds(square.points);
    expect(exact.width, closeTo(exact.height, 1e-8));
    final rotated = path(
      [
        const Offset(50, 0),
        b,
        const Offset(100, 60),
        const Offset(0, 60),
        a,
        const Offset(50, 0),
      ],
    ).map((p) => Offset(p.dx * .8 - p.dy * .6, p.dx * .6 + p.dy * .8)).toList();
    expect(QuickShape.recognize(rotated)!.kind, ShapeKind.rectangle);
    for (final (x, kind) in [
      (100.0, ShapeKind.circle),
      (180.0, ShapeKind.ellipse),
    ]) {
      final s = QuickShape.recognize([
        for (var i = 0; i <= 180; i++)
          Offset(
            x * math.cos(i * math.pi / 90),
            100 * math.sin(i * math.pi / 90),
          ),
      ])!;
      expect(s.kind, kind);
      final adjusted = s.adjusted(const Offset(100, 0), const Offset(0, 200));
      expect(adjusted.points.first, adjusted.points.last);
      if (kind == ShapeKind.circle)
        for (final p in adjusted.points) {
          expect(p.distance, closeTo(200, .01));
        }
    }
    final line = QuickShape.recognize(path([a, b]))!;
    final reoriented = line.adjusted(
      const Offset(103, 2),
      const Offset(3, 202),
    );
    expect(reoriented.points.first, a);
    expect(
      (reoriented.points.last - const Offset(0, 200)).distance,
      lessThan(.001),
    );
    final arrow = line.withArrowhead();
    expect(
      QuickShape.bounds(arrow.points).top,
      -QuickShape.bounds(arrow.points).bottom,
    );
    final curve = QuickShape.elastic(path([a, const Offset(50, 60), b]))!;
    final bent = curve.adjusted(b, const Offset(130, 20));
    expect(bent.points.first, a);
    expect(bent.points.last, b);
    expect(bent.points[64] - curve.points[64], const Offset(30, 20));
  });

  testWidgets(
    'a hold preserves contact on open paths and averages closed contact across their seam',
    (t) async {
      List<RevealPoint>? fitted;
      final hold = ShapeHold((s) => fitted = s);
      final p = path(const [
        Offset.zero,
        Offset(60, 0),
        Offset(60, 60),
        Offset(0, 60),
        Offset.zero,
      ]);
      for (var i = 0; i < p.length; i++) {
        final point = sample(p[i], i);
        if (i == 0) {
          hold.begin(point, p[i], 1, elastic: false);
        } else {
          hold.sampleInput(point, p[i]);
        }
      }
      await t.pump(const Duration(milliseconds: 649));
      expect(fitted, isNull);
      await t.pump(const Duration(milliseconds: 1));
      expect(hold.fitted!.kind, ShapeKind.square);
      expect(fitted!.last.pressure, fitted!.first.pressure);
      expect(fitted!.first.pressure, closeTo(.26, .00001));
      expect(fitted!.first.tilt, closeTo(.06, .00001));
      expect(fitted!.every((s) => s.speed == 0), isTrue);
      expect(fitted!.last.micros, 600000);
      hold.clear();
      fitted = null;
      for (var i = 0; i <= 30; i++) {
        final point = sample(Offset(i * 4.0, 0), i);
        if (i == 0) {
          hold.begin(point, point.point, 1, elastic: false);
        } else {
          hold.sampleInput(point, point.point);
        }
      }
      await t.pump(const Duration(milliseconds: 650));
      expect(fitted!.first.pressure, .2);
      expect(fitted!.last.tilt, .03);
      hold.clear();
      fitted = null;
      final small = path(const [Offset.zero, Offset(8, 3)]);
      for (var i = 0; i < small.length; i++) {
        final point = sample(small[i], i);
        if (i == 0) {
          hold.begin(point, point.point, 1, elastic: false);
        } else {
          hold.sampleInput(point, point.point);
        }
      }
      await t.pump(const Duration(milliseconds: 650));
      expect(fitted, isNull);
      hold.clear();
    },
  );

  test(
    'adjusted provisional strokes preserve selection and recorded timing, cancel cleanly and undo once',
    () {
      final doc = Sketch(width: 120, height: 100)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 5;
      final filtered = path(const [
        Offset(5, 15),
        Offset(55, 16),
        Offset(110, 15),
      ]);
      final shape = QuickShape.recognize(filtered)!;
      final points = [
        for (var i = 0; i < shape.points.length; i++)
          sample(shape.points[i], i),
      ];
      doc
        ..selection = const Rect.fromLTWH(0, 0, 60, 90)
        ..start(filtered.first, 1, 0, 0);
      doc.replaceProvisionalStroke(points);
      expect(doc.read(30, 15), isNot(0));
      expect(doc.read(90, 15), 0);
      doc.cancel();
      expect(doc.read(30, 15), 0);
      expect(doc.undoCount, 0);
      doc
        ..start(filtered.first, 1, 0, 0)
        ..replaceProvisionalStroke(points)
        ..finish();
      expect(doc.read(30, 15), isNot(0));
      expect(doc.undoCount, 1);
      doc.undo();
      expect(doc.read(30, 15), 0);
      doc.redo();
      expect(doc.read(30, 15), isNot(0));
      doc
        ..addFrame()
        ..addFrame()
        ..selectFrame(0)
        ..armStrokeReveal(2, RecordingTiming.realTime);
      doc
        ..start(const Offset(5, 30), 1, 0, 0)
        ..replaceProvisionalStroke([
          for (var i = 0; i <= 100; i++)
            (
              point: Offset(5.0 + i, 30),
              pressure: 1.0,
              tilt: 0.0,
              direction: 0.0,
              speed: 0.0,
              micros: i * 5000,
            ),
        ])
        ..finish();
      doc.selectFrame(0);
      expect(doc.read(100, 30), 0);
      doc.selectFrame(2);
      expect(doc.read(100, 30), isNot(0));
    },
  );

  testWidgets(
    'stylus paints immediately, snaps after hold, accepts a second-finger arrow, commits once or cancels',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('tipstroke-held-shape');
      addTearDown(() => dir.deleteSync(recursive: true));
      await t.pumpWidget(
        MaterialApp(
          home: DrawingPage(
            sketchFile: File('${dir.path}/sketch'),
            brushDirectory: dir,
          ),
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (var i = 0; i < 100 && surface.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      final dynamic page = t.state(find.byType(DrawingPage));
      final Sketch doc = page.doc;
      final dynamic paper = t.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
      );
      final center = t.getCenter(surface), top = t.getTopLeft(surface);
      final a = center - const Offset(52, 0), b = center + const Offset(52, 0);
      final g = await t.createGesture(
        pointer: 61,
        kind: PointerDeviceKind.stylus,
      );
      await g.down(a);
      expect(doc.wetStroke, true);
      final Offset start = paper.logical(a - top);
      expect(doc.read(start.dx.round(), start.dy.round()), isNot(0));
      await g.moveTo(center + const Offset(0, 4));
      await g.moveTo(b);
      await t.pump(const Duration(milliseconds: 649));
      expect(paper.shapeHold.fitted, isNull);
      await t.pump(const Duration(milliseconds: 1));
      expect(paper.shapeHold.fitted.kind, ShapeKind.line);
      await g.moveTo(b + const Offset(0, -10));
      final modifier = await t.createGesture(
        pointer: 62,
        kind: PointerDeviceKind.touch,
      );
      await modifier.down(center + const Offset(30, 35));
      expect(paper.shapeHold.fitted.kind, ShapeKind.arrow);
      await modifier.up();
      expect(doc.wetStroke, true);
      await g.up();
      expect(doc.undoCount, 1);
      doc.undo();
      expect(doc.read(start.dx.round(), start.dy.round()), 0);
      await g.down(a);
      await g.moveTo(center);
      await g.moveTo(b);
      await t.pump(const Duration(milliseconds: 651));
      expect(paper.shapeHold.fitted.kind, ShapeKind.line);
      await g.cancel();
      expect(doc.undoCount, 0);
      expect(doc.read(start.dx.round(), start.dy.round()), 0);
      doc.aids.elasticLine = true;
      await g.down(a);
      await g.moveTo(center + const Offset(0, 20));
      await g.moveTo(b);
      await t.pump(const Duration(milliseconds: 651));
      expect(paper.shapeHold.fitted.kind, ShapeKind.curve);
      final QuickShape fit = paper.shapeHold.fitted;
      await g.moveTo(b + const Offset(0, 30));
      await t.pump();
      final Offset last = paper.logical(b - top);
      expect(doc.read(last.dx.floor(), last.dy.floor()), isNot(0));
      expect(fit.points.last, last);
      await g.up();
      expect(doc.undoCount, 1);
      doc.undo();
      // Magnetic ruler owns the stroke even when Elastic line is switched on.
      doc.aids.ruler = RulerMode.onePoint;
      await g.down(a);
      await g.moveTo(center);
      await g.moveTo(b);
      await t.pump(const Duration(milliseconds: 651));
      expect(paper.shapeHold.tracking, isFalse);
      await g.cancel();
      doc.aids.ruler = RulerMode.off;
      doc.aids.elasticLine = false;
      // A stationary finger keeps the user's existing tap-hold shortcut.
      final finger = await t.createGesture(
        pointer: 63,
        kind: PointerDeviceKind.touch,
      );
      await finger.down(a);
      await t.pump(const Duration(milliseconds: 660));
      expect(paper.shapeHold.fitted, isNull);
      expect(doc.wetStroke, false);
      await finger.up();
      for (var i = 0; i < 12; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump();
      }
    },
  );
}
