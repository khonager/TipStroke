import 'dart:ui' as ui;
import 'support/arrange.dart';
import 'package:flutter/rendering.dart' show OffsetLayer, RenderRepaintBoundary;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/editor_chrome.dart' show canvasControlSurface;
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
      theme: ThemeData.dark(useMaterial3: true),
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
  testWidgets('blend rows follow the finger both ways without changing the layer', (t) async {
    final doc = Sketch(width: 128, height: 128)..addLayer();
    await openLayers(t, doc, const Size(390, 844));
    await t.tap(find.byTooltip('Expand settings for Layer 2'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Choose blend mode'));
    await t.pumpAndSettle();
    final list = find.byKey(const ValueKey('blend-list'));
    final normal = find.byKey(const ValueKey('blend-preview-normal'));
    final last = find.byKey(const ValueKey('blend-preview-luminosity'));
    final before = doc.undoCount;
    expect(t.getCenter(normal).dy - t.getTopLeft(list).dy, closeTo(21, 1));
    expect(last.hitTestable(), findsNothing);
    final darken = find.byKey(const ValueKey('blend-preview-darken'));
    final start = t.getCenter(darken).dy;
    final bounds = t.getRect(list);
    final drag = await t.startGesture(t.getCenter(list));
    var time = Duration.zero;
    Future<void> move(double delta, double displacement) async {
      time += const Duration(milliseconds: 12);
      await drag.moveBy(Offset(0, delta), timeStamp: time);
      await t.pump(const Duration(milliseconds: 12));
      expect(t.getCenter(darken).dy, closeTo(start + displacement, 1));
      expect(t.getRect(list), bounds);
    }

    await move(-24, -24);
    await move(-36, -60);
    await move(25, -35);
    await move(-21, -56);
    await drag.up(timeStamp: time + const Duration(milliseconds: 2));
    await t.pumpAndSettle();
    // The last motion was upward. Residual velocity must not fling back down.
    expect(t.getCenter(darken).dy, lessThanOrEqualTo(start - 55));
    await t.fling(list, const Offset(0, -100), 2000);
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    expect(t.getBottomLeft(list).dy - t.getCenter(last).dy, closeTo(21, 1));
    expect(normal.hitTestable(), findsNothing);
    await t.tap(last);
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.luminosity);
    expect(doc.undoCount, before + 1);
    await t.fling(list, const Offset(0, 100), 2000);
    await t.pumpAndSettle();
    expect(t.getCenter(normal).dy - t.getTopLeft(list).dy, closeTo(21, 1));
    await t.tap(find.byTooltip('Close blend modes'));
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.luminosity);
    expect(doc.undoCount, before + 1);
  });

  testWidgets('Layer settings reopens at the draft blend and cancels cleanly', (t) async {
    final doc = Sketch(width: 128, height: 128)..addLayer();
    await openLayers(t, doc, const Size(780, 940));
    await t.tap(find.byTooltip('Options for Layer 2'));
    await t.pumpAndSettle();
    await t.tap(find.text('Layer settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Blend · Normal'));
    await t.pumpAndSettle();
    final list = find.byKey(const ValueKey('blend-list'));
    await t.drag(list, const Offset(0, -800));
    await t.pumpAndSettle();
    await t.tap(find.text('Luminosity'));
    await t.pumpAndSettle();
    final hold = await t.startGesture(t.getCenter(find.text('Color')));
    await t.pump(const Duration(milliseconds: 550));
    await hold.up();
    await t.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('Blend · Luminosity'));
      await t.pumpAndSettle();
    }
    expect(find.text('Luminosity').hitTestable(), findsOneWidget);
    expect(find.text('Normal').hitTestable(), findsNothing);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
  });

  testWidgets('compact blends show five rows and share the layer preview settings', (t) async {
    final cache = LayerThumbnailCache();
    addTearDown(cache.dispose);
    final doc = Sketch()..addLayer();
    await openLayers(t, doc, const Size(320, 540), thumbnails: cache);
    await t.tap(find.byTooltip('Expand settings for Layer 2'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Choose blend mode'));
    await t.pumpAndSettle();
    final list = find.byKey(const ValueKey('blend-list'));
    final examples = find.descendant(
      of: list,
      matching: find.byType(LayerPreviewBackdrop),
    );
    expect(t.getSize(list).height, 5 * 36);
    expect(examples.hitTestable().evaluate().length, 5);
    for (final background in LayerPreviewBackground.values) {
      cache.options.value = (background: background, artworkOnly: true);
      await t.pumpAndSettle();
      final rows = t.widgetList<LayerPreviewBackdrop>(examples);
      expect(rows.length, greaterThanOrEqualTo(5));
      expect(rows.map((w) => w.background), everyElement(background));
      expect(rows.map((w) => w.canvasColor), everyElement(Color(doc.effectiveBackground)));
    }
    await t.tap(find.text('Darken'));
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.darken);
    expect(find.descendant(of: list, matching: find.byType(ImageFiltered)), findsNothing);
    expect(examples.hitTestable().evaluate().length, 5);
  });

  testWidgets('browsing blend examples never requests drawing pixels or repaints', (t) async {
    final doc = Sketch(width: 8192, height: 8192)..addLayer();
    var reads = 0, redraws = 0;
    doc.previewBase = (x, y) {
      reads++;
      return 0xff232323;
    };
    await openLayers(t, doc, const Size(1024, 1024), preview: () => redraws++);
    await t.tap(find.byTooltip('Expand settings for Layer 2'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Choose blend mode'));
    await t.pumpAndSettle();
    final list = find.byKey(const ValueKey('blend-list'));
    expect(t.getSize(list).height, 10 * 42);
    final drag = await t.startGesture(t.getCenter(list));
    await drag.moveBy(const Offset(0, -24));
    for (var i = 0; i < LayerBlendMode.values.length - 10; i++) {
      await drag.moveBy(const Offset(0, -36));
    }
    expect(reads, 0);
    expect(redraws, 0);
    await t.pump(const Duration(milliseconds: 16));
    await drag.up();
    await t.pumpAndSettle();
    expect(redraws, 0);
    expect(reads, 0);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
  });

  testWidgets('flinging the list leaves painted editor tiles and undo untouched', (t) async {
    final seed = Sketch(width: 512, height: 512)..addLayer();
    for (final (layer, color) in [(0, 0xffdf9044), (1, 0xff569dde)]) {
      seed.addImportedTiles(layer, {
        for (var i = 0; i < seed.tileCount; i++)
          i: Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, color + i),
      });
    }
    final view = CanvasSnapshot(t);
    await view.open(seed);
    await t.binding.setSurfaceSize(const Size(390, 844));
    await t.pumpAndSettle();
    final Sketch doc = view.paper.widget.doc;
    for (final target in [
      find.bySemanticsIdentifier('editor-layers'),
      find.byTooltip('Expand settings for Layer 2'),
      find.byTooltip('Choose blend mode'),
    ]) {
      await t.tap(target);
      await t.pumpAndSettle();
    }
    for (var i = 0; i < 10; i++) await view.cycle();
    final list = find.byKey(const ValueKey('blend-list'));
    final start = t.getCenter(list);
    final drag = await t.startGesture(start);
    final original = List.of(doc.revisions);
    final before = doc.undoCount;
    const step = Duration(milliseconds: 16);
    var elapsed = Duration.zero;
    for (final dy in [-28, -36, -36, 36, 36, -36, -36, -36]) {
      elapsed += step;
      await drag.moveBy(Offset(0, dy.toDouble()), timeStamp: elapsed);
      await t.pump(step);
      expect(t.getCenter(list), start);
      expect(doc.revisions, original);
    }
    await drag.up(timeStamp: elapsed + const Duration(milliseconds: 5));
    await t.pumpAndSettle();
    expect(doc.revisions, original);
    expect(doc.undoCount, before);

    Future<void> checkEdge(LayerBlendMode mode) async {
      final row = find.text(mode.label).hitTestable();
      final position = t.getCenter(row);
      final hold = await t.startGesture(position);
      await t.pump(const Duration(milliseconds: 550));
      expect(
        doc.compositeTile(0, showAppearancePreview: true)![0],
        doc.compositePixel(0, 0, appearance: (1, 1.0, mode)),
      );
      await hold.up();
      await t.pumpAndSettle();
      expect(t.getCenter(row), position);
      expect(doc.compositeTile(0, showAppearancePreview: true)![0],
          doc.compositePixel(0, 0));
      expect(doc.undoCount, before);
    }

    await t.drag(list, const Offset(0, -600));
    await t.pumpAndSettle();
    await checkEdge(LayerBlendMode.luminosity);
    await t.drag(list, const Offset(0, 600));
    await t.pumpAndSettle();
    await checkEdge(LayerBlendMode.normal);
    await t.tap(find.byTooltip('Close layers'));
    await t.pumpAndSettle();
    await view.close();
  });

  testWidgets('phone keeps distinct examples visible and previews a held mode', (
    t,
  ) async {
    final doc = Sketch(width: 128, height: 128);
    Uint32List solid(int color) =>
        Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, color);
    doc.addImportedTiles(0, {0: solid(0xffdf9044)});
    doc.addLayer();
    doc.addImportedTiles(1, {0: solid(0xff569dde)});
    var previews = 0;
    await openLayers(t, doc, const Size(390, 844), preview: () => previews++);
    await t.tap(find.byTooltip('Expand settings for Layer 2'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Choose blend mode'));
    await t.pumpAndSettle();
    final images = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.key.toString().contains('blend-preview-'),
    );
    expect(images.hitTestable().evaluate().length, greaterThanOrEqualTo(7));
    final center = t.getCenter(
      find.byKey(const ValueKey('blend-preview-normal')),
    );
    final before = doc.undoCount;
    final drag = await t.startGesture(center);
    await drag.moveBy(
      const Offset(0, -24),
      timeStamp: const Duration(milliseconds: 50),
    );
    await drag.moveBy(
      const Offset(0, -36),
      timeStamp: const Duration(milliseconds: 120),
    );
    await t.pump(const Duration(milliseconds: 16));
    expect(previews, 0);
    // The scrolling viewport temporarily ignores hit tests. Inspect the
    // rendered output to verify adjacent previews are not clipped away.
    final screen = t.binding.renderViews.first;
    final bytes = await t.runAsync(() async {
      final image = await (screen.debugLayer! as OffsetLayer).toImage(
        Offset.zero & screen.size,
      );
      final raw = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      image.dispose();
      return raw!;
    });
    final list = t.getRect(find.byKey(const ValueKey('blend-list')));
    final displayed = <int>{};
    var count = 0;
    for (final element in images.evaluate()) {
      final box = element.renderObject as RenderBox;
      final at = box.localToGlobal(box.size.center(Offset.zero));
      if (!list.contains(at)) continue;
      count++;
      displayed.add(bytes!.getUint32((at.dy.floor() * 390 + at.dx.floor()) * 4));
    }
    expect(count, greaterThanOrEqualTo(7));
    expect(displayed.length, greaterThanOrEqualTo(5));
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    await drag.up(timeStamp: const Duration(milliseconds: 550));
    await t.pumpAndSettle();
    expect(previews, 0);
    final target = find.text('Lighten');
    final beforeHold = t.getRect(target);
    final hold = await t.startGesture(beforeHold.center);
    await t.pump(const Duration(milliseconds: 550));
    expect(t.getRect(target), beforeHold);
    expect(find.byTooltip('Close layers').hitTestable(), findsNothing);
    expect(previews, 1);
    expect(
      doc.compositeTile(0, showAppearancePreview: true)![0],
      doc.compositePixel(0, 0, appearance: (1, 1.0, LayerBlendMode.lighten)),
    );
    expect(doc.undoCount, before);
    await hold.cancel();
    await t.pumpAndSettle();
    expect(t.getRect(target), beforeHold);
    expect(find.byTooltip('Close layers').hitTestable(), findsOneWidget);
    expect(doc.compositeTile(0, showAppearancePreview: true)![0], 0xff569dde);
    expect(previews, 2);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    expect(doc.undoCount, before);
    await t.tap(target);
    await t.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.lighten);
    expect(doc.undoCount, before + 1);
    doc.undo();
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

  testWidgets('the inline blend list previews and a tap commits once', (
    tester,
  ) async {
    final doc = Sketch(width: 128, height: 128);
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)..[0] = 0xffe6c553,
    });
    doc.addLayer();
    doc.addImportedTiles(1, {
      0: Uint32List(Sketch.tilePixels)..[0] = 0xff326e9b,
    });
    final before = doc.undoCount;
    await openLayers(tester, doc, const Size(1050, 740));
    await tester.tap(find.byTooltip('Expand settings for Layer 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Choose blend mode'));
    await tester.pumpAndSettle();
    final wheel = find.byKey(const ValueKey('blend-list'));
    expect(tester.getSize(wheel).height, greaterThanOrEqualTo(180));
    final scroll = await tester.startGesture(tester.getCenter(wheel));
    await scroll.moveBy(
      const Offset(0, -22),
      timeStamp: const Duration(milliseconds: 60),
    );
    await scroll.moveBy(
      const Offset(0, -40),
      timeStamp: const Duration(milliseconds: 100),
    );
    await tester.pump();
    expect(find.byTooltip('Close layers').hitTestable(), findsOneWidget);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    expect(doc.compositeTile(0, showAppearancePreview: true)![0], 0xff326e9b);
    expect(doc.undoCount, before);
    await scroll.up(timeStamp: const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final hold = await tester.startGesture(tester.getCenter(find.text('Darken')));
    await tester.pump(const Duration(milliseconds: 550));
    expect(
      doc.compositeTile(0, showAppearancePreview: true)![0],
      doc.compositePixel(0, 0, appearance: (1, 1.0, LayerBlendMode.darken)),
    );
    await hold.up();
    await tester.pumpAndSettle();
    expect(doc.compositeTile(0, showAppearancePreview: true)![0], 0xff326e9b);
    expect(doc.undoCount, before);
    expect(find.byTooltip('Close layers').hitTestable(), findsOneWidget);
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
    await tester.tap(find.text('Darken'));
    await tester.pumpAndSettle();
    expect(doc.layerBlendMode(1), LayerBlendMode.darken);
    expect(doc.undoCount, before + 1);
    doc.undo();
    expect(doc.layerBlendMode(1), LayerBlendMode.normal);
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
      expect(find.text('Import photo'), findsOneWidget);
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
