import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('a closed polygon can move directly with the panel hidden', (t) async {
    final view = CanvasSnapshot(t);
    final seed = Sketch(width: 256, height: 256)
      ..tool = DrawingTool.pen
      ..size = 12;
    seed.start(const Offset(90, 100), 1, 0, 0);
    seed.finish();
    await view.open(seed);
    final select = find.byKey(const ValueKey('dock-select'));
    await t.tap(select);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Selection shape'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckedPopupMenuItem<SelectionShape>, 'Polygon'));
    await t.pumpAndSettle();
    for (final (x, y) in [(60.0, 70.0), (120.0, 70.0), (90.0, 150.0), (60.0, 70.0)]) {
      await t.tapAt(view.screen(x, y));
      await t.pump();
    }
    final doc = view.paper.widget.doc as Sketch;
    expect(doc.region!.contains(90, 100), isTrue);
    expect(find.text('Modify'), findsOneWidget);
    await t.tap(select);
    await t.pumpAndSettle();
    expect(find.text('Modify'), findsNothing);
    final drag = await t.startGesture(view.screen(90, 100));
    await drag.moveTo(view.screen(130, 100));
    await drag.up();
    await t.pump();
    expect(doc.hasFloatingMove, isTrue);
    expect(doc.read(130, 100), isNot(0));
    await t.tap(select);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Cancel move'));
    await t.pumpAndSettle();
    expect(doc.read(90, 100), isNot(0));
    expect(doc.read(130, 100), 0);
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    expect(doc.layerCount, 2);
    expect(doc.read(90, 100), isNot(0));
    await view.close();
  });

  for (final liftFirst in [true, false]) {
    testWidgets('pinch transforms only a moving selection, liftFirst=$liftFirst', (t) async {
      final view = CanvasSnapshot(t);
      final seed = Sketch(width: 256, height: 256)
        ..tool = DrawingTool.pen
        ..size = 12;
      seed.start(const Offset(90, 100), 1, 0, 0);
      seed.finish();
      await view.open(seed);
      final select = find.byKey(const ValueKey('dock-select'));
      await t.tap(select);
      await t.pumpAndSettle();
      await t.tap(select);
      await t.pumpAndSettle();
      final paper = view.paper;
      final doc = paper.widget.doc as Sketch;
      final outline = await t.startGesture(view.screen(70, 80));
      await outline.moveTo(view.screen(110, 120));
      await outline.up();
      await t.pump();
      expect(doc.region, isNotNull);
      final zoom = paper.zoom;
      final angle = paper.rotation;
      final first = await t.startGesture(view.screen(90, 100));
      await first.moveTo(view.screen(110, 100));
      final second = await t.startGesture(view.screen(140, 100));
      await second.moveTo(view.screen(110, 160));
      await t.pump();
      expect(doc.floatingPose!.scale, closeTo(2, .001));
      expect(doc.floatingPose!.degrees, closeTo(90, .001));
      expect(doc.read(110, 100), isNot(0));
      expect(paper.zoom, zoom);
      expect(paper.rotation, angle);
      await (liftFirst ? first : second).up();
      final remaining = liftFirst ? second : first;
      await remaining.moveBy(view.screen(10, 0) - view.screen(0, 0));
      await remaining.up();
      await t.pump();
      expect(doc.read(120, 100), isNot(0));
      final pose = doc.floatingPose;
      final left = await t.startGesture(view.screen(120, 100));
      final right = await t.startGesture(view.screen(145, 100));
      await right.moveTo(view.screen(180, 110));
      await left.up();
      await right.up();
      await t.pumpAndSettle();
      expect(paper.zoom, greaterThan(zoom as double));
      expect(doc.floatingPose, same(pose));
      await t.tap(select);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Place selection'));
      await t.pump();
      doc.undo();
      expect(doc.read(90, 100), isNot(0));
      expect(doc.read(120, 100), 0);
      await view.close();
    });
  }
  for (final confirmation in ['canvas tap', 'Ink', 'Select', 'Cancel move']) {
    testWidgets(
      'a smudge floats between drags and completes on $confirmation',
      (tester) async {
        rootBundle.evict('assets/brushes/android_presets.json');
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
        final ink = find.byKey(const ValueKey('tip-button-ink-v1'));
        for (int i = 0; i < 120 && (surface.evaluate().isEmpty ||
            confirmation == 'Ink' && ink.evaluate().isEmpty); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.tap(find.byKey(const ValueKey('dock-select')));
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
        } else if (confirmation == 'Ink') {
          await tester.longPress(ink);
        } else if (confirmation == 'Cancel move') {
          await tester.tap(find.byTooltip('Cancel move'));
        } else {
          final select = find.byKey(const ValueKey('dock-select'));
          await tester.tap(select);
          await tester.pumpAndSettle();
          expect(find.byTooltip('Place selection'), findsNothing);
          expect(doc.tool, DrawingTool.select);
          expect(doc.hasFloatingMove, isTrue);
          await tester.tap(select);
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Place selection'));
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
  testWidgets(
    'moving smudged paint on two layers restores crossed artwork on screen and after reopen',
    (t) async {
      final doc = Sketch(width: 256, height: 256)
        ..setBackground(0xff242328, 1)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 8
        ..color = 0xff4b71af;
      doc.start(const Offset(120, 40), 1, 0, 0);
      doc.extend(const Offset(120, 175), 1, 0, 0);
      doc.finish();
      doc.addLayer();
      doc.color = 0xffe6e1d7;
      doc.size = 14;
      doc.start(const Offset(51, 110), 1, 0, 0);
      doc.finish();
      doc.tool = DrawingTool.smudge;
      doc.start(const Offset(51, 110), 1, 0, 0);
      doc.extend(const Offset(57, 119), 1, 0, 0);
      doc.finish();
      doc.addLayer();
      doc.tool = DrawingTool.pen;
      doc.color = 0xffcf772a;
      doc.start(const Offset(51, 125), 1, 0, 0);
      doc.finish();
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final live = view.paper.widget.doc as Sketch;
      live.toggleLayerSelection(1);
      await t.tap(find.byKey(const ValueKey('dock-select')));
      await t.pumpAndSettle();
      Future<void> drag(double x, double y, double endX, double endY) async {
        final pointer = await t.startGesture(
          view.screen(x, y),
          kind: PointerDeviceKind.stylus,
        );
        await pointer.moveTo(view.screen(endX, endY));
        await t.pump();
        await pointer.up();
        await t.pump();
      }

      final original = live.compositePixel(51, 110),
          second = live.compositePixel(51, 125);
      final before = live.undoCount;
      await drag(36, 95, 68, 138);
      await drag(51, 110, 120, 110);
      await drag(120, 110, 193, 110);
      expect(live.hasFloatingMove, isTrue);
      final read = await view.pixels();
      final crossed = view.screen(120, 110), source = view.screen(51, 110);
      expect(read(crossed.dx.floor(), crossed.dy.floor()), 0x4b71afff);
      expect(read(source.dx.floor(), source.dy.floor()), 0x242328ff);
      expect(live.undoCount, before);
      await t.tapAt(view.screen(220, 60));
      await view.cycle();
      expect(live.hasFloatingMove, isFalse);
      expect(live.undoCount, before + 1);
      final folder = Directory.systemTemp.createTempSync(
        'tipstroke-smudged-move',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      final store = SketchStore(File('${folder.path}/saved'));
      final reopened = Sketch();
      await t.runAsync(() async {
        await store.save(live);
        await store.open(reopened);
      });
      expect(reopened.compositePixel(120, 110), 0xff4b71af);
      expect(reopened.compositePixel(193, 110), original);
      expect(reopened.compositePixel(193, 125), second);
      live.undo();
      expect(live.compositePixel(51, 110), original);
      expect(live.compositePixel(51, 125), second);
      live.redo();
      expect(live.compositePixel(193, 110), original);
      expect(live.compositePixel(193, 125), second);
      await t.pumpWidget(const SizedBox.shrink());
      await view.cycle();
    },
  );
}
