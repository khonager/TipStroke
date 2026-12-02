import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/layer_filters.dart';
import 'package:ink_lab/sketch.dart';

void main() {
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
      expect(await doc.generateColors(0, 1, gap: 0), true);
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
      final newSeeds = Uint32List(Sketch.tilePixels)..[128 + 5] = 0xff0022aa;
      restored.addImportedTiles(hint, {0: newSeeds});
      expect(
        await restored.generateColors(line, hint, updateOutput: 0, gap: 0),
        true,
      );
      restored.selectLayer(0);
      expect(restored.read(5, 2), 0xff0022aa);
      expect(restored.read(2, 2), 0);
      restored.undo();
      expect(restored.read(2, 2), 0xffee2424);
    },
  );
}
