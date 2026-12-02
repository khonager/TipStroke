import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  for (final confirmation in ['canvas tap', 'Pen', 'Select', 'Cancel move']) {
    testWidgets(
      'a smudge floats between drags and completes on $confirmation',
      (tester) async {
        tester.view.physicalSize = const Size(420, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final dir = Directory.systemTemp.createTempSync('tipstroke-move-');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/sketch.bin');
        final seed = Sketch(width: 256, height: 256)
          ..setBackground(0xff242328, 1)
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..color = 0xff4b71af
          ..size = 6;
        seed.start(const Offset(120, 12), 1, 0, 0);
        seed.extend(const Offset(120, 235), 1, 0, 0);
        seed.finish();
        seed.color = 0xffe6e1d7;
        seed.size = 14;
        seed.start(const Offset(51, 110), 1, 0, 0);
        seed.finish();
        seed.tool = DrawingTool.smudge;
        seed.size = 20;
        seed.start(const Offset(51, 110), 1, 0, 0);
        seed.extend(const Offset(57, 120), 1, 0, 0);
        seed.finish();
        await tester.runAsync(() => SketchStore(file).save(seed));
        await tester.pumpWidget(
          MaterialApp(
            home: DrawingPage(sketchFile: file, brushDirectory: dir),
          ),
        );
        final surface = find.byKey(const ValueKey('drawing-surface'));
        for (int i = 0; i < 120 && surface.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.tap(find.text('Select'));
        await tester.pumpAndSettle();
        dynamic painter() => tester
            .widget<CustomPaint>(
              find
                  .descendant(of: surface, matching: find.byType(CustomPaint))
                  .first,
            )
            .painter;
        final doc = painter().doc as Sketch;
        Offset screen(double x, double y) {
          final p = painter();
          return tester.getTopLeft(surface) +
              (p.origin as Offset) +
              Offset(x, y) * (p.scale as double);
        }

        Future<void> drag(
          double from,
          double to, {
          double startY = 110,
          double endY = 110,
        }) async {
          final g = await tester.startGesture(
            screen(from, startY),
            kind: PointerDeviceKind.stylus,
          );
          await g.moveTo(screen(to, endY));
          await tester.pump();
          await g.up();
          await tester.pump();
        }

        await drag(36, 67, startY: 95, endY: 129);
        expect(doc.region, isNotNull);
        final pigment = doc.read(51, 110),
            underneath = doc.read(120, 110),
            before = doc.undoCount;
        await drag(51, 120);
        expect(doc.read(120, 110), Sketch.blend(underneath, pigment, 1));
        expect(doc.hasFloatingMove, isTrue);
        expect(doc.undoCount, before);
        await drag(120, 193);
        expect(doc.read(120, 110), underneath);
        expect(doc.read(193, 110), pigment);
        expect(doc.read(51, 110), 0);
        final committed = Sketch()..restoreFromDisk(doc.snapshotForDisk());
        expect(committed.read(51, 110), pigment);
        expect(committed.read(193, 110), 0);
        if (confirmation == 'canvas tap') {
          await tester.tapAt(screen(200, 40));
        } else if (confirmation == 'Cancel move') {
          await tester.tap(find.byTooltip('Cancel move'));
        } else {
          await tester.tap(find.text(confirmation));
        }
        await tester.pump();
        expect(doc.hasFloatingMove, isFalse);
        expect(doc.read(120, 110), underneath);
        if (confirmation == 'Cancel move') {
          expect(doc.undoCount, before);
          expect(doc.read(51, 110), pigment);
          expect(doc.read(193, 110), 0);
        } else {
          expect(doc.undoCount, before + 1);
          expect(doc.region, isNull);
          expect(doc.read(193, 110), pigment);
          doc.undo();
          expect(doc.read(51, 110), pigment);
          expect(doc.read(193, 110), 0);
        }
        for (int i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
      },
    );
  }
}
