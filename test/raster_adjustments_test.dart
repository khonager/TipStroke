import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/editor_document.dart';
import 'support/canvas_snapshot.dart';
import 'package:ink_lab/filter_dialogs.dart';
import 'package:ink_lab/layer_filters.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'bounded preview samples across tile seams and preserves selection over empty paint',
    () async {
      final doc = Sketch(width: 649, height: 271);
      final tile = Uint32List.fromList(
        List.generate(Sketch.tilePixels, (i) => 0xff000000 | i),
      );
      doc.addImportedTiles(0, {0: tile, 1: tile, 8: tile, 17: tile});
      doc.selection = const Rect.fromLTWH(88, 52, 324, 196);
      final (w, h, pixels, mask) = (await doc.effectPreview(
        0,
        130,
        stillNeeded: () => true,
      ))!;
      expect((w, h), (130, 54));
      var selectedEmpty = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final sx = ((x + .5) * doc.width / w).floor();
          final sy = ((y + .5) * doc.height / h).floor();
          final pos = y * w + x;
          expect(pixels[pos], doc.layerPixel(0, sx, sy));
          expect(mask![pos], doc.region!.contains(sx, sy) ? 1 : 0);
          if (mask[pos] == 1 && pixels[pos] == 0) selectedEmpty++;
        }
      }
      expect(selectedEmpty, greaterThan(0));
      expect(await doc.effectPreview(0, 448, stillNeeded: () => false), isNull);
    },
  );
  testWidgets(
    'canvas adjustment controls remain reachable in short landscape with large text',
    (t) async {
      await t.binding.setSurfaceSize(const Size(640, 320));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final doc = Sketch(width: 32, height: 32)
        ..addImportedTiles(0, {
          0: Uint32List(Sketch.tilePixels)..[0] = 0xff225588,
        });
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  editFilter(context, doc, 0, repaintCanvas: () {}),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.byType(Slider).first);
      await t.pumpAndSettle();
      expect(find.byType(Slider).first.hitTestable(), findsOneWidget);
      await t.ensureVisible(find.text('Cancel'));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.text('Blur & bloom'), findsNothing);
    },
  );
  test(
    'adjacent tiles on a lower layer share the preview budget at maximum blur radius',
    () {
      final tile = Uint32List(Sketch.tilePixels)..[0] = 0xff123456;
      final doc = Sketch(width: 2048, height: 2048)
        ..addImportedTiles(0, {85: tile, 86: tile, 101: tile, 102: tile})
        ..addLayer();
      expect(doc.canOverlayFilterPreview(0), false);
      expect(doc.canPreviewFilterOnCanvas(0), true);
      doc.addImportedTiles(0, {170: tile, 171: tile, 186: tile, 187: tile});
      expect(doc.canPreviewFilterOnCanvas(0), false);
    },
  );

  testWidgets(
    'Layers previews a large translucent top layer on the canvas and applies once',
    (t) async {
      final blue = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff0000ff);
      final seed = Sketch(width: 1024, height: 1024)
        ..setBackground(0xffff0000, 1)
        ..addImportedTiles(0, {18: blue, 19: blue})
        ..setLayerOpacity(0, .5);
      expect(seed.canPreviewFilterOnCanvas(0), isFalse);
      expect(seed.canOverlayFilterPreview(0), isTrue);
      final canvas = CanvasSnapshot(t);
      await canvas.open(seed);
      final doc = editorDocument(t);
      final history = doc.undoCount;
      final edge = canvas.screen(252, 320), middle = canvas.screen(320, 320);
      int read(int Function(int, int) pixels, Offset at) =>
          pixels(at.dx.floor(), at.dy.floor());
      final original = await canvas.pixels();
      expect(read(original, edge), 0xff0000ff);
      final purple = read(original, middle);
      await t.tap(find.byTooltip('Layers'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Expand settings for Layer 1'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byTooltip('Options for Layer 1'));
      await t.tap(find.byTooltip('Options for Layer 1'));
      await t.pumpAndSettle();
      await t.tap(find.text('Blur & bloom'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('layers-palette')), findsNothing);
      for (var i = 0; i < 100 && canvas.paper.filterOverlay == null; i++) {
        await canvas.cycle();
      }
      expect(canvas.paper.filterOverlay.image.width, 448);
      final preview = await canvas.pixels();
      expect(read(preview, edge), isNot(0xff0000ff));
      expect(
        (read(preview, middle) >>> 8) & 255,
        closeTo((purple >>> 8) & 255, 1),
      );
      expect(doc.read(252, 320), 0);
      expect(doc.undoCount, history);
      await t.tap(find.text('Apply'));
      for (
        var i = 0;
        i < 200 && find.text('Apply').evaluate().isNotEmpty;
        i++
      ) {
        await canvas.cycle();
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(doc.layerCount, 2);
      expect(doc.undoCount, history + 1);
      expect(canvas.paper.filterOverlay, isNull);
      expect(doc.read(252, 320) >>> 24, greaterThan(0));
      doc.undo();
      expect(doc.layerCount, 1);
      expect(doc.read(252, 320), 0);
      await t.pumpWidget(const SizedBox());
      await canvas.cycle();
    },
  );

  testWidgets(
    'canvas adjustment previews between real layers and Cancel restores the drawing',
    (t) async {
      Uint32List stripe(int from, int to, int color) {
        final tile = Uint32List(Sketch.tilePixels);
        for (var y = 0; y < 64; y++) {
          tile.fillRange(
            y * Sketch.tileSize + from,
            y * Sketch.tileSize + to,
            color,
          );
        }
        return tile;
      }

      final seed = Sketch(width: 64, height: 64)
        ..addImportedTiles(0, {0: stripe(0, 64, 0xffff0000)})
        ..addLayer()
        ..addImportedTiles(1, {0: stripe(30, 34, 0xff0000ff)})
        ..addLayer()
        ..addImportedTiles(2, {0: stripe(33, 38, 0xff00ff00)})
        ..selectLayer(1);
      final canvas = CanvasSnapshot(t);
      await canvas.open(seed);
      final doc = editorDocument(t);
      final left = canvas.screen(29.5, 15.5), cover = canvas.screen(34.5, 15.5);
      int read(int Function(int, int) pixels, Offset at) =>
          pixels(at.dx.floor(), at.dy.floor());
      final original = await canvas.pixels();
      expect(read(original, left), 0xff0000ff);
      expect(read(original, cover), 0x00ff00ff);
      final history = doc.undoCount;
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      expect(find.text('Blur & bloom'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Layers'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Expand settings for Layer 2'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byTooltip('Options for Layer 2'));
      await t.tap(find.byTooltip('Options for Layer 2'));
      await t.pumpAndSettle();
      await t.tap(find.text('Blur & bloom'));
      await t.pumpAndSettle();
      expect(find.text('Blur & bloom'), findsOneWidget);
      int mixed = 0xff0000ff;
      for (var tries = 0; tries < 12 && mixed == 0xff0000ff; tries++) {
        final pixels = await canvas.pixels();
        expect(read(pixels, cover), 0x00ff00ff);
        mixed = read(pixels, left);
      }
      expect((mixed >>> 8) & 255, greaterThan(0));
      expect(mixed >>> 24, greaterThan(0));
      expect(doc.read(29, 15), 0);
      expect(doc.undoCount, history);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(read(await canvas.pixels(), left), 0xff0000ff);
      expect(doc.undoCount, history);
      await t.pumpWidget(const SizedBox());
      await canvas.cycle();
    },
  );

  testWidgets('adjustment preview protects pixels outside the selection', (
    t,
  ) async {
    final tile = Uint32List(Sketch.tilePixels);
    for (var y = 0; y < 32; y++) {
      tile[y * Sketch.tileSize + 16] = 0xff225588;
    }
    final doc = Sketch(width: 32, height: 32)
      ..addImportedTiles(0, {0: tile})
      ..selection = const Rect.fromLTWH(0, 0, 16, 32);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => editFilter(context, doc, 0),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    final preview = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(RawImage),
    );
    ui.Image? image;
    for (var i = 0; i < 80 && image == null; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 8)),
      );
      await t.pump();
      image = t.widget<RawImage>(preview).image;
    }
    expect(image, isNotNull);
    final bytes = await t.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
    );
    int pixel(int x) => bytes!.getUint32((16 * 32 + x) * 4);
    expect(pixel(15) & 255, greaterThan(0));
    expect(pixel(16), 0x225588ff);
    expect(pixel(17), 0);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(doc.read(15, 16), 0);
  });

  testWidgets('motion blur shows its axis and refreshes during a slider drag', (
    t,
  ) async {
    final doc = Sketch(width: 32, height: 32)
      ..addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)..[16] = 0xff334466,
      });
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => editFilter(context, doc, 0),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButton<RasterFilter>));
    await t.pumpAndSettle();
    await t.tap(find.text('Motion blur').last);
    await t.pumpAndSettle();
    expect(find.text('Radius  32 px'), findsOneWidget);
    expect(find.byIcon(Icons.horizontal_rule), findsOneWidget);
    final direction = find.byType(Slider).last;
    expect(t.widget<Slider>(direction).min, 0);
    expect(t.widget<Slider>(direction).max, 180);
    final picture = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(RawImage),
    );
    final snapshots = <ui.Image>{};
    for (var i = 0; i < 50; i++) {
      t.widget<Slider>(direction).onChanged!(i.toDouble());
      await t.pump(const Duration(milliseconds: 12));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 8)),
      );
      final image = t.widget<RawImage>(picture).image;
      if (image != null) snapshots.add(image);
      if (snapshots.length >= 3) break;
    }
    expect(snapshots.length, greaterThanOrEqualTo(3));
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(doc.layerFilter(0), isNull);
  });

  testWidgets(
    'Drawing tools creates hints and previews colors without changing the saved layers',
    (t) async {
      final canvas = CanvasSnapshot(t);
      await canvas.open(Sketch(width: 32, height: 32));
      final doc = editorDocument(t);
      Future<void> openMask() async {
        await t.tap(find.byKey(const ValueKey('dock-tools')));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Colorize mask'));
        await t.tap(find.text('Colorize mask'));
        await t.pumpAndSettle();
      }

      await openMask();
      await t.tap(find.text('Create mask'));
      await t.pumpAndSettle();
      expect(doc.activeLayer, 2);
      expect(doc.tool, DrawingTool.pen);
      await t.tapAt(canvas.screen(15, 15));
      await t.pumpAndSettle();
      final count = doc.undoCount;
      await openMask();
      await t.tap(find.text('Preview colors'));
      await t.pumpAndSettle();
      await t.tap(find.text('Preview'));
      for (var i = 0; i < 160 && find.text('Apply').evaluate().isEmpty; i++) {
        await canvas.cycle();
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(
        find.text('Apply'),
        findsOneWidget,
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(' | '),
      );
      expect(doc.undoCount, count);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(doc.undoCount, count);
      expect(doc.isLayerVisible(2), isTrue);
      await t.pumpWidget(const SizedBox());
      await canvas.cycle();
    },
  );

  test(
    'creating a mask preserves the line art and reopens its editable hints',
    () {
      final doc = Sketch(width: 8, height: 8);
      final line = doc.layerId(0);
      expect(doc.createColorizeMask(), true);
      expect(doc.indexOfLayerId(line), 1);
      expect(doc.activeLayer, 2);
      expect(doc.selectedLayerCount, 1);
      expect(doc.activeColorizeOutput, 0);
      expect(doc.createColorizeMask(), false);
      final saved = doc.encode();
      doc.undo();
      expect(doc.layerCount, 1);
      doc.redo();
      expect(doc.encode(), saved);
      final reopened = Sketch()..load(saved);
      reopened.setLayerVisible(2, false);
      reopened.selectLayer(1);
      expect(reopened.activeColorizeOutput, 0);
      expect(reopened.editColorizeHints(0), true);
      expect(reopened.activeLayer, 2);
      expect(reopened.isLayerVisible(2), true);
      final motion = Sketch()..addFrame();
      expect(motion.createColorizeMask(), false);
    },
  );

  test(
    'all four patches match the Kotlin RasterEffects fixture within a channel step',
    () {
      const w = 11, h = 9;
      final input = Uint32List(w * h);
      for (int y = 1; y <= 6; y++)
        for (int x = 2; x < 8; x++)
          input[y * w + x] =
              (86 + x * 5 + y * 8) << 24 | (x * 33) << 16 | (y * 31) << 8 | 250;
      final fixture = ByteData.sublistView(
        File('test/fixtures/native_filter_patch.argb').readAsBytesSync(),
      );
      for (final kind in RasterFilter.values) {
        final rendered = filterPatch(
          input,
          w,
          h,
          FilterSettings(
            kind: kind,
            radius: 3,
            angle: 30,
            centerX: .53,
            centerY: .2,
            threshold: .15,
            intensity: 1.4,
          ),
          originX: 5,
          originY: 8,
          width: 37,
          height: 59,
        );
        for (int i = 0; i < rendered.length; i++) {
          final expected = fixture.getUint32(
            (kind.index * w * h + i) * 4,
            Endian.little,
          );
          for (final shift in [24, 16, 8, 0]) {
            expect(
              (rendered[i] >>> shift) & 255,
              closeTo((expected >>> shift) & 255, 1),
              reason: '${kind.name} pixel $i channel $shift',
            );
          }
        }
      }
    },
  );

  test(
    'filter crosses tile boundary; editable source+settings survive undo and reopening',
    () async {
      final doc = Sketch(width: 256, height: 32);
      final input = Uint32List(Sketch.tilePixels)
        ..[16 * 128 + 127] = 0xffffffff;
      doc.addImportedTiles(0, {0: input});
      final original = doc.encode();
      expect(await doc.applyFilter(0, const FilterSettings(radius: 2)), true);
      expect(doc.layerCount, 2);
      expect(doc.isLayerVisible(0), false);
      expect(doc.read(128, 16) >>> 24, greaterThan(0));
      final filtered = doc.encode();
      doc.undo();
      expect(doc.encode(), original);
      doc.redo();
      expect(doc.encode(), filtered);
      final restored = Sketch()..load(filtered);
      expect(restored.layerFilter(1)?.radius, 2);
      expect(
        await restored.applyFilter(
          1,
          const FilterSettings(kind: RasterFilter.motion, radius: 3),
        ),
        true,
      );
      expect(restored.layerCount, 2);
      expect(restored.read(125, 16) >>> 24, greaterThan(0));
      expect(restored.read(127, 15), 0);
    },
  );

  test(
    'selection leaves pixels beyond the selection unchanged on full resolution filter',
    () async {
      final doc = Sketch(width: 16, height: 16);
      final input = Uint32List(Sketch.tilePixels)..[8 * 128 + 8] = 0xffffffff;
      doc.addImportedTiles(0, {0: input});
      doc.selection = const ui.Rect.fromLTWH(9, 0, 7, 16);
      expect(
        await doc.applyFilter(
          0,
          const FilterSettings(radius: 1),
          preserveSource: false,
        ),
        true,
      );
      expect(doc.read(8, 8), 0xffffffff);
      expect(doc.read(9, 8) >>> 24, greaterThan(0));
      doc.undo();
      expect(doc.read(9, 8), 0);
    },
  );

  test(
    'colorize uses editable line/hint links, transparent seeds and undoable regeneration',
    () async {
      final doc = Sketch(width: 7, height: 7);
      final lines = Uint32List(Sketch.tilePixels);
      for (int y = 0; y < 7; y++) lines[y * 128 + 3] = 0xff000000;
      doc.addImportedTiles(0, {0: lines});
      doc.addLayer();
      final seeds = Uint32List(Sketch.tilePixels)
        ..[128 + 1] = 0xffee2424
        ..[128 + 5] = 0xffff00ff;
      doc.addImportedTiles(1, {0: seeds});
      final original = doc.encode();
      final preview = (await doc.prepareColors(0, 1, gap: 0))!;
      final shown = Sketch()..restoreFromDisk(preview.artwork);
      expect(shown.compositePixel(2, 2), 0xffee2424);
      expect(shown.compositePixel(3, 2), 0xff000000);
      expect(shown.compositePixel(5, 2), 0xffffffff);
      expect(doc.encode(), original);
      expect(preview.apply(), true);
      expect(preview.apply(), false);
      expect(doc.layerCount, 3);
      expect(doc.read(2, 2), 0xffee2424);
      expect(doc.read(3, 2), 0);
      expect(doc.read(5, 2), 0);
      final generated = doc.encode();
      doc.undo();
      expect(doc.encode(), original);
      doc.redo();
      expect(doc.encode(), generated);
      final restored = Sketch()..load(generated);
      final mask = restored.colorizeInputs(0)!;
      final line = restored.indexOfLayerId(mask.lineArtId),
          hint = restored.indexOfLayerId(mask.hintsId);
      expect(restored.isLayerVisible(hint), isFalse);
      restored.setLayerVisible(hint, true);
      final newSeeds = Uint32List(Sketch.tilePixels)..[128 + 5] = 0xff0022aa;
      final stale = (await restored.prepareColors(
        line,
        hint,
        updateOutput: 0,
        gap: 0,
      ))!;
      restored.addImportedTiles(hint, {0: newSeeds});
      final edited = restored.encode();
      expect(stale.apply(), false);
      expect(restored.encode(), edited);
      expect(
        await restored.generateColors(line, hint, updateOutput: 0, gap: 0),
        true,
      );
      expect(restored.isLayerVisible(hint), isFalse);
      restored.selectLayer(0);
      expect(restored.read(5, 2), 0xff0022aa);
      expect(restored.read(2, 2), 0);
      restored.undo();
      expect(restored.isLayerVisible(hint), isTrue);
      expect(restored.read(2, 2), 0xffee2424);
    },
  );
}
