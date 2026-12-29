import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/procreate_import.dart';

import 'mask_path_test.dart' show roundStamp;
import 'procreate_import_test.dart' show fixture, stroke;

(int, int) extent(Uint8List p) {
  final xs = [
    for (int i = 3; i < p.length; i += 4)
      if (p[i] > 0) i ~/ 4 % 216,
  ]..sort();
  return (xs.first, xs.last);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Native sparse placement adapts and can be overridden without repainting the canvas', () async {
    final tip = await roundStamp(24, 1.25);
    expect(tip.stampPreview, true);
    final mark = extent(await renderBrushSample(tip));
    expect(mark.$1, greaterThan(77));
    expect(mark.$2, lessThan(138));
    final before = stroke((group: null, brushes: [tip]));
    tip.previewMode = 'Stroke';
    final path = extent(await renderBrushSample(tip));
    expect(path.$2 - path.$1, greaterThan(125));
    expect(stroke((group: null, brushes: [tip])), before);
    tip.previewMode = 'Auto';
    tip.spacing = .15;
    expect(tip.stampPreview, false);
  });
  test('A custom archive can request a single centered shape even at dense spacing', () async {
    // Original binary keyed archive with stamp=true and previewSize=.5.
    final settings = base64Decode(
      'YnBsaXN0MDDUAQIDBAUGERRZJGFyY2hpdmVyWCRvYmplY3RzVCR0b3BYJHZlcnNpb25fEA9OU0tleWVkQXJjaGl2ZXKiBwhVJG51bGzUCQoLDA0ODxBUbmFtZVtwbG90U3BhY2luZ1twcmV2aWV3U2l6ZVVzdGFtcFxJbGx1c3RyYXRpb24jP5R64UeuFHsjP+AAAAAAAAAJ0RITVHJvb3SAARIAAYagCBEbJCkyREdNVltnc3mGj5iZnKGjAAAAAAAAAQEAAAAAAAAAFQAAAAAAAAAAAAAAAAAAAKg=',
    );
    final shape = ZipDecoder().decodeBytes(fixture()).findFile('Shape.png')!;
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('Brush.archive', settings))
      ..addFile(shape);
    final pack = (await convertProcreate(
      'Test.brush',
      ZipEncoder().encodeBytes(archive),
    )).pack;
    final tip = pack.brushes.single;
    final size = tip.size;
    expect(tip.previewMode, 'Stamp');
    expect(tip.previewSize, .5);
    final rgba = await renderBrushSample(tip);
    final small = extent(rgba);
    expect(small.$1, greaterThanOrEqualTo(92));
    expect(small.$2, lessThan(124));
    final saved = decodeBrushFile(encodeBrushFile([tip])).brushes.single;
    expect(await renderBrushSample(saved), rgba);
    tip.previewSize = 1;
    final full = extent(await renderBrushSample(tip));
    expect(full.$2 - full.$1, greaterThan(small.$2 - small.$1));
    tip.previewMode = 'Auto';
    tip.previewSize = null;
    final copy = LibraryBrush.fromPackage(tip.package());
    expect(copy.stampPreview, false);
    expect(copy.previewSize, isNull);
    expect(copy.size, size);
    expect(
      stroke((group: null, brushes: [copy])),
      stroke((group: null, brushes: [saved])),
    );
    expect(
      () => LibraryBrush.fromPackage({...copy.package(), 'previewSize': 2}),
      throwsFormatException,
    );
  });
}
