import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/stroke_filter.dart';

/// Replays identical pen samples on each host and returns the reopened ARGB pixels.
Future<Uint8List> recordedBrushScene(Directory directory) async {
  final tips = LibraryBrush.parse(
    await rootBundle.loadString('assets/brushes/android_presets.json'),
  );
  final sketch = Sketch(width: 256, height: 256)..tool = DrawingTool.pen;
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

  final project = File('${directory.path}/recorded-brush-sketch');
  await SketchStore(project).save(sketch);
  final reopened = Sketch();
  if (!await SketchStore(project).open(reopened) || reopened.layerCount != 2) {
    throw StateError('Recorded brush scene could not be reopened');
  }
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
