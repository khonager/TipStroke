import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';

const ink = 0xff24417a;
void main() {
  test('a manual mask keeps margins and ignores paint inside holes', () {
    final doc = Sketch(width: 512, height: 512);
    doc.addImportedTiles(0, {0: Uint32List(Sketch.tilePixels)..[10] = ink});
    doc.selectAllPixels();
    doc.applySelection(
      PixelSelection.rectangle(const Rect.fromLTWH(8, 0, 4, 4)),
      SelectionOperation.subtract,
    );
    expect(doc.beginFloatingMove(), false);
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)
        ..[10] = ink
        ..[20] = ink,
    });
    final mask = doc.region;
    expect(doc.beginFloatingMove(), true);
    expect(doc.transformRegion(), same(mask));
    doc.previewFloatingMove(const Offset(0, 10));
    expect(doc.commitFloatingMove(), true);
    expect(doc.read(10, 0), ink);
    expect(doc.read(20, 10), ink);
    expect(doc.selectionContains(10, 10), false);
  });

  test('Select all ignores transparent RGB and unused edge tile padding', () {
    final doc = Sketch(width: 8065, height: 8065);
    doc.selectAllPixels();
    final all = doc.region;
    expect(doc.beginFloatingMove(), false);
    final tile = Uint32List(Sketch.tilePixels)
      ..[0] = 0x00abcdef
      ..[1] = ink;
    doc.addImportedTiles(0, {doc.tileCount - 1: tile});
    expect(doc.beginFloatingMove(), false);
    expect(doc.region, same(all));
    tile[0] = 0x01223344;
    doc.addImportedTiles(0, {doc.tileCount - 1: tile});
    expect(doc.beginFloatingMove(), true);
    expect(doc.floatingPose!.center, const Offset(8064.5, 8064.5));
    doc.previewFloatingMove(const Offset(-130.1, -130.1));
    expect(doc.commitFloatingMove(), true);
    expect(doc.selection, const Rect.fromLTWH(7934, 7934, 1, 1));
    expect(doc.read(7934, 7934), 0x01223344);
    doc.undo();
    expect(doc.region, same(all));
    expect(doc.read(8064, 8064), 0x01223344);
    expect(doc.moveSelection(-1, -1), true);
    expect(doc.read(8063, 8063), 0x01223344);
  });
  test(
    'Select all uses only selected paint, rotates and scales as a group',
    () {
      final doc = Sketch(width: 1024, height: 1024);
      void put(int layer, int x, int color) => doc.addImportedTiles(layer, {
        0: Uint32List(Sketch.tilePixels)..[20 * 128 + x] = color,
      });
      put(0, 100, ink);
      doc.addLayer();
      put(1, 10, ink);
      doc.addLayer();
      put(2, 12, 0xff556677);
      doc.toggleLayerSelection(1);
      doc.selectAllPixels();
      final all = doc.region;
      expect(doc.beginFloatingMove(), true);
      const center = Offset(11.5, 20.5);
      expect(doc.floatingPose!.center, center);
      doc.cancelFloatingMove();
      expect(doc.region, same(all));
      final steps = doc.undoCount;
      doc.previewSelection(
        PixelTransform(center: center, scale: 3, degrees: 90, bilinear: false),
      );
      expect(doc.commitSelectionPreview(), true);
      expect(doc.undoCount, steps + 1);
      for (var y = 15; y <= 25; y++) {
        for (var x = 9; x <= 13; x++) {
          final inside = x >= 10 && x <= 12;
          expect(
            doc.layerPixel(1, x, y),
            inside && y >= 16 && y <= 18 ? ink : 0,
          );
          expect(
            doc.layerPixel(2, x, y),
            inside && y >= 22 && y <= 24 ? 0xff556677 : 0,
          );
        }
      }
      expect(doc.layerPixel(0, 100, 20), ink);
      doc.undo();
      expect(doc.region, same(all));
      expect(doc.layerPixel(1, 10, 20), ink);
      doc.redo();
      final disk = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(disk.layerPixel(1, 11, 17), ink);
      expect(disk.layerPixel(2, 11, 23), 0xff556677);
    },
  );
}
