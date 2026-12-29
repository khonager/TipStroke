import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tile_overview.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

Future<Sketch> _open(WidgetTester t, CanvasSnapshot view, InkMode mode) async {
  await view.open(Sketch(width: 384, height: 240));
  await t.pumpAndSettle();
  final Sketch doc = view.paper.widget.doc;
  final tip = (await t.runAsync(paintTip))!
    ..stabilization = 0
    ..spacing = .18
    ..secondary = (await t.runAsync(() => roundStamp(76, .28)))!
    ..independentMask = true;
  tip.dynamics!.values['wetVariation'] = .24;
  doc
    ..inkMode = mode
    ..tool = DrawingTool.pen
    ..libraryBrush = tip
    ..size = 96
    ..color = 0xff21843d;
  await t.pump();
  return doc;
}

Future<void> _lift(WidgetTester t, CanvasSnapshot view) async {
  final pen = await t.startGesture(
    view.screen(80, 90),
    kind: PointerDeviceKind.stylus,
  );
  await pen.moveTo(
    view.screen(190, 152),
    timeStamp: const Duration(milliseconds: 10),
  );
  await pen.moveTo(
    view.screen(295, 98),
    timeStamp: const Duration(milliseconds: 20),
  );
  await pen.up(timeStamp: const Duration(milliseconds: 24));
}

void main() {
  testWidgets(
    'pinching during Viewport release refines current textures in batches',
    (t) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      final seed = Sketch(width: 1536, height: 1536);
      final tiles = {
        for (var y = 4; y < 8; y++)
          for (var x = 4; x < 8; x++)
            y * seed.columns + x: Uint32List(Sketch.tilePixels)
              ..fillRange(0, Sketch.tilePixels, 0xff125690 + x + y),
      };
      seed.addImportedTiles(0, tiles);
      final view = CanvasSnapshot(t);
      await view.open(seed);
      try {
        final dynamic paper = view.paper;
        final Sketch doc = paper.widget.doc;
        doc
          ..inkMode = InkMode.viewport
          ..tool = DrawingTool.pen
          ..libraryBrush = ((await t.runAsync(paintTip))!..stabilization = 0)
          ..size = 96
          ..color = 0xffcf2139;
        Future<void> settle() async {
          await t.pumpAndSettle();
          for (int i = 0; i < 80 && paper.pending.isNotEmpty; i++) {
            await view.cycle();
          }
          expect(paper.pending, isEmpty);
        }

        int side() =>
            Sketch.tileSize ~/
            overviewStep(paper.base * paper.zoom, Sketch.tileSize);
        await settle();
        final before = side();
        for (final key in tiles.keys) {
          expect(paper.images[key].width, before);
        }
        // An independent stripe above the warm tiles should not change them.
        final pen = await t.startGesture(
          view.screen(520, 350),
          kind: PointerDeviceKind.stylus,
        );
        await pen.moveTo(view.screen(960, 350));
        await pen.up();
        expect(paper.viewportPending, isTrue);
        final center = t.getCenter(view.canvas);
        final a = await t.startGesture(center - const Offset(50, 0));
        final b = await t.startGesture(center + const Offset(50, 0));
        await a.moveTo(center - const Offset(100, 0));
        await b.moveTo(center + const Offset(100, 0));
        await a.up();
        await b.up();
        expect(paper.viewportPending, isTrue);
        await t.pump();
        final after = side();
        expect(after, greaterThan(before));
        expect(
          tiles.keys.where(
            (key) =>
                paper.pending.contains(key) || paper.images[key].width == after,
          ),
          hasLength(4),
        );
        await view.settleInk();
        await settle();
        expect(doc.wetStroke, isFalse);
        expect(doc.read(720, 350), isNot(0));
        for (final key in tiles.keys) {
          expect(paper.images[key].width, after);
          expect(doc.rawPaintTile(key, 0), tiles[key]);
        }
        final ink = doc.read(720, 350);
        doc.undo();
        expect(doc.read(720, 350), 0);
        doc.redo();
        expect(doc.read(720, 350), ink);
      } finally {
        await view.close();
      }
    },
  );

  testWidgets('Viewport pinch and pan leave lifted wet dual work scheduled', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final reference = await _open(t, view, InkMode.baseline);
    await _lift(t, view);
    await t.pumpAndSettle();
    final expected = pixels(reference);
    expect(expected.any((p) => p != 0), isTrue);
    await view.close();

    final doc = await _open(t, view, InkMode.viewport);
    final dynamic paper = view.paper;
    final GestureOptions gestures = paper.widget.gestures;
    gestures.drag = FingerDrag.draw;
    await _lift(t, view);
    final contact = doc.contactId;
    void stillQueued() {
      expect(doc.wetStroke, isTrue);
      expect(doc.contactId, contact);
      expect(doc.undoCount, 0);
    }

    stillQueued();
    final center = t.getCenter(view.canvas);
    final zoom = paper.zoom as double;
    final first = await t.startGesture(center - const Offset(40, 0));
    stillQueued();
    final second = await t.startGesture(center + const Offset(40, 0));
    await first.moveTo(center - const Offset(84, 96));
    await second.moveTo(center + const Offset(84, 96));
    expect(paper.zoom, greaterThan(zoom * 2));
    expect((paper.rotation as double).abs(), greaterThan(.1));
    await first.up();
    await second.up();
    expect(doc.galleryRotationQuarterTurns, 1);
    stillQueued();

    // No frame pump yet. A synchronous fence anywhere on the input path
    // would have finished the old stroke, even on a very fast host.
    final Offset pan = paper.pan;
    gestures.drag = FingerDrag.navigate;
    final finger = await t.startGesture(center);
    await finger.moveBy(const Offset(-18, 25));
    await finger.up();
    expect(paper.pan, pan + const Offset(-18, 25));
    stillQueued();
    final mouse = await t.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    await mouse.moveBy(const Offset(22, 0));
    await mouse.up();
    final Offset afterMouse = paper.pan;
    expect(afterMouse.dx, closeTo(pan.dx + 4, .001));
    expect(afterMouse.dy, closeTo(pan.dy + 25, .001));
    stillQueued();
    await view.settleInk();
    expect(doc.wetStroke, isFalse);
    expect(doc.undoCount, 1);
    expect(pixels(doc), expected);
    final edit = doc.editLastStroke()!;
    final replay = edit.preview();
    await t.pumpAndSettle();
    expect(await replay, isTrue);
    expect(pixels(doc), expected);
    edit.cancel();
    doc.undo();
    expect(doc.tiles, isEmpty);
    doc.redo();
    expect(pixels(doc), expected);
    await view.close();
  });

  testWidgets('a lone finger during release still draws, taps or cancels', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await _open(t, view, InkMode.viewport);
    final GestureOptions gestures = view.paper.widget.gestures;
    gestures
      ..drag = FingerDrag.draw
      ..hold = PenShortcut.none;
    for (final action in ['cancel', 'tap', 'drag', 'wait']) {
      await _lift(t, view);
      final finger = await t.startGesture(view.screen(100, 199));
      expect(doc.wetStroke, isTrue);
      expect(doc.undoCount, 0);
      if (action == 'cancel') {
        await finger.cancel();
        expect(doc.wetStroke, isTrue);
      } else {
        if (action == 'wait') await t.pumpAndSettle();
        if (action == 'drag') await finger.moveTo(view.screen(300, 199));
        await finger.up();
      }
      await t.pumpAndSettle();
      // A queued stroke can be waiting on the ordered worker even when
      // Flutter has no frame scheduled. Only yield after checking input.
      for (int i = 0; i < 500 && view.paper.viewportPending; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(doc.wetStroke, isFalse, reason: action);
      expect(doc.undoCount, action == 'cancel' ? 1 : 2, reason: action);
      if (action != 'cancel') {
        expect(doc.read(100, 199), isNot(0));
        if (action == 'drag') expect(doc.read(285, 199), isNot(0));
        doc.undo();
      }
      expect(doc.read(100, 199), 0);
      expect(doc.read(80, 90), isNot(0));
      doc.undo();
      expect(doc.tiles, isEmpty);
      await t.pump();
    }
    await view.close();
  });

  testWidgets('two-finger undo still fences and reverts the lifted stroke', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await _open(t, view, InkMode.viewport);
    final GestureOptions gestures = view.paper.widget.gestures;
    gestures
      ..drag = FingerDrag.draw
      ..two = PenShortcut.undo;
    await _lift(t, view);
    final center = t.getCenter(view.canvas);
    final a = await t.startGesture(center - const Offset(40, 0));
    final b = await t.startGesture(center + const Offset(40, 0));
    await a.up();
    expect(doc.wetStroke, isTrue);
    await b.up();
    expect(doc.wetStroke, isTrue);
    await view.settleInk();
    expect(doc.wetStroke, isFalse);
    expect(doc.tiles, isEmpty);
    doc.redo();
    expect(doc.read(80, 90), isNot(0));
    await view.close();
  });
}
