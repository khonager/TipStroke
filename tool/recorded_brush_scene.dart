import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/copy_paint_layer.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/stroke_filter.dart';

/// Replays identical pen samples on each host and returns the reopened ARGB pixels.
Future<Uint8List> recordedBrushScene(Directory directory) async {
  await _checkNativePhotoCopy(directory);
  final tips = LibraryBrush.parse(
    await rootBundle.loadString('assets/brushes/android_presets.json'),
  );
  final sketch = Sketch(width: 256, height: 416)..tool = DrawingTool.pen;
  void stroke(double y, {bool stabilized = false}) {
    final filter = StrokeFilter();
    final initial = Offset(18, y);
    filter.start(initial, Duration.zero);
    sketch.start(initial, .18, .04, .2);
    for (final (index, point) in [
      Offset(53, y + 3),
      Offset(116, y - 4),
      Offset(131, y + 3),
      Offset(191, y - 1),
      Offset(231, y + 2),
    ].indexed) {
      final time = Duration(milliseconds: 12 * (index + 1));
      sketch.extend(
        stabilized ? filter.sample(point, time) : point,
        .22 + index * .17,
        .12 + index * .17,
        .31 + index * .21,
      );
    }
    sketch.finish();
  }

  for (final (index, tip) in tips.indexed) {
    sketch
      ..libraryBrush = tip
      ..size = 10
      ..color = 0xff215ea4;
    stroke(10.0 + index * 12);
  }
  sketch
    ..libraryBrush = null
    ..addLayer()
    ..setLayerBlendMode(1, LayerBlendMode.multiply)
    ..color = 0xffdb5325
    ..size = 15;
  for (final (index, nib) in InkNib.values.indexed) {
    sketch.nib = nib;
    stroke(171.0 + index * 14, stabilized: nib == InkNib.stabilized);
  }
  sketch.tool = DrawingTool.pencil;
  stroke(239);
  sketch.tool = DrawingTool.smudge;
  stroke(201);
  sketch.tool = DrawingTool.eraser;
  stroke(231);
  sketch.undo();
  sketch.redo();

  // Keep the original eight bands and compare editable custom tip variants
  // separately so their strokes cannot be hidden behind the original artwork.
  final templates = LibraryBrush.parse(
    await rootBundle.loadString('assets/brushes/new_tip_templates.json'),
  );
  final stamp = templates.firstWhere((brush) => brush.dynamics != null)
    ..shape = 'OVAL'
    ..angle = .6
    ..tiltSize = 1.4;
  final customInk = templates.firstWhere((brush) => brush.configurableInk)
    ..inkRounding = .35
    ..angle = .4
    ..tiltSize = .6;
  sketch
    ..tool = DrawingTool.pen
    ..size = 8
    ..color = 0xffc167ad;
  void sampleCustom(LibraryBrush brush, double y) {
    sketch.libraryBrush = LibraryBrush.fromPackage(brush.package());
    stroke(y);
  }

  sampleCustom(stamp, 264);
  stamp.shape = 'BRISTLES';
  sampleCustom(stamp, 280);
  sampleCustom(customInk, 296);
  customInk
    ..separateStamps = true
    ..spacing = 1.6;
  sampleCustom(customInk, 312);
  customInk
    ..inkTexture = 'SOFT'
    ..inkBuildup = true
    ..spacing = .16;
  sampleCustom(customInk, 328);

  stamp
    ..shape = 'ROUND'
    ..grainDepth = .6
    ..grainScale = 32;
  for (final (index, kind) in ['LINES', 'PAPER', 'NOISE'].indexed) {
    stamp.grainType = kind;
    stamp.grainOnCanvas = index != 1;
    sampleCustom(stamp, 344.0 + index * 16);
  }

  // Put the opaque swatch in a new tile row of the same layer.
  sketch.addImportedTiles(1, {
    for (var col = 0; col < 2; col++)
      6 + col: Uint32List.fromList(
        List.generate(
          Sketch.tilePixels,
          (i) => 0xff000000 | ((i * 0x7f4a7c15 + col * 31) & 0x00ffffff),
        ),
      ),
  });
  sketch
    ..libraryBrush = null
    ..tool = DrawingTool.smudge
    ..size = 32;
  stroke(400);

  final project = File('${directory.path}/recorded-brush-sketch');
  // Save on an empty frame so the recorded artwork reopens as dormant paint.
  sketch.addFrame();
  await SketchStore(project).save(sketch);
  sketch.selectFrame(0);
  final reopened = Sketch();
  if (!await SketchStore(project).open(reopened) || reopened.layerCount != 2) {
    throw StateError('Recorded brush scene could not be reopened');
  }
  final pending = reopened.prepareFrame(0, () => true);
  if (reopened.selectedFrame != 1 || pending == null) {
    throw StateError('Expected a dormant recorded frame');
  }
  await pending;
  reopened.selectFrame(0);
  final output = ByteData(reopened.width * reopened.height * 4);
  var offset = 0;
  for (var y = 0; y < reopened.height; y++) {
    for (var x = 0; x < reopened.width; x++) {
      final pixel = reopened.compositePixel(x, y, includeBackground: false);
      if (pixel != sketch.compositePixel(x, y, includeBackground: false)) {
        throw StateError('Saved artwork differs at ($x, $y)');
      }
      output.setUint32(offset, pixel);
      offset += 4;
    }
  }
  return output.buffer.asUint8List();
}

/// Reproduce opening an image-only native project, then draw on bare paper.
/// The side photo and native manifest must remain byte-identical across saves.
Future<void> _checkNativePhotoCopy(Directory directory) async {
  final native = Directory('${directory.path}/native');
  final assets = await Directory(
    '${native.path}/assets',
  ).create(recursive: true);
  final source = File('${assets.path}/side.source');
  final png = img.encodePng(
    img.Image(width: 16, height: 16, numChannels: 4)
      ..clear(img.ColorRgba8(30, 120, 255, 255)),
  );
  await source.writeAsBytes(png);
  final manifest = File('${native.path}/manifest.json');
  final metadata = jsonEncode({
    'schemaVersion': 14,
    'name': 'Side reference',
    'widthPx': 256,
    'heightPx': 160,
    'selectedLayerId': 'side',
    'layers': [
      {
        'id': 'side',
        'name': 'Side photo',
        'kind': 'image',
        'originalWidthPx': 16,
        'originalHeightPx': 16,
        'centerX': 12,
        'centerY': 12,
        'scale': 1,
        'filtered': false,
      },
    ],
  });
  await manifest.writeAsString(metadata);
  final copied = await importNativeDrawing(native);
  prepareImageCopyForPainting(copied.sketch, newCopy: true);
  final store = SketchStore(File('${directory.path}/photo-copy'));
  await store.save(copied.sketch);
  final editor = Sketch();
  if (!await store.open(editor) ||
      editor.activeLayer != 1 ||
      editor.layerPhoto(1) != null) {
    throw StateError('The copied image did not open on a paint layer');
  }
  const pigment = 0xffbc3724;
  editor
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 6
    ..color = pigment;
  editor.start(const Offset(128.5, 80.5), 1, .2, .4);
  editor.extend(const Offset(153.5, 80.5), .7, .4, .5);
  if (!editor.finish() || editor.read(140, 80) != pigment) {
    throw StateError('The first outside-photo pen stroke left no ink');
  }
  await store.save(editor);
  final reopened = Sketch();
  if (!await store.open(reopened) ||
      reopened.layerCount != 2 ||
      reopened.activeLayer != 1 ||
      reopened.layerId(0) != 'side' ||
      !listEquals(reopened.layerPhoto(0)?.original, png) ||
      reopened.compositePixel(12, 12, includeBackground: false) != 0xff1e78ff ||
      reopened.compositePixel(140, 80, includeBackground: false) != pigment ||
      reopened.compositePixel(140, 90, includeBackground: false) != 0 ||
      !listEquals(await source.readAsBytes(), png) ||
      await manifest.readAsString() != metadata) {
    throw StateError(
      'The reopened native copy changed the photo, outside stroke, transparency, or original',
    );
  }
}
