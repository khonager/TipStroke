import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/photo_layer.dart';
import 'package:ink_lab/cel_tiles.dart';
import 'package:ink_lab/photo_scale_slider.dart';
import 'package:ink_lab/photo_snapping.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/warp_mesh.dart';

import 'support/canvas_snapshot.dart';

const blue = 0xff234575, green = 0xff37b852, red = 0xffe73722;
Future<Sketch> scene({required bool foreground}) async {
  final src = img.Image(width: 32, height: 24, numChannels: 4)
    ..clear(img.ColorRgba8(231, 55, 34, 255));
  final erase = img.Image(width: 256, height: 256, numChannels: 4);
  img.fillRect(
    erase,
    x1: 6,
    y1: 5,
    x2: 12,
    y2: 18,
    color: img.ColorRgba8(0, 0, 0, 255),
  );
  final image = img.encodePng(src), mask = img.encodePng(erase);
  final photo = PhotoLayer.fromMetadata({
    'width': 32, 'height': 24, 'imageBytes': image.length,
    'masks': [
      [0, 0, mask.length],
    ],
    'x': 28, 'y': 56, 'scale': 1, 'angle': 0, 'stretchX': 1,
    'stretchY': 1, 'filtered': false,
    'crop': [0, 0, .8, 0, .8, 1, 0, 1],
    // Offset the source within the mesh. The mask must travel through it too.
    'warp': [
      for (final p in WarpMesh.identity().points) ...[p.dx + .125, p.dy],
    ],
  }, Uint8List.fromList([...image, ...mask]));
  final doc = Sketch(width: 96, height: 96)..setBackground(0xfff0cc57, 1);
  doc.addFrame();
  doc.addFrame();
  doc.selectFrame(1);
  final base = Uint32List(Sketch.tilePixels);
  for (int y = 30; y < 85; y++) {
    for (int x = 5; x < 90; x++) {
      base[y * Sketch.tileSize + x] = blue;
    }
  }
  doc.addImportedTiles(0, {0: base});
  doc.addLayer();
  await doc.placePhoto(1, photo);
  if (foreground) {
    doc.addLayer();
    final stripe = Uint32List(Sketch.tilePixels);
    for (int y = 30; y < 85; y++) {
      for (int x = 49; x < 54; x++) {
        stripe[y * Sketch.tileSize + x] = green;
      }
    }
    doc.addImportedTiles(2, {0: stripe});
    doc.selectLayer(1);
  }
  return doc;
}

Future<void> extra(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('More image actions'));
  await tester.pumpAndSettle();
  final action = find.text(label);
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('photo pinch stays on the image and the stick moves only the camera', (t) async {
    final view = CanvasSnapshot(t);
    final seed = (await t.runAsync(() async {
      final doc = await scene(foreground: false);
      await doc.placePhoto(1, doc.layerPhoto(1)!.resetShape().withCrop(null).positioned(48, 48, 1, 0));
      return doc;
    }))!;
    await view.open(seed);
    final result = view.paper.transformPhoto() as Future<bool>;
    for (var i = 0; i < 80 && view.paper.motionOverlay == null; i++) {
      await view.cycle();
    }
    final stick = find.byKey(const ValueKey('canvas-thumbstick'));
    expect(stick, findsNothing);
    final center = view.screen(48, 48);
    final outside = center + const Offset(0, 200);
    await t.dragFrom(outside, const Offset(40, 0));
    await t.pump();
    expect(view.paper.pan, const Offset(40, 0));
    final left = await t.startGesture(outside);
    final right = await t.startGesture(outside + const Offset(160, 0));
    await right.moveBy(const Offset(-100, 0), timeStamp: const Duration(milliseconds: 60));
    await right.up(timeStamp: const Duration(milliseconds: 90));
    await left.up(timeStamp: const Duration(milliseconds: 100));
    await t.pumpAndSettle();
    expect(view.paper.pan, Offset.zero);
    expect(view.paper.zoom, 1);
    final a = await t.startGesture(center - const Offset(30, 0));
    final b = await t.startGesture(center + const Offset(30, 0));
    await a.moveTo(center - const Offset(240, 0));
    await t.pump();
    await b.moveTo(center + const Offset(240, 0));
    await b.up();
    await a.moveBy(const Offset(0, 40));
    await a.up();
    await t.pumpAndSettle();
    final pose = view.paper.motionOverlay.pose as PhotoLayer;
    expect(pose.scale, closeTo(8, .001));
    expect(pose.x, closeTo(48, .001));
    expect(pose.y, closeTo(48, .001));
    expect(view.paper.zoom, 1);
    expect(stick.hitTestable(), findsOneWidget);
    final thumb = await t.startGesture(t.getCenter(stick));
    await thumb.moveBy(const Offset(-32, 0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    await thumb.up();
    await t.pumpAndSettle();
    expect(view.paper.pan.dx, lessThan(0));
    expect(view.paper.motionOverlay.pose, same(pose));
    await t.tap(stick);
    await t.pumpAndSettle();
    expect(view.paper.pan, Offset.zero);
    final c = await t.startGesture(center - const Offset(120, 0));
    final d = await t.startGesture(center + const Offset(120, 0));
    await c.moveBy(const Offset(90, 0), timeStamp: const Duration(milliseconds: 60));
    await d.moveBy(const Offset(-90, 0), timeStamp: const Duration(milliseconds: 70));
    await c.up(timeStamp: const Duration(milliseconds: 90));
    await d.up(timeStamp: const Duration(milliseconds: 100));
    await t.pumpAndSettle();
    expect(view.paper.motionOverlay.pose.scale, closeTo(2, .001));
    expect(stick, findsNothing);
    expect(view.paper.zoom, 1);
    await t.binding.handlePopRoute();
    await view.cycle();
    expect(await result, isFalse);
    await view.close();
  });

  testWidgets('bottom rotation and two-finger camera are independent on a tablet', (t) async {
    final view = CanvasSnapshot(t);
    final seed = (await t.runAsync(() async {
      final doc = await scene(foreground: false);
      await doc.placePhoto(1, doc.layerPhoto(1)!.resetShape().withCrop(null));
      return doc;
    }))!;
    await view.open(seed);
    await t.binding.setSurfaceSize(const Size(1100, 700));
    await t.pumpAndSettle();
    final live = view.paper.widget.doc as Sketch;
    final original = live.layerPhoto(1)!;
    final undo = live.undoCount;
    final result = view.paper.transformPhoto() as Future<bool>;
    for (var i = 0; i < 80 && view.paper.motionOverlay == null; i++) {
      await view.cycle();
    }
    expect(find.byKey(const ValueKey('dock-select')).hitTestable(), findsOneWidget);
    expect(find.text('Layers').hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('transform-photo-opacity')).hitTestable(), findsOneWidget);
    final center = view.screen(28, 56);
    final bottom = view.screen(28, 68) + const Offset(0, 36);
    final handle = await t.startGesture(bottom);
    await handle.moveTo(center + Offset(-(bottom - center).dy, 0));
    await t.pump();
    await handle.up();
    await view.cycle();
    final turned = view.paper.motionOverlay.pose as PhotoLayer;
    expect(turned.angle, closeTo(90, .01));
    expect(turned.x, closeTo(original.x, .001));
    expect(turned.y, closeTo(original.y, .001));
    expect(turned.scale, original.scale);
    expect(view.paper.rotation, 0);

    for (final mode in ['Move', 'Crop', 'Warp']) {
      await t.tap(find.byTooltip('$mode image'));
      await t.pumpAndSettle();
      final before = view.screen(28, 56);
      final zoom = view.paper.zoom as double;
      final rotation = view.paper.rotation as double;
      final a = await t.startGesture(before - const Offset(110, 0));
      final b = await t.startGesture(before + const Offset(110, 0));
      await a.moveTo(before + const Offset(-105, -8));
      await b.moveTo(before + const Offset(125, 8));
      await t.pump();
      await a.up();
      await b.moveBy(const Offset(35, 40));
      await b.up();
      await view.cycle();
      expect(view.paper.zoom, greaterThan(zoom));
      expect(view.paper.rotation, greaterThan(rotation));
      expect((view.screen(28, 56) - before - const Offset(10, 0)).distance, lessThan(.01));
      expect(view.paper.motionOverlay.pose, same(turned));
    }
    final camera = view.screen(28, 56);
    await t.binding.handlePopRoute();
    await view.cycle();
    expect(await result, isFalse);
    expect(view.screen(28, 56), camera);
    expect(live.layerPhoto(1), same(original));
    expect(live.undoCount, undo);

    final next = view.paper.transformPhoto() as Future<bool>;
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('transform-photo-opacity')));
    await t.pump();
    await t.tap(find.bySemanticsIdentifier('editor-layers'));
    for (var i = 0; i < 80 && find.byKey(const ValueKey('transform-photo-on-canvas')).evaluate().isNotEmpty; i++) {
      await view.cycle();
    }
    await t.pumpAndSettle();
    expect(await next, isTrue);
    expect(live.layerOpacity(1), closeTo(.5, .02));
    expect(live.undoCount, undo + 1);
    expect(find.byTooltip('Expand settings for ${live.layerName(1)}'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await view.close();
  });

  testWidgets('phone transform retains both pictures and commits crop, drag and opacity together', (t) async {
    final view = CanvasSnapshot(t);
    await view.open((await t.runAsync(() => scene(foreground: true)))!);
    await t.binding.setSurfaceSize(const Size(390, 844));
    await t.pumpAndSettle();
    final live = view.paper.widget.doc as Sketch;
    live.selectLayer(1);
    live.setOnionPreview(false);
    final original = live.layerPhoto(1)!;
    final undo = live.undoCount;
    for (final apply in [false, true]) {
      final result = view.paper.transformPhoto() as Future<bool>;
      for (var i = 0; i < 80 && view.paper.motionOverlay == null; i++) {
        await view.cycle();
      }
      final image = view.paper.motionOverlay.image;
      final front = view.paper.motionOverlay.foreground;
      expect(front, isNotNull);
      await t.dragFrom(view.screen(28, 56), view.screen(40, 56) - view.screen(28, 56));
      await t.pump();
      expect(view.paper.motionOverlay.pose.x, closeTo(40, .01));
      await t.tap(find.byTooltip('Crop image'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Clear crop'));
      await t.pumpAndSettle();
      await t.dragFrom(view.screen(31, 49), view.screen(49, 63) - view.screen(31, 49));
      await t.pump();
      final crop = view.paper.motionOverlay.pose.crop as List<double>;
      expect(crop[0], closeTo(7 / 32, .01));
      expect(crop[5], closeTo(19 / 24, .01));
      await t.tap(find.byTooltip('Image opacity'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('transform-photo-opacity')));
      await t.pumpAndSettle();
      expect(view.paper.motionOverlay.opacity, closeTo(.5, .02));
      expect(view.paper.motionOverlay.image, same(image));
      expect(view.paper.motionOverlay.foreground, same(front));
      expect(live.layerOpacity(1), 1);
      expect(live.layerPhoto(1), same(original));
      await t.tap(find.byTooltip(apply ? 'Apply transform' : 'Cancel'));
      for (var i = 0; i < 80 && view.paper.motionOverlay != null; i++) {
        await view.cycle();
      }
      expect(await result, apply);
      if (apply) {
        expect(live.layerOpacity(1), closeTo(.5, .02));
        expect(live.layerPhoto(1)!.crop, crop);
        expect(live.undoCount, undo + 1);
        live.undo();
      }
      expect(live.layerPhoto(1), same(original));
      expect(live.layerOpacity(1), 1);
      expect(live.undoCount, undo);
    }
    await view.close();
  });

  test('long moving photos keep late cels compressed and editable', () async {
    final doc = Sketch(width: 640, height: 640);
    final src = img.Image(width: 32, height: 32, numChannels: 4)
      ..clear(img.ColorRgba8(220, 30, 45, 255));
    final png = img.encodePng(src);
    final photo = PhotoLayer.fromMetadata({
      'width': 32, 'height': 32, 'imageBytes': png.length, 'masks': [],
      'x': 300, 'y': 320, 'scale': 18, 'angle': 0, 'filtered': false,
      'stretchX': 1, 'stretchY': 1,
    }, png);
    doc.configureImportedTimeline(
      [for (var i = 0; i < 16; i++) (id: 'cel-$i', exposure: 1)],
      fps: 12, mode: PlaybackMode.loop, selected: 0,
    );
    await doc.placePhoto(0, photo);
    final end = photo.positioned(340, 320, 18, 0);
    expect(await doc.recordImageMotion(
      [(micros: 0, pose: photo), (micros: 10000, pose: end)],
      0, 15, RecordingTiming.fitRange,
    ), isTrue);
    final cold = doc.snapshotForDisk().layers.single.cels[doc.frameId(15)] as CelTiles;
    expect(cold.encoded, isNotEmpty);
    expect(cold.residentBuffers, isEmpty);
    final directory = Directory.systemTemp.createTempSync('cold-photo-motion');
    addTearDown(() => directory.deleteSync(recursive: true));
    final store = SketchStore(File('${directory.path}/sketch'));
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    await reopened.prepareFrame(15, () => true);
    reopened.selectFrame(15);
    expect(reopened.layerPhoto(0)!.x, 340);
    expect(reopened.read(320, 320), 0xffdc1e2d);
    await doc.prepareFrame(15, () => true);
    doc.selectFrame(15);
    expect(doc.read(320, 320), 0xffdc1e2d);
    expect(doc.layerPhoto(0)!.x, 340);
    doc.undo();
    expect(doc.layerPhoto(0)!.x, 300);
    doc.redo();
    doc.selectFrame(15);
    expect(doc.read(320, 320), 0xffdc1e2d);
  });
  test('a held photo motion across 300 cels keeps prior undo history', () async {
    final doc = Sketch(width: 96, height: 96);
    doc.configureImportedTimeline(
      [for (var i = 0; i < 300; i++) (id: 'cel-$i', exposure: 1)],
      fps: 12, mode: PlaybackMode.loop, selected: 0,
    );
    final source = (await scene(foreground: false)).layerPhoto(1)!;
    final destination = source.positioned(60, 56, 1, 0);
    await doc.placePhoto(0, source);
    final before = doc.undoTileWeight;
    expect(await doc.recordImageMotion(
      [(micros: 0, pose: source), (micros: 10000, pose: destination)],
      0, 299, RecordingTiming.realTime,
    ), isTrue);
    expect(doc.undoTileWeight - before, inInclusiveRange(1, 5));
    doc.selectFrame(299);
    expect(doc.layerPhoto(0)!.x, 60);
    doc.undo();
    expect(doc.layerPhoto(0)!.x, source.x);
    doc.undo();
    expect(doc.layerPhoto(0), isNull);
  });

  test('recorded image motion blends a flat mesh into a warp and switches crops at halfway', () async {
    final doc = await scene(foreground: false);
    final warped = doc.layerPhoto(1)!;
    final flat = warped.resetShape().croppedToCanvasRect(const Rect.fromLTWH(8, 8, 16, 16));
    final early = flat.interpolateMotion(warped, .25);
    final middle = flat.interpolateMotion(warped, .5);
    expect(early.crop, same(flat.crop));
    expect(middle.crop, same(warped.crop));
    expect(early.warp![0], closeTo(.03125, 1e-8));
    expect(middle.warp![0], closeTo(.0625, 1e-8));
    expect(warped.interpolateMotion(flat, .5).warp, middle.warp);
    expect(flat.interpolateMotion(warped, 0), same(flat));
    expect(flat.interpolateMotion(warped, 1), same(warped));
  });

  test(
    'photo snapping follows warped bounds, zoom and neighboring rotation',
    () async {
      final doc = await scene(foreground: false);
      final photo = doc.layerPhoto(1)!;
      final canvas = PhotoSnapping(const Rect.fromLTWH(0, 0, 96, 96), []);
      // This mesh shifts the source four document pixels to the right.
      final raw = photo.positioned(45, 50, 1, 1);
      final snapped = canvas.align(raw, 15, .5, 1);
      expect([snapped.x, snapped.y, snapped.angle], [44, 48, 0]);
      final zoomed = canvas.align(raw, 15, .5, 20);
      expect([zoomed.x, zoomed.y], [45, 50]);
      final neighbor = photo.positioned(200, 190, 1, 18);
      final targets = PhotoSnapping(const Rect.fromLTWH(0, 0, 96, 96), [
        neighbor,
      ]);
      final aligned = targets.align(
        photo.positioned(201, 191, 1, 377),
        90,
        1,
        1,
      );
      expect(aligned.angle, 378);
      expect(aligned.x, closeTo(200, 1e-8));
      expect(aligned.y, closeTo(190, 1e-8));
      expect(GestureOptions().imageSnapping, isFalse);
      final prefs = GestureOptions()
        ..imageSnapping = true
        ..imageSnapAngle = 90
        ..imageSnapStrength = .75;
      final restored = GestureOptions()..restore(prefs.toJson());
      expect(restored.toJson(), prefs.toJson());
    },
  );

  testWidgets(
    'inline image scale previews the chosen cel and records one edit on release',
    (t) async {
      final seed = (await t.runAsync(() => scene(foreground: true)))!;
      final view = CanvasSnapshot(t);
      await view.open(seed);
      final live = view.paper.widget.doc as Sketch;
      final original = live.layerPhoto(1)!;
      final before = live.undoCount;
      await t.tap(find.bySemanticsIdentifier('editor-layers'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Expand settings for ${live.layerName(1)}'));
      await t.pumpAndSettle();
      final finder = find.descendant(
        of: find.byType(PhotoScaleSlider),
        matching: find.byType(Slider),
      );
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
      final center = t.getCenter(finder);
      final canceled = await t.startGesture(center);
      await canceled.moveBy(const Offset(24, 0));
      await view.cycle();
      await canceled.cancel();
      await view.cycle();
      expect(live.undoCount, before);
      expect(live.layerPhoto(1)!.scale, original.scale);
      expect(t.widget<Slider>(finder).value, original.scale);
      final gesture = await t.startGesture(t.getCenter(finder));
      await gesture.moveBy(const Offset(30, 0));
      await t.pump();
      final scale = t.widget<Slider>(finder).value;
      expect(scale, greaterThan(1));
      final comparison = Sketch()..restoreFromDisk(live.snapshotForDisk());
      await t.runAsync(
        () => comparison.placePhoto(
          1,
          original.positioned(original.x, original.y, scale, original.angle),
        ),
      );
      final expected = comparison.compositeTile(0)!;
      expect(listEquals(expected, live.compositeTile(0)), isFalse);
      for (var i = 0; i < 80; i++) {
        await view.cycle();
        if (listEquals(expected, live.compositeTile(0, showPhotoPreview: true)))
          break;
      }
      expect(
        listEquals(expected, live.compositeTile(0, showPhotoPreview: true)),
        isTrue,
      );
      expect(live.layerPhoto(1)!.scale, original.scale);
      expect(live.undoCount, before);
      await gesture.up();
      for (var i = 0; i < 80 && live.undoCount == before; i++)
        await view.cycle();
      expect(live.undoCount, before + 1);
      final result = live.layerPhoto(1)!;
      expect(result.scale, greaterThan(1));
      expect(
        [result.x, result.y, result.angle],
        [original.x, original.y, original.angle],
      );
      expect(result.original, same(original.original));
      live.undo();
      expect(live.layerPhoto(1)!.scale, original.scale);
      await view.close();
    },
  );

  testWidgets(
    'photo mesh tools preview without changing the source and commit one editable pose',
    (t) async {
      final seed = (await t.runAsync(() => scene(foreground: false)))!;
      final view = CanvasSnapshot(t);
      await view.open(seed);
      final live = view.paper.widget.doc as Sketch;
      final original = live.layerPhoto(1)!;
      await t.tap(find.byKey(const ValueKey('dock-select')));
      await t.pumpAndSettle();
      Future<void> open() async {
        await t.tap(find.byTooltip('More selection actions'));
        await t.pumpAndSettle();
        await t.tap(find.text('Transform image'));
        await t.pumpAndSettle();
      }

      Future<void> deform(String mode, double x, double y) async {
        if (mode == 'Warp') {
          await t.tap(find.byTooltip('Warp image'));
        } else {
          await extra(t, mode);
        }
        await t.pump();
        final gesture = await t.startGesture(view.screen(x, y));
        await gesture.moveTo(view.screen(x + 3, y));
        await t.pump();
        await gesture.moveTo(view.screen(x + 4, y + 1));
        await t.pump();
        await gesture.up();
        for (var i = 0; i < 20; i++) await view.cycle();
        expect(live.layerPhoto(1), same(original));
        expect(
          view.paper.motionOverlay.pose.warp,
          isNot(orderedEquals(original.warp!)),
          reason: mode,
        );
      }

      final before = live.undoCount;
      await open();
      // A fingertip can land beside the smaller dot and still scale.
      final resize = await t.startGesture(view.screen(16, 44) + const Offset(12, 8));
      await resize.moveTo(view.screen(13, 41));
      await t.pump();
      await resize.moveTo(view.screen(9, 38));
      await t.pump();
      await resize.up();
      for (var i = 0; i < 20; i++) await view.cycle();
      final scaled = view.paper.motionOverlay.pose as PhotoLayer;
      expect(scaled.scale, greaterThan(original.scale));
      expect([scaled.x, scaled.y], [original.x, original.y]);
      await extra(t, 'Reset image transform');
      final center = view.screen(26.8, 56);
      final bottom = view.screen(26.8, 68) + const Offset(0, 36);
      await t.dragFrom(bottom, center + Offset((bottom - center).dy, 0) - bottom);
      await view.cycle();
      final turned = view.paper.motionOverlay.pose as PhotoLayer;
      expect(turned.angle, closeTo(-90, .01));
      final pivot = turned.documentCoordinates(const Offset(.4625, .5));
      expect((pivot - const Offset(26.8, 56)).distance, lessThan(.01));
      await extra(t, 'Reset image shape');
      for (var i = 0; i < 20; i++) await view.cycle();
      final reset = view.paper.motionOverlay.pose as PhotoLayer;
      expect(reset.warp, isNull);
      expect(reset.original, same(original.original));
      expect(reset.crop, original.crop);
      expect(reset.scale, turned.scale);
      await t.tap(find.byTooltip('Cancel'));
      await view.cycle();
      expect(live.layerPhoto(1), same(original));
      expect(live.undoCount, before);
      for (final mode in ['Warp', 'Distort', 'Push', 'Bulge', 'Pinch']) {
        await open();
        final corner = mode == 'Distort';
        await deform(mode, corner ? 16 : 32, corner ? 44 : 56);
        await t.tap(find.byTooltip(mode == 'Pinch' ? 'Apply transform' : 'Cancel'));
        for (
          var i = 0;
          i < 80 && find.byKey(const ValueKey('transform-photo-on-canvas')).evaluate().isNotEmpty;
          i++
        ) {
          await view.cycle();
        }
        expect(live.undoCount, before + (mode == 'Pinch' ? 1 : 0));
      }
      final reopened = Sketch()..restoreFromDisk(live.snapshotForDisk());
      expect(
        reopened.layerPhoto(1)!.warp,
        orderedEquals(live.layerPhoto(1)!.warp!),
      );
      expect(
        reopened.layerPhoto(1)!.original,
        orderedEquals(original.original),
      );
      live.undo();
      expect(live.layerPhoto(1)!.warp, orderedEquals(original.warp!));
    },
  );

  testWidgets('a layer can be transformed on the canvas as a single edit', (
    tester,
  ) async {
    final doc = (await tester.runAsync(() => scene(foreground: true)))!;
    final view = CanvasSnapshot(tester);
    await view.open(doc);
    final live = view.paper.widget.doc as Sketch;
    final layer = live.layerName(1);
    final original = live.layerPhoto(1)!;
    final before = live.undoCount;
    await tester.tap(find.bySemanticsIdentifier('editor-layers'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Expand settings for $layer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move, resize or rotate image'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('transform-photo-on-canvas')),
      findsOneWidget,
    );
    await extra(tester, 'Image snapping');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snap to canvas and images'));
    await tester.tap(find.text('45°'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(view.paper.widget.gestures.imageSnapping, isTrue);
    expect(view.paper.widget.gestures.imageSnapAngle, 45);
    final gesture = await tester.startGesture(view.screen(28, 56));
    await gesture.moveTo(view.screen(34, 56));
    await tester.pump();
    final guides = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('photo-transform-guides')),
    ).painter!;
    var repaints = 0;
    void onRepaint() => repaints++;
    guides.addListener(onRepaint);
    await gesture.moveTo(view.screen(44, 56));
    await tester.pump();
    await gesture.moveTo(view.screen(56, 56));
    await tester.pump();
    await gesture.up();
    guides.removeListener(onRepaint);
    expect(repaints, greaterThan(0));
    expect(live.layerPhoto(1)!.x, original.x);
    expect(live.undoCount, before);
    await tester.tap(find.byTooltip('Apply transform'));
    for (
      var i = 0;
      i < 80 && find.byKey(const ValueKey('transform-photo-on-canvas')).evaluate().isNotEmpty;
      i++
    ) {
      await view.cycle();
    }
    expect(find.byTooltip('Apply transform'), findsNothing);
    expect(live.layerPhoto(1)!.x, greaterThan(40));
    expect(live.layerPhoto(1)!.original, original.original);
    expect(live.undoCount, before + 1);
    live.undo();
    expect(live.layerPhoto(1)!.x, original.x);
    for (
      var i = 0;
      i < 80 && find.byKey(const ValueKey('dock-select')).hitTestable().evaluate().isEmpty;
      i++
    ) {
      await view.cycle();
    }
    await tester.tap(find.byKey(const ValueKey('dock-select')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More selection actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transform image'));
    await tester.pumpAndSettle();
    for (final action in [
      'Flip image vertically',
      'Rotate image 45°',
      'Reset image transform',
    ]) {
      await extra(tester, action);
      await view.cycle();
    }
    await tester.tap(find.byTooltip('Apply transform'));
    await tester.pumpAndSettle();
    expect(live.layerPhoto(1), same(original));
    expect(live.undoCount, before);
    await tester.tap(find.byTooltip('More selection actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transform image'));
    await tester.pumpAndSettle();
    await extra(tester, 'Stretch');
    await tester.pump();
    final stretch = await tester.startGesture(view.screen(32, 56));
    await stretch.moveTo(view.screen(39, 56));
    await tester.pump();
    await stretch.moveTo(view.screen(47, 56));
    await tester.pump();
    await stretch.up();
    await view.cycle();
    expect(live.layerPhoto(1), same(original));
    await extra(tester, 'Nearest pixel sampling');
    await view.cycle();
    await extra(tester, 'Flip image horizontally');
    await extra(tester, 'Rotate image 45°');
    await extra(tester, 'Fit image to canvas');
    await view.cycle();
    expect(live.layerPhoto(1), same(original));
    await tester.tap(find.byTooltip('Apply transform'));
    for (
      var i = 0;
      i < 80 && find.byKey(const ValueKey('transform-photo-on-canvas')).evaluate().isNotEmpty;
      i++
    ) {
      await view.cycle();
    }
    final fitted = live.layerPhoto(1)!;
    expect(fitted.filtered, isTrue);
    expect(fitted.stretchX, lessThan(-original.stretchX));
    expect(fitted.stretchY, original.stretchY);
    expect(fitted.angle, original.angle + 45);
    final bounds = fitted.documentBounds;
    expect(bounds.center.dx, closeTo(live.width / 2, .001));
    expect(bounds.center.dy, closeTo(live.height / 2, .001));
    expect(bounds.longestSide, closeTo(live.width.toDouble(), .001));
    expect(live.undoCount, before + 1);
  });

  test(
    'a moving coverage-only masked photo clips foreground paint without modifying its saved frame',
    () async {
      final doc = await scene(foreground: true);
      final original = doc.layerPhoto(1)!;
      final coverage = PhotoLayer.fromMetadata({
        ...original.metadata,
        'coverageOnly': true,
      }, original.original);
      await doc.placePhoto(1, coverage);
      doc.setLayerClip(2, 1);
      final directory = Directory.systemTemp.createTempSync(
        'photo-gallery-preview',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final store = SketchStore(File('${directory.path}/sketch'));
      await store.save(doc);
      final previewDoc = Sketch();
      await store.readArtwork(previewDoc);
      expect(previewDoc.layerPhoto(1), isNull);
      expect(
        previewDoc.compositeTile(0, includeBackground: true),
        doc.compositeTile(0, includeBackground: true),
      );
      final before = doc.undoCount;
      final moved = coverage.positioned(52, 56, 1, 0);
      final picture = await coverage.recordArtwork();
      addTearDown(picture.dispose);
      final rendered = await moved.render(
        96,
        96,
        Sketch.tileSize,
        artwork: picture,
      );
      doc.previewPhotoTiles(1, rendered);
      final show = doc.compositeTile(
        0,
        showPhotoPreview: true,
        includeBackground: true,
      )!;
      final saved = doc.compositeTile(0, includeBackground: true)!;
      int preview(int x) => show[56 * Sketch.tileSize + x];
      // Center 52 puts the warped mask at 46..52, just under the clipped stripe.
      expect(preview(50), blue);
      expect(preview(53), green);
      expect(saved[56 * Sketch.tileSize + 53], blue);
      expect(doc.undoCount, before);
      expect(doc.layerPhoto(1), same(coverage));
      final disk = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(disk.compositePixel(53, 56), blue);
      doc.previewPhotoTiles(1, null);
      expect(
        doc.compositeTile(0, showPhotoPreview: true, includeBackground: true),
        saved,
      );
    },
  );

  test(
    'applying shared photo motion and undoing it preserves dormant cels outside the recording',
    () async {
      final doc = await scene(foreground: false);
      final original = doc.layerPhoto(1)!;
      doc.selectFrame(0);
      final dormant = original.positioned(74, 56, 1, 0);
      await doc.placePhoto(1, dormant);
      doc.selectFrame(1);
      doc.setTimelineBackground(1, true);
      final before = doc.undoCount;
      final moved = original.positioned(58, 56, 1, 0);
      expect(
        await doc.recordImageMotion(
          [(micros: 0, pose: original), (micros: 10000, pose: moved)],
          1,
          2,
          RecordingTiming.fitRange,
        ),
        isTrue,
      );
      expect(doc.undoCount, before + 1);
      expect(doc.isTimelineBackground(1), isFalse);
      expect(doc.photoAtFrame(1, 0)!.x, 74);
      expect(doc.photoAtFrame(1, 2)!.x, 58);
      doc.undo();
      expect(doc.isTimelineBackground(1), isTrue);
      expect(doc.photoAtFrame(1, 2)!.x, 28);
      doc.redo();
      expect(doc.photoAtFrame(1, 0)!.x, 74);
      expect(doc.photoAtFrame(1, 2)!.x, 58);
    },
  );
  for (final (foreground, flat) in [(false, false), (true, false), (false, true)]) {
    testWidgets(
      'record image motion on the painted frame with foreground=$foreground and flat=$flat',
      (t) async {
        final doc = (await t.runAsync(() => scene(foreground: foreground)))!;
        if (flat) {
          await t.runAsync(() => doc.placePhoto(1, doc.layerPhoto(1)!.resetShape()));
        }
        if (foreground) {
          doc.galleryRotationQuarterTurns = 1;
        } else {
          doc.setTimelineBackground(1, true);
        }
        final view = CanvasSnapshot(t);
        await view.open(doc);
        final live = view.paper.widget.doc as Sketch;
        live.selectLayer(1);
        await t.tap(find.byTooltip('Timeline options'));
        await t.pumpAndSettle();
        await t.tap(find.text('Expand timeline'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Frame actions'));
        await t.pumpAndSettle();
        await t.tap(find.text('Record image motion'));
        await t.pumpAndSettle();
        await t.tap(find.text('Record'));
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('record-photo-on-canvas')),
          findsOneWidget,
        );
        final before = live.undoCount;
        final gesture = await t.startGesture(view.screen(28, 56));
        await gesture.moveTo(view.screen(33, 56));
        await t.pump();
        await gesture.moveTo(view.screen(52, 56));
        await t.pump();
        await gesture.moveTo(view.screen(60, 56));
        await t.pump();
        await gesture.up();
        final pixels = await view.pixels();
        int at(int x, int y) {
          final pt = view.screen(x.toDouble(), y.toDouble());
          final rgba = pixels(pt.dx.floor(), pt.dy.floor());
          return (rgba >>> 8) | ((rgba & 255) << 24);
        }

        expect(
          at(7, 56),
          blue,
        ); // Painting under the image, on the selected frame.
        expect(at(8, 90), 0xfff0cc57); // Actual paper.
        expect(
          at(17, 56),
          blue,
        ); // Original photo position is restored underneath.
        if (foreground) expect(at(51, 56), green);
        expect(live.undoCount, before);
        expect(live.layerPhoto(1)!.x, 28);
        expect(live.compositePixel(17, 56), red);
        if (!foreground) {
          final moved = view.paper.motionOverlay.pose as PhotoLayer;
          final offset = (moved.x - 28).round();
          expect(at(30 + offset, 56), red);
          expect(at(23 + offset, 56), blue);
          expect(at(41 + offset, 56), blue);
          await t.tap(find.text('Cancel'));
          await t.pumpAndSettle();
          expect(live.undoCount, before);
          expect(live.isTimelineBackground(1), isTrue);
          expect(live.layerPhoto(1)!.x, 28);
          final restored = await view.pixels();
          final p = view.screen(17, 56);
          expect(restored(p.dx.floor(), p.dy.floor()), 0xe73722ff);
        } else {
          await t.tap(find.text('Apply motion'));
          for (
            int i = 0;
            i < 80 && find.text('Apply motion').evaluate().isNotEmpty;
            i++
          ) {
            await view.cycle();
          }
          expect(live.undoCount, before + 1);
          final moved = live.photoAtFrame(1, 2)!;
          expect(moved.x, greaterThan(40));
          final offset = (moved.x - 28).round();
          expect(
            at(30 + offset, 56),
            red,
            reason: 'Moved photo should be visible.',
          );
          expect(
            at(23 + offset, 56),
            blue,
            reason: 'The warped hole must show the frame beneath.',
          );
          expect(
            at(41 + offset, 56),
            blue,
            reason: 'Crop must still hide the right edge.',
          );
          expect(moved.crop, live.layerPhoto(1)!.crop);
          expect(moved.warp, live.layerPhoto(1)!.warp);
          expect(moved.masks, isNotEmpty);
          live.undo();
          expect(live.photoAtFrame(1, 2), isNull);
        }
        await view.close();
      },
    );
  }
}
