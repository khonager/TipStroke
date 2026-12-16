import 'dart:typed_data';
import 'dart:ui' show Offset;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/sketch.dart';
import 'support/canvas_snapshot.dart';

const dark = 0xff242328;

void main() {
  test(
    'opacity interpolation is reserved for ordinary overlapping paint over opaque paper',
    () {
      final tile = Uint32List(Sketch.tilePixels)..[0] = 0xff44aa77;
      final doc = Sketch(width: 128, height: 128)
        ..addImportedTiles(0, {0: tile})
        ..addLayer()
        ..addImportedTiles(1, {0: tile});
      void preview(int layer, [LayerBlendMode mode = LayerBlendMode.normal]) =>
          doc.previewLayerAppearance(layer, .75, mode);
      preview(0);
      expect(doc.interpolatedOpacityLayer, 0);
      preview(1);
      expect(doc.interpolatedOpacityLayer, 1);
      preview(1, LayerBlendMode.multiply);
      expect(doc.interpolatedOpacityLayer, isNull);
      preview(1);
      doc.setBackground(0xffabcdef, .5);
      expect(doc.interpolatedOpacityLayer, isNull);
      doc.setBackground(0xffabcdef, 1);
      doc.setLayerBlendMode(0, LayerBlendMode.multiply);
      expect(doc.interpolatedOpacityLayer, isNull);
      doc.setLayerBlendMode(0, LayerBlendMode.normal);
      expect(doc.interpolatedOpacityLayer, 1);
      doc.clearLayerAppearancePreview();
      expect(doc.interpolatedOpacityLayer, isNull);
    },
  );

  testWidgets('a shared solid fill uploads once and detaches an edited tile', (
    t,
  ) async {
    final doc = Sketch(width: 384, height: 128)..color = 0xff337755;
    await doc.fillAt(0, 0);
    final view = CanvasSnapshot(t);
    await view.open(doc);
    await view.pixels();
    final first = view.paper.images[0];
    final second = view.paper.images[1];
    expect(first.isCloneOf(second), isTrue);
    final dynamic page = t.state(find.byType(DrawingPage));
    final Sketch live = page.doc;
    live
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 12
      ..color = 0xff992222;
    live.start(const Offset(64, 64), 1, 0, 0);
    live.finish();
    page.setState(() {});
    final read = await view.pixels();
    expect(view.paper.images[0].isCloneOf(view.paper.images[1]), isFalse);
    final untouched = view.screen(192, 64);
    expect(read(untouched.dx.floor(), untouched.dy.floor()), 0x337755ff);
  });
  testWidgets(
    'a sparse layer reuses isolated tiles while overlapping paint blends live',
    (t) async {
      Uint32List tile(int color) =>
          Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, color);
      final doc = Sketch(width: 256, height: 128)
        ..addImportedTiles(0, {1: tile(0xff0000ff)})
        ..addLayer()
        ..addImportedTiles(1, {0: tile(0xffff0000), 1: tile(0xffff0000)});
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final dynamic page = t.state(find.byType(DrawingPage));
      final Sketch active = page.doc;
      final left = view.screen(64, 64), right = view.screen(192, 64);
      await view.pixels();
      final isolatedTexture = view.paper.images[0];
      expect(isolatedTexture, isNotNull);
      Object? belowTexture, aboveTexture;
      for (final opacity in [.25, .75]) {
        active.previewLayerAppearance(1, opacity, LayerBlendMode.normal);
        page.setState(() {});
        final pixel = await view.pixels();
        final a = pixel(left.dx.floor(), left.dy.floor()),
            b = pixel(right.dx.floor(), right.dy.floor());
        expect(a >>> 24, 255);
        expect((a >>> 16) & 255, closeTo(255 * (1 - opacity), 1));
        expect(b >>> 24, closeTo(255 * opacity, 1));
        expect((b >>> 16) & 255, 0);
        expect((b >>> 8) & 255, closeTo(255 * (1 - opacity), 1));
        expect(view.paper.images[0], same(isolatedTexture));
        final pair = view.paper.opacityTextures[1];
        expect(pair.below, isNotNull);
        expect(pair.full, isNotNull);
        belowTexture ??= pair.below;
        aboveTexture ??= pair.full;
        expect(pair.below, same(belowTexture));
        expect(pair.full, same(aboveTexture));
      }
      active.clearLayerAppearancePreview();
      page.setState(() {});
      final finalPixels = await view.pixels();
      expect(view.paper.opacityTextures, isEmpty);
      expect(finalPixels(right.dx.floor(), right.dy.floor()), 0xff0000ff);
      expect(view.paper.images[0], same(isolatedTexture));
      active.setLayerOpacity(1, .5);
      page.setState(() {});
      final committed = await view.pixels();
      expect(
        committed(left.dx.floor(), left.dy.floor()) >>> 16 & 255,
        closeTo(128, 1),
      );
      expect(view.paper.images[0], same(isolatedTexture));
      active.undo();
      page.setState(() {});
      await view.pixels();
      expect(view.paper.images[0], same(isolatedTexture));
    },
  );

  testWidgets(
    'overlapping translucent ink matches committed color at reduced resolution',
    (t) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      const edge = Sketch.tileSize;
      final bottom = Uint32List(Sketch.tilePixels),
          top = Uint32List(Sketch.tilePixels);
      for (var y = 0; y < edge; y++) {
        for (var x = 0; x < edge; x++) {
          final i = y * edge + x;
          bottom[i] = ((x * 19 + y * 7) & 255) << 24 | 0x24aad5;
          top[i] =
              ((x * 3 + y * 23) & 255) << 24 | (x.isEven ? 0xdf360f : 0x474491);
        }
      }
      const key = 3 * 8 + 3;
      final doc = Sketch(width: 1024, height: 1024)
        ..setBackground(0xff3d2c19, 1)
        ..addImportedTiles(0, {key: bottom})
        ..setLayerOpacity(0, .61)
        ..addLayer()
        ..addImportedTiles(1, {key: top})
        ..addLayer()
        ..addImportedTiles(2, {key: bottom})
        ..setLayerOpacity(2, .37)
        ..addLayer()
        ..addImportedTiles(3, {key: top})
        ..setLayerVisible(3, false);
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final dynamic page = t.state(find.byType(DrawingPage));
      final Sketch live = page.doc;
      for (final (layer, opacity) in [(0, .17), (1, .49), (2, .86)]) {
        live.previewLayerAppearance(layer, opacity, LayerBlendMode.normal);
        page.setState(() {});
        final preview = await view.pixels();
        expect(view.paper.opacityTextures[key].step, greaterThan(1));
        live.clearLayerAppearancePreview();
        live.setLayerOpacity(layer, opacity);
        page.setState(() {});
        final committed = await view.pixels();
        expect(view.paper.opacityTextures, isEmpty);
        final origin = view.screen(384, 384);
        final dx = view.screen(385, 384) - origin,
            dy = view.screen(384, 385) - origin;
        var largestDifference = 0;
        for (var y = 3; y < 126; y += 3) {
          for (var x = 3; x < 126; x += 3) {
            final point = origin + dx * x.toDouble() + dy * y.toDouble();
            final a = preview(point.dx.floor(), point.dy.floor());
            final b = committed(point.dx.floor(), point.dy.floor());
            for (final shift in [0, 8, 16, 24]) {
              final delta = (((a >>> shift) & 255) - ((b >>> shift) & 255))
                  .abs();
              if (delta > largestDifference) largestDifference = delta;
            }
          }
        }
        expect(
          largestDifference,
          lessThanOrEqualTo(2),
          reason: 'layer $layer opacity $opacity',
        );
      }
    },
  );

  testWidgets(
    'a single layer fades on screen without reuploading unchanged ink',
    (t) async {
      final doc = Sketch(width: 128, height: 128);
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..fillRange(0, Sketch.tilePixels, 0xff000000),
      });
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final dynamic page = t.state(find.byType(DrawingPage));
      final Sketch active = page.doc;
      final center = view.screen(64, 64);
      Future<int> red() async =>
          (await view.pixels())(center.dx.floor(), center.dy.floor()) >>> 24;
      expect(await red(), 0);
      final initialImage = view.paper.images[0];
      expect(initialImage, isNotNull);
      int? firstPreviewRevision;
      for (final opacity in [.2, .8, .4]) {
        active.previewLayerAppearance(0, opacity, LayerBlendMode.normal);
        page.setState(() {});
        expect(await red(), closeTo(255 * (1 - opacity), 1));
        firstPreviewRevision ??= active.revisions[0];
        expect(active.revisions[0], firstPreviewRevision);
        expect(view.paper.images[0], same(initialImage));
        expect(active.layerOpacity(0), 1);
      }
      active.clearLayerAppearancePreview();
      page.setState(() {});
      expect(await red(), 0);
      expect(view.paper.images[0], same(initialImage));
      active.setLayerOpacity(0, .3);
      page.setState(() {});
      expect(await red(), closeTo(178.5, 1));
      expect(view.paper.images[0], same(initialImage));
      active.undo();
      page.setState(() {});
      expect(await red(), 0);
      expect(view.paper.images[0], same(initialImage));
      active.addLayer();
      active.setBackground(0xff00ff00, 1);
      page.setState(() {});
      expect(active.isolatedPaint, isNull);
      expect(await red(), 0);
    },
  );

  testWidgets('ColorDrop reveal keeps committed layer opacity on both sides', (
    t,
  ) async {
    final doc = Sketch(width: 512, height: 128);
    doc.addImportedTiles(0, {
      for (var i = 0; i < doc.tileCount; i++)
        i: Uint32List(Sketch.tilePixels)
          ..fillRange(0, Sketch.tilePixels, 0xff000000),
    });
    doc.setLayerOpacity(0, .5);
    final view = CanvasSnapshot(t);
    await view.open(doc);
    final dynamic page = t.state(find.byType(DrawingPage));
    final Sketch active = page.doc;
    final paper = view.paper;
    final near = view.screen(64, 64), far = view.screen(352, 64);
    final before = await view.pixels();
    final grey = before(far.dx.floor(), far.dy.floor());
    expect(grey >>> 24, closeTo(128, 1));
    active.color = 0xffff0000;
    paper.fillFeedback.begin(
      active,
      const Offset(64, 64),
      active.color,
      paper.images,
      paper.versions,
      tileOpacity: paper.displayedTileOpacity,
    );
    final changed = await t.runAsync(() => active.fillAt(64, 64));
    expect(changed, true);
    paper.fillFeedback.finish(active, true, 1000);
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    final during = await view.pixels();
    expect(during(far.dx.floor(), far.dy.floor()), grey);
    final red = during(near.dx.floor(), near.dy.floor());
    // At 25% the reveal crosses the second tile. Check both sides of that
    // boundary as well as the fully covered and untouched tiles above.
    final inside = view.screen(160, 64), outside = view.screen(190, 64);
    expect(during(inside.dx.floor(), inside.dy.floor()), red);
    expect(during(outside.dx.floor(), outside.dy.floor()), grey);
    expect(red >>> 24, 255);
    expect((red >>> 16) & 255, closeTo(128, 1));
    await t.pump(const Duration(milliseconds: 800));
    final after = await view.pixels();
    expect(after(far.dx.floor(), far.dy.floor()), red);
  });

  testWidgets(
    'adjacent opaque tiles cover their shared edge on fractional canvas coordinates',
    (t) async {
      final doc = Sketch(width: 384, height: 512);
      for (var i = 0; i < doc.tileCount; i++) {
        doc.addImportedTiles(0, {
          i: Uint32List(Sketch.tilePixels)
            ..fillRange(0, Sketch.tilePixels, dark),
        });
      }
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final image = await view.pixels(), edge = view.screen(128, 128);
      // Sampling both rows around the edge catches pixel coverage at any subpixel phase.
      for (var y = edge.dy.floor() - 2; y <= edge.dy.ceil() + 2; y++) {
        for (var x = edge.dx.floor() - 2; x <= edge.dx.ceil() + 2; x++) {
          expect(
            image(x, y),
            0x242328ff,
            reason: 'pixel ($x,$y) deviated from flat paint',
          );
        }
      }
    },
  );

  testWidgets(
    'switching a distant layer to a blend mode preserves dark paper in cached tiles',
    (t) async {
      final doc = Sketch(width: 384, height: 512)
        ..setBackground(dark, 1)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 6
        ..color = 0xffdddddd
        ..start(const Offset(143, 140), 1, 0, 0)
        ..finish()
        ..addLayer()
        ..start(const Offset(25, 20), 1, 0, 0)
        ..finish();
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final p = view.screen(184, 155);
      expect((await view.pixels())(p.dx.floor(), p.dy.floor()), 0x242328ff);
      final dynamic page = t.state(find.byType(DrawingPage));
      final Sketch active = page.doc;
      active.setLayerBlendMode(1, LayerBlendMode.multiply);
      page.setState(() {});
      expect(active.compositePixel(184, 155), dark);
      expect((await view.pixels())(p.dx.floor(), p.dy.floor()), 0x242328ff);
    },
  );

  testWidgets('1× commits without a preparation bloom or reveal', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128));
    final dynamic page = t.state(find.byType(DrawingPage));
    final Sketch doc = page.doc;
    final GestureOptions options =
        page.brushPrefs?.gestures ?? page.initialGestures;
    options.fillSpeed = 1;
    page.colorAction = 'fill';
    doc.color = 0xff552277;
    final Future<void> pending = page.applyColorAction(const Offset(15, 15));
    expect(view.paper.fillFeedback.preparing, isFalse);
    await pending;
    await t.pump();
    expect(doc.read(80, 80), 0xff552277);
    expect(view.paper.fillFeedback.animation.isAnimating, isFalse);
    expect(view.paper.fillFeedback.revealedCircle, isNull);
    await view.close();
  });
}
