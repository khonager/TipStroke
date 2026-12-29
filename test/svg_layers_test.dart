import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

const _svg =
    '<svg viewBox="0 0 192 144">'
    '<rect x="24" y="24" width="65" height="48" fill="#ee6644"/>'
    '<path d="M76 55 C90 80.125 135 12.5 173 94" '
    'stroke="#028155" stroke-width="3.5" fill="none"/>'
    '</svg>';

void _draw(Sketch doc, Offset at) {
  doc
    ..selectLayer(0)
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 14
    ..color = 0xff5769ac
    ..start(at, 1, 0, 0);
  expect(doc.finish(), isTrue);
}

Future<Sketch> _drawing() async {
  final doc = Sketch(width: 192, height: 144);
  _draw(doc, const Offset(42, 38));
  expect(await doc.importSvg(_svg, name: 'Curve'), isTrue);
  return doc;
}

Uint32List _composite(Sketch doc) => Uint32List.fromList([
  for (var y = 0; y < doc.height; y++)
    for (var x = 0; x < doc.width; x++) doc.compositePixel(x, y),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'SVG obeys picking, visibility, blend, opacity and edit locks',
    () async {
      final doc = await _drawing();
      const point = Offset(42, 38);
      expect(doc.hasAnimationTimeline, isFalse);
      expect(doc.layerCapabilities(0).canPaint, isTrue);
      expect(doc.layerCapabilities(1).canPaint, isFalse);
      expect(doc.canEditPaint(1), isFalse);
      expect(doc.colorDropUnavailableReason, contains('paint layer'));
      doc.selectAllPixels();
      expect(doc.canCopySelection, isFalse);
      expect(doc.copyPaint(1), isFalse);
      expect(doc.copyCelToLayer(), isFalse);
      expect(doc.layerAt(point), 1);
      expect(doc.layerAt(const Offset(92, 135)), isNull);
      expect(doc.compositePixel(42, 38), 0xffee6644);
      doc.setLayerVisible(1, false);
      expect(doc.layerAt(point), 0);
      expect(doc.compositePixel(42, 38), 0xff5769ac);
      doc.undo();
      doc.setLayerOpacity(1, 0);
      expect(doc.layerAt(point), 0);
      doc.setLayerOpacity(1, .65);
      final normal = doc.compositePixel(42, 38);
      expect(normal, isNot(anyOf(0xffee6644, 0xff5769ac)));
      doc.setLayerBlendMode(1, LayerBlendMode.multiply);
      expect(doc.compositePixel(42, 38), isNot(normal));
      doc.undo();
      expect(doc.compositePixel(42, 38), normal);
      doc.setLayerLocked(1, true);
      expect(doc.layerAt(point), 1);
      expect(doc.layerCapabilities(1).canEditPaths, isFalse);
      final steps = doc.undoCount;
      expect(
        await doc.transformVector(1, PixelTransform(center: point, scale: 2)),
        isFalse,
      );
      expect(doc.undoCount, steps);
      expect(doc.layerPixel(0, 42, 38), 0xff5769ac);
    },
  );

  test(
    'clip masks affect picking and a duplicate keeps its own geometry',
    () async {
      final doc = await _drawing();
      const bare = Offset(65, 45), painted = Offset(42, 38);
      final paths = doc.vectorSource(1)!.metadata;
      expect(doc.layerAt(bare), 1);
      expect(doc.setLayerClip(1, 0), isTrue);
      expect(doc.layerAt(bare), isNull);
      expect(doc.layerAt(painted), 1);
      doc.undo();
      expect(doc.duplicateLayer(1), isTrue);
      expect(doc.vectorSource(2)!.metadata, paths);
      expect(doc.layerId(2), isNot(doc.layerId(1)));
      expect(
        await doc.transformVector(
          2,
          PixelTransform(center: painted, offset: const Offset(54, 10)),
        ),
        isTrue,
      );
      expect(doc.vectorSource(1)!.metadata, paths);
      expect(doc.vectorSource(2)!.metadata, isNot(paths));
      expect(doc.layerAt(bare), 1);
      doc.undo();
      expect(doc.layerAt(bare), 2);
      expect(doc.vectorSource(2)!.metadata, paths);
      doc.redo();
      expect(doc.layerAt(bare), 1);
    },
  );

  test('PNG, gallery proof and editable reopen agree at every pixel', () async {
    final dir = await Directory.systemTemp.createTemp('mixed-layers-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/drawing.bin');
    final store = SketchStore(file);
    final doc = await _drawing();
    doc.setLayerOpacity(1, .65);
    doc.setLayerBlendMode(1, LayerBlendMode.multiply);
    final paths = doc.vectorSource(1)!.metadata;
    await store.save(doc);
    Map layer() => jsonDecode(file.readAsStringSync())['layers'][1] as Map;
    final blob = layer()['vectorFile'] as String;
    expect(layer()['metadata'], isNot(contains('vectorSource')));
    expect(await File('${file.path}.tiles/$blob').readAsString(), paths);
    _draw(doc, const Offset(142, 70));
    await store.save(doc);
    expect(layer()['vectorFile'], blob);
    final pixels = _composite(doc);
    final reopened = Sketch(), reader = SketchStore(file);
    expect(await reader.open(reopened), isTrue);
    expect(reopened.layerName(1), 'Curve');
    expect(reopened.layerId(1), doc.layerId(1));
    expect(reopened.vectorSource(1)!.metadata, paths);
    expect(reopened.vectorSource(1)!.frame().marks.last.commands, ['M', 'C']);
    expect(_composite(reopened), pixels);
    final preview = Sketch();
    await SketchStore(file).readArtwork(preview);
    expect(preview.vectorSource(1), isNull);
    expect(_composite(preview), pixels);
    expect(
      reopened.snapshotForDisk(currentFrameOnly: true).layers[1].metadata,
      isNot(contains('vectorSource')),
    );
    final png = img.decodePng(
      await encodeCurrentArtwork(
        reopened,
        ArtworkFormat.png,
        divisor: 1,
        includePaper: true,
      ),
    )!;
    expect((png.width, png.height), (192, 144));
    final exported = Uint32List.fromList([
      for (final p in png)
        p.a.toInt() << 24 | p.r.toInt() << 16 | p.g.toInt() << 8 | p.b.toInt(),
    ]);
    expect(exported, pixels);
    _draw(reopened, const Offset(160, 110));
    await reader.save(reopened);
    expect(layer()['vectorFile'], blob);
  });

  test('scale and canvas resize undo with geometry and paint intact', () async {
    final doc = await _drawing();
    final original = doc.vectorSource(1)!;
    final pose = PixelTransform(
      center: const Offset(88, 60),
      scale: 1.25,
      degrees: 15,
      offset: const Offset(3, 1),
    );
    expect(await doc.transformVector(1, pose), isTrue);
    final scaled = doc.vectorSource(1)!;
    final curve = original.frame().marks.last;
    expect(
      scaled.frame().marks.last.points,
      curve.points.map(pose.forward).toList(),
    );
    expect(scaled.frame().marks.last.width, curve.width * pose.scale);
    final pixels = _composite(doc);
    expect(doc.layerPixel(0, 42, 38), 0xff5769ac);
    expect(doc.resizeCanvas(240, 180), isFalse);
    expect(await doc.resizeArtwork(240, 180, offsetX: 7, offsetY: 13), isTrue);
    final shifted = doc.vectorSource(1)!;
    expect(shifted.size, const Size(240, 180));
    expect(
      shifted.frame().marks.last.points,
      scaled
          .frame()
          .marks
          .last
          .points
          .map((p) => p + const Offset(7, 13))
          .toList(),
    );
    expect(doc.layerPixel(0, 49, 51), 0xff5769ac);
    doc.undo();
    expect(doc.vectorSource(1)!.metadata, scaled.metadata);
    expect(_composite(doc), pixels);
    doc.undo();
    expect(doc.vectorSource(1)!.metadata, original.metadata);
    doc.redo();
    doc.redo();
    expect(doc.vectorSource(1)!.metadata, shifted.metadata);
    expect(await doc.reduceResolution(2), isTrue);
    final reduced = doc.vectorSource(1)!;
    expect(reduced.size, const Size(120, 90));
    expect(
      reduced.frame().marks.last.points,
      shifted.frame().marks.last.points.map((p) => p * .5).toList(),
    );
    expect(reduced.frame().marks.last.width, curve.width * pose.scale / 2);
    expect(doc.layerPixel(0, 24, 25), 0xff5769ac);
  });

  test('a stale projection cannot insert paths into a changed stack', () async {
    final doc = Sketch(width: 192, height: 144);
    final pending = doc.importSvg(_svg);
    expect(doc.addLayer(), isTrue);
    expect(await pending, isFalse);
    expect(doc.layerCount, 2);
    expect(doc.vectorSource(1), isNull);
    expect(doc.undoCount, 1);
  });

  test(
    'a missing or invalid source cannot silently flatten editable artwork',
    () async {
      final dir = await Directory.systemTemp.createTemp('svg-source-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/drawing.bin');
      final doc = await _drawing();
      await SketchStore(file).save(doc);
      final index = jsonDecode(await file.readAsString());
      final layer = index['layers'][1] as Map;
      final blob = layer['vectorFile'] as String;
      final attachment = File('${file.path}.tiles/$blob');
      await attachment.delete();
      final preview = Sketch();
      await SketchStore(file).readArtwork(preview);
      expect(_composite(preview), _composite(doc));
      await expectLater(
        SketchStore(file).open(Sketch()),
        throwsA(isA<FileSystemException>()),
      );
      await attachment.writeAsString('<svg><script/></svg>');
      await expectLater(
        SketchStore(file).open(Sketch()),
        throwsFormatException,
      );
      layer['vectorFile'] = '../$blob';
      await file.writeAsString(jsonEncode(index));
      await expectLater(
        SketchStore(file).open(Sketch()),
        throwsFormatException,
      );
    },
  );
}
