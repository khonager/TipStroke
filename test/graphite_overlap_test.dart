import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'even_paint_test.dart' show tip;

const paper = 0xfff9eee2, ink = 0xffad275f;

LibraryBrush graphite() {
  final input = Platform.environment['TIP_FILE'];
  if (input != null) {
    return decodeBrushFile(File(input).readAsBytesSync()).brushes.single;
  }
  // Pressure controls and taper are fixed so only edge coverage changes.
  final b = tip('ink-v1')
    ..opacity = 1
    ..hardness = .3499999940395355
    ..minOpacity = 1
    ..minWidth = 1
    ..speedTaper = 0
    ..grainType = 'GRAPHITE'
    ..grainScale = 64
    ..grainDepth = .40093454273910134
    ..grainOnCanvas = true;
  b.studio.buildUp = false;
  return b;
}

void equip(Sketch doc, LibraryBrush brush, int size) {
  doc
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..color = ink;
  doc.changeTipSize(size.toDouble());
}

Sketch scene(int size, {bool clear = false}) {
  final doc = Sketch(width: 432, height: 344)..tool = DrawingTool.pen;
  if (!clear) {
    doc
      ..libraryBrush = tip('jetpack-round-v1')
      ..color = paper
      ..size = 800
      ..tipOpacity = 1;
    doc.start(const Offset(216, 172), 1, 0, 0);
    doc.finish();
    expect(doc.read(216, 172), paper);
  }
  equip(doc, graphite(), size);
  return doc;
}

bool line(Sketch doc, {bool cross = false}) {
  doc.start(
    cross ? const Offset(216.2, 12) : const Offset(24.4, 172.2),
    .73,
    0,
    0,
  );
  doc.extend(
    cross ? const Offset(216.2, 331) : const Offset(407.1, 172.2),
    .94,
    0,
    0,
  );
  return doc.finish();
}

Uint32List raster(Sketch doc) {
  final data = Uint32List(doc.width * doc.height);
  var i = 0;
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      data[i++] = doc.read(x, y);
    }
  }
  return data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['PROOF_DIR'];
  for (final size in [4, 11, 32, 96, 256]) {
    test(
      'graphite $size px preserves the first pass across lifts and reload',
      () async {
        final dir = Directory.systemTemp.createTempSync('graphite');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/painting');
        final doc = scene(size);
        expect(doc.libraryBrush!.evenPaint, isTrue);
        expect(line(doc), isTrue);
        final first = raster(doc);
        expect(first.any((p) => p != paper), isTrue);
        await SketchStore(file).save(doc);
        final reopened = Sketch();
        expect(await SketchStore(file).open(reopened), isTrue);
        equip(reopened, graphite(), size);
        final loaded = raster(reopened);
        expect(loaded, first);
        for (int pass = 0; pass < 4; pass++) {
          expect(line(reopened), isFalse);
          expect(line(doc), isFalse);
        }
        final after = raster(reopened);
        expect(raster(doc), first);
        expect(line(doc, cross: true), isTrue);
        final second = raster(doc);
        int retrace = 0, changed = 0, added = 0;
        for (int i = 0; i < first.length; i++) {
          if (first[i] != after[i]) retrace++;
          if (first[i] != second[i]) {
            if (first[i] == paper) {
              added++;
            } else {
              changed++;
            }
          }
        }
        final bytes = await file.length();
        final coats = Directory('${file.path}.tiles')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.coat'))
            .fold(0, (int n, f) => n + f.lengthSync());
        final index = jsonDecode(await file.readAsString()) as Map;
        for (final layer in index['layers'] as List) {
          (layer as Map).remove('paintCoverage');
        }
        final extra = coats + bytes - utf8.encode(jsonEncode(index)).length;
        expect(extra, greaterThan(0));
        if (out != null) {
          print('size=$size retrace=$retrace crossing=$changed extra=$extra');
          for (final e in {
            'first': first,
            'cross': second,
            'reload': after,
          }.entries) {
            File('$out/$size-${e.key}.argb')
                .writeAsBytesSync(Uint8List.sublistView(e.value));
          }
        }
        expect(added, greaterThan(0));
        expect(changed, greaterThan(0), reason: 'Soft edges should join');
        final other = scene(size);
        line(other, cross: true);
        final vertical = raster(other);
        // The stronger impression wins. Softer edges can join the centre of
        // another stroke, but never stack to a darker shade than either one.
        var wrong = 0;
        for (int i = 0; i < second.length; i++) {
          final h = (first[i] >> 8) & 255, v = (vertical[i] >> 8) & 255;
          final g = (second[i] >> 8) & 255;
          if (g != (h < v ? h : v)) wrong++;
        }
        expect(wrong, 0);
        expect(retrace, 0);
        expect(line(reopened, cross: true), isTrue);
        expect(raster(reopened), second);
      },
    );
  }

  for (final size in [11, 96]) {
    test('slightly shifted passes at $size px join without stacking', () async {
      final dir = Directory.systemTemp.createTempSync('shifted');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/painting');
      var combined = scene(size);
      var store = SketchStore(file);
      final darkest = Uint8List(combined.width * combined.height)
        ..fillRange(0, combined.width * combined.height, (paper >> 8) & 255);
      for (final jitter in [0.0, .04, -.03, .06, -.06]) {
        void trace(Sketch doc) {
          final shift = jitter * size;
          doc.start(Offset(24.4, 172.2 + shift), .73, 0, 0);
          doc.extend(Offset(407.1, 172.2 - shift), .94, 0, 0);
          doc.finish();
        }

        final separate = scene(size);
        trace(separate);
        trace(combined);
        final single = raster(separate), stacked = raster(combined);
        var differences = 0;
        for (var i = 0; i < single.length; i++) {
          final channel = (single[i] >> 8) & 255;
          if (channel < darkest[i]) darkest[i] = channel;
          if ((stacked[i] >> 8) & 255 != darkest[i]) differences++;
        }
        expect(
          differences,
          0,
          reason: 'Each pixel should match its strongest pass',
        );
        await store.save(combined);
        store = SketchStore(file);
        combined = Sketch();
        expect(await store.open(combined), isTrue);
        equip(combined, graphite(), size);
      }
    });
  }
}
