import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_diagnostics.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'support/editor_document.dart';

import 'support/canvas_snapshot.dart';

void main() {
  for (final name in [
    'Canvas actions',
    'Tools',
    'Colors',
    'Export',
    'Tip aids',
  ]) {
    testWidgets('exposed paper pans, rotates and zooms behind $name', (
      t,
    ) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 512, height: 512));
      await t.tap(
        name == 'Tools' || name == 'Tip aids'
            ? find.byKey(const ValueKey('dock-tools'))
            : find.byTooltip(name),
      );
      await t.pumpAndSettle();
      if (name == 'Tip aids') {
        await t.tap(find.text('Tip aids'));
        await t.pumpAndSettle();
      }
      final menu = find.text(switch (name) {
        'Tip aids' => 'Paint inside',
        'Tools' => 'Drawing tools',
        'Canvas actions' => 'Canvas and layers',
        'Colors' => 'Hex',
        _ => 'Export artwork',
      });
      expect(menu, findsOneWidget);
      final start = name == 'Tip aids'
          ? const Offset(20, 30)
          : const Offset(20, 610);
      await t.dragFrom(start, const Offset(0, 55));
      await t.pump();
      expect(view.paper.pan.dy, closeTo(55, .01));
      final a = await t.startGesture(start);
      final b = await t.startGesture(start + const Offset(0, 80));
      await b.moveBy(const Offset(40, 70));
      await b.up();
      await a.up();
      await t.pumpAndSettle();
      expect(view.paper.zoom, greaterThan(1.5));
      expect(view.paper.rotation.abs(), greaterThan(.1));
      expect(view.paper.widget.doc.undoCount, 0);
      expect(menu, findsOneWidget);
      final fixed = await t.startGesture(start);
      final moving = await t.startGesture(start + const Offset(0, 180));
      await moving.moveBy(const Offset(0, -110),
          timeStamp: const Duration(milliseconds: 80));
      await moving.up(timeStamp: const Duration(milliseconds: 100));
      await fixed.up(timeStamp: const Duration(milliseconds: 110));
      await t.pumpAndSettle();
      expect(view.paper.zoom, 1);
      expect(view.paper.pan, Offset.zero);
      expect(view.paper.rotation, 0);
      expect(menu, findsOneWidget);
      await t.tapAt(start);
      await t.pumpAndSettle();
      expect(menu, findsNothing);
      await view.close();
    });
  }

  for (final density in [1.0, 2.625, 3.0]) {
    testWidgets('Actual pixels aligns rotated art at ${density}x density', (t) async {
      t.view.devicePixelRatio = density;
      addTearDown(t.view.resetDevicePixelRatio);
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 127, height: 65)..galleryRotationQuarterTurns = 1);
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Actual pixels (100%)'));
      await t.pumpAndSettle();
      final origin = view.screen(0, 0) * density;
      expect(origin.dx, closeTo(origin.dx.round(), .0001));
      expect(origin.dy, closeTo(origin.dy.round(), .0001));
      expect((view.screen(1, 0) * density - origin).distance, closeTo(1, .0001));
      expect((view.screen(0, 1) * density - origin).distance, closeTo(1, .0001));
      expect(view.paper.widget.zoomPercent.value, 100);
      expect(view.paper.widget.doc.undoCount, 0);
      view.paper.fit();
      await t.pumpAndSettle();
      expect(view.paper.zoom, 1);
    });
  }

  testWidgets('pan and pinch outside Layers without marking or closing', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512));
    await t.tap(find.byTooltip('Layers'));
    await t.pumpAndSettle();
    final panel = find.byKey(const ValueKey('layers-palette'));
    const a = Offset(100, 730), b = Offset(240, 730);
    await t.dragFrom(a, const Offset(45, 50));
    await t.pump();
    expect(view.paper.pan, const Offset(45, 50));
    final left = await t.startGesture(a);
    final right = await t.startGesture(b);
    await right.moveBy(const Offset(140, 0));
    await right.up();
    await left.up();
    await t.pumpAndSettle();
    expect(view.paper.zoom, closeTo(2, .001));
    expect(view.paper.widget.doc.undoCount, 0);
    expect(panel, findsOneWidget);
    await t.tapAt(a);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
  });

  testWidgets('Fit fills a screen-sized canvas up to the viewport edges', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 630, height: 1130));
    final bounds = t.getRect(view.canvas);
    view.paper.zoom = 2.0;
    view.paper.fit();
    await t.pumpAndSettle();
    expect(view.screen(0, 0), bounds.topLeft);
    expect(view.screen(630, 1130), bounds.bottomRight);
  });

  testWidgets('wheel modifiers preserve the original navigation and zoom anchor', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512));
    final cursor = view.screen(190, 220);
    final local = cursor - t.getTopLeft(view.canvas);
    Future<void> wheel() async {
      await t.sendEventToBinding(PointerScrollEvent(
        position: cursor,
        scrollDelta: const Offset(0, -48),
      ));
      await t.pump();
    }

    await wheel();
    expect(view.paper.pan, const Offset(0, 48));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await wheel();
    expect(view.paper.pan, const Offset(48, 48));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await wheel();
    expect(view.paper.zoom, 1);
    expect(view.paper.pan, const Offset(48, 48));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final Offset previous = view.paper.logical(local);
    await wheel();
    expect(view.paper.zoom, closeTo(math.exp(.12), .0001));
    expect(((view.paper.logical(local) as Offset) - previous).distance, lessThan(.001));
    expect(view.paper.widget.doc.undoCount, 0);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('mouse panning and trackpad gestures keep ink under the cursor', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512));
    final cursor = view.screen(230, 230);
    for (final buttons in [kMiddleMouseButton, kSecondaryMouseButton]) {
      final before = view.paper.pan as Offset;
      final mouse = await t.startGesture(cursor, kind: PointerDeviceKind.mouse, buttons: buttons);
      await mouse.moveBy(const Offset(12, 9));
      await mouse.up();
      await t.pump();
      expect(view.paper.pan, before + const Offset(12, 9));
    }

    final local = cursor - t.getTopLeft(view.canvas);
    final anchor = view.paper.logical(local) as Offset;
    final pad = await t.createGesture(kind: PointerDeviceKind.trackpad);
    await pad.panZoomStart(cursor);
    for (final (pan, scale, angle) in [
      (const Offset(15, 10), 1.3, .4),
      (const Offset(41, -7), 2.2, -.2),
    ]) {
      await pad.panZoomUpdate(cursor, pan: pan, scale: scale, rotation: angle);
      await t.pump();
      expect(view.paper.zoom, closeTo(scale, .0001));
      expect(view.paper.rotation, closeTo(angle, .0001));
      expect(((view.paper.logical(local + pan) as Offset) - anchor).distance, lessThan(.001));
    }
    await pad.panZoomEnd();
    expect(view.paper.widget.doc.undoCount, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('animated fit follows the original scale and center path', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512));
    final paper = view.paper;
    const startZoom = 16.0, angle = .7;
    const pan = Offset(187, -91);
    paper.zoom = startZoom;
    paper.rotation = angle;
    paper.pan = pan;
    paper.fit();
    await t.pump();
    await t.pump(const Duration(milliseconds: 110));
    final remaining = math.pow(.5, 3.2).toDouble();
    final zoom = math.pow(startZoom, remaining).toDouble();
    expect(paper.zoom, closeTo(zoom, .0001));
    expect(paper.rotation, closeTo(angle * remaining, .0001));
    final Offset expected = paper.rotate(
      pan * (remaining * zoom / startZoom),
      angle * (remaining - 1),
    );
    expect(((paper.pan as Offset) - expected).distance, lessThan(.001));
    await t.pump(const Duration(milliseconds: 110));
    expect(paper.zoom, 1);
    expect(paper.pan, Offset.zero);
    expect(paper.rotation, 0);
  });

  testWidgets(
    'memory pressure frees offscreen display textures and fitting restores their artwork',
    (t) async {
      final doc = Sketch(width: 1024, height: 1024);
      final stroke = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xffbb2800);
      final middle = doc.columns * 4 + 4;
      doc.addImportedTiles(0, {0: stroke, middle: stroke});
      final view = CanvasSnapshot(t);
      await view.open(doc);
      Future<void> warm() async {
        for (var i = 0; i < 80 && view.paper.pending.isNotEmpty; i++) {
          await view.cycle();
        }
        expect(view.paper.pending, isEmpty);
      }

      await warm();
      expect(view.paper.images.containsKey(0), true);
      final center = t.getCenter(view.canvas);
      final a = await t.startGesture(center - const Offset(60, 0));
      final b = await t.startGesture(center + const Offset(60, 0));
      await a.moveTo(center - const Offset(240, 0));
      await b.moveTo(center + const Offset(240, 0));
      await a.up();
      await b.up();
      await t.pump();
      await warm();
      final visible = view.paper.images[middle];
      expect(visible, isNotNull);
      t.binding.handleMemoryPressure();
      expect(view.paper.images[middle], same(visible));
      expect(view.paper.images.containsKey(0), false);
      expect(view.paper.widget.doc.read(1, 1), 0xffbb2800);
      view.paper.fit();
      await t.pumpAndSettle();
      await warm();
      expect(view.paper.images.containsKey(0), true);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'quick fit reuses a warmed 8K canvas and refines tiles in batches',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final sketch = Sketch(width: 8192, height: 8192);
      final tile = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff27558a);
      final tiles = {
        for (var y = 31; y <= 32; y++)
          for (var x = 26; x < 38; x++)
            y * sketch.columns + x: Uint32List.fromList(tile)
              ..[0] = 0xff275580 + x + y,
      };
      sketch.addImportedTiles(0, tiles);
      final view = CanvasSnapshot(tester);
      await view.open(sketch);
      Future<void> waitForTextures() async {
        for (var i = 0; i < 50 && view.paper.pending.isNotEmpty; i++) {
          await view.cycle();
        }
        expect(view.paper.pending, isEmpty);
      }

      await waitForTextures();
      await tester.tap(find.byTooltip('Canvas actions'));
      await tester.pumpAndSettle();
      final diagnostics = find.text('Diagnostics');
      await tester.ensureVisible(diagnostics);
      await tester.pumpAndSettle();
      await tester.tap(diagnostics);
      await tester.pumpAndSettle();
      final measurements = tester
          .widget<CanvasDiagnostics>(find.byType(CanvasDiagnostics))
          .measurements;
      final center = tester.getCenter(view.canvas);
      final left = await tester.startGesture(center - const Offset(60, 0));
      final right = await tester.startGesture(center + const Offset(60, 0));
      await left.moveTo(center - const Offset(240, 0));
      await right.moveTo(center + const Offset(240, 0));
      await left.up();
      await right.up();
      await tester.pump();
      await waitForTextures();
      final beforePinch = measurements.textures;

      final a = await tester.startGesture(center - const Offset(140, 0));
      final b = await tester.startGesture(center + const Offset(140, 0));
      await a.moveTo(
        center - const Offset(70, 0),
        timeStamp: const Duration(milliseconds: 50),
      );
      await b.moveTo(
        center + const Offset(70, 0),
        timeStamp: const Duration(milliseconds: 60),
      );
      await tester.pump();
      expect(measurements.textures - beforePinch, tiles.length);
      // Let decode callbacks install the coarser image before fitting back.
      await waitForTextures();
      final warmed = measurements.textures;

      await a.up(timeStamp: const Duration(milliseconds: 90));
      await b.up(timeStamp: const Duration(milliseconds: 91));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(measurements.textures, warmed);

      await tester.pump(const Duration(milliseconds: 30));
      expect(measurements.textures - warmed, 4);
      await tester.pumpAndSettle();
      expect(measurements.textures - warmed, tiles.length);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a quick inward pinch fits and a held pinch keeps its zoom', (
    tester,
  ) async {
    rootBundle.evict('assets/brushes/android_presets.json');
    tester.view.physicalSize = const Size(760, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final dir = Directory.systemTemp.createTempSync('tipstroke-quick-fit');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(
        home: DrawingPage(
          sketchFile: File('${dir.path}/sketch'),
          brushDirectory: dir,
        ),
      ),
    );
    final surface = find.byKey(const ValueKey('drawing-surface'));
    final library = find.byKey(const ValueKey('tip-button-category:Pens & Pencils'));
    for (var i = 0; i < 100; i++) {
      if (surface.evaluate().isNotEmpty &&
          library.evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final center = tester.getCenter(surface), area = tester.getSize(surface);
    final doc = editorDocument(tester);
    final fit = math.min(
      area.width / doc.width,
      area.height / doc.height,
    );

    Future<void> pinch(double from, double to, int releaseMs) async {
      final a = await tester.startGesture(center - Offset(from, 0));
      final b = await tester.startGesture(center + Offset(from, 0));
      await a.moveTo(
        center - Offset(to, 0),
        timeStamp: const Duration(milliseconds: 50),
      );
      await b.moveTo(
        center + Offset(to, 0),
        timeStamp: const Duration(milliseconds: 60),
      );
      await a.up(timeStamp: Duration(milliseconds: releaseMs));
      await b.up(timeStamp: Duration(milliseconds: releaseMs + 1));
      await tester.pumpAndSettle();
    }

    await pinch(100, 50, 450);
    await tester.tapAt(center + Offset(100 * fit, 0));
    await tester.pumpAndSettle();
    expect(doc.read(doc.width ~/ 2 + 200, doc.height ~/ 2), isNot(0));
    expect(doc.read(doc.width ~/ 2 + 100, doc.height ~/ 2), 0);

    await pinch(100, 50, 100);
    await tester.tapAt(center + Offset(100 * fit, 0));
    await tester.pumpAndSettle();
    expect(doc.read(doc.width ~/ 2 + 100, doc.height ~/ 2), isNot(0));

    // A fast 40% contraction used to snap back to fit.
    await pinch(100, 60, 100);
    final dynamic paper = tester.state(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
    );
    expect(paper.zoom, closeTo(.6, .001));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
