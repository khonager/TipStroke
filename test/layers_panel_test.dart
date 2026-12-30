import 'dart:ui' as ui;
import 'support/arrange.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/blend_wheel.dart' show BlendSample;
import 'package:ink_lab/editor_chrome.dart' show CanvasHeader, CanvasDock, canvasControlSurface;
import 'package:ink_lab/layer_preview_options.dart';
import 'package:ink_lab/layer_thumbnail.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/photo_import.dart';
import 'package:image/image.dart' as img;

import 'support/canvas_snapshot.dart';

Future<void> openLayers(
  WidgetTester tester,
  Sketch doc,
  Size size, {
  Alignment anchor = Alignment.topRight,
  ThemeData? theme,
  double textScale = 1,
  VoidCallback? change,
  VoidCallback? preview,
  VoidCallback? onMediaTrack,
  ValueChanged<String>? onMediaClip,
  ValueChanged<String>? onMediaTransform,
  LayerThumbnailCache? thumbnails,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ThemeData.dark(useMaterial3: true),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: anchor,
          child: Builder(
            builder: (context) => IconButton(
              tooltip: 'Layers',
              icon: const Icon(Icons.layers_outlined),
              onPressed: () {
                showLayersPanel(
                  context,
                  doc,
                  change ?? () {},
                  anchor: context,
                  thumbnails: thumbnails,
                  onPreview: preview,
                  onMediaTrack: onMediaTrack,
                  onMediaClip: onMediaClip,
                  onMediaTransform: onMediaTransform,
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byTooltip('Layers'));
  await tester.pumpAndSettle();
}

void main() {
  for (final size in [const Size(320, 568), const Size(640, 320)]) {
    testWidgets('Canvas background stays usable at 200% text on $size', (t) async {
      final doc = Sketch();
      await openLayers(t, doc, size, textScale: 2);
      await t.tap(find.byTooltip('Canvas background'));
      await t.pumpAndSettle();
      await t.tap(find.text('Surfaces'));
      await t.pumpAndSettle();
      final linen = find.text('Linen canvas');
      await t.ensureVisible(linen);
      await t.pumpAndSettle();
      await t.tap(linen);
      await t.pumpAndSettle();
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(doc.paperSurface, PaperSurface.linen);
    });
  }

  final wheel = find.byKey(const ValueKey('blend-wheel'));
  final blend = find.byTooltip('Choose blend mode');
  final layers = find.byKey(const ValueKey('layers-palette'));
  Finder sample(LayerBlendMode mode) => find.byKey(ValueKey('blend-preview-${mode.name}'));

  // Inspect the very first frame after pointer-up as well as the fade.
  // If the wheel was coasting, Layers must stay offstage throughout.
  Future<void> checkBlendDismissal(WidgetTester t, {Rect? bounds}) async {
    var gone = bounds == null;
    var seen = false;
    for (var ms = 0; ms <= 160; ms += 8) {
      await t.pump(ms == 0 ? Duration.zero : const Duration(milliseconds: 8));
      if (layers.evaluate().isEmpty) {
        gone = true;
      } else {
        expect(gone, isFalse, reason: 'Layers flashed back at ${ms}ms');
        expect(t.getRect(layers), bounds, reason: 'Layers moved during dismissal at ${ms}ms');
        seen = true;
      }
    }
    if (bounds != null && !t.platformDispatcher.accessibilityFeatures.disableAnimations) {
      expect(seen, isTrue, reason: 'Keep the normal Layers fade');
    }
    expect(layers, findsNothing);
    expect(wheel, findsNothing);
  }

  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets('Layers → Blend previews under the finger and restores Layers on $size', (
      t,
    ) async {
      // Exercise both the exact single-tile path and the cached display
      // textures with clipped ink below a translucent Screen layer.
      final cached = size.width > 600;
      final seed = Sketch(width: cached ? 256 : 128, height: 128);
      for (final (i, color) in [(0, 0xffdb6e45), (1, 0xff4584bb), (2, 0x60439165)]) {
        if (i > 0) seed.addLayer();
        final tile = Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, color);
        if (i == 0) tile.fillRange(0, 32 * 128, 0); // Gap in the clipping source.
        seed.addImportedTiles(i, {0: tile, if (cached) 1: Uint32List.fromList(tile)});
      }
      seed.setLayerClip(1, 0);
      seed.setLayerAppearance(1, .6, LayerBlendMode.overlay);
      seed.setLayerBlendMode(2, LayerBlendMode.screen);
      for (var i = 0; i < 10; i++) seed.addLayer();
      seed.selectLayer(1);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final view = CanvasSnapshot(t);
      await view.open(seed);
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      final Sketch doc = view.paper.widget.doc;
      final history = doc.undoCount;
      final center = size.center(Offset.zero);
      final a = await t.startGesture(center - const Offset(100, 0));
      final b = await t.startGesture(center + const Offset(100, 0));
      await b.moveBy(const Offset(-24, -23));
      await t.pump();
      await a.up();
      await b.up();
      await t.pumpAndSettle();
      expect(view.paper.rotation.abs(), greaterThan(.05));
      await t.tap(find.bySemanticsIdentifier('editor-layers'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Expand settings for Layer 2'));
      await t.pumpAndSettle();
      final panel = t.element(layers);
      final button = t.getRect(blend);
      final dock = t.getRect(find.byType(CanvasDock).first);
      expect(wheel, findsNothing);
      final scroll = Scrollable.of(t.element(blend)).position;
      final offset = scroll.pixels;
      expect(offset, greaterThan(0));
      final camera = (view.paper.pan, view.paper.zoom, view.paper.rotation, view.screen(0, 0));
      final original = doc.compositePixel(32, 64);
      final revisions = doc.revisions.toList();

      void centered(LayerBlendMode mode) {
        expect(t.getCenter(sample(mode)).dy, closeTo(t.getCenter(wheel).dy, .01));
        expect(t.getCenter(find.text(mode.label)).dy, closeTo(t.getCenter(wheel).dy, .01));
      }

      Future<void> checkPixels(LayerBlendMode mode, {bool accepted = false}) async {
        // Advance both the budgeted tile preparation and native decodes.
        if (cached) {
          await t.pump(const Duration(milliseconds: 16));
          await view.cycle();
          await t.pump(const Duration(milliseconds: 16));
        }
        final pixels = await view.pixels();
        for (final y in [16, 64]) {
          final p = view.screen(32, y.toDouble());
          final expected = doc.compositePixel(32, y, appearance: (1, .6, mode));
          final rgba = pixels(p.dx.floor(), p.dy.floor());
          // Display textures round premultiplied channels to eight bits.
          for (final shift in [0, 8, 16]) {
            expect(
              (rgba >> (shift + 8)) & 255,
              closeTo((expected >> shift) & 255, cached && !accepted ? 2 : 0),
              reason: '${mode.label} y=$y channel=$shift',
            );
          }
          expect(rgba & 255, 255);
        }
      }

      await t.tap(blend);
      await t.pumpAndSettle();
      expect(layers, findsNothing);
      expect(find.byType(CanvasHeader), findsNothing);
      expect(find.byTooltip('Apply blend'), findsNothing);
      expect(find.byTooltip('Cancel blend'), findsNothing);
      expect(find.byType(PageView), findsNothing);
      expect(t.getCenter(wheel).dx, greaterThan(size.width / 2));
      final bounds = t.getRect(wheel);
      final selector = t.element(wheel);
      expect(bounds.top, greaterThan(size.height / 2));
      expect(bounds.width, lessThanOrEqualTo(152));
      expect(bounds.height, lessThanOrEqualTo(205));
      expect(bounds.overlaps(dock), isFalse);
      if (!cached) {
        expect(dock.top - bounds.bottom, inInclusiveRange(4, 32));
      }
      centered(LayerBlendMode.overlay);
      for (final mode in LayerBlendMode.values) {
        expect(
          sample(mode),
          (mode.index - LayerBlendMode.overlay.index).abs() <= 2
              ? findsOneWidget
              : findsNothing,
        );
      }
      if (!cached) await checkPixels(LayerBlendMode.overlay);
      final row = t.getSize(wheel).height / 5;
      final drag = await t.startGesture(t.getCenter(wheel));
      // Reverse before the first preview frame, while uploads can be pending.
      if (cached) {
        for (final rows in [-2, 4, -3, 1]) {
          await drag.moveBy(Offset(0, rows * row));
        }
      }
      await drag.moveBy(Offset(0, -row));
      await t.pump();
      centered(LayerBlendMode.softLight);
      await checkPixels(LayerBlendMode.softLight);
      expect(doc.compositePixel(32, 64), original);
      expect(doc.undoCount, history);
      await drag.moveBy(Offset(0, row * 2));
      await t.pump();
      centered(LayerBlendMode.add);
      await checkPixels(LayerBlendMode.add);
      if (cached) {
        for (final rows in [-2, 1, 2, 0, 1, -2, 2, -1]) {
          await drag.moveTo(t.getCenter(wheel) + Offset(0, row * rows));
          await t.pump(const Duration(milliseconds: 8));
          centered(LayerBlendMode.values[LayerBlendMode.overlay.index - rows]);
          expect(doc.revisions, orderedEquals(revisions));
        }
        await drag.moveTo(t.getCenter(wheel) + Offset(0, row));
        await t.pump(const Duration(milliseconds: 8));
        centered(LayerBlendMode.add);
        await checkPixels(LayerBlendMode.add);
      }
      expect(doc.layerBlendMode(1), LayerBlendMode.overlay);
      await drag.moveBy(Offset(0, row * .4));
      await drag.up();
      await t.pumpAndSettle();
      void restored(LayerBlendMode draft) {
        expect(wheel, findsOneWidget, reason: 'Lifting must leave the draft selector open');
        expect(t.element(wheel), same(selector));
        expect(t.getRect(wheel), bounds);
        expect(t.getRect(layers).overlaps(bounds), isFalse);
        centered(draft);
        expect(t.element(layers), same(panel));
        expect(t.getRect(blend), button);
        expect(scroll.pixels, offset);
        expect(find.text('Blend · ${draft.label}'), findsOneWidget);
        expect(find.byType(CanvasHeader), findsOneWidget);
        expect(doc.activeLayer, 1);
        if (cached) expect(doc.revisions, orderedEquals(revisions));
        expect(doc.layerBlendMode(1), LayerBlendMode.overlay);
        expect(doc.undoCount, history);
        expect((view.paper.pan, view.paper.zoom, view.paper.rotation, view.screen(0, 0)), camera);
      }

      restored(LayerBlendMode.add);
      // Catch a second, ballistic gesture on the same dock. A contact that
      // began during the drag must not become a tap-out after it settles.
      await t.flingFrom(bounds.center, Offset(0, -2 * row), 1280);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(layers, findsNothing);
      final catchWheel = await t.startGesture(bounds.center);
      final moving = LayerBlendMode.values.singleWhere((mode) =>
          sample(mode).evaluate().isNotEmpty &&
          (t.getCenter(sample(mode)).dy - bounds.center.dy).abs() < row / 2);
      expect(moving.index, greaterThan(LayerBlendMode.softLight.index));
      await catchWheel.moveBy(Offset(0, row));
      await t.pump();
      final other = await t.startGesture(const Offset(4, 4));
      await catchWheel.up();
      await t.pumpAndSettle();
      await other.up();
      await t.pumpAndSettle();
      restored(LayerBlendMode.values[moving.index - 1]);

      final sweep = await t.startGesture(t.getCenter(wheel));
      await sweep.moveBy(Offset(0, -12 * row));
      await t.pump();
      expect(layers, findsNothing);
      expect(find.byType(CanvasHeader), findsNothing);
      centered(LayerBlendMode.luminosity);
      expect(sample(LayerBlendMode.normal), findsNothing);
      await sweep.moveBy(Offset(0, 18 * row));
      await t.pump();
      centered(LayerBlendMode.normal);
      expect(sample(LayerBlendMode.luminosity), findsNothing);
      await checkPixels(LayerBlendMode.normal);
      await sweep.up();
      await t.pumpAndSettle();
      restored(LayerBlendMode.normal);

      final end = await t.startGesture(t.getCenter(wheel));
      for (final rows in [-1, -2, 2]) {
        await end.moveBy(Offset(0, rows * row));
      }
      await t.pump();
      centered(LayerBlendMode.multiply);
      await checkPixels(LayerBlendMode.multiply);
      await end.up();
      await t.pumpAndSettle();
      restored(LayerBlendMode.multiply);
      await t.tap(find.text('Normal'));
      await t.pumpAndSettle();
      restored(LayerBlendMode.normal);

      final compact = t.getRect(layers);
      await t.tapAt(const Offset(4, 4));
      await checkBlendDismissal(t, bounds: compact);
      expect(doc.layerBlendMode(1), LayerBlendMode.normal);
      expect(doc.layerOpacity(1), .6);
      expect(doc.layerClip(1), 0);
      expect(doc.layerBlendMode(2), LayerBlendMode.screen);
      expect(doc.undoCount, history + 1);
      expect((view.paper.pan, view.paper.zoom, view.paper.rotation, view.screen(0, 0)), camera);
      await checkPixels(LayerBlendMode.normal, accepted: true);
      doc.undo();
      expect(doc.undoCount, history);
      expect(doc.layerBlendMode(1), LayerBlendMode.overlay);
      expect(doc.compositePixel(32, 64), original);
      await view.close();
    });
  }

  testWidgets('Blend drags directly from the row, coasts and can be caught or accepted', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final seed = Sketch(width: 256, height: 256);
    for (final (i, color) in [0xffdb6e45, 0xff4584bb].indexed) {
      if (i > 0) seed.addLayer();
      seed.addImportedTiles(i, {
        for (var j = 0; j < 4; j++)
          j: Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, color),
      });
    }
    final view = CanvasSnapshot(t);
    await view.open(seed);
    await t.binding.setSurfaceSize(const Size(390, 844));
    await t.pumpAndSettle();
    final Sketch doc = view.paper.widget.doc;
    final history = doc.undoCount;
    final original = doc.compositePixel(64, 64);
    final camera = (view.paper.pan, view.paper.zoom, view.paper.rotation);
    await t.tap(find.bySemanticsIdentifier('editor-layers'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Expand settings for Layer 2'));
    await t.pumpAndSettle();
    final button = t.getCenter(blend);
    final panel = t.element(layers);
    final revisions = doc.revisions.toList();

    LayerBlendMode nearest() {
      final center = t.getCenter(wheel);
      return LayerBlendMode.values.singleWhere((mode) =>
          sample(mode).evaluate().isNotEmpty &&
          (t.getCenter(sample(mode)).dy - center.dy).abs() < 20.001);
    }

    Future<void> flick(double direction) async {
      final from = wheel.evaluate().isEmpty ? button : t.getCenter(wheel);
      await t.flingFrom(from, Offset(0, 80 * direction), 1280);
      await t.pump();
      expect(wheel, findsOneWidget);
      expect(layers, findsNothing);
    }

    await flick(-1);
    expect(nearest(), LayerBlendMode.darken);
    await t.pump(const Duration(milliseconds: 96));
    final moving = nearest();
    expect(moving.index, greaterThan(2));
    final grab = await t.startGesture(t.getCenter(wheel));
    final y = t.getCenter(sample(moving)).dy;
    await t.pump(const Duration(milliseconds: 140));
    expect(t.getCenter(sample(moving)).dy, y);
    await grab.moveBy(const Offset(0, 80));
    await t.pump();
    final reversed = nearest();
    expect(reversed.index, moving.index - 2);
    await grab.up();
    await t.pumpAndSettle();
    expect(wheel, findsOneWidget);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    expect(t.element(layers), same(panel));
    expect(find.text('Blend · ${reversed.label}'), findsOneWidget);
    expect(doc.undoCount, history);

    await flick(1);
    await t.pumpAndSettle();
    expect(wheel, findsOneWidget);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    expect(find.text('Blend · Normal'), findsOneWidget);
    await flick(-1);
    await t.pumpAndSettle();
    expect(wheel, findsOneWidget);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    expect(find.text('Blend · Overlay'), findsOneWidget);
    expect(doc.undoCount, history);
    expect(doc.revisions, orderedEquals(revisions));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(t.element(layers), same(panel));
    expect(find.text('Blend · Normal'), findsOneWidget);
    expect(doc.compositePixel(64, 64), original);
    expect(doc.undoCount, history);

    await flick(-1);
    await t.pump(const Duration(milliseconds: 112));
    final accepted = nearest();
    final expected = doc.compositePixel(64, 64, appearance: (1, 1.0, accepted));
    // Read the real painter without advancing the simulated flick clock.
    final pixels = await view.pixels();
    final point = view.screen(64, 64);
    final rgba = pixels(point.dx.floor(), point.dy.floor());
    for (final shift in [0, 8, 16]) {
      expect((rgba >> (shift + 8)) & 255, closeTo((expected >> shift) & 255, 2));
    }
    expect(nearest(), accepted);
    final outside = await t.startGesture(const Offset(4, 4));
    await t.pump(const Duration(milliseconds: 120));
    expect(nearest(), accepted);
    await outside.up();
    await checkBlendDismissal(t);
    await t.pump(const Duration(seconds: 1));
    expect(layers, findsNothing);
    expect(wheel, findsNothing);
    expect(doc.layerBlendMode(1), accepted);
    expect(doc.compositePixel(64, 64), expected);
    expect((view.paper.pan, view.paper.zoom, view.paper.rotation), camera);
    expect(doc.undoCount, history + 1);
    doc.undo();
    expect(doc.compositePixel(64, 64), original);
    await view.close();
  });

  testWidgets('blend cancellation and unchanged selections leave no history', (t) async {
    final doc = Sketch(width: 128, height: 128)..addLayer();
    final before = doc.undoCount;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    t.view.padding = const FakeViewPadding(bottom: 32, right: 12);
    addTearDown(t.view.resetPadding);
    await openLayers(t, doc, const Size(320, 640), textScale: 1.5);
    await t.tap(find.byTooltip('Expand settings for Layer 2'));
    await t.pumpAndSettle();
    await t.flingFrom(t.getCenter(blend), const Offset(0, -60), 1400);
    await t.pump();
    expect(wheel, findsOneWidget);
    expect(t.getRect(layers).overlaps(t.getRect(wheel)), isFalse);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    expect(find.text('Blend · Multiply'), findsOneWidget);
    expect(doc.undoCount, before);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    for (final action in ['cancel', 'back', 'reverse', 'tap', 'back after lift']) {
      await t.tap(blend);
      await t.pumpAndSettle();
      expect(t.getRect(wheel).bottom, lessThanOrEqualTo(608));
      expect(t.getRect(wheel).right, lessThanOrEqualTo(308));
      if (action == 'tap') {
        await t.tap(find.text('Normal'));
      } else {
        final drag = await t.startGesture(t.getCenter(wheel));
        await drag.moveBy(const Offset(0, -60));
        await t.pump();
        expect(t.getCenter(sample(LayerBlendMode.multiply)).dy, t.getCenter(wheel).dy);
        expect(doc.displayNeedsBackgroundInTiles, isTrue);
        if (action == 'cancel') {
          await drag.cancel();
        } else {
          if (action == 'back') {
            await t.binding.handlePopRoute();
            await t.pumpAndSettle();
          } else if (action == 'reverse') {
            await drag.moveBy(const Offset(0, 60));
          }
          await drag.up();
        }
      }
      await t.pumpAndSettle();
      if (action == 'tap' || action == 'reverse' || action == 'back after lift') {
        expect(wheel, findsOneWidget);
        expect(doc.undoCount, before);
        if (action == 'back after lift') {
          await t.binding.handlePopRoute();
        } else {
          await t.tapAt(t.getTopLeft(layers) + const Offset(16, 16));
        }
        await t.pumpAndSettle();
      }
      expect(doc.displayNeedsBackgroundInTiles, isFalse);
      expect(doc.undoCount, before);
      expect(wheel, findsNothing);
      expect(blend.hitTestable(), findsOneWidget);
    }
    await t.tap(blend);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(doc.displayNeedsBackgroundInTiles, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.multiply);
    expect(doc.undoCount, before + 1);

    // Reduced motion still dismisses directly from the compact layout.
    await t.tap(blend);
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: wheel, matching: find.text('Multiply')));
    await t.pumpAndSettle();
    final compact = t.getRect(layers);
    await t.tapAt(const Offset(4, 4));
    await checkBlendDismissal(t, bounds: compact);
    expect(doc.undoCount, before + 1);
  });

  const coral = 0xffed6a5a, blue = 0xff75a7ff;
  // Independent sRGB results for opaque blue over opaque coral. Off the
  // intersection the source and destination never meet.
  const overlaps = {
    LayerBlendMode.normal: 0xff75a7ff,
    LayerBlendMode.multiply: 0xff6d455a,
    LayerBlendMode.darken: 0xff756a5a,
    LayerBlendMode.colorBurn: 0xffd81b5a,
    LayerBlendMode.lighten: 0xffeda7ff,
    LayerBlendMode.screen: 0xfff5ccff,
    LayerBlendMode.colorDodge: 0xffffffff,
    LayerBlendMode.add: 0xffffffff,
    LayerBlendMode.overlay: 0xffec8bb4,
    LayerBlendMode.softLight: 0xffec7c97,
    LayerBlendMode.hardLight: 0xffd998ff,
    LayerBlendMode.difference: 0xff783da5,
    LayerBlendMode.exclusion: 0xff8986a5,
    LayerBlendMode.hue: 0xff6095f3,
    LayerBlendMode.saturation: 0xffe76c5d,
    LayerBlendMode.color: 0xff6395ed,
    LayerBlendMode.luminosity: 0xffff7c6c,
  };

  test('isolated circles match the two-layer compositor in every mode', () {
    // Four adjacent pixels represent outside, coral, overlap and blue.
    final reference = Sketch(width: 128, height: 128)
      ..setBackground(0xff299e70, 0)
      ..addImportedTiles(0, {0: Uint32List(Sketch.tilePixels)..fillRange(1, 3, coral)})
      ..addLayer()
      ..addImportedTiles(1, {0: Uint32List(Sketch.tilePixels)..fillRange(2, 4, blue)});
    for (final mode in LayerBlendMode.values) {
      reference.setLayerBlendMode(1, mode);
      final colors = [0, coral, overlaps[mode]!, blue];
      final tile = reference.compositeTile(0, includeBackground: false)!;
      expect(tile.take(4), colors, reason: mode.label);
      expect([
        for (var x = 0; x < 4; x++) reference.compositePixel(x, 0, includeBackground: false),
      ], colors, reason: mode.label);
    }
  });

  for (final (brightness, background, opacity, paper) in [
    (Brightness.dark, 0xff299e70, 0.0, PaperSurface.solid),
    (Brightness.dark, 0xff299e70, 1.0, PaperSurface.solid),
    (Brightness.light, 0xffebc254, .6, PaperSurface.smooth),
    (Brightness.light, 0xff887363, 1.0, PaperSurface.rough),
    (Brightness.dark, 0xff5a94c2, 1.0, PaperSurface.linen),
  ]) {
    testWidgets('overlapping circles in Layers and wheel on $brightness, $paper at $opacity', (t) async {
      final doc = Sketch()..setBackground(background, opacity, surface: paper);
      final history = doc.undoCount;
      final theme = ThemeData(brightness: brightness, useMaterial3: true);
      await openLayers(t, doc, const Size(390, 844), theme: theme);
      await t.tap(find.byTooltip('Expand settings for Layer 1'));
      await t.pumpAndSettle();
      await t.tap(blend);
      await t.pumpAndSettle();
      final inline = find.descendant(
        of: blend,
        matching: find.byWidgetPredicate((w) => w is CustomPaint && w.painter is BlendSample),
      );
      // Record both actual painters at their own sizes on transparent
      // pixels and on the theme surface. Only the outside may show through.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const modes = LayerBlendMode.values;
      final width = modes.length * 30;
      final surface = theme.colorScheme.surface;
      canvas.drawRect(Rect.fromLTWH(0, 40, width.toDouble(), 40), Paint()..color = surface);
      for (final mode in modes) {
        await t.tap(find.descendant(of: wheel, matching: find.text(mode.label)));
        await t.pumpAndSettle();
        expect(t.getCenter(sample(mode)).dy, t.getCenter(wheel).dy);
        expect(find.text('Blend · ${mode.label}'), findsOneWidget);
        for (final (finder, y) in [(sample(mode), 0), (inline, 20)]) {
          final paint = t.widget<CustomPaint>(finder);
          for (final offset in [0, 40]) {
            canvas.save();
            canvas.translate(mode.index * 30.0, (y + offset).toDouble());
            paint.painter!.paint(canvas, paint.size);
            canvas.restore();
          }
        }
      }
      final picture = recorder.endRecording();
      final data = (await t.runAsync(() async {
        final image = await picture.toImage(width, 80);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        image.dispose();
        return bytes;
      }))!;
      picture.dispose();
      int argb(int x, int y) {
        final rgba = data.getUint32((y * width + x) * 4);
        return ((rgba & 255) << 24) | (rgba >>> 8);
      }
      for (final mode in modes) {
        final x = mode.index * 30;
        for (final (name, y, radius) in [('wheel', 0, 10), ('Layers', 20, 8)]) {
          for (final (offset, outside) in [(0, 0), (40, surface.toARGB32())]) {
            final top = y + offset;
            expect([
              argb(x, top),
              for (final i in [1, 3, 5]) argb(x + i * radius ~/ 2, top + radius),
            ], [outside, coral, overlaps[mode]!, blue], reason: '${mode.label} in $name at $offset');
          }
        }
      }
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(doc.undoCount, history);
    });
  }

  testWidgets('settings keeps the blend in its draft until Apply', (t) async {
    final doc = Sketch()..addLayer();
    await openLayers(t, doc, const Size(780, 940));
    await t.tap(find.byTooltip('Options for Layer 2'));
    await t.pumpAndSettle();
    await t.tap(find.text('Layer settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Blend · Normal'));
    await t.pump();
    await t.tap(find.text('Multiply'));
    await t.pumpAndSettle();
    expect(wheel, findsOneWidget);
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    expect(find.text('Blend · Multiply'), findsOneWidget);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
  });

  testWidgets('preview choices update all rows without editing the drawing', (t) async {
    final cache = LayerThumbnailCache();
    addTearDown(cache.dispose);
    final doc = Sketch()..addLayer();
    final history = doc.undoCount;
    var edits = 0;
    await openLayers(t, doc, const Size(320, 640), textScale: 1.5,
        thumbnails: cache, change: () => edits++);

    Future<void> tap(Finder target) async {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    await tap(find.byTooltip('Layer previews'));
    await tap(find.text('Artwork only'));
    for (final background in LayerPreviewBackground.values) {
      await tap(find.text(background.label));
      expect(cache.options.value, (background: background, artworkOnly: true));
    }
    await tap(find.byTooltip('Close'));
    final previews = t.widgetList<LayerPreviewBackdrop>(find.byType(LayerPreviewBackdrop));
    expect(previews.length, 2);
    expect(previews.map((w) => w.background), everyElement(LayerPreviewBackground.white));
    await tap(find.byTooltip('Layer previews'));
    await tap(find.text('Whole canvas'));
    await tap(find.text('Canvas color'));
    await tap(find.byTooltip('Close'));
    expect(cache.options.value, defaultLayerPreviews);
    expect(edits, 0);
    expect(doc.undoCount, history);
  });

  testWidgets('photo options confirm conversion to a paint layer', (t) async {
    final doc = (await t.runAsync(() => photoDrawingBytes(
      img.encodePng(img.Image(width: 32, height: 32)), 'Ocean',
    )))!;
    doc.selectLayer(0);
    await openLayers(t, doc, const Size(800, 700));
    Future<void> tap(Finder target) async {
      await t.tap(target);
      await t.pumpAndSettle();
    }
    await tap(find.byTooltip('Expand settings for Ocean'));
    await tap(find.byTooltip('Options for Ocean'));
    await tap(find.text('Convert to paint'));
    await tap(find.text('Cancel'));
    expect(doc.layerPhoto(0), isNotNull);
    await tap(find.byTooltip('Options for Ocean'));
    await tap(find.text('Convert to paint'));
    await tap(find.text('Convert'));
    expect(doc.layerPhoto(0), isNull);
    expect(find.byTooltip('Hide layer 1'), findsOneWidget);
  });

  test('layer drop preview changes displayed pixels while the document and history keep their order', () {
    final doc = Sketch(width: 128, height: 128);
    doc.addImportedTiles(0, {0: Uint32List(Sketch.tilePixels)..[0] = 0xffbb0000});
    doc.addLayer();
    doc.addImportedTiles(1, {0: Uint32List(Sketch.tilePixels)..[0] = 0xff0000bb});
    final before = doc.undoCount;
    final first = doc.layerId(0);
    int live() => doc.compositeTile(0, showAppearancePreview: true)![0];
    expect(doc.previewLayerDrop(0, 1, above: true, group: false), isTrue);
    expect(live(), 0xffbb0000);
    expect(doc.layerId(0), first);
    expect(doc.compositeTile(0)![0], 0xff0000bb);
    expect(doc.undoCount, before);
    expect(doc.clearLayerDropPreview(), isTrue);
    expect(live(), 0xff0000bb);
    doc.previewLayerDrop(0, 1, above: true, group: false);
    doc.dropLayer(0, 1, above: true, group: false);
    expect(live(), 0xffbb0000);
    expect(doc.undoCount, before + 1);
    doc.undo();
    expect(live(), 0xff0000bb);
  });

  testWidgets('reopening Layers restores dense 8K row previews immediately after an opacity edit', (t) async {
    final doc = Sketch(width: 8192, height: 8192);
    final cache = LayerThumbnailCache();
    addTearDown(cache.dispose);
    cache.options.value = (background: LayerPreviewBackground.black, artworkOnly: true);
    // Every tile position is painted. A layer shares its solid tile so this
    // exercises the full document geometry without allocating 4 GiB of paint.
    for (var layer = 0; layer < 16; layer++) {
      if (layer > 0) doc.addLayer();
      final tile = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff102030 + layer);
      doc.addImportedTiles(layer, {for (var i = 0; i < doc.tileCount; i++) i: tile});
    }
    await openLayers(t, doc, const Size(390, 844), thumbnails: cache);
    final rows = find.byType(LayerArtworkThumbnail);
    final previews = find.descendant(of: rows, matching: find.byType(RawImage));
    for (var i = 0; i < 150 && previews.evaluate().length < rows.evaluate().length; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3)));
      await t.pump(const Duration(milliseconds: 16));
    }
    final before = t.widgetList<RawImage>(previews).map((w) => w.image!).toList();
    expect(before.length, greaterThan(1));
    expect(before.length, rows.evaluate().length);
    final slider = find.byType(Slider);
    await t.tapAt(t.getCenter(slider));
    await t.pumpAndSettle();
    expect(doc.layerOpacity(doc.activeLayer), closeTo(.5, .02));
    await t.tap(find.byTooltip('Close layers'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Layers'));
    await t.pump();
    expect(t.widgetList<RawImage>(previews).map((w) => w.image), orderedEquals(before));
    await t.tap(find.byTooltip('Close layers'));
    await t.pumpAndSettle();
  });

  testWidgets('Layers shows the independently timed actor above the backing scene and opens it by ID', (t) async {
    final asset = VideoAsset('a', 'Artwork', 'image', 'art.png', 1000000);
    final doc = Sketch()..setVideoEdit(VideoEdit({'a': asset}, [
      VideoClip('scene', 'a', 'Scene', 0, 1000000),
      VideoClip('actor', 'a', 'Actor', 0, 500000),
    ], overlayStarts: {'actor': 200000}));
    String? opened, transformed;
    await openLayers(t, doc, const Size(400, 900), onMediaTrack: () {}, onMediaClip: (id) => opened = id, onMediaTransform: (id) => transformed = id);
    expect(find.text('0.20–0.70 s'), findsOneWidget);
    expect(t.getTopLeft(find.text('Actor')).dy, lessThan(t.getTopLeft(find.text('Scene')).dy));
    await t.ensureVisible(find.byTooltip('Hide Actor'));
    await t.tap(find.byTooltip('Hide Actor'));
    await t.pumpAndSettle();
    expect(doc.videoEdit!.samples(250000).map((s) => s.clip.id), ['scene']);
    expect(doc.videoEdit!.durationUs, 1000000);
    final restored = VideoEdit.fromJson(doc.videoEdit!.json).split(1, 200000, 'second');
    expect(restored.clips.skip(1).every((c) => c.overlayHidden), isTrue);
    await t.tap(find.byTooltip('Show Actor'));
    await t.pumpAndSettle();
    expect(doc.videoEdit!.samples(250000).last.clip.id, 'actor');
    await t.ensureVisible(find.text('Actor'));
    await t.tap(find.text('Actor'));
    await t.pumpAndSettle();
    expect(opened, 'actor');
    await t.tap(find.byTooltip('Layers'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Transform Actor'));
    await t.pumpAndSettle();
    expect(transformed, 'actor');
    expect(find.byKey(const ValueKey('layers-palette')), findsNothing);
  });
  testWidgets('dragging a timed media layer changes stacking without changing timing', (t) async {
    final asset = VideoAsset('p', 'Photo', 'image', 'photo.png', 1000000);
    final edit = VideoEdit({'p': asset}, [
      VideoClip('base', 'p', 'Scene', 0, 1000000),
      VideoClip('back', 'p', 'Backdrop', 0, 800000),
      VideoClip('actor', 'p', 'Actor', 0, 600000),
    ], overlayStarts: {'back': 100000, 'actor': 200000});
    final doc = Sketch()..setVideoEdit(edit);
    int changes = 0;
    await openLayers(t, doc, const Size(600, 1100), change: () => changes++,
        onMediaTrack: () {}, onMediaClip: (_) {});
    final handle = find.byTooltip('Drag to reorder Actor');
    final target = find.text('Backdrop');
    await t.ensureVisible(target);
    final start = t.getCenter(handle);
    final gesture = await t.startGesture(start);
    await gesture.moveBy(const Offset(0, 20));
    await t.pump();
    await gesture.moveTo(t.getCenter(target));
    await t.pump();
    await gesture.up();
    await t.pumpAndSettle();
    expect(changes, 1);
    expect(doc.videoEdit!.samples(300000).map((s) => s.clip.id), ['base', 'actor', 'back']);
    expect(doc.videoEdit!.overlayStarts, edit.overlayStarts);
    doc.undo();
    expect(doc.videoEdit!.samples(300000).map((s) => s.clip.id), ['base', 'back', 'actor']);
    final paint = find.text('一');
    await t.ensureVisible(paint);
    final toPaint = await t.startGesture(t.getCenter(handle));
    await toPaint.moveBy(const Offset(0, -20));
    await t.pump();
    await toPaint.moveTo(t.getCenter(paint));
    await t.pump();
    await toPaint.up();
    await t.pumpAndSettle();
    expect(doc.videoEdit!.clips.last.abovePaintLayer, doc.layerId(0));
    expect(t.getTopLeft(find.text('Actor')).dy, lessThan(t.getTopLeft(paint).dy));
    final row = find.ancestor(of: paint, matching: find.byType(Stack)).first;
    final destination = t.getBottomLeft(row) + Offset(t.getSize(row).width / 2, -3);
    final toBottom = await t.startGesture(t.getCenter(handle));
    await toBottom.moveBy(const Offset(0, 20));
    await t.pump();
    await toBottom.moveTo(destination);
    await t.pump();
    await toBottom.up();
    await t.pumpAndSettle();
    expect(doc.videoEdit!.clips.last.abovePaintLayer, isNull);
    expect(doc.videoEdit!.overlayStarts, edit.overlayStarts);
    expect(t.getTopLeft(find.text('Actor')).dy, greaterThan(t.getTopLeft(paint).dy));
    doc.undo();
    expect(doc.videoEdit!.clips.last.abovePaintLayer, doc.layerId(0));
  });
  testWidgets('empty animation accepts timed media from the layer stack', (t) async {
    var opened = 0;
    await openLayers(t, Sketch(), const Size(400, 800), onMediaTrack: () => opened++);
    await t.ensureVisible(find.text('Add timed media'));
    await t.tap(find.text('Add timed media'));
    await t.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Add timed media'), findsNothing);
  });
  testWidgets('memory warnings reach the open palette and can be dismissed', (
    t,
  ) async {
    final doc = Sketch();
    await openLayers(t, doc, const Size(400, 800));
    t.binding.handleMemoryPressure();
    await t.pump();
    expect(find.textContaining('reported low memory'), findsOneWidget);
    await t.tap(find.byTooltip('Close layers'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Layers'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Dismiss memory warning'));
    await t.pump();
    expect(find.textContaining('reported low memory'), findsNothing);
    expect(doc.hasMemoryWarning, isFalse);
  });

  testWidgets(
    'layer capacity explains disabled actions and updates after edits',
    (t) async {
      final doc = Sketch();
      while (doc.layerCount < Sketch.maxLayers - 1) {
        doc.addLayer();
      }
      doc.toggleLayerSelection(doc.activeLayer - 1);
      await openLayers(t, doc, const Size(400, 800));
      expect(find.textContaining('1 is available'), findsOneWidget);
      await t.tap(find.text('Add layer'));
      await t.pumpAndSettle();
      expect(find.textContaining('All 64 layers are in use'), findsOneWidget);
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Add layer'))
            .onPressed,
        isNull,
      );
      await t.tap(find.byTooltip('Delete active layer'));
      await t.pumpAndSettle();
      expect(doc.layerCount, 63);
      expect(find.textContaining('All 64 layers are in use'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'paper swatch in Layers previews numeric and harmony colors before one commit',
    (t) async {
      final doc = Sketch();
      var changes = 0;
      await openLayers(t, doc, const Size(400, 800), change: () => changes++);
      await t.tap(find.byTooltip('Canvas background'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Values'));
      await t.pumpAndSettle();
      final red = find.widgetWithText(TextField, 'R');
      await t.enterText(red, '0');
      await t.pump();
      expect(doc.displayBackground, 0xff00ffff);
      expect(doc.backgroundColor, 0xffffffff);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.tap(find.byTooltip('Harmony'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('#FF0000'));
      await t.pump();
      expect(doc.displayBackground, 0xffff0000);
      expect(doc.undoCount, 0);
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(changes, 1);
      expect(doc.backgroundColor, 0xffff0000);
      expect(doc.undoCount, 1);
      doc.undo();
      expect(doc.backgroundColor, 0xffffffff);
    },
  );

  testWidgets('the editor warms visible opacity tiles after Layers opens', (
    t,
  ) async {
    final seed = Sketch(width: 128, height: 128);
    seed.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)..[0] = 0xff225588,
    });
    seed.addLayer();
    seed.addImportedTiles(1, {
      0: Uint32List(Sketch.tilePixels)..[0] = 0x80bb3300,
    });
    final view = CanvasSnapshot(t);
    await view.open(seed);
    final Sketch doc = view.paper.widget.doc;
    const visible = Rect.fromLTWH(0, 0, 128, 128);
    expect(doc.opacityWarmTiles(1, visible), [0]);

    await t.tap(find.bySemanticsIdentifier('editor-layers'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 145));
    expect(doc.opacityWarmTiles(1, visible), [0]);

    await t.pump(const Duration(milliseconds: 40));
    await t.pumpAndSettle();
    expect(doc.opacityWarmTiles(1, visible), isEmpty);
    expect(doc.layerOpacity(1), 1);
    expect(doc.undoCount, 0);
    for (var i = 0; i < 80 && view.paper.opacityTextures[0].full == null; i++) {
      await view.cycle();
    }
    expect(view.paper.opacityTextures[0].below, isNotNull);
    expect(view.paper.opacityTextures[0].full, isNotNull);

    await t.tap(find.byTooltip('Close layers'));
    await t.pumpAndSettle();
    expect(doc.opacityWarmTiles(1, visible), [0]);
    expect(view.paper.opacityTextures, isEmpty);
  });

  testWidgets('opening Layers prepares bottom-layer opacity beneath painted ink', (t) async {
    final seed = Sketch(width: 256, height: 128);
    final ink = Uint32List(Sketch.tilePixels)..[0] = 0xff225588;
    seed.addImportedTiles(0, {0: ink, 1: ink});
    seed.addLayer();
    seed.addImportedTiles(1, {1: Uint32List(Sketch.tilePixels)..[0] = 0x80bb3300});
    seed.selectLayer(0);
    final view = CanvasSnapshot(t);
    await view.open(seed);
    await t.tap(find.bySemanticsIdentifier('editor-layers'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    for (var i = 0; i < 80 && view.paper.opacityTextures[1]?.full == null; i++) {
      await view.cycle();
    }
    expect(view.paper.opacityTextures.keys, [1]);
    expect(view.paper.opacityTextures[1].full, isNotNull);
    expect(view.paper.opacityTextures[1].below, isNotNull);
  });

  testWidgets('arrange layers stages whole groups and cancels or undoes together', (t) async {
    final doc = Sketch()..addLayer()..addLayer();
    doc.groupWithBelow(1);
    final group = doc.layerGroup(0);
    final top = doc.layerId(2);
    await openLayers(t, doc, const Size(1050, 740));
    for (final save in [false, true]) {
      await t.tap(find.byTooltip('Arrange layers'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(find.byType(Dialog), findsNothing);
      expect(find.descendant(
        of: find.byKey(const ValueKey('layers-palette')),
        matching: find.byTooltip('Save order'),
      ), findsOneWidget);
      // Drop past the midpoint of the two-row group.
      await dragRow(t, 0, 1, pastCenter: const Offset(0, 40));
      expect(doc.layerId(2), top);
      await t.tap(find.byTooltip(save ? 'Save order' : 'Cancel arranging'));
      await t.pumpAndSettle();
      expect(doc.layerId(save ? 0 : 2), top);
    }
    expect(doc.layerGroup(2), group);
    expect(doc.layerGroup(1), group);
    doc.undo();
    expect(doc.layerId(2), top);
  });

  testWidgets('layer drag and drop reorders and groups at the shown target', (
    t,
  ) async {
    final doc = Sketch()
      ..addLayer()
      ..addLayer()
      ..selectLayer(0);
    doc.addImportedTiles(0, {0: Uint32List(Sketch.tilePixels)..[0] = 0xffaa0000});
    doc.addImportedTiles(2, {0: Uint32List(Sketch.tilePixels)..[0] = 0xff0000aa});
    await openLayers(t, doc, const Size(1050, 740));
    final steps = doc.undoCount;
    final start = t.getCenter(find.text('一'));
    final top = t.getTopLeft(find.text('三'));
    final first = await t.startGesture(start);
    await t.pump(const Duration(milliseconds: 550));
    await first.moveTo(Offset(top.dx + 12, top.dy - 2));
    await t.pump();
    expect(find.byKey(const ValueKey('layer-insertion-line')), findsOneWidget);
    expect(doc.compositeTile(0, showAppearancePreview: true)![0], 0xffaa0000);
    expect(doc.compositeTile(0)![0], 0xff0000aa);
    expect(doc.layerName(0), 'Layer 1');
    await first.up();
    await t.pumpAndSettle();
    expect(
      [for (var i = 0; i < 3; i++) doc.layerName(i)],
      ['Layer 2', 'Layer 3', 'Layer 1'],
    );
    expect(doc.undoCount, steps + 1);
    final second = await t.startGesture(t.getCenter(find.text('三')));
    await t.pump(const Duration(milliseconds: 550));
    final thumbnail = find.byWidgetPredicate(
      (w) => w is LayerArtworkThumbnail && w.index == 0,
    );
    await second.moveTo(t.getCenter(thumbnail));
    await t.pump();
    expect(find.byKey(const ValueKey('layer-group-target')), findsOneWidget);
    expect(find.text('Group with Layer 一'), findsOneWidget);
    await second.up();
    await t.pumpAndSettle();
    expect(doc.layerGroup(0), isNotNull);
    expect(doc.layerGroup(1), doc.layerGroup(0));
    expect(doc.layerName(1), 'Layer 1');
    expect(doc.undoCount, steps + 2);
    expect(find.text('Group · 2 layers'), findsOneWidget);
    await t.tap(find.byTooltip('Select group'));
    await t.pumpAndSettle();
    expect(doc.selectedLayerCount, 2);

    final cancelled = await t.startGesture(t.getCenter(find.text('三')));
    await t.pump(const Duration(milliseconds: 550));
    await cancelled.moveTo(t.getCenter(thumbnail));
    await t.pump();
    expect(find.text('Add to Layer 一’s group'), findsOneWidget);
    await cancelled.moveTo(const Offset(20, 320));
    await t.pump();
    expect(find.text('Release to keep in place'), findsOneWidget);
    await cancelled.up();
    await t.pumpAndSettle();
    expect(doc.layerName(2), 'Layer 3');
    expect(doc.undoCount, steps + 2);
    doc.undo();
    expect(doc.layerName(2), 'Layer 1');
    expect(doc.layerGroup(0), isNull);
    doc.redo();
    expect(doc.layerName(1), 'Layer 1');
    await t.tap(find.byTooltip('Ungroup'));
    await t.pumpAndSettle();
    expect(doc.layerGroup(0), isNull);
    expect(find.byTooltip('Select group'), findsNothing);
    expect(doc.undoCount, steps + 3);
    doc.undo();
    expect(doc.layerGroup(1), isNotNull);
    expect(doc.layerGroup(0), doc.layerGroup(1));
  });

  testWidgets('reopening Layers immediately shows the cached preview', (
    t,
  ) async {
    final doc = Sketch(width: 128, height: 128);
    final tiles = Uint32List(Sketch.tilePixels)
      ..fillRange(0, Sketch.tilePixels, 0xffaa6600);
    doc.addImportedTiles(0, {0: tiles});
    final cache = LayerThumbnailCache();
    addTearDown(cache.dispose);
    await openLayers(t, doc, const Size(1050, 740), thumbnails: cache);
    final bitmap = find.byType(RawImage);
    for (var i = 0; i < 50 && bitmap.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 16));
    }
    final first = t.widget<RawImage>(bitmap).image;
    await t.tap(find.byTooltip('Close layers'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Layers'));
    await t.pump();
    expect(t.widget<RawImage>(bitmap).image, same(first));
  });

  testWidgets('holding a dragged layer at the edge scrolls to later rows', (
    tester,
  ) async {
    final doc = Sketch();
    for (var i = 0; i < 16; i++) doc.addLayer();
    await openLayers(tester, doc, const Size(400, 720));
    final scroller = find
        .descendant(
          of: find.byKey(const ValueKey('layers-palette')),
          matching: find.byType(Scrollable),
        )
        .first;
    final bounds = tester.getRect(scroller);
    final start = tester.getCenter(find.text('十七'));
    final drag = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 550));
    await drag.moveTo(Offset(start.dx, bounds.bottom - 4));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 17));
    }
    final position = tester.state<ScrollableState>(scroller).position;
    expect(position.pixels, greaterThan(250));
    expect(find.byKey(const ValueKey('layer-insertion-line')), findsOneWidget);
    expect(doc.layerName(16), 'Layer 17');
    final before = doc.undoCount;
    await drag.up();
    await tester.pumpAndSettle();
    expect(doc.layerName(16), isNot('Layer 17'));
    expect(doc.undoCount, before + 1);
  });

  testWidgets('lifting a held layer with another finger down cancels the drop', (
    tester,
  ) async {
    final doc = Sketch()..addLayer()..addLayer();
    await openLayers(tester, doc, const Size(400, 720));
    final from = tester.getCenter(find.text('三'));
    final to = tester.getBottomLeft(find.text('一'));
    final before = doc.undoCount;
    final drag = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 550));
    await drag.moveTo(to);
    await tester.pump();
    expect(find.byKey(const ValueKey('layer-insertion-line')), findsOneWidget);
    final second = await tester.startGesture(from);
    await drag.up();
    await second.cancel();
    await tester.pumpAndSettle();
    expect(doc.layerName(2), 'Layer 3');
    expect(doc.undoCount, before);
    expect(find.byKey(const ValueKey('layer-insertion-line')), findsNothing);
  });

  testWidgets('a held layer scrolls past either end and drops only inside', (
    tester,
  ) async {
    final doc = Sketch();
    for (var i = 0; i < 30; i++) doc.addLayer();
    await openLayers(tester, doc, const Size(400, 720));
    final scroller = find.descendant(
      of: find.byKey(const ValueKey('layers-palette')),
      matching: find.byType(Scrollable),
    ).first;
    final viewport = tester.getRect(scroller);
    final position = tester.state<ScrollableState>(scroller).position;
    final start = tester.getCenter(find.text('三十一'));
    final drag = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 550));
    Future<void> hold(Offset at) async {
      await drag.moveTo(at);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    await hold(Offset(start.dx, viewport.bottom + 50));
    final down = position.pixels;
    expect(down, inInclusiveRange(100, 160));
    await hold(Offset(viewport.right + 4, viewport.bottom + 50));
    expect(position.pixels, down);
    await hold(Offset(start.dx, viewport.top - 50));
    expect(position.pixels, lessThan(down - 95));
    final before = doc.undoCount;
    await drag.up();
    await tester.pumpAndSettle();
    expect(doc.layerName(30), 'Layer 31');
    expect(doc.undoCount, before);
  });

  testWidgets(
    'a floating tablet palette leaves the canvas visible and applies layer changes',
    (t) async {
      final doc = Sketch(width: 100, height: 100);
      var changes = 0;
      await openLayers(t, doc, const Size(1050, 740), change: () => changes++);
      final palette = find.byKey(const ValueKey('layers-palette'));
      final rect = t.getRect(palette);
      expect(rect.width, lessThan(420));
      expect(rect.left, greaterThan(600));
      expect(
        rect.top,
        greaterThanOrEqualTo(
          t.getBottomLeft(find.byTooltip('Layers', skipOffstage: false)).dy,
        ),
      );
      expect(find.text('Add layer'), findsOneWidget);
      expect(find.byTooltip('Import image'), findsOneWidget);
      expect(find.text('一'), findsOneWidget);
      expect(find.byTooltip('Hide layer 1'), findsOneWidget);
      await t.tap(find.text('Add layer'));
      await t.pumpAndSettle();
      expect((doc.layerCount, doc.activeLayer), (2, 1));
      expect(find.text('Layers  二 / 二'), findsOneWidget);
      await t.tap(find.byTooltip('Hide layer 2'));
      await t.pumpAndSettle();
      expect(doc.isLayerVisible(1), isFalse);
      await t.tap(find.text('一'));
      await t.pumpAndSettle();
      expect(doc.activeLayer, 0);
      await t.tap(find.byTooltip('Add Layer 2 to selection'));
      await t.pumpAndSettle();
      expect(doc.selectedLayerCount, 2);
      expect(find.byTooltip('Duplicate 2 selected layers'), findsOneWidget);
      await t.tap(find.byTooltip('Expand settings for Layer 1'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Choose blend mode'), findsOneWidget);
      expect(find.byTooltip('Clip to layer'), findsOneWidget);
      expect(find.byTooltip('Use as Reference strokes'), findsOneWidget);
      await t.tap(find.byTooltip('Options for Layer 1'));
      await t.pumpAndSettle();
      expect(find.text('Layer settings'), findsOneWidget);
      await t.tap(find.text('Layer settings'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Layer name'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.longPress(find.text('一'));
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pumpAndSettle();
      final name = find.byType(TextField);
      await t.enterText(name, '  Sketch lines  ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(doc.layerName(0), 'Sketch lines');
      expect(find.byTooltip('Expand settings for Sketch lines'),findsOneWidget);
      await t.pumpAndSettle();
      expect(find.byTooltip('Choose blend mode'), findsNothing);
      await t.tapAt(const Offset(60, 300));
      await t.pumpAndSettle();
      expect(palette, findsNothing);
      expect(changes, greaterThanOrEqualTo(3));
    },
  );

  testWidgets('expanded opacity shows only the slider until cancellation', (t) async {
    final doc = Sketch();
    await openLayers(t, doc, const Size(390, 844), textScale: 1.4);
    final palette = find.byKey(const ValueKey('layers-palette'));
    final surface = find.descendant(of: palette, matching: find.byType(Material)).first;
    expect(t.widget<Material>(surface).color, canvasControlSurface);
    await t.tap(find.byTooltip('Expand settings for Layer 1'));
    await t.pumpAndSettle();

    final slider = find.byType(Slider);
    final close = find.byTooltip('Close layers').hitTestable();
    final blend = find.byTooltip('Choose blend mode').hitTestable();
    expect(close, findsOneWidget);
    expect(blend, findsOneWidget);
    final before = t.getRect(slider);
    final gesture = await t.startGesture(before.center);
    await gesture.moveBy(const Offset(-35, 0));
    await t.pump();
    expect(close, findsNothing);
    expect(blend, findsNothing);
    expect(find.textContaining('Opacity ').hitTestable(), findsNothing);
    expect(slider.hitTestable(), findsOneWidget);
    expect(t.getRect(slider), before);
    final settings = find.ancestor(of: slider, matching: find.byType(Material)).first;
    expect(t.widget<Material>(settings).color, Colors.transparent);
    expect(t.widget<Material>(surface).color, canvasControlSurface);

    await gesture.cancel();
    await t.pumpAndSettle();
    expect(close, findsOneWidget);
    expect(blend, findsOneWidget);
    expect(t.getRect(slider), before);
    expect(t.widget<Slider>(slider).value, 1);
    expect(doc.layerOpacity(0), 1);
  });

  testWidgets(
    'the palette opens above a bottom anchor, scrolls to the primary layer and commits opacity once',
    (t) async {
      var previews = 0;
      final doc = Sketch();
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..fillRange(0, Sketch.tilePixels, 0xffff0000),
      });
      for (var i = 1; i < 20; i++) doc.addLayer();
      doc.selectLayer(0);
      await openLayers(
        t,
        doc,
        const Size(360, 640),
        anchor: Alignment.bottomRight,
        preview: () => previews++,
      );
      final rect = t.getRect(find.byKey(const ValueKey('layers-palette')));
      expect(rect.bottom, lessThan(600));
      expect(rect.width, lessThan(330));
      expect(t.getRect(find.text('一')).bottom, lessThan(rect.bottom));
      final steps = doc.undoCount;
      final slider = find.byType(Slider);
      final trackBefore = t.getRect(slider);
      final trackBoundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('opacity-track-Active layer opacity')),
      );
      trackBoundary.debugResetMetrics();
      final start = trackBefore.center;
      final gesture = await t.startGesture(start);
      await gesture.moveBy(Offset(-trackBefore.width * .1, 0));
      await gesture.moveBy(const Offset(5, 0));
      expect(previews, 0);
      await t.pump();
      expect(previews, 1);
      final percent = (t.widget<Slider>(slider).value * 100).round();
      expect(t.getRect(slider), trackBefore);
      expect(slider.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Close layers').hitTestable(), findsNothing);
      expect(trackBoundary.debugAsymmetricPaintCount, greaterThan(0));
      expect(find.text('Opacity $percent%'), findsOneWidget);
      expect(find.text('$percent%'), findsOneWidget);
      final live = doc.compositeTile(0, showAppearancePreview: true)!;
      expect(live[0] >>> 24, lessThan(255));
      expect(doc.compositeTile(0)![0], 0xffff0000);
      expect(doc.snapshotForDisk().layers.first.metadata['opacity'], 1);
      expect(doc.undoCount, steps);
      final initial = t.widget<Slider>(slider).value;
      await gesture.moveBy(const Offset(0, -160));
      await gesture.moveBy(const Offset(50, 0));
      await gesture.up();
      await t.pumpAndSettle();
      expect(find.byTooltip('Close layers').hitTestable(), findsOneWidget);
      expect(
        doc.layerOpacity(0) - initial,
        closeTo(5 / (trackBefore.width - kMinInteractiveDimension), .001),
      );
      expect(doc.undoCount, steps + 1);
      expect(
        previews,
        2,
        reason: 'release clears the preview and pending update',
      );
      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('layers-palette')), findsNothing);
    },
  );

  testWidgets(
    'layer settings previews one value per frame and applies the latest draft',
    (t) async {
      final doc = Sketch()
        ..addImportedTiles(0, {
          0: Uint32List(Sketch.tilePixels)..[0] = 0xffaa3311,
        });
      var previews = 0;
      await openLayers(t, doc, const Size(780, 940), preview: () => previews++);
      await t.tap(find.byTooltip('Expand settings for Layer 1'));
      await t.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      final slider = find.descendant(of: dialog, matching: find.byType(Slider));

      Future<void> openSettings() async {
        await t.tap(find.byTooltip('Options for Layer 1'));
        await t.pumpAndSettle();
        await t.tap(find.text('Layer settings'));
        await t.pumpAndSettle();
      }

      await openSettings();
      final change = t.widget<Slider>(slider).onChanged!;
      change(.65);
      change(.25);
      expect(previews, 0);
      await t.pump();
      expect(previews, 1);
      expect(doc.compositeTile(0, showAppearancePreview: true)![0] >>> 24, 64);
      expect(doc.layerOpacity(0), 1);

      change(.72);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(doc.compositeTile(0, showAppearancePreview: true)![0], 0xffaa3311);
      expect(doc.undoCount, 0);
      expect(previews, 2);

      await openSettings();
      t.widget<Slider>(slider).onChanged!(.72);
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(doc.layerOpacity(0), .72);
      expect(doc.undoCount, 1);
      expect(previews, 2);
    },
  );

  testWidgets(
    'short landscape surfaces can scroll the palette on large text without overflowing',
    (t) async {
      final doc = Sketch();
      await openLayers(t, doc, const Size(568, 300), textScale: 1.55);
      final palette = find.byKey(const ValueKey('layers-palette'));
      final rect = t.getRect(palette);
      expect(rect.bottom, lessThanOrEqualTo(300));
      expect(rect.left, greaterThan(0));
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.byTooltip('Active layer settings'),
        70,
        scrollable: find
            .descendant(of: palette, matching: find.byType(Scrollable))
            .first,
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
