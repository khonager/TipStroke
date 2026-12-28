import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat, PointerDeviceKind;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart'
    show kPrimaryStylusButton, kStylusContact;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_adjustment_stamp.dart';
import 'package:ink_lab/tool_dock.dart';

import 'support/canvas_snapshot.dart';

const _ink = 0xff5a2d20;

void _dots(Sketch s, int index, Map<int, int> dots) {
  final pixels = Uint32List(Sketch.tilePixels);
  for (final dot in dots.entries) {
    pixels[64 * Sketch.tileSize + dot.key] = dot.value;
  }
  s.addImportedTiles(index, {0: pixels});
}

Sketch _scene() {
  final s = Sketch(width: 128, height: 128);
  _dots(s, 0, {48: _ink, 64: _ink, 80: _ink});
  s.addLayer();
  _dots(s, 1, {48: _ink, 64: 0x80dd7722, 80: 0x00ffffff});
  s.renameLayer(1, 'Accent');
  s.selectLayer(0);
  return s;
}

void main() {
  const target = Offset(64.5, 64.5);
  final lens = find.byKey(const ValueKey('layer-picker-loupe'));

  Future<int> lensColor(WidgetTester t, {int dx = 0, int dy = 0}) async {
    final box = t.renderObject<RenderRepaintBoundary>(lens);
    return (await t.runAsync(() async {
      final image = await box.toImage();
      try {
        final bytes = (await image.toByteData(
          format: ImageByteFormat.rawRgba,
        ))!;
        final x = image.width ~/ 2 + dx, y = image.height ~/ 2 + dy;
        final i = 4 * (y * image.width + x);
        return bytes.getUint32(i) >>> 8;
      } finally {
        image.dispose();
      }
    }))!;
  }

  test('top painted coverage, including the same colour, excludes blank paper and hidden content', () {
    final s = _scene();
    expect(s.layerAt(target), 1);
    expect(s.layerAt(const Offset(48, 64)), 1);
    expect(s.layerAt(const Offset(80, 64)), 0);
    expect(s.layerAt(Offset.zero), isNull);
    expect(s.layerAt(const Offset(-.1, 64)), isNull);
    expect(s.layerAt(const Offset(128, 64)), isNull);
    expect(s.layerAt(Offset.infinite), isNull);
    expect(s.layerPickerPixel(-1, 64), isNull);
    expect(s.layerPickerPixel(64, 64), s.compositePixel(64, 64));
    s.setLayerOpacity(1, 0);
    expect(s.layerAt(target), 0);
    s.setLayerOpacity(1, .25);
    expect(s.layerAt(target), 1);
    s.setLayerVisible(1, false);
    expect(s.layerAt(target), 0);
    s.setLayerVisible(0, false);
    expect(s.layerAt(target), isNull);
    expect(s.activeLayer, 0);
  });

  test(
    'clip chains use source alpha, even for a hidden mask, and group strength',
    () {
      final s = _scene();
      s.selectLayer(1);
      s.addLayer();
      _dots(s, 2, {48: 0xff00ffff, 64: 0xff00ffff, 80: 0xff00ffff});
      s.addLayer();
      _dots(s, 3, {64: _ink});
      expect(s.setLayerClip(2, 1), isTrue);
      expect(s.setLayerClip(1, 3), isTrue);
      s.setLayerVisible(3, false);
      expect(s.layerAt(const Offset(48, 64)), 0);
      expect(s.layerAt(const Offset(80, 64)), 0);
      expect(s.layerAt(target), 2);
      s.groupWithBelow(2);
      s.setGroupAppearance(1, visible: false);
      expect(s.layerAt(target), 0);
      s.setGroupAppearance(1, visible: true, opacity: 0);
      expect(s.layerAt(target), 0);
      s.setGroupAppearance(1, opacity: .75);
      expect(s.layerAt(target), 2);
    },
  );

  test(
    'neutral blend, preview and media occlusion follow the actual composite',
    () {
      final s = _scene();
      _dots(s, 1, {64: 0xffffffff});
      s.setLayerBlendMode(1, LayerBlendMode.multiply);
      expect(s.compositePixel(64, 64), _ink);
      expect(s.layerAt(target), 0);
      s.previewLayerAppearance(1, 1, LayerBlendMode.normal);
      expect(s.layerAt(target), 1);
      expect(s.layerPickerPixel(64, 64), 0xffffffff);
      s.clearLayerAppearancePreview();
      s.previewMediaAbove = {s.layerId(1): (x, y) => 0xffabdef0};
      expect(s.layerAt(target), isNull);
    },
  );

  test(
    'moved pixels and timeline cels never hit the old location or onion skin',
    () {
      final s = _scene();
      s.selectLayer(1);
      s.selection = const Rect.fromLTWH(60, 60, 10, 10);
      expect(s.moveSelection(12, 22), isTrue);
      expect(s.layerAt(target), 0);
      const moved = Offset(76, 86);
      expect(s.layerAt(moved), 1);
      s.setOnionSettings(1, 0, .5);
      s.setOnionPreview(true);
      s.addFrame();
      expect(s.layerAt(moved), isNull);
      s.selectFrame(0);
      expect(s.layerAt(moved), 1);
      final version = s.undoToken;
      final count = s.undoCount;
      for (var i = 0; i < 10; i++) {
        expect(s.layerAt(moved), 1);
      }
      expect(s.undoToken, version);
      expect(s.undoCount, count);
    },
  );

  Future<void> arm(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('dock-tools')));
    await t.pumpAndSettle();
    final item = find.text('Layer picker');
    await t.ensureVisible(item);
    await t.pumpAndSettle();
    await t.tap(item);
    await t.pumpAndSettle();
    expect(find.byType(TipAdjustmentPreview), findsNothing);
    expect(
      t.widget<ToolDock>(find.byType(ToolDock)).action,
      DrawingAction.layerPicker,
    );
  }

  testWidgets(
    'Tools picks under zoom and rotation, retaining colour, tip, pixels and history',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(_scene());
      final paper = view.paper;
      final s = paper.widget.doc as Sketch;
      final desktop = defaultTargetPlatform == TargetPlatform.windows;
      paper.zoom = 1.25;
      paper.rotation = .37;
      paper.pan = const Offset(24, 12);
      await t.binding.setSurfaceSize(
        desktop ? const Size(1240, 800) : const Size(400, 800),
      );
      await t.pumpAndSettle();
      paper.widget.gestures.drag = FingerDrag.navigate;
      s.color = 0xff22ccff;
      s.toggleLayerSelection(1);
      final history = (s.undoToken, s.undoCount, s.redoCount);
      final tool = s.tool;
      final pixel = s.compositePixel(48, 64);
      await arm(t);
      final pointer = await t.startGesture(
        view.screen(47.5, 64.5),
        kind: desktop ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
      );
      await t.pump(const Duration(milliseconds: 650));
      expect(lens, findsOneWidget);
      expect(t.getRect(lens).contains(view.screen(47.5, 64.5)), isFalse);
      expect(await lensColor(t), s.compositePixel(47, 64) & 0xffffff);
      await pointer.moveTo(view.screen(48.5, 64.5));
      await t.pump();
      expect(await lensColor(t), pixel & 0xffffff);
      expect(find.byKey(const ValueKey('finger-color-preview')), findsNothing);
      expect(find.byType(TipAdjustmentPreview), findsNothing);
      expect(s.activeLayer, 0);
      await pointer.up();
      await t.pump();
      expect(lens, findsNothing);
      expect(s.activeLayer, 1);
      expect(s.selectedLayerCount, 1);
      expect(s.color, 0xff22ccff);
      expect(s.tool, tool);
      expect(paper.widget.drawingAction, isNull);
      expect((s.undoToken, s.undoCount, s.redoCount), history);
      expect(s.compositePixel(48, 64), pixel);
      expect(find.text('Selected · Accent'), findsWidgets);
      expect(find.byType(TipAdjustmentPreview), findsNothing);
      await view.close();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'sub-screen-pixel artwork stays distinct and the lift chooses the last cell',
    (t) async {
      final view = CanvasSnapshot(t);
      final seed = Sketch(width: 128, height: 128);
      _dots(seed, 0, {63: 0xff2244dd, 64: 0xff2244dd});
      seed.addLayer();
      _dots(seed, 1, {64: 0xffff6600});
      seed.selectLayer(0);
      await view.open(seed);
      final paper = view.paper;
      final doc = paper.widget.doc as Sketch;
      paper.zoom = .25 / (paper.base as double);
      paper.rotation = -1.2;
      await arm(t);
      final left = view.screen(63.5, 64.5);
      final right = view.screen(64.5, 64.5);
      expect((right - left).distance, lessThan(1));
      final pointer = await t.startGesture(left);
      await t.pump();
      expect(await lensColor(t), 0x2244dd);
      // The adjacent document pixel rotates with the canvas in the lens.
      expect(await lensColor(t, dx: 4, dy: -10), 0xff6600);
      await pointer.moveTo(view.screen(-.5, 64.5));
      await t.pump();
      expect(lens, findsNothing);
      await pointer.moveTo(right);
      await t.pump();
      expect(await lensColor(t), 0xff6600);
      expect(doc.activeLayer, 0);
      await pointer.up();
      await t.pump();
      expect(lens, findsNothing);
      expect(doc.activeLayer, 1);
      await view.close();
    },
  );

  testWidgets(
    'blocked hits, blank paper, cancelled taps and pinch preserve selection',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(_scene()..setLayerLocked(1, true));
      final s = view.paper.widget.doc as Sketch;
      s.selection = const Rect.fromLTWH(32, 30, 40, 50);
      final before = (
        s.activeLayer,
        s.selection,
        s.color,
        s.undoToken,
        s.redoCount,
      );
      await arm(t);
      final contact = await t.startGesture(view.screen(64.5, 64.5));
      await t.pump();
      expect(lens, findsOneWidget);
      await contact.cancel();
      await t.pump();
      expect(lens, findsNothing);
      expect(view.paper.widget.drawingAction, DrawingAction.layerPicker);
      final one = await t.startGesture(view.screen(64.5, 64.5));
      await t.pump();
      expect(lens, findsOneWidget);
      final two = await t.startGesture(view.screen(96, 96));
      await two.moveBy(const Offset(0, 55));
      await t.pump();
      expect(lens, findsNothing);
      await one.up();
      await two.up();
      await t.pumpAndSettle();
      expect(view.paper.widget.drawingAction, DrawingAction.layerPicker);
      await t.tapAt(view.screen(64.5, 64.5));
      await t.pump();
      expect(find.text('Locked · Accent'), findsWidgets);
      expect(s.isUserLocked(1), isTrue);
      expect((
        s.activeLayer,
        s.selection,
        s.color,
        s.undoToken,
        s.redoCount,
      ), before);
      await arm(t);
      await t.tapAt(view.screen(72, 74));
      await t.pump();
      expect(find.text('No visible layer here'), findsWidgets);
      expect((
        s.activeLayer,
        s.selection,
        s.color,
        s.undoToken,
        s.redoCount,
      ), before);
      await view.close();
    },
  );

  testWidgets(
    'assigned hold and stylus picker never sample colour or exit the eraser',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(_scene());
      final paper = view.paper;
      final doc = paper.widget.doc as Sketch;
      paper.widget.gestures
        ..drag = FingerDrag.navigate
        ..hold = PenShortcut.layerPicker;
      final before = (doc.color, doc.undoToken, doc.redoCount);
      final held = await t.startGesture(view.screen(64.5, 64.5));
      await t.pump(const Duration(milliseconds: 630));
      expect(lens, findsOneWidget);
      expect(doc.activeLayer, 0);
      await held.moveTo(view.screen(48.5, 64.5));
      await t.pump();
      expect(await lensColor(t), _ink & 0xffffff);
      expect(doc.activeLayer, 0);
      await held.up();
      await t.pump();
      expect(lens, findsNothing);
      expect(doc.activeLayer, 1);
      await t.tap(find.byKey(const ValueKey('dock-eraser')));
      await t.pumpAndSettle();
      expect(doc.tool, DrawingTool.eraser);
      await arm(t);
      final pen = await t.startGesture(
        view.screen(64.5, 64.5),
        kind: PointerDeviceKind.stylus,
      );
      await t.pump();
      expect(lens, findsOneWidget);
      await pen.moveTo(view.screen(80.5, 64.5));
      await t.pump();
      expect(doc.activeLayer, 1);
      await pen.up();
      await t.pump();
      expect(lens, findsNothing);
      expect(doc.activeLayer, 0);
      expect(doc.tool, DrawingTool.eraser);
      expect((doc.color, doc.undoToken, doc.redoCount), before);
      await view.close();
    },
  );

  testWidgets('picking from Hand restores the highlighted tray shortcut', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(_scene());
    await t.tap(find.byKey(const ValueKey('dock-tools')));
    await t.pumpAndSettle();
    await t.tap(find.text('Hand'));
    await t.pumpAndSettle();
    await arm(t);
    await t.tapAt(view.screen(64.5, 64.5));
    await t.pump();
    final dock = t.widget<ToolDock>(find.byType(ToolDock));
    expect(dock.action, DrawingAction.hand);
    expect(dock.shortcut, TrayTool.hand);
    expect(view.paper.widget.doc.activeLayer, 1);
    await view.close();
  });

  testWidgets(
    'a pick button pressed mid-stroke cannot cancel or split the active ink',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(_scene());
      final paper = view.paper;
      final doc = paper.widget.doc as Sketch;
      paper.widget.gestures.primary = PenShortcut.layerPicker;
      final before = doc.undoCount;
      const id = 95;
      const pen = PointerDeviceKind.stylus;
      final stroke = await t.startGesture(
        view.screen(38, 44),
        kind: pen,
        pointer: id,
      );
      await stroke.moveTo(
        view.screen(51, 54),
        timeStamp: const Duration(milliseconds: 16),
      );
      await t.sendEventToBinding(
        PointerMoveEvent(
          pointer: id,
          kind: pen,
          position: view.screen(64.5, 64.5),
          buttons: kPrimaryStylusButton | kStylusContact,
          timeStamp: const Duration(milliseconds: 32),
        ),
      );
      await stroke.moveTo(
        view.screen(80, 80),
        timeStamp: const Duration(milliseconds: 48),
      );
      await stroke.up(timeStamp: const Duration(milliseconds: 60));
      await view.settleInk();
      expect(doc.activeLayer, 0);
      expect(doc.undoCount, before + 1);
      expect(doc.read(38, 44), isNot(0));
      expect(doc.read(80, 80), isNot(0));
      doc.undo();
      expect(doc.read(38, 44), 0);
      expect(doc.read(80, 80), 0);
      await view.close();
    },
  );
}
