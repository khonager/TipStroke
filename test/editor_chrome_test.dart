import 'dart:io';
import 'dart:async';
import 'dart:ui' show FrameTiming, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_diagnostics.dart';
import 'package:ink_lab/display_rotation.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/editor_panel.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/studio_icon.dart';
import 'package:ink_lab/stylus_input.dart';
import 'package:ink_lab/laser_pointer.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/timeline_panel.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('anchored panels clear the full dock and header', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256));
    for (final size in [const Size(1152, 720), const Size(390, 844)]) {
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      final tools = find.byKey(const ValueKey('dock-tools'));
      final tip = find.byKey(const ValueKey('tip-button-category:Pens & Pencils'));
      if (find.byKey(const ValueKey('tip-Size')).evaluate().isEmpty) {
        await t.longPress(tip);
        await t.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('tip-Size')), findsOneWidget);
      for (final button in [tools, find.byTooltip('Colors'), find.byTooltip('Canvas actions')]) {
        await t.tap(button);
        await t.pumpAndSettle();
        final layout = find.descendant(
          of: find.byType(EditorPanel),
          matching: find.byType(CustomSingleChildLayout),
        ).first;
        final child = t.widget<CustomSingleChildLayout>(layout).child!;
        final panel = t.getRect(find.byWidget(child));
        final dock = t.getRect(find.byType(CanvasDock));
        expect(panel.overlaps(dock), isFalse, reason: '$size $button');
        expect(panel.overlaps(t.getRect(find.byType(CanvasHeader))), isFalse);
        if (button == tools && size.width > size.height) {
          expect(panel.left, greaterThan(dock.right));
        }
        await t.tapAt(const Offset(2, 2));
        await t.pumpAndSettle();
      }
    }
    await view.close();
  });

  testWidgets('edit the latest stylus stroke from Canvas actions', (tester) async {
    final view = CanvasSnapshot(tester);
    await view.open(Sketch(width: 630, height: 1130));
    final Sketch doc = view.paper.widget.doc;
    doc
      ..tool = DrawingTool.pen
      ..libraryBrush = null
      ..nib = InkNib.direct
      ..size = 32;
    final pen = await tester.startGesture(
      view.screen(300, 330),
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveTo(view.screen(350, 330));
    await pen.up();
    await pen.removePointer();
    await tester.pumpAndSettle();
    final original = doc.undoToken;
    await tester.tap(find.byTooltip('Canvas actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit last stroke'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider).last, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(doc.undoToken, original);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(doc.undoToken, isNot(original));
    expect(doc.size, 32);

    final next = await tester.startGesture(
      view.screen(310, 420),
      kind: PointerDeviceKind.stylus,
    );
    await next.up();
    await next.removePointer();
    await tester.pumpAndSettle();
    final saved = doc.read(300, 330);
    final second = doc.read(310, 420);
    expect(saved, isNot(0));
    expect(second, isNot(0));
    await tester.tap(find.byTooltip('Canvas actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit strokes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('1 · ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hide stroke to identify it'));
    await tester.pumpAndSettle();
    expect(doc.read(300, 330), 0);
    expect(doc.read(310, 420), second);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(doc.read(300, 330), saved);
    await view.close();
  });

  testWidgets('artwork stays visible and drawable between toolbar buttons', (
    tester,
  ) async {
    addTearDown(() => rootBundle.evict('assets/brushes/android_presets.json'));
    final view = CanvasSnapshot(tester);
    final seed = Sketch(width: 630, height: 1130)..setBackground(0xff517b67, 1);
    await view.open(seed);
    final surface = tester.renderObject(view.canvas);
    final dynamic paper = view.paper;
    final Sketch doc = paper.widget.doc;
    doc
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..color = 0xffc93722
      ..size = 5;
    final before = await view.pixels();
    final points = <Offset>[];
    for (final y in [
      tester.getCenter(find.byTooltip('Undo')).dy,
      tester.getTopLeft(find.bySemanticsIdentifier('editor-current-tip')).dy - 5,
    ]) {
      final point = [for (var x = 2; x < 628; x += 2) Offset(x.toDouble(), y)]
          .firstWhere(
            (p) =>
                before(p.dx.round(), p.dy.round()) == 0x517b67ff &&
                tester
                    .hitTestOnBinding(p)
                    .path
                    .any((entry) => identical(entry.target, surface)),
          );
      final gesture = await tester.startGesture(
        point,
        kind: PointerDeviceKind.stylus,
      );
      await gesture.up();
      await gesture.removePointer();
      await tester.pump();
      points.add(point);
    }
    final after = await view.pixels();
    for (final p in points) {
      expect(after(p.dx.round(), p.dy.round()), 0xc93722ff);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('only the editor UI follows the device through all four sides', (
    tester,
  ) async {
    addTearDown(() => rootBundle.evict('assets/brushes/android_presets.json'));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final rotations = StreamController<int>.broadcast();
    final routes = DrawingRouteObserver();
    final directory = Directory.systemTemp.createTempSync(
      'tipstroke-device-turn',
    );
    addTearDown(rotations.close);
    addTearDown(routes.active.dispose);
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        navigatorObservers: [routes],
        builder: (_, child) => EditorDisplay(
          active: routes.active,
          rotation: rotations.stream,
          child: child!,
        ),
        home: StationaryViewport(
          child: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.topLeft,
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    DrawingRoute(
                      builder: (_) => DrawingPage(
                        brushDirectory: directory,
                        sketchFile: File('${directory.path}/sketch'),
                      ),
                    ),
                  ),
                  child: const Text('Open drawing'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final gallery = find.text('Open drawing');
    final galleryPosition = tester.getCenter(gallery);
    rotations.add(1);
    await tester.pumpAndSettle();
    expect(rotations.hasListener, isFalse);
    expect(tester.getCenter(gallery), galleryPosition);
    await tester.tap(gallery);

    final view = CanvasSnapshot(tester);
    for (var i = 0; i < 120 && view.canvas.evaluate().isEmpty; i++) {
      await view.cycle();
    }
    await tester.pumpAndSettle();
    // A native sensor subscription overrides the host rotation policy.
    expect(rotations.hasListener, isFalse);
    rotations.add(1);
    await tester.pumpAndSettle();
    expect(EditorDisplay.turnsOf(tester.element(view.canvas)), 0);
    EditorDisplay.setAppRotation(tester.element(view.canvas), true);
    await tester.pumpAndSettle();
    expect(rotations.hasListener, isTrue);
    final dynamic paper = view.paper;
    final canvas = tester.getCenter(view.canvas);
    final left = await tester.startGesture(canvas - const Offset(45, 0));
    final right = await tester.startGesture(canvas + const Offset(45, 0));
    await left.moveTo(canvas + const Offset(-45, -50));
    await right.moveTo(canvas + const Offset(100, 54));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(paper.zoom, greaterThan(1.0));
    expect((paper.rotation as double).abs(), greaterThan(0.1));
    expect((paper.pan as Offset).distance, greaterThan(0.1));

    final surface = tester.renderObject(view.canvas);
    final rect = tester.getRect(view.canvas);
    const points = [Offset(300, 450), Offset(400, 460), Offset(450, 600)];
    final screenPoints = points.map((p) => view.screen(p.dx, p.dy)).toList();
    final header = find.byType(CanvasHeader);
    final controlSlots = [
      find.byType(BackButton),

      find.bySemanticsIdentifier('editor-current-tip'),
      find.byKey(const ValueKey('dock-eraser')),
      find.byKey(const ValueKey('dock-tools')),
    ];
    final controlCenters = controlSlots.map(tester.getCenter).toList();
    const longName = 'Foreground clouds and mist';
    final Sketch drawing = paper.widget.doc;
    drawing.renameLayer(drawing.activeLayer, longName);
    await tester.tap(find.byTooltip('Canvas actions'));
    await tester.pumpAndSettle();
    final menu = find.text('Canvas and layers');
    expect(menu, findsOneWidget);
    for (final turns in [1, 3, 2, 0, 3]) {
      rotations.add(turns);
      await tester.pumpAndSettle();
      expect(tester.getSize(header).width, 393);
      expect(menu.hitTestable(), findsOneWidget);
      for (final (index, control) in controlSlots.indexed) {
        expect((tester.getCenter(control) - controlCenters[index]).distance, lessThan(0.001));
      }
      final undo = tester.renderObject<RenderBox>(find.byIcon(Icons.undo));
      final direction = undo.localToGlobal(const Offset(1, 0)) - undo.localToGlobal(Offset.zero);
      const quarterTurns = [Offset(1, 0), Offset(0, 1), Offset(-1, 0), Offset(0, -1)];
      expect((direction - quarterTurns[turns]).distance, lessThan(0.001));
      final label = find.descendant(of: header, matching: find.text(drawing.layerPosition));
      expect(label, findsOneWidget);
      expect(drawing.layerName(drawing.activeLayer), longName);
      expect(tester.getSize(find.bySemanticsIdentifier('editor-layers')).width,
          turns.isOdd ? 40 : 92);
      expect(tester.renderObject(view.canvas), same(surface));
      expect(view.paper, same(paper));
      final newRect = tester.getRect(view.canvas);
      expect((newRect.topLeft - rect.topLeft).distance, lessThan(0.001));
      expect(
        (newRect.bottomRight - rect.bottomRight).distance,
        lessThan(0.001),
      );
      for (final (index, p) in points.indexed) {
        expect(
          (view.screen(p.dx, p.dy) - screenPoints[index]).distance,
          lessThan(0.001),
        );
      }
    }

    final hide = find.text('Hide controls');
    await tester.ensureVisible(hide);
    await tester.pumpAndSettle();
    await tester.tap(hide);
    await tester.pumpAndSettle();
    final stroke = await tester.startGesture(
      screenPoints.first,
      kind: PointerDeviceKind.stylus,
    );
    rotations.add(1);
    await tester.pumpAndSettle();
    await stroke.moveTo(screenPoints[1]);
    await stroke.up();
    await stroke.removePointer();
    await tester.pumpAndSettle();
    final Sketch doc = paper.widget.doc;
    expect(doc.read(300, 450), isNot(0));
    expect(doc.read(400, 460), isNot(0));

    await tester.tap(find.byTooltip('Show drawing controls'));
    await tester.pumpAndSettle();
    for (final tip in ['category:Pens & Pencils', 'category:Light & Fire', 'category:Airbrushes', 'category:Digital']) {
      expect(find.byKey(ValueKey('tip-button-$tip')).hitTestable(), findsOneWidget);
    }

    Rect bounds(Finder finder) {
      final box = tester.renderObject<RenderBox>(finder);
      return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    }

    final color = find.byTooltip('Colors');
    final colorBounds = bounds(color);
    await tester.tap(color);
    await tester.pumpAndSettle();
    final colorPanel = find.byKey(const ValueKey('color-palette'));
    expect(bounds(colorPanel).overlaps(bounds(header)), isFalse);
    expect(bounds(colorPanel).inflate(20).overlaps(colorBounds), isTrue);
    await tester.tap(find.byTooltip('Close colors'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('editor-layers'));
    await tester.pumpAndSettle();
    rotations.add(3);
    await tester.pumpAndSettle();
    final layersBounds = bounds(find.bySemanticsIdentifier('editor-layers'));
    final layersPanel = find.byKey(const ValueKey('layers-palette'));
    expect(bounds(layersPanel).overlaps(bounds(header)), isFalse);
    expect(bounds(layersPanel).inflate(20).overlaps(layersBounds), isTrue);
    expect(find.byTooltip('Close layers').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Close layers'));
    await tester.pumpAndSettle();
    rotations.add(0);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dock-select')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Selection shape'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<SelectionShape>, 'Polygon'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Select all'));
    await tester.pumpAndSettle();
    final selectedRegion = doc.region;
    expect(selectedRegion, isNotNull);
    final modify = find.byTooltip('Modify selection');
    final labelText = find.text('Modify');
    for (final (turns, axis) in [
      (0, const Offset(1, 0)),
      (1, const Offset(0, 1)),
      (3, const Offset(0, -1)),
      (2, const Offset(-1, 0)),
      (0, const Offset(1, 0)),
    ]) {
      rotations.add(turns);
      await tester.pumpAndSettle();
      expect(modify.hitTestable(), findsOneWidget);
      expect(find.byTooltip('More selection actions').hitTestable(), findsOneWidget);
      final text = tester.renderObject<RenderBox>(labelText);
      final baseline =
          text.localToGlobal(const Offset(1, 0)) -
          text.localToGlobal(Offset.zero);
      expect((baseline - axis).distance, lessThan(0.001));
      if (turns == 1) {
        await tester.tap(modify);
        await tester.pumpAndSettle();
        expect(find.text('Tap corners, then tap the first dot to close.'), findsOneWidget);
        await tester.tap(find.byTooltip('Selection operation'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(CheckedPopupMenuItem<SelectionOperation>, 'Add'));
        await tester.pumpAndSettle();
        expect(find.text('Add'), findsOneWidget);
        await tester.tap(find.byTooltip('Finish modifying selection'));
        await tester.pumpAndSettle();
      }
      expect(doc.region, same(selectedRegion));
      expect(tester.renderObject(view.canvas), same(surface));
    }
    await tester.tap(find.byTooltip('Deselect'));
    await tester.pumpAndSettle();
    expect(doc.region, isNull);
    await tester.tap(find.byTooltip('Canvas actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Animation timeline'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Expand timeline'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add blank frame'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Collapse timeline'));
    await tester.pumpAndSettle();
    final timeline = find.byType(TimelinePanel);
    final state = tester.state(timeline);
    for (final turn in [1, 3]) {
      rotations.add(turn);
      await tester.pumpAndSettle();
      expect(tester.state(timeline), same(state));
      expect(tester.getSize(timeline).width, greaterThan(500));
      expect(tester.getSize(timeline).height, lessThanOrEqualTo(54));
      await tester.tap(find.byTooltip('Expand timeline'));
      await tester.pumpAndSettle();
      expect(tester.getSize(timeline).height, lessThanOrEqualTo(108));
      final first = find.widgetWithText(ChoiceChip, '1');
      final second = find.widgetWithText(ChoiceChip, '2');
      final delta = tester.getCenter(second) - tester.getCenter(first);
      expect(delta.dx.abs(), lessThan(.1));
      expect(delta.dy * (turn == 1 ? 1 : -1), greaterThan(40));
      final centers = (tester.getCenter(first), tester.getCenter(second));
      final idle = tester.getSize(timeline).height;
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(doc.selectedFrame, 0);
      expect(tester.getSize(timeline).height, greaterThan(idle));
      expect((tester.getCenter(first), tester.getCenter(second)), centers);
      await tester.tap(find.byTooltip('Clear frame selection'));
      await tester.pumpAndSettle();
      expect(tester.getSize(timeline).height, idle);
      expect((tester.getCenter(first), tester.getCenter(second)), centers);
      await tester.tap(find.byTooltip('Collapse timeline'));
      await tester.pumpAndSettle();
    }
    Future<void> toggleLock(bool wasLocked) async {
      final label = wasLocked ? 'Unlock screen rotation' : 'Lock screen rotation';
      final lock = find.text(label);
      await tester.tap(find.byTooltip('Canvas actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(lock);
      await tester.pumpAndSettle();
      // Compare local padding even when the menu is turned sideways.
      (double, double) geometry(String text) {
        final row = find.widgetWithText(PopupMenuItem<String>, text);
        final box = tester.renderObject<RenderBox>(row);
        final title = tester.renderObject<RenderBox>(find.text(text));
        return (title.localToGlobal(Offset.zero, ancestor: box).dx, box.size.height);
      }

      expect(geometry(label), geometry('Hide controls'));
      expect(geometry(label), geometry('Diagnostics'));
      await tester.tap(lock);
      await tester.pumpAndSettle();
    }

    int editorTurns() => EditorDisplay.turnsOf(tester.element(view.canvas));
    expect(editorTurns(), 3);
    await toggleLock(false);
    final controls = [header, timeline, ...controlSlots];
    final centers = controls.map(tester.getCenter).toList();
    final artwork = points.map((p) => view.screen(p.dx, p.dy)).toList();
    for (final turn in [0, 2, 1]) {
      rotations.add(turn);
      await tester.pumpAndSettle();
      expect(editorTurns(), 3);
      expect(controls.map(tester.getCenter), orderedEquals(centers));
      expect(points.map((p) => view.screen(p.dx, p.dy)), orderedEquals(artwork));
      expect(tester.renderObject(view.canvas), same(surface));
    }
    await toggleLock(true);
    expect(editorTurns(), 1);
    rotations.add(0);
    await tester.pumpAndSettle();
    expect(editorTurns(), 0);
    expect(tester.state(timeline), same(state));
    await tester.tap(find.byType(BackButton));
    for (var i = 0; i < 500 && routes.active.value; i++) {
      await view.cycle();
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(rotations.hasListener, isFalse);
    expect(tester.getCenter(gallery), galleryPosition);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('diagnostics reports recent frame stages at the display rate', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('dev.tipstroke/media');
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'diagnosticDevice');
      return 'SM-S931B · Android 16 · test build';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final measures = CanvasMeasurements();
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    await tester.pumpWidget(
      MaterialApp(
        home: CanvasDiagnostics(doc: Sketch(), measurements: measures),
      ),
    );
    await tester.pump();
    expect(measures.report, contains('SM-S931B · Android 16 · test build'));
    expect(find.textContaining('Waiting for frame timings'), findsOneWidget);

    FrameTiming frame(int build, int raster, {int number = -1}) => FrameTiming(
      frameNumber: number,
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: build,
      rasterStart: build,
      rasterFinish: build + raster,
      rasterFinishWallTime: build + raster,
    );
    measures.markFrame(9, 'Layer opacity', 120);
    measures.markFrame(10, 'Pinch to fit', 60);
    tester.platformDispatcher.onReportTimings!([
      frame(10000, 2500, number: 9),
      frame(3000, 2000, number: 10),
      frame(50000, 50000),
      ...List.filled(114, frame(5000, 7000)),
      ...List.filled(3, frame(9000, 7000)),
      ...List.filled(3, frame(5000, 9000)),
    ]);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.textContaining('Layer opacity · p95 10.0 / 2.5 ms'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Pinch to fit · p95 3.0 / 2.0 ms'),
      findsOneWidget,
    );
    expect(
      find.textContaining('p95 build 5.0 ms · raster 7.0 ms'),
      findsOneWidget,
    );
    expect(
      find.textContaining('6 / 120 over 8.3 ms per stage (120 Hz)'),
      findsOneWidget,
    );
    expect(measures.report, contains('Pinch to fit · p95 3.0 / 2.0 ms'));
    tester.view.display.refreshRate = 60;
    measures.markFrame(11, 'Layer opacity', 60);
    tester.platformDispatcher.onReportTimings!([
      frame(10000, 2500, number: 11),
    ]);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      measures.report,
      contains('1 / 2 over the per-frame budget (60–120 Hz)'),
    );
    expect(measures.report, contains('Layers 1 · Frames 1'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Hand pans and Laser fades without painting', (tester) async {
    final view = CanvasSnapshot(tester);
    await view.open(Sketch());
    final center = tester.getCenter(view.canvas);
    Future<void> choose(String label) async {
      await tester.tap(find.byKey(const ValueKey('dock-tools')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('Hand');
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
      final before = view.paper.pan as Offset;
      await tester.dragFrom(center, const Offset(36, 0), kind: kind);
      await tester.pump();
      expect((view.paper.pan as Offset).dx, closeTo(before.dx + 36, .01));
    }
    await choose('Laser pointer');
    final overlay = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is LaserPainter,
    );
    final laser = (tester.widget<CustomPaint>(overlay).painter as LaserPainter).laser;
    final pen = await tester.startGesture(center, kind: PointerDeviceKind.stylus);
    await tester.pump();
    expect(laser.visible, isTrue);
    await pen.moveBy(const Offset(40, 20));
    await tester.pump();
    await pen.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(laser.visible, isTrue);
    await tester.pump(LaserPointer.lifetime);
    expect(laser.visible, isFalse);
    final undo = find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'Undo');
    expect(tester.widget<IconButton>(undo).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('dock-eraser')));
    await tester.pump();
    expect(overlay, findsNothing);
    await view.close();
  });

  testWidgets('Canvas actions lists searchable icons and omits old shortcuts', (tester) async {
    final view = CanvasSnapshot(tester);
    await view.open(Sketch());
    await tester.tap(find.byTooltip('Canvas actions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Touch draws'), findsNothing);
    expect(find.text('Pick color from canvas'), findsNothing);
    await tester.tap(find.text('Icon legend'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '#7');
    await tester.pump();
    expect(find.textContaining('Reference strokes'), findsOneWidget);
    expect(find.textContaining('Lasso fill'), findsNothing);
    await tester.enterText(find.byType(TextField), 'duplicate');
    await tester.pump();
    expect(find.byWidgetPredicate((w) => w is StudioIcon && w.glyph == StudioGlyph.duplicate), findsOneWidget);
    await tester.tap(find.byTooltip('Close icon legend'));
    await tester.pumpAndSettle();
    await view.close();
  });

  for (final (size, textScale) in [
    (const Size(320, 568), 1.0),
    (const Size(360, 700), 1.0),
    (const Size(640, 320), 1.0),
    (const Size(736, 360), 1.0),
    (const Size(768, 1024), 1.0),
    (const Size(1024, 768), 1.0),
    (const Size(1152, 720), 1.6),
    (const Size(320, 568), 2.0),
    (const Size(640, 320), 2.0),
  ]) {
    final viewport = '$size with ${textScale}x text';
    testWidgets('canvas controls stay reachable and anchored at $viewport', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final handle = size == const Size(1152, 720);
      final bottomInset = size == const Size(640, 320) || size == const Size(320, 568) ? 16.0 : 0.0;
      if (bottomInset > 0) {
        tester.view.padding = FakeViewPadding(bottom: bottomInset);
        addTearDown(tester.view.resetPadding);
      }
      if (handle) {
        tester.view.padding = const FakeViewPadding(top: 24);
        addTearDown(tester.view.resetPadding);
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          StylusHost.channel,
          (call) async => call.method == 'hasWindowHandle' ? true : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(StylusHost.channel, null));
      }
      final directory = Directory.systemTemp.createTempSync('tipstroke-chrome');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/sketch');
      const dim = 1024;
      await tester.runAsync(
        () => SketchStore(file).save(Sketch(width: dim, height: dim)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          initialRoute: '/drawing',
          routes: {
            '/': (_) => const SizedBox.shrink(),
            '/drawing': (_) => DrawingPage(
              sketchFile: file,
              brushDirectory: directory,
              title: 'The orchard',
            ),
          },
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (int i = 0; i < 100 && surface.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump();
      }
      expect(surface, findsOneWidget);
      expect(tester.takeException(), isNull);
      final exit = tester.getCenter(find.byTooltip('Back'));
      final clock = tester.getCenter(find.bySemanticsIdentifier('editor-active-time'));
      expect(clock.dx, greaterThanOrEqualTo(exit.dx));

      final undo = tester.getCenter(find.byTooltip('Undo'));
      final redo = tester.getCenter(find.byTooltip('Redo'));
      if (size.width >= 360) {
        final export = tester.getCenter(find.bySemanticsIdentifier('editor-export'));
        expect(clock.dx, lessThan(export.dx));
        expect((exit - export).distance, lessThan((export - undo).distance));
        expect((undo - redo).distance, lessThan((export - undo).distance));
      }
      final layers = find.bySemanticsIdentifier('editor-layers');
      expect(layers.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Colors').hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('dock-tools')).hitTestable(), findsOneWidget);
      final dockPen = find.bySemanticsIdentifier('editor-current-tip');
      final penPosition = tester.getCenter(dockPen);
      if (size.shortestSide >= 600) {
        expect(penPosition.dx, lessThan(80));
      }
      if (size.shortestSide >= 600 && size.width >= 900 && size.width > size.height) {
        final eraser = tester.getCenter(find.byKey(const ValueKey('dock-eraser')));
        final dock = tester.getRect(find.byType(CanvasDock));
        expect(dock.right, lessThan(tester.getRect(find.byTooltip('Back')).left));
        if (handle) {
          expect(dock.center.dy, closeTo(size.height / 2, 1));
          expect(tester.getRect(find.byTooltip('Back')).top, lessThan(24));
          final center = Rect.fromLTWH(size.width / 2 - 40, 0, 80, 24);
          for (final island in find.byType(ChromeIsland).evaluate()) {
            expect(tester.getRect(find.byWidget(island.widget)).overlaps(center), isFalse);
          }
        }
        expect(dock.bottom, lessThan(size.height));
        expect(eraser.dx, penPosition.dx);
        expect(eraser.dy, greaterThan(penPosition.dy));
        expect(tester.getCenter(find.byTooltip('Colors')).dy, closeTo(undo.dy, 4));
      }
      final paperRect = tester.getRect(surface);
      expect(paperRect, Offset.zero & size);
      final canvasBox = tester.renderObject(surface);
      bool hitsCanvas(Offset point) => tester
          .hitTestOnBinding(point)
          .path
          .any((entry) => identical(entry.target, canvasBox));
      expect(hitsCanvas(Offset(2, exit.dy)), isTrue);
      expect(hitsCanvas(Offset(2, size.height - 2)), isTrue);
      expect(hitsCanvas(exit), isFalse);
      expect(hitsCanvas(penPosition), isFalse);
      final landscapePhone =
          size.width > size.height && size.shortestSide < 600;
      double fittedSquare() {
        final dynamic painter = tester
            .widget<CustomPaint>(
              find
                  .descendant(of: surface, matching: find.byType(CustomPaint))
                  .first,
            )
            .painter;
        return (painter.scale as double) * dim;
      }

      if (landscapePhone) {
        expect(fittedSquare(), greaterThan(size.height * .73));
        expect(
          tester.getRect(find.byKey(const ValueKey('dock-tools'))).right,
          lessThan(paperRect.center.dx),
        );
        expect(
          tester.getCenter(find.byTooltip('Colors')).dy,
          closeTo(undo.dy, 4),
        );
        expect(dockPen.hitTestable(), findsOneWidget);
        for (final label in ['Size', 'Opacity']) {
          expect(
            find.byKey(ValueKey('tip-$label')),
            findsNothing,
          );
        }
      } else {
        expect(paperRect.width, greaterThan(size.width * .9));
      }
      final originalDock = tester.getRect(find.byType(CanvasDock));
      await tester.tap(find.byTooltip('Canvas actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Animation timeline'));
      await tester.tap(find.text('Animation timeline'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play animation'), findsOneWidget);
      if (landscapePhone) expect(fittedSquare(), greaterThan(size.height * .55));
      final timeline = find.byType(TimelinePanel);
      final compact = tester.getRect(timeline);
      final bottom = size.width > size.height &&
              (landscapePhone || size.width >= 900)
          ? size.height - bottomInset
          : originalDock.top;
      void checkBottom() {
        final rect = tester.getRect(timeline);
        expect(rect.bottom, closeTo(compact.bottom, .01));
        expect(bottom - rect.bottom, inInclusiveRange(0, 10));
        expect(tester.getRect(find.byType(CanvasDock)), rectMoreOrLessEquals(originalDock));
        expect(rect.overlaps(originalDock), isFalse);
        expect(rect.overlaps(tester.getRect(find.byType(CanvasHeader))), isFalse);
        expect(dockPen.hitTestable(), findsOneWidget);
      }
      checkBottom();
      await tester.tap(find.byTooltip('Expand timeline'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      checkBottom();
      final midway = tester.getRect(timeline);
      expect(midway.top, lessThan(compact.top));
      await tester.pumpAndSettle();
      checkBottom();
      expect(tester.getRect(timeline).top, lessThan(midway.top));
      await tester.tap(find.byTooltip('Frame actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Show layer on all frames'));
      await tester.pumpAndSettle();
      expect(find.text('Show layer on all frames').hitTestable(), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      final full = tester.getRect(timeline);
      final travel = full.height - compact.height;
      Future<void> move(TestGesture finger, double fraction) async {
        await finger.moveBy(Offset(0, fraction * travel));
        await tester.pump();
        checkBottom();
      }

      final down = await tester.startGesture(
        tester.getCenter(find.byTooltip('Collapse timeline')),
      );
      await move(down, .65);
      expect(tester.getSize(timeline).height, closeTo(full.height - .65 * travel, 1));
      await move(down, -.25);
      expect(tester.getSize(timeline).height, closeTo(full.height - .40 * travel, 1));
      await move(down, .32);
      await down.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(timeline), compact);
      final up = await tester.startGesture(
        tester.getCenter(find.byTooltip('Expand timeline')),
      );
      await move(up, -.60);
      expect(tester.getSize(timeline).height, closeTo(compact.height + .60 * travel, 1));
      await up.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(timeline), full);
      await tester.tap(find.byTooltip('Collapse timeline'));
      await tester.pumpAndSettle();
      expect(tester.getRect(timeline), compact);
      expect(dockPen.hitTestable(), findsOneWidget);
      for (final name in ['Eraser', 'Select', 'Tools']) {
        expect(find.byKey(ValueKey('dock-${name.toLowerCase()}')).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Timeline options'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Close timeline'));
      await tester.tap(find.text('Close timeline'));
      await tester.pumpAndSettle();
      await tester.longPress(dockPen);
      await tester.pump();
      final dock = tester.getRect(find.byType(CanvasDock));
      final sizeTrack = find.byKey(const ValueKey('tip-Size'));
      final opacityTrack = find.byKey(const ValueKey('tip-Opacity'));
      final adjust = find.byKey(const ValueKey('tip-adjust'));
      expect(adjust.hitTestable(), findsOneWidget);
      final button = tester.getRect(adjust);
      expect(button.size, const Size.square(44));
      final sizeRect = tester.getRect(sizeTrack);
      final opacityRect = tester.getRect(opacityTrack);
      expect(sizeTrack.hitTestable(), findsOneWidget);
      expect(opacityTrack.hitTestable(), findsOneWidget);
      expect(sizeRect.width, opacityRect.width);
      expect(sizeRect.height, closeTo(opacityRect.height, .001));

      expect(tester.getCenter(dockPen), penPosition);
      if (landscapePhone || (size.width >= 900 && size.width > size.height)) {
        expect(sizeRect.top, dock.top);
        expect(sizeRect.width, 44);
        expect(sizeRect.left, opacityRect.left);
        expect(sizeRect.bottom, closeTo(button.top, .001));
        expect(button.bottom, closeTo(opacityRect.top, .001));
        expect(opacityRect.bottom, closeTo(dock.bottom, .001));
        expect(sizeRect.left, greaterThanOrEqualTo(tester.getRect(dockPen).right));
      } else {
        expect(sizeRect.right, button.left);
        expect(button.right, opacityRect.left);
        expect(sizeRect.left, dock.left);
        expect(opacityRect.right, dock.right);
        expect(sizeRect.bottom, lessThan(tester.getCenter(dockPen).dy));
      }
      await tester.longPress(dockPen);
      await tester.pump();
      expect(sizeTrack, findsNothing);
      if (size.shortestSide < 600) {
        final original = tester.getRect(surface);
        dynamic canvasPainter() => tester
            .widget<CustomPaint>(
              find
                  .descendant(of: surface, matching: find.byType(CustomPaint))
                  .first,
            )
            .painter;
        (Offset, double) camera() {
          final dynamic painter = canvasPainter();
          return (
            tester.getTopLeft(surface) + (painter.origin as Offset),
            painter.scale as double,
          );
        }

        final Sketch doc = canvasPainter().doc;
        doc.tool = DrawingTool.pen;
        doc.nib = InkNib.direct;
        final startCamera = camera();
        void expectSameCamera() {
          final current = camera();
          expect((current.$1 - startCamera.$1).distance, lessThan(1e-8));
          expect(current.$2, closeTo(startCamera.$2, 1e-12));
        }
        final edge = landscapePhone
            ? Offset(original.left + 12, original.center.dy)
            : Offset(original.center.dx, original.top + 12);
        final gesture = await tester.startGesture(
          original.center,
          kind: PointerDeviceKind.stylus,
        );
        await gesture.moveTo(edge);
        await tester.pump();
        expect(find.byTooltip('Canvas actions'), findsNothing);
        expect(tester.getRect(surface).size, size);
        expectSameCamera();
        final returnPoint = original.center + const Offset(38, 28);
        await gesture.moveTo(returnPoint);
        await tester.pump();
        expect(find.byTooltip('Canvas actions'), findsOneWidget);
        expectSameCamera();
        await gesture.moveTo(edge);
        await tester.pump();
        await gesture.up();
        await tester.pump();
        final pixel = (returnPoint - startCamera.$1) / startCamera.$2;
        expect(
          doc.layerPixel(doc.activeLayer, pixel.dx.floor(), pixel.dy.floor()),
          isNonZero,
        );
        final cancelled = await tester.startGesture(
          original.center,
          kind: PointerDeviceKind.stylus,
        );
        await cancelled.moveTo(edge);
        await tester.pump();
        await cancelled.cancel();
        await tester.pump();
        expect(find.byTooltip('Canvas actions'), findsOneWidget);
        expectSameCamera();
        expect(
          tester
              .widget<IconButton>(
                find.byWidgetPredicate(
                  (w) => w is IconButton && w.tooltip == 'Undo',
                ),
              )
              .onPressed,
          isNotNull,
        );
      }
      expect(paperRect.contains(size.center(Offset.zero)), true);
      await tester.tap(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      expect(tester.getCenter(dockPen), penPosition);
      await tester.tap(find.byTooltip(size.width < 360 ? 'Canvas actions' : 'Export'));
      await tester.pumpAndSettle();
      expect(find.text('Export artwork'), findsOneWidget);
      expect(find.text('Export editable project'), findsOneWidget);
      await tester.tapAt(Offset(size.width - 2, size.height - 2));
      await tester.pumpAndSettle();
      await tester.tap(layers);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close layers'), findsOneWidget);
      await tester.tap(find.byTooltip('Close layers'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('dock-select')));
      await tester.pumpAndSettle();
      expect(tester.getSize(surface).height, greaterThan(size.height / 3));
      for (final label in [
        'Selection shape',
        'Selection operation',
        'Select all',
        'More selection actions',
      ]) {
        final action = find.byTooltip(label);
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton));
      for (int i = 0; i < 500 && surface.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(surface, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
    });
  }
}
