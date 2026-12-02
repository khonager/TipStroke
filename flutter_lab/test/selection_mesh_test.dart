import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'native lattice, perspective and local deformation remain invertible and reject foldovers',
    () {
      final mesh = WarpMesh.identity();
      expect(WarpMesh.indices.take(6), [0, 1, 17, 18, 17, 1]);
      for (final divisions in [2, 4, 8]) {
        final warped = mesh.moveControl(
          divisions ~/ 2,
          divisions ~/ 2,
          divisions,
          const Offset(.02, .01),
        );
        expect(
          (warped.map(const Offset(.5, .5)) - const Offset(.52, .51)).distance,
          lessThan(1e-10),
        );
        expect(
          (warped.inverse(const Offset(.52, .51))! - const Offset(.5, .5))
              .distance,
          lessThan(1e-10),
        );
        expect(warped.map(Offset.zero), Offset.zero);
        expect(
          mesh.moveControl(
            divisions ~/ 2,
            divisions ~/ 2,
            divisions,
            const Offset(10, 0),
          ),
          same(mesh),
        );
      }
      const center = Offset(.5, .5),
          delta = Offset(.02, 0),
          point = Offset(.625, .5);
      expect(
        mesh
            .deform(SelectionTransformMode.push, center, delta, .25, 1)
            .map(center)
            .dx,
        greaterThan(.5),
      );
      expect(
        mesh
            .deform(SelectionTransformMode.bulge, center, delta, .25, 1)
            .map(point)
            .dx,
        greaterThan(point.dx),
      );
      expect(
        mesh
            .deform(SelectionTransformMode.pinch, center, delta, .25, 1)
            .map(point)
            .dx,
        lessThan(point.dx),
      );
      expect(
        mesh.deform(
          SelectionTransformMode.push,
          center,
          const Offset(4, 0),
          .25,
          1,
        ),
        same(mesh),
      );
      final perspective = mesh.distortCorner(0, 0, const Offset(.15, .1));
      expect(
        (perspective.map(Offset.zero) - const Offset(.15, .1)).distance,
        lessThan(1e-12),
      );
      expect(perspective.map(const Offset(1, 1)), const Offset(1, 1));
      final a = perspective.map(const Offset(.25, 0)),
          b = perspective.map(const Offset(.25, 1));
      final middle = perspective.map(const Offset(.25, .5));
      expect(
        ((middle.dx - a.dx) * (b.dy - a.dy) -
                (middle.dy - a.dy) * (b.dx - a.dx))
            .abs(),
        lessThan(1e-7),
      );
      expect(mesh.distortCorner(0, 0, const Offset(2, 2)), same(mesh));
      final transform = PixelTransform(
        center: const Offset(80, 40),
        scaleX: 1.75,
        scaleY: .8,
        degrees: 28,
        flipX: true,
        mesh: perspective,
        sourceBounds: const Rect.fromLTWH(20, 20, 120, 40),
      );
      final dest = transform.forward(const Offset(50, 41));
      expect(
        (transform.sourceAt(dest)! - const Offset(50, 41)).distance,
        lessThan(1e-7),
      );
    },
  );

  test(
    'warp moves ink and the selection edge from the original capture on every preview',
    () {
      final doc = Sketch(width: 160, height: 160);
      final tile = Uint32List(Sketch.tilePixels);
      for (var y = 20; y < 24; y++) {
        for (var x = 79; x < 83; x++) {
          tile[y * 128 + x] = 0xffcc3377;
        }
      }
      tile[1 * 128 + 1] = 0xff112233;
      doc.addImportedTiles(0, {0: tile});
      doc.selection = const Rect.fromLTWH(16, 16, 128, 128);
      final initial = doc.encode(), originalArea = doc.region!;
      final warp = WarpMesh.identity().moveControl(
        1,
        0,
        2,
        const Offset(0, .1),
      );
      final transform = PixelTransform(
        center: originalArea.bounds.center,
        mesh: warp,
        sourceBounds: originalArea.bounds,
      );
      doc.previewSelection(transform);
      expect(doc.read(80, 33), 0xffcc3377);
      expect(doc.read(80, 21), 0);
      expect(doc.read(1, 1), 0xff112233);
      expect(doc.selectionContains(80, 20), false);
      expect(doc.selectionContains(80, 34), true);
      expect(doc.region!.path.contains(const Offset(80.5, 20.5)), false);
      final first = doc.encode();
      doc.previewSelection(transform);
      expect(doc.encode(), first);
      final saved = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(saved.read(80, 21), 0xffcc3377);
      expect(saved.read(80, 33), 0);
      doc.cancel();
      expect(doc.encode(), initial);
      expect(doc.region, same(originalArea));
      doc.previewSelection(transform);
      final warpedArea = doc.region;
      expect(doc.commitSelectionPreview(), true);
      expect(doc.undoCount, 1);
      doc.undo();
      expect(doc.region, same(originalArea));
      expect(doc.encode(), initial);
      doc.redo();
      expect(doc.region, same(warpedArea));
      expect(doc.encode(), first);
    },
  );

  test(
    'nearest and bilinear sample the same sparse source with premultiplied edge color',
    () {
      final doc = Sketch(width: 260, height: 40);
      final left = Uint32List(Sketch.tilePixels),
          right = Uint32List(Sketch.tilePixels);
      left[20 * 128 + 127] = 0xffff0000;
      right[20 * 128] = 0x800000ff;
      doc.addImportedTiles(0, {0: left, 1: right});
      doc.selection = const Rect.fromLTWH(126, 19, 5, 4);
      final center = doc.selection!.center;
      doc.previewSelection(
        PixelTransform(center: center, offset: const Offset(.5, 0)),
      );
      expect(doc.read(128, 20), 0x800000ff);
      doc.previewSelection(
        PixelTransform(
          center: center,
          offset: const Offset(.5, 0),
          bilinear: true,
        ),
      );
      expect(doc.read(128, 20), 0xc0aa0055);
      expect(doc.read(129, 20), 0x400000ff);
      doc.previewSelection(PixelTransform(center: center));
      expect(doc.commitSelectionPreview(), false);
      expect(doc.undoCount, 0);
      expect(doc.read(127, 20), 0xffff0000);
    },
  );
}
