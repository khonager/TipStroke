import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void paintPixel(Sketch doc, int index, int pixel, {int offset = 0}) {
  final tile = Uint32List(Sketch.tilePixels)..[offset] = pixel;
  doc.addImportedTiles(index, {0: tile});
}

void main() {
  test('opening the timeline retains the opacity fast path until a neighbor can contribute', () {
    final doc = Sketch(width: 128, height: 128);
    paintPixel(doc, 0, 0xffc04020);
    doc.setOnionSettings(1, 0, .5);
    doc.setOnionPreview(true);
    doc.previewLayerAppearance(0, .5, LayerBlendMode.normal);
    expect(doc.isolatedPaint, (index: 0, opacity: .5));
    doc.clearLayerAppearancePreview();
    doc.addFrame();
    expect(doc.isolatedPaint, isNull);
    expect(doc.compositeTile(0, showOnions: true)!.first >>> 24, greaterThan(0));
    doc.setOnionSettings(1, 0, 0);
    expect(doc.isolatedPaint, isNotNull);
    doc.selectFrame(0);
    doc.setOnionSettings(1, 0, .5);
    expect(doc.isolatedPaint, isNotNull);
  });
  test('equal overlapping fill tiles share one exact result per opacity value', () async {
    final doc = Sketch(width: 384, height: 128)..color = 0xff123456;
    await doc.fillAt(1, 1);
    doc.addLayer();
    doc.color = 0xffabcd78;
    await doc.fillAt(1, 1);
    for (final opacity in [.3, .7, 1.0]) {
      doc.previewLayerAppearance(1, opacity, LayerBlendMode.normal);
      final blend = doc.compositeTile(0, showAppearancePreview: true)!;
      expect(doc.compositeTile(1, showAppearancePreview: true), same(blend));
      expect(blend.first, Sketch.blend(0xff123456, 0xffabcd78, opacity));
    }
    doc.clearLayerAppearancePreview();
    doc.tool = DrawingTool.pen;
    doc.color = 0xff3344ee;
    doc.start(const ui.Offset(192, 64), 1, 0, 0);
    doc.finish();
    doc.previewLayerAppearance(1, .7, LayerBlendMode.normal);
    final left = doc.compositeTile(0, showAppearancePreview: true)!;
    final center = doc.compositeTile(1, showAppearancePreview: true)!;
    expect(left, isNot(same(center)));
    expect(center[64 * Sketch.tileSize + 64], isNot(left.first));
    expect(doc.compositeTile(2, showAppearancePreview: true)!.first, left.first);
  });
  test(
    'duplicated timeline frames retain undo without charging shared paint twice',
    () {
      final doc = Sketch(width: 2048, height: 2048)
        ..layerMemoryAllowance = 16 * 1024 * 1024;
      doc.addImportedTiles(0, {
        for (int i = 0; i < 32; i++)
          i: Uint32List(Sketch.tilePixels)..[0] = 0xff202020,
      });
      final originalBudget = doc.undoBudgetTiles;
      for (int i = 0; i < 64; i++) {
        expect(doc.addFrame(duplicate: true), isTrue);
      }
      expect(doc.undoBudgetTiles, originalBudget - 1);
      expect(doc.undoCount, 64);
      expect(doc.undoTileWeight, 64);
      for (int i = 0; i < 64; i++) {
        doc.undo();
      }
      expect(doc.frameCount, 1);
      expect(doc.read(0, 0), 0xff202020);
      for (int i = 0; i < 64; i++) {
        doc.redo();
      }
      expect(doc.frameCount, 65);
      expect(doc.read(0, 0), 0xff202020);
    },
  );

  test(
    'undo uses the host allowance and preserves available undo on a memory warning',
    () {
      const mib = 1024 * 1024;
      final doc = Sketch(width: 2048, height: 2048)
        ..layerMemoryAllowance = 32 * mib;
      expect(doc.undoBudgetTiles * Sketch.tilePixels * 4, 96 * mib);
      final tile = Uint32List(Sketch.tilePixels)..[0] = 0xff2288aa;
      final ink = {for (var i = 0; i < 16; i++) i: tile};
      for (var i = 0; i < 32; i++) {
        doc.addImportedTiles(0, ink);
        expect(doc.clear(), true);
      }
      expect(doc.undoTileWeight, greaterThan(Sketch.historyTileBudget));
      final prior = doc.undoCount;
      doc.reportMemoryPressure();
      expect(doc.undoCount, prior);
      doc.undo();
      expect(doc.read(0, 0), 0xff2288aa);
      doc.redo();
      expect(doc.read(0, 0), 0);
      doc.addImportedTiles(0, ink);
      doc.clear();
      expect(doc.undoTileWeight, lessThanOrEqualTo(Sketch.historyTileBudget));
      final large = Sketch(width: 8192, height: 8192)
        ..layerMemoryAllowance = 16 * mib;
      expect(large.undoBudgetTiles * Sketch.tilePixels * 4, 48 * mib);
      large.addImportedTiles(0, {
        for (var i = 0; i < 640; i++) i: Uint32List.fromList(tile),
      });
      expect(large.undoBudgetTiles * Sketch.tilePixels * 4, 8 * mib);
    },
  );

  test(
    'single-layer opacity preserves source-over rounding for every alpha',
    () {
      final doc = Sketch(width: 128, height: 128);
      final tile = Uint32List(Sketch.tilePixels);
      for (var i = 0; i < 256; i++) {
        tile[i] = i << 24 | 0x24cd87;
      }
      doc.addImportedTiles(0, {0: tile});
      for (final opacity in [.005, .125, .5, .99, .125]) {
        doc.previewLayerAppearance(0, opacity, LayerBlendMode.normal);
        final output = doc.compositeTile(0, showAppearancePreview: true)!;
        for (var i = 0; i < 256; i++) {
          expect(output[i], Sketch.blend(0, tile[i], opacity));
        }
      }
    },
  );

  test('normal layers match source-over at each alpha on mixed backdrops', () {
    final doc = Sketch(width: 128, height: 128);
    final lower = Uint32List(Sketch.tilePixels);
    final upper = Uint32List(Sketch.tilePixels);
    for (var i = 0; i < upper.length; i++) {
      // Vary each input separately as well as repeating complete pixel pairs.
      final lowerSample = i ~/ 3, upperSample = i ~/ 2;
      lower[i] =
          ((lowerSample.isEven ? 255 : (i ~/ 256) * 4) << 24) |
          ((lowerSample * 0x7f4a7c15) & 0xffffff);
      upper[i] = ((upperSample & 255) << 24) |
          ((upperSample * 0x342ab29f) & 0xffffff);
    }
    // Start and end with a flat span so the last tile boundary is exercised.
    for (final i in [0, 1, upper.length - 2, upper.length - 1]) {
      lower[i] = 0x91234567;
      upper[i] = 0x80432109;
    }
    doc.addImportedTiles(0, {0: lower});
    doc.addLayer();
    doc.addImportedTiles(1, {0: upper});
    for (final opacity in [.01, .2, .5, .8, 1.0]) {
      doc.previewLayerAppearance(1, opacity, LayerBlendMode.normal);
      final composited = doc.compositeTile(0, showAppearancePreview: true)!;
      final expected = Uint32List.fromList([
        for (var i = 0; i < lower.length; i++)
          Sketch.blend(lower[i], upper[i], opacity),
      ]);
      expect(composited, orderedEquals(expected));
    }
  });

  test(
    'opacity warmup reserves its budget for visible overlaps on dense drawings',
    () {
      final doc = Sketch(width: 2048, height: 2048);
      final ink = Uint32List(Sketch.tilePixels)..[0] = 0xff123456;
      doc.addImportedTiles(0, {210: ink});
      doc.addLayer();
      doc.addImportedTiles(1, {for (int i = 0; i < 256; i++) i: ink});
      const visible = ui.Rect.fromLTWH(0, 0, 2048, 2048);
      expect(doc.opacityWarmTiles(1, visible), [210]);
      expect(
        doc.opacityWarmTiles(1, const ui.Rect.fromLTWH(0, 0, 128, 128)),
        isEmpty,
      );
      expect(doc.warmOpacityTile(1, 210), isTrue);
      expect(doc.opacityWarmTiles(1, visible), isEmpty);
      doc.releaseOpacityPreviewCache();
      doc.setLayerOpacity(0, 0);
      expect(doc.opacityWarmTiles(1, visible), isEmpty);
    },
  );
  test('zoomed opacity warmup clips the viewport and skips empty layers', () {
    final doc = Sketch(width: 512, height: 512);
    final ink = Uint32List(Sketch.tilePixels)..[0] = 0xff123456;
    doc.addImportedTiles(0, {for (var i = 0; i < 16; i++) if (i != 12) i: ink});
    doc.addLayer();
    doc.addImportedTiles(1, {for (var i = 0; i < 16; i++) if (i != 13) i: ink});
    const corner = ui.Rect.fromLTRB(-100, 390, 270, 900);
    expect(doc.opacityWarmTiles(1, corner), [14]);
    expect(doc.warmOpacityTile(1, 14), isTrue);
    expect(doc.opacityWarmTiles(1, corner), isEmpty);
    expect(doc.opacityWarmTiles(1, const ui.Rect.fromLTRB(-100, -100, -1, -1)), isEmpty);
  });

  test(
    'live opacity reuses lower layers and tracks edits to underneath ink',
    () {
      final doc = Sketch(width: 128, height: 128);
      for (final (index, color) in [
        (0, 0xff28639c),
        (1, 0x7fbb9988),
        (2, 0xeecf2345),
        (3, 0x9733dd11),
      ]) {
        if (index > 0) doc.addLayer();
        final tile = Uint32List(Sketch.tilePixels);
        for (var i = 0; i < 256; i++) {
          tile[i] = (color & 0x00ffffff) | ((i ^ (color >>> 24)) << 24);
        }
        doc.addImportedTiles(index, {0: tile});
      }
      doc.setLayerClip(3, 0);
      final original = doc.encode();
      const visible = ui.Rect.fromLTWH(0, 0, 128, 128);
      expect(doc.opacityWarmTiles(2, visible), [0]);
      expect(doc.warmOpacityTile(2, 0), isTrue);
      expect(doc.opacityWarmTiles(2, visible), isEmpty);
      expect(doc.encode(), original);

      void compare(int layer, double opacity) {
        final before = doc.encode();
        final reference = Sketch()..load(before);
        reference.setLayerOpacity(layer, opacity);
        doc.previewLayerAppearance(layer, opacity, LayerBlendMode.normal);
        expect(
          doc.compositeTile(0, showAppearancePreview: true),
          reference.compositeTile(0),
        );
        expect(doc.encode(), before);
      }

      compare(2, .07);
      expect(doc.warmOpacityTile(2, 0), isFalse);
      compare(2, .55);
      expect(doc.clearLayerAppearancePreview(), isTrue);
      expect(doc.setLayerOpacity(2, .55), isTrue);
      compare(2, .32);
      paintPixel(doc, 0, 0x80338145, offset: 7);
      compare(2, .88);
      compare(2, 0);
      doc.moveLayer(0, 2);
      compare(1, .61);
      compare(2, .27);
      compare(0, .74);
      doc.releaseOpacityPreviewCache();
      compare(0, .28);
      expect(doc.clearLayerAppearancePreview(), isTrue);
      expect(
        doc.compositeTile(0, showAppearancePreview: true),
        doc.compositeTile(0),
      );
    },
  );

  test(
    'merge down flattens visible pixels and restores the original on undo',
    () {
      final doc = Sketch(width: 128, height: 128)
        ..renameLayer(0, 'Paint below');
      final lowerId = doc.layerId(0);
      paintPixel(doc, 0, 0xff224466);
      doc
        ..addLayer()
        ..renameLayer(1, 'Glaze')
        ..setLayerOpacity(1, .5);
      paintPixel(doc, 1, 0xffcc4400);
      doc.addLayer();
      doc.setLayerClip(2, 1);
      final before = doc.encode();
      final pixel = doc.compositeTile(0)![0], history = doc.undoCount;
      expect(doc.mergeLayerDown(1), isTrue);
      expect(doc.layerCount, 2);
      expect(doc.layerId(0), lowerId);
      expect(doc.layerName(0), 'Paint below');
      expect(doc.layerClip(1), 0);
      expect(doc.compositeTile(0)![0], pixel);
      expect(doc.activeLayer, 0);
      expect(doc.undoCount, history + 1);
      final merged = doc.encode();
      doc.undo();
      expect(doc.encode(), before);
      doc.redo();
      expect(doc.encode(), merged);
      final restored = Sketch()..load(merged);
      expect(restored.compositeTile(0)![0], pixel);
    },
  );

  test(
    'merge down respects the lower lock and keeps a visible upper layer',
    () {
      final doc = Sketch(width: 128, height: 128)..addLayer();
      paintPixel(doc, 0, 0xffaa4400);
      paintPixel(doc, 1, 0xff337744);
      doc.setLayerLocked(0, true);
      expect(doc.mergeLayerDown(1), isFalse);
      doc
        ..setLayerLocked(0, false)
        ..setLayerVisible(0, false);
      expect(doc.mergeLayerDown(1), isTrue);
      expect(doc.isLayerVisible(0), isTrue);
      expect(doc.compositeTile(0)![0], 0xff337744);
    },
  );

  test(
    'reorder, duplicate, delete and metadata undo/redo address persistent layers',
    () {
      final doc = Sketch(width: 128, height: 128);
      doc.renameLayer(0, 'Sky');
      paintPixel(doc, 0, 0xff112233);
      doc.addLayer();
      doc.renameLayer(1, 'Shadow');
      paintPixel(doc, 1, 0xff558877);
      doc.setLayerOpacity(1, .5);
      doc.setLayerBlendMode(1, LayerBlendMode.multiply);
      doc.setAlphaLocked(1, true);
      final start = doc.encode();
      expect(doc.duplicateLayer(1), true);
      expect(doc.layerName(2), 'Shadow copy');
      expect(doc.layerOpacity(2), .5);
      final duplicated = doc.encode();
      doc.moveLayer(2, 0);
      expect(doc.layerName(0), 'Shadow copy');
      expect(doc.activeLayer, 0);
      doc.deleteLayer(0);
      doc.undo();
      doc.undo();
      expect(doc.encode(), duplicated);
      doc.undo();
      expect(doc.encode(), start);
      doc.redo();
      expect(doc.encode(), duplicated);
      final reopened = Sketch()..load(doc.encode());
      expect(reopened.encode(), doc.encode());
      expect(reopened.isAlphaLocked(2), true);
    },
  );

  test(
    'producer blends all 17 layer modes against Flutter native compositor',
    () async {
      final modes = <ui.BlendMode>[
        ui.BlendMode.srcOver,
        ui.BlendMode.multiply,
        ui.BlendMode.darken,
        ui.BlendMode.colorBurn,
        ui.BlendMode.lighten,
        ui.BlendMode.screen,
        ui.BlendMode.colorDodge,
        ui.BlendMode.plus,
        ui.BlendMode.overlay,
        ui.BlendMode.softLight,
        ui.BlendMode.hardLight,
        ui.BlendMode.difference,
        ui.BlendMode.exclusion,
        ui.BlendMode.hue,
        ui.BlendMode.saturation,
        ui.BlendMode.color,
        ui.BlendMode.luminosity,
      ];
      const src = 0xffde7326, dst = 0xff436998;
      final r = ui.PictureRecorder(), canvas = ui.Canvas(r);
      canvas.drawColor(const ui.Color(dst), ui.BlendMode.src);
      final doc = Sketch(width: 32, height: 1)..setBackground(dst, 1);
      for (var i = 0; i < modes.length; i++) {
        canvas.drawRect(
          ui.Rect.fromLTWH(i.toDouble(), 0, 1, 1),
          ui.Paint()
            ..color = const ui.Color(src)
            ..blendMode = modes[i],
        );
      }
      final picture = r.endRecording();
      final image = await picture.toImage(modes.length, 1);
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
      for (var i = 0; i < modes.length; i++) {
        doc.setLayerBlendMode(0, LayerBlendMode.values[i]);
        paintPixel(doc, 0, src, offset: i);
        final sample = doc.compositePixel(i, 0);
        expect(doc.compositeTile(0, includeBackground: true)![i], sample);
        for (var channel = 0; channel < 3; channel++) {
          final expected = data.getUint8(i * 4 + channel);
          expect(
            (sample >> (16 - 8 * channel)) & 255,
            closeTo(expected, 2),
            reason: '${modes[i]} channel $channel',
          );
        }
      }
      image.dispose();
      picture.dispose();
    },
  );

  test(
    'hidden clip source, nested clip, background, group and restore keep their semantics',
    () {
      final doc = Sketch(width: 64, height: 64)..setBackground(0xff355544, .45);
      paintPixel(doc, 0, 0x80202020);
      doc.setLayerVisible(0, false);
      doc.addLayer();
      paintPixel(doc, 1, 0x80ffffff);
      doc.setLayerClip(1, 0);
      doc.setLayerVisible(1, false);
      doc.setLayerOpacity(1, .3);
      doc.addLayer();
      paintPixel(doc, 2, 0xffab1911);
      doc.setLayerClip(2, 1);
      expect(doc.compositePixel(0, 0, includeBackground: false) >>> 24, 64);
      expect(doc.setLayerClip(0, 2), false);
      expect(doc.groupWithBelow(2), true);
      expect(doc.layerGroup(2), doc.layerGroup(1));
      final before = doc.encode();
      doc.moveGroup(2, -1);
      expect(doc.layerName(0), 'Layer 2');
      doc.undo();
      expect(doc.encode(), before);
      doc.deleteLayer(1);
      expect(doc.layerClip(1), null);
      doc.undo();
      expect(doc.encode(), before);
      final reopened = Sketch()..load(doc.encode());
      expect(reopened.layerClip(2), 1);
      expect(reopened.layerClip(1), 0);
      expect(
        reopened.compositePixel(0, 0),
        doc.compositeTile(0, includeBackground: true)![0],
      );
      expect(reopened.backgroundOpacity, .45);
      expect(reopened.compositePixel(10, 10), reopened.effectiveBackground);
      reopened.setBackground(0xff000000, .25);
      reopened.undo();
      expect(reopened.encode(), before);
    },
  );

  test(
    'alpha lock preserves partial coverage, including eraser, undo and empty space',
    () {
      final doc = Sketch(width: 64, height: 64)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct;
      paintPixel(doc, 0, 0x60060606, offset: 5 * 128 + 5);
      doc.setAlphaLocked(0, true);
      doc.start(const ui.Offset(5.5, 5.5), 1, 0, 0);
      doc.finish();
      expect(doc.read(5, 5) >>> 24, 0x60);
      expect(doc.read(5, 6), 0);
      doc.tool = DrawingTool.eraser;
      doc.start(const ui.Offset(5.5, 5.5), 1, 0, 0);
      expect(doc.finish(), false);
      expect(doc.clear(), false);
      expect(doc.read(5, 5) >>> 24, 0x60);
    },
  );
}
