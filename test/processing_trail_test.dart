import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/processing_trail.dart';
import 'package:ink_lab/sketch.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;
import 'wet_paint_test.dart' show paintTip, stripe;

void main() {
  testWidgets('a burst over the queue bound still commits every corner once', (
    t,
  ) async {
    final tip = (await t.runAsync(paintTip))!;
    final doc = stripe(), expected = stripe();
    for (final s in [doc, expected]) {
      s
        ..libraryBrush = tip
        ..size = 10
        ..start(const Offset(3, 31), .8, 0, 0, colorSeed: 7);
    }
    final trail = ProcessingTrail(() {}, budgetMicros: 0);
    for (int i = 1; i <= 48; i++) {
      final p = Offset(3 + i * 7.0, i.isOdd ? 56 : 31);
      final speed = i * 35.0;
      expected
        ..strokeSpeed = speed
        ..extend(p, .8, 0, 0);
      trail.add(doc, (
        point: p,
        pressure: .8,
        tilt: 0.0,
        direction: 0.0,
        speed: speed,
        micros: i,
      ));
      if (i == 3) await t.pump();
    }
    trail.finish();
    doc.finish();
    expected.finish();
    await t.pump();
    expect(pixels(doc), pixels(expected));
    expect(doc.undoCount, expected.undoCount);
  });

  testWidgets(
    'interrupted wet dual preserves stamp phase, pressure, speed and undo',
    (t) async {
      final tip = (await t.runAsync(paintTip))!;
      tip
        ..secondary = (await t.runAsync(() => roundStamp(15, .33)))!
        ..independentMask = true;
      tip.dynamics!.values.addAll({
        'speedSpacing': .4,
        'spacingJitter': .2,
        'speedOpacity': .7,
        'wetVariation': .2,
      });
      final doc = stripe(), expected = stripe();
      for (final s in [doc, expected]) {
        s
          ..libraryBrush = tip
          ..size = 20
          ..color = 0xffdd1030
          ..start(const Offset(20, 20), .2, 0, 0, colorSeed: 4);
      }
      final trail = ProcessingTrail(() {}, budgetMicros: 0);
      final points = <RevealPoint>[
        (
          point: const Offset(144, 69),
          pressure: .9,
          tilt: .7,
          direction: .3,
          speed: 1500,
          micros: 2,
        ),
        (
          point: const Offset(244, 25),
          pressure: .6,
          tilt: .4,
          direction: .1,
          speed: 500,
          micros: 5,
        ),
        (
          point: const Offset(262, 27),
          pressure: .6,
          tilt: .4,
          direction: .1,
          speed: 500,
          micros: 6,
        ),
      ];
      for (final p in points) {
        expected
          ..strokeSpeed = p.speed
          ..extend(p.point, p.pressure, p.tilt, p.direction);
      }
      expected.finish();
      trail.add(doc, points.first);
      await t.pump();
      expect(doc.hasPendingStamps, isTrue);
      expect(doc.wetEndpoint!.dx, inExclusiveRange(20, 144));
      trail.add(doc, points[1]);
      int commits = 0;
      trail.release(() {
        commits++;
        doc.finish();
      }, endpoint: points.last);
      for (int n = 0; n < 200 && trail.pending; n++) {
        await t.pump();
      }
      expect(commits, 1);
      expect(pixels(doc), pixels(expected));
      final edit = doc.editLastStroke()!;
      final future = edit.preview();
      await t.pumpAndSettle();
      expect(await future, isTrue);
      expect(pixels(doc), pixels(expected));
      edit.cancel();
      doc.undo();
      expect(pixels(doc), pixels(stripe()));
      doc.redo();
      expect(pixels(doc), pixels(expected));
    },
  );

  testWidgets(
    'new contact cannot inherit a partial segment or deferred commit',
    (t) async {
      final tip = (await t.runAsync(paintTip))!;
      final s = stripe(blue: 0)
        ..libraryBrush = tip
        ..size = 16
        ..start(const Offset(8, 20), 1, 0, 0);
      final trail = ProcessingTrail(() {}, budgetMicros: 0);
      const sample = (
        point: Offset(208, 20),
        pressure: 1.0,
        tilt: 0.0,
        direction: 0.0,
        speed: 500.0,
        micros: 2,
      );
      trail.add(s, sample);
      await t.pump();
      expect(s.hasPendingStamps, true);
      trail.release(() => fail('stale callback'));
      s
        ..cancel()
        ..start(const Offset(4, 64), 1, 0, 0);
      await t.pump();
      expect(trail.pending, false);
      expect(s.read(10, 20), 0);
      expect(s.wetEndpoint, const Offset(4, 64));
      trail.add(s, sample);
      await t.pump();
      int commits = 0;
      trail.release(() {
        commits++;
        s.finish();
      });
      trail.finish();
      await t.pump();
      expect(commits, 1);
      expect(s.wetStroke, false);
    },
  );

  testWidgets(
    'pending ink drains in order, flushes on lift and cancels cleanly',
    (t) async {
      final doc = Sketch(width: 128, height: 128)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 4;
      int repaints = 0;
      final trail = ProcessingTrail(() => repaints++, budgetMicros: 0);
      void move(double x, double y) => trail.add(doc, (
        point: Offset(x, y),
        pressure: 1,
        tilt: 0,
        direction: 0,
        speed: x,
        micros: 0,
      ));
      doc.start(const Offset(20, 20), 1, 0, 0);
      move(40, 20);
      move(40, 60);
      expect(doc.read(40, 20), 0);
      await t.pump();
      expect(repaints, 1);
      expect(doc.read(40, 20), doc.color);
      expect(doc.read(40, 60), 0);
      trail.finish();
      expect(doc.read(40, 60), doc.color);
      expect(doc.read(30, 40), 0);
      doc.finish();
      expect(doc.undoCount, 1);
      doc.start(const Offset(10, 80), 1, 0, 0);
      for (var i = 1; i <= 8; i++) {
        move(10 + 10.0 * i, 80);
      }
      expect(doc.wetEndpoint, const Offset(50, 80));
      trail.clear();
      doc.cancel();
      doc.start(const Offset(12, 110), 1, 0, 0);
      await t.pump();
      expect(doc.wetEndpoint, const Offset(12, 110));
      expect(doc.read(40, 80), 0);
      expect(repaints, 1);
      doc.cancel();
    },
  );
}
