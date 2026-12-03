import 'dart:typed_data';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/tip_controls.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  Sketch ink(int width, int height) => Sketch(width: width, height: height)
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 5;
  test(
    'paint inside preserves soft alpha, overrides reference coverage, and skips empty tiles',
    () async {
      final s = ink(512, 512);
      s.setReferenceLayer(0, true); // The reference is empty.
      s.addLayer();
      final tile = Uint32List(Sketch.tilePixels)
        ..[50 * Sketch.tileSize + 127] = 0x80ff0000;
      final next = Uint32List(Sketch.tilePixels)
        ..[50 * Sketch.tileSize] = 0xffff0000;
      s.addImportedTiles(1, {1: tile, 2: next});
      s.resetHistory();
      s.color = 0xff0000ff;
      s.aids.paintInside = true;
      s.tipOpacity = .5;
      s.start(const Offset(256, 50), 1, 0, 0);
      s.extend(const Offset(256, 52), 1, 0, 0);
      s.finish();
      expect(
        s.read(255, 50),
        0x80800080,
        reason: 'soft edge stays half-transparent',
      );
      expect(s.read(256, 50) >>> 24, 255);
      expect(s.read(257, 50), 0);
      expect(s.undoCount, 1);
      s.undo();
      expect(s.read(255, 50), 0x80ff0000);
      s.aids.paintInside = false;
      s.start(const Offset(256, 50), 1, 0, 0);
      expect(s.finish(), false);
      s.aids.paintInside = true;
      s.tool = DrawingTool.eraser;
      s.start(const Offset(256, 50), 1, 0, 0);
      s.finish();
      expect(s.read(255, 50), 0);
    },
  );
  test(
    'mirror wheel clips each copy in document coordinates and commits only touched tiles in one edit',
    () {
      for (final copies in [2, 4, 6, 8, 12]) {
        final s = ink(4096, 4096);
        s.aids.mirrorCopies = copies;
        const p = Offset(3108, 2132);
        s.start(p, 1, 0, 0);
        s.extend(p + const Offset(8, 3), 1, 0, 0);
        s.finish();
        final points = s.brushAidCopies(p);
        expect(points.length, copies);
        for (final point in points) {
          expect(s.read(point.dx.floor(), point.dy.floor()), s.color);
        }
        if (copies == 2) expect(points.last, const Offset(988, 2132));
        expect(s.allocatedTileCount, lessThanOrEqualTo(copies * 2));
        expect(s.undoCount, 1);
        s.undo();
        expect(s.allocatedTileCount, 0);
        s.redo();
        expect(s.read(3108, 2132), s.color);
        s.undo();
        s.selection = const Rect.fromLTWH(3100, 2120, 20, 20);
        s.start(p, 1, 0, 0);
        s.finish();
        expect(s.allocatedTileCount, 1);
        s.undo();
        s.start(p, 1, 0, 0);
        s.cancel();
        expect(s.allocatedTileCount, 0);
      }
    },
  );
  test(
    'rulers wait four logical pixels, lock once, reset on lift and leave other tools independent',
    () {
      final s = ink(512, 512)..size = 2;
      s.aids.ruler = RulerMode.onePoint;
      s.aids.firstVanishing = const Offset(100, 100);
      const anchor = Offset(10, 10);
      s.start(anchor, 1, 0, 0, canvasScale: .5);
      s.extend(const Offset(16, 12), 1, 0, 0);
      expect(s.read(16, 12), 0);
      s.extend(const Offset(30, 28), 1, 0, 0);
      s.extend(const Offset(100, 18), 1, 0, 0);
      s.finish();
      expect(s.read(59, 59) >>> 24, greaterThan(160));
      expect(s.read(100, 18), 0);
      s.aids.ruler = RulerMode.twoPoint;
      s.aids.firstVanishing = const Offset(-100, 0);
      s.aids.secondVanishing = const Offset(100, 0);
      s.start(const Offset(20, 50), 1, 0, 0);
      s.extend(const Offset(21, 80), 1, 0, 0);
      s.finish();
      expect(s.read(20, 77), s.color);
      s.aids.ruler = RulerMode.off;
      s.start(anchor, 1, 0, 0);
      s.extend(const Offset(16, 12), 1, 0, 0);
      s.finish();
      expect(s.read(15, 12) >>> 24, greaterThan(0));
    },
  );
  test(
    'mirror center stays on paper while vanishing points can be placed beyond its edge',
    () {
      final a = BrushAids();
      const doc = Size(120, 80);
      expect(a.hasRuler, false);
      expect(a.mirrorCopies, 1);
      expect(a.paintInside, false);
      a.placing = AidPoint.mirrorCenter;
      a.place(const Offset(150, -20), doc);
      expect(a.center(doc), const Offset(120, 0));
      a.placing = AidPoint.secondVanishing;
      a.place(const Offset(200, -40), doc);
      expect(a.second(doc), const Offset(200, -40));
      expect(a.placing, isNull);
    },
  );
  testWidgets(
    'Drawing tools places a mirror center and the next contact draws both sides',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'tipstroke-brush-aids',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final sketchFile = File('${directory.path}/sketch');
      await tester.runAsync(
        () => SketchStore(sketchFile).save(Sketch(width: 128, height: 128)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: DrawingPage(sketchFile: sketchFile, brushDirectory: directory),
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (var i = 0; i < 80 && surface.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.longPress(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Brush aids'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Brush aids'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2 copies').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place mirror center'));
      await tester.pumpAndSettle();
      final doc = tester.widget<TipControls>(find.byType(TipControls)).doc;
      final bounds = tester.getRect(surface);
      final scale = (math.min(bounds.width, bounds.height) - 16) / 128;
      Offset screen(double x, double y) =>
          bounds.center + Offset(x - 64, y - 64) * scale;
      await tester.tapAt(screen(54, 64));
      await tester.pump();
      expect(doc.aids.center(doc.documentSize).dx, closeTo(54, .01));
      expect(doc.undoCount, 0);
      expect(doc.allocatedTileCount, 0);
      await tester.tapAt(screen(74, 64));
      await tester.pump();
      expect(doc.read(74, 64), doc.color);
      expect(doc.read(34, 64), doc.color);
      expect(doc.undoCount, 1);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
