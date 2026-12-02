import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_controls.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  void draw(Sketch doc) {
    doc.start(const Offset(15, 20), .8, .7, 0);
    doc.extend(const Offset(70, 20), .8, .7, 0);
    doc.extend(const Offset(15, 20), .8, .7, 0);
    doc.finish();
  }

  test(
    'a partial pen pass holds opacity across repeated samples, with pencil and tilt grain',
    () {
      for (final (tool, nib) in [
        (DrawingTool.pencil, InkNib.direct),
        ...InkNib.values.map((n) => (DrawingTool.pen, n)),
      ]) {
        int alphaAt(double opacity) {
          final doc = Sketch(width: 100, height: 64)
            ..tool = tool
            ..nib = nib
            ..tipOpacity = opacity;
          draw(doc);
          return doc.read(41, 20) >>> 24;
        }

        expect(alphaAt(.3), inInclusiveRange(1, 77), reason: '$tool $nib');
        expect(alphaAt(1), greaterThan(alphaAt(.3)));
      }
      final doc = Sketch(width: 100, height: 64)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct;
      draw(doc);
      doc.tool = DrawingTool.eraser;
      doc.tipOpacity = .25;
      draw(doc);
      expect(doc.read(41, 20) >>> 24, 191);
      draw(doc);
      expect(doc.read(41, 20) >>> 24, 143);
      doc.undo();
      expect(doc.read(41, 20) >>> 24, 191);
    },
  );
  test(
    'smudge opacity controls pigment transport independently of its strength',
    () {
      int carriedAlpha(double opacity) {
        final doc = Sketch(width: 90, height: 50)
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..size = 10;
        doc.start(const Offset(20, 20), 1, 0, 0);
        doc.finish();
        doc.tool = DrawingTool.smudge;
        doc.size = 18;
        doc.tipOpacity = opacity;
        doc.start(const Offset(20, 20), 1, 0, 0);
        doc.extend(const Offset(40, 20), 1, 0, 0);
        doc.finish();
        return doc.read(28, 20) >>> 24;
      }

      expect(carriedAlpha(.2), lessThan(carriedAlpha(1)));
    },
  );
  test(
    'each nib, tool and library tip retains size and opacity in the brush preferences',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-adjustments');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/brushes.json').writeAsStringSync('{"finger":true}');
      final prefs = await BrushPreferences.load(dir);
      final doc = Sketch()
        ..tips = prefs.tips
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..tipOpacity = .25
        ..changeTipSize(75);
      doc.nib = InkNib.tiltShading;
      expect(doc.tipOpacity, 1);
      expect(doc.preferredSize, 10);
      doc.tool = DrawingTool.eraser;
      doc.tipOpacity = .6;
      doc.changeTipSize(19);
      doc.tool = DrawingTool.pen;
      doc.libraryBrush = prefs.brushes.firstWhere((b) => b.id == 'ink-v1');
      doc.tipOpacity = .5;
      doc.changeTipSize(88);
      doc.start(const Offset(20, 20), 1, 0, 0);
      doc.finish();
      expect(doc.read(20, 20) >>> 24, 128);
      await prefs.save();
      final stored = await BrushPreferences.load(dir);
      doc.tips = stored.tips;
      doc.libraryBrush = null;
      doc.nib = InkNib.direct;
      expect((doc.preferredSize, doc.tipOpacity), (75, .25));
      doc.tool = DrawingTool.eraser;
      expect((doc.preferredSize, doc.tipOpacity), (19, .6));
      final tip = stored.brushes.firstWhere((b) => b.id == 'ink-v1');
      expect((tip.size, tip.opacity), (88, .5));
    },
  );
  test(
    'progressive cels retain the chosen stroke opacity across a tile boundary',
    () {
      final s = Sketch(width: 300, height: 64)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..tipOpacity = .25;
      s.addFrame();
      s.addFrame();
      s.selectFrame(0);
      final points = [
        for (final (x, time) in [(10.0, 0), (265.0, 600000)])
          (
            point: Offset(x, 20),
            pressure: 1.0,
            tilt: 0.0,
            direction: 0.0,
            micros: time,
            speed: 0.0,
          ),
      ];
      expect(
        s.recordStrokeReveal(points, 0, 2, RecordingTiming.fitRange),
        isTrue,
      );
      for (var i = 0; i < 3; i++) {
        s.selectFrame(i);
        expect(s.read(15, 20) >>> 24, 64);
      }
      expect(s.read(261, 20) >>> 24, 64);
    },
  );
  for (final tablet in [true, false]) {
    testWidgets(
      'size and opacity adjust on ${tablet ? 'compact tablet tracks' : 'the compact phone sheet'}',
      (tester) async {
        final doc = Sketch()
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct;
        var finished = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, refresh) => TipControls(
                  doc: doc,
                  vertical: tablet,
                  onChanged: () => refresh(() {}),
                  onFinished: () => finished++,
                ),
              ),
            ),
          ),
        );
        if (!tablet) {
          expect(find.byType(Slider), findsNothing);
          await tester.tap(find.text('10 px · 100%'));
          await tester.pumpAndSettle();
        }
        final size = find.byKey(const ValueKey('tip-Size'));
        final opacity = find.byKey(const ValueKey('tip-Opacity'));
        final sizeRect = tester.getRect(size),
            opacityRect = tester.getRect(opacity);
        if (tablet) {
          expect(sizeRect.height, closeTo(opacityRect.height, .001));
          expect(sizeRect.right, lessThanOrEqualTo(opacityRect.left));
          expect(sizeRect.height, lessThan(150));
          expect(sizeRect.height, greaterThan(sizeRect.width));
        }
        await tester.tapAt(opacityRect.center);
        await tester.pump();
        expect(doc.tipOpacity, inInclusiveRange(.51, .54));
        await tester.tapAt(sizeRect.center);
        await tester.pump();
        expect(doc.size, greaterThan(20));
        final firstSize = doc.size, firstOpacity = doc.tipOpacity;
        await tester.tap(find.byTooltip('Increase size'));
        await tester.pump();
        await tester.tap(find.byTooltip('Decrease opacity'));
        await tester.pump();
        expect(doc.size, firstSize + 1);
        expect(doc.tipOpacity, closeTo(firstOpacity - .01, 1e-8));
        expect(finished, 4);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
