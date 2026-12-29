import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/path_brush.dart';
import 'package:ink_lab/path_input.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/vector_art.dart';
import 'package:ink_lab/vector_objects.dart';

Future<Sketch> _reopen(Sketch doc, Directory dir) async {
  final file = File('${dir.path}/${doc.artworkRevision}-drawing.bin');
  await SketchStore(file).save(doc);
  final opened = Sketch();
  expect(await SketchStore(file).open(opened), isTrue);
  return opened;
}

Future<Sketch> _exchange(Sketch doc, Directory dir) async {
  final file = File('${dir.path}/drawing Ü.tipstroke');
  writeNativePackages(file, [(name: 'Mixed', drawing: doc.snapshotForDisk())]);
  return (await openNativePackage(file)).single.sketch;
}

Future<void> _fullProof(Sketch doc, {int layer = 1}) async {
  final source = doc.vectorSource(layer)!;
  final full = await source.rasterize(maxTiles: doc.tileCount);
  for (var i = 0; i < doc.tileCount; i++) {
    final expected = full[i], actual = doc.rawPaintTile(i, layer);
    if (listEquals(expected, actual)) continue;
    if (expected == null || actual == null) fail('Tile $i occupancy differs');
    var differences = 0, first = -1;
    for (var p = 0; p < actual.length; p++) {
      if (actual[p] == expected[p]) continue;
      if (first == -1) first = p;
      differences++;
    }
    fail(
      'After ${source.length} marks, tile $i differs at $differences pixels. '
      'First $first expected ${expected[first].toRadixString(16)}, got ${actual[first].toRadixString(16)}.',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('blank vector layer, released ink, alpha, undo and erasing the last path survive exchange', () async {
    final dir = await Directory.systemTemp.createTemp('shared-svg-');
    addTearDown(() => dir.delete(recursive: true));
    final seed = Sketch(width: 180, height: 150)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..color = 0xff254fa0
      ..size = 16
      ..start(const Offset(78, 80), 1, 0, 0);
    expect(seed.finish(), isTrue);
    final paint = Uint32List.fromList(seed.rawPaintTile(0, 0)!);
    expect(seed.addPathLayer(), isTrue);
    final id = seed.layerId(1);
    final doc = await _reopen(seed, dir);
    expect(doc.activeLayer, 1);
    expect(doc.vectorSource(1)!.isEmpty, isTrue);
    expect(
      doc.layerCapabilities(1).target(LayerOperation.draw),
      LayerTarget.geometry,
    );
    expect(
      doc.layerCapabilities(1).target(LayerOperation.editPixels),
      LayerTarget.paintCopy,
    );
    expect(doc.hasAnimationTimeline, isFalse);
    final input = PathInput();
    addTearDown(input.dispose);
    doc
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 16
      ..color = 0xffbe397b
      ..tipOpacity = .5;
    input.begin(doc, const Offset(38, 80), 1, PathBrushKind.pen);
    input.update(const Offset(150, 50));
    input.cancel();
    expect(input.release(doc, const Offset(170, 40)), isNull);
    expect(doc.canUndo, isFalse);
    input.begin(doc, const Offset(38, 80), 1, PathBrushKind.pen);
    input.update(const Offset(108, 80));
    final action = input.release(doc, const Offset(164, 119))! as AddPath;
    expect(input.active, isFalse);
    expect(doc.vectorSource(1)!.isEmpty, isTrue);
    expect(await doc.applyPathCommand(1, action), isTrue);
    input.published(action);
    final source = doc.vectorSource(1)!;
    expect(source.mark(0).commands, contains('C'));
    expect(source.mark(0).points.last, const Offset(164, 119));
    expect(source.mark(0).stroke!.toARGB32(), 0x80be397b);
    expect(doc.layerPixel(1, 78, 80) >>> 24, 128);
    expect(doc.undoCount, 1);
    doc.undo();
    expect(doc.vectorSource(1)!.isEmpty, isTrue);
    expect(doc.rawPaintTile(0, 1), isNull);
    doc.redo();
    expect(doc.vectorSource(1)!.metadata, source.metadata);
    expect(doc.rawPaintTile(0, 0), paint);
    final png = img.decodePng(
      await encodeCurrentArtwork(
        doc,
        ArtworkFormat.png,
        divisor: 1,
        includePaper: true,
      ),
    )!;
    for (final px in png) {
      final argb =
          px.a.toInt() << 24 |
          px.r.toInt() << 16 |
          px.g.toInt() << 8 |
          px.b.toInt();
      if (argb != doc.compositePixel(px.x, px.y))
        fail('PNG mismatch at ${px.x},${px.y}');
    }
    final opened = await _exchange(doc, dir);
    expect(opened.vectorSource(1)!.metadata, source.metadata);
    for (var i = 0; i < doc.tileCount; i++) {
      expect(opened.compositeTile(i), doc.compositeTile(i));
    }
    expect(
      await doc.applyPathCommand(
        1,
        ErasePaths(const [Offset(78, 20), Offset(78, 130)], 2, null),
      ),
      isTrue,
    );
    expect(doc.vectorSource(1)!.isEmpty, isTrue);
    doc.undo();
    expect(doc.vectorSource(1)!.metadata, source.metadata);
    doc.redo();
    for (final blank in [await _reopen(doc, dir), await _exchange(doc, dir)]) {
      expect(blank.layerCount, 2);
      expect(blank.layerId(1), id);
      expect(blank.vectorSource(1)!.isEmpty, isTrue);
      expect(blank.rawPaintTile(0, 0), paint);
      expect(blank.rawPaintTile(0, 1), isNull);
    }
  });

  test('shape fill, single-node edit, bounded selection transform, copy and delete share history', () async {
    final doc = Sketch(width: 300, height: 220)..addPathLayer();
    final box = PathBrush(
      kind: PathBrushKind.rectangle,
      color: const Color(0xff483257),
      width: 5,
      start: const Offset(18, 20),
    )..add(const Offset(86, 80));
    expect(await doc.applyPathCommand(1, AddPath(box.finish()!)), isTrue);
    final curve = VectorMark(stroke: const Color(0xff123456), width: 4)
      ..moveTo(138, 32)
      ..cubicTo(144, 128, 200, 120, 236, 90);
    expect(await doc.applyPathCommand(1, AddPath(curve)), isTrue);
    const at = Offset(48, 46);
    expect(doc.layerPixel(1, 48, 46), 0);
    const fill = PaintPath(at, Color(0x9010a34c));
    expect(await doc.applyPathCommand(1, fill), isTrue);
    expect(doc.vectorSource(1)!.mark(0).fill!.toARGB32(), 0x9010a34c);
    final before = doc.vectorSource(1)!;
    final node = MovePathNode(before, 1, 1, const Offset(11, 7));
    expect(await doc.applyPathCommand(1, node), isTrue);
    expect(await doc.applyPathCommand(1, node), isFalse);
    final edited = doc.vectorSource(1)!;
    expect(edited.mark(1).points[1], const Offset(155, 135));
    expect(edited.mark(0).svg(), before.mark(0).svg());
    final selection = PixelSelection.rectangle(
      const Rect.fromLTWH(42, 40, 8, 8),
    );
    doc.region = selection;
    final objects = selectedPaths(edited, selection);
    expect(objects, {0});
    final pose = PixelTransform(
      center: at,
      degrees: 30,
      scale: 1.25,
      offset: const Offset(0, 90),
    );
    expect(await doc.transformVector(1, pose, objects: objects), isTrue);
    final moved = doc.vectorSource(1)!;
    expect(moved.mark(1).svg(), edited.mark(1).svg());
    expect(moved.mark(0).points, edited.mark(0).points.map(pose.forward));
    expect(moved.mark(0).width, 6.25);
    doc.undo();
    expect(doc.vectorSource(1)!.metadata, edited.metadata);
    doc.redo();
    expect(doc.vectorSource(1)!.metadata, moved.metadata);
    final selected = PixelSelection.rectangle(
      const Rect.fromLTWH(42, 130, 8, 8),
    );
    doc.region = selected;
    expect(await doc.editSelectedPaths(copy: true), isTrue);
    expect(doc.layerCount, 3);
    expect(doc.activeLayer, 2);
    expect(doc.vectorSource(2)!.length, 1);
    expect(doc.vectorSource(2)!.mark(0).svg(), moved.mark(0).svg());
    doc.selectLayer(1);
    doc.region = selected;
    expect(await doc.editSelectedPaths(copy: false), isTrue);
    expect(doc.vectorSource(1)!.length, 1);
    expect(doc.vectorSource(1)!.mark(0).svg(), moved.mark(1).svg());
    doc.undo();
    doc.undo();
    expect(doc.layerCount, 2);
    expect(doc.vectorSource(1)!.metadata, moved.metadata);
    doc.redo();
    doc.redo();
    expect(doc.vectorSource(1)!.length, 1);
    expect(doc.vectorSource(2)!.length, 1);
    doc.setLayerLocked(1, true);
    expect(await doc.applyPathCommand(1, AddPath(curve)), isFalse);
    doc.setLayerLocked(1, false);
    expect(
      await doc.applyPathCommand(1, AddPath(curve), stillOpen: () => false),
      isFalse,
    );
    expect(doc.vectorSource(1)!.length, 1);
  });

  test('dirty append agrees with full reprojection across tile and render band boundaries', () async {
    final doc = Sketch(width: 1111, height: 590)..addPathLayer();
    final long = VectorMark(stroke: const Color(0xc96137aa), width: 8.5)
      ..moveTo(7.75, 16.25)
      ..cubicTo(221.7, 533.8, 815.2, 442.7, 1103.25, 544.75);
    expect(await doc.applyPathCommand(1, AddPath(long)), isTrue);
    await _fullProof(doc);
    final first = doc.rawPaintTile(0, 1);
    expect(first, isNotNull);
    for (final point in const [
      Offset(1024, 512),
      Offset(256, 256),
      Offset(388.33, 258.8),
      Offset(1110, 589),
      // Grow the source bounds towards the top and left without touching
      // the original first tile. Its cached ink must remain authoritative.
      Offset(1.1, 200),
      Offset(212, 1.1),
    ]) {
      final dot = PathBrush(
        kind: PathBrushKind.pen,
        color: const Color(0x986925dd),
        width: 16.5,
        start: point,
      ).finish()!;
      expect(await doc.applyPathCommand(1, AddPath(dot)), isTrue);
      expect(doc.rawPaintTile(0, 1), same(first));
      await _fullProof(doc);
    }
    doc.undo();
    await _fullProof(doc);
    doc.redo();
    await _fullProof(doc);
  });
}
