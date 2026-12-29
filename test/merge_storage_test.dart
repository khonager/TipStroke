import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

Uint32List _tile(int color) =>
    Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, color);

Sketch _scene({bool pressure = true}) {
  final d = Sketch(width: 2048, height: 1792)..layerMemoryAllowance = 64 << 20;
  d.addLayer();
  d.addImportedTiles(0, {
    for (int i = 0; i < 224; i++) i: _tile(0x90007000 + i),
  });
  d.addImportedTiles(1, {
    for (int i = 0; i < 224; i++) i: _tile(0xeeff0010 + i)..[28] = 0x7f432911,
  });
  d
    ..setLayerClip(1, 0)
    ..setLayerBlendMode(1, LayerBlendMode.multiply)
    ..groupWithBelow(1)
    ..setGroupAppearance(0, opacity: .62)
    ..selectLayerGroup(0);
  if (pressure) d.reportMemoryPressure();
  return d;
}

void main() {
  test('Pressure merge matches normal blend and clip in every tile, survives save, undo and redo', () async {
    final d = _scene();
    final history = d.undoCount, weight = d.historyWeight;
    final group = d.layerGroup(0);
    final start = ProcessInfo.currentRss;
    var high = start;
    expect(d.mergeSelectedLayers, throwsA(isA<MergeNeedsStorage>()));
    final sw = Stopwatch()..start();
    expect(
      await d.mergeWithStorage(
        canceled: () => false,
        progress: (n, total) {
          high = max(high, ProcessInfo.currentRss);
        },
      ),
      isTrue,
    );
    sw.stop();
    print(
      'Low memory merge: 224x2 sources + 224 result tiles, ${d.historyWeight - weight} charged for both states; ${sw.elapsedMilliseconds} ms, sampled RSS $start to $high',
    );
    expect(d.historyWeight, lessThanOrEqualTo(d.undoBudgetTiles));
    expect(d.undoCount, history + 1);
    final expected = _scene(pressure: false);
    expect(expected.mergeSelectedLayers(), isTrue);
    void exact(Sketch s) {
      expect(s.layerCount, 1);
      for (var i = 0; i < s.tileCount; i++) {
        final pixels = s.rawPaintTile(i, 0)!,
            want = expected.rawPaintTile(i, 0)!;
        for (var j = 0; j < pixels.length; j++) {
          if (pixels[j] != want[j]) fail('Changed pixel $i/$j');
        }
      }
    }

    exact(d);
    final tmp = Directory.systemTemp.createTempSync('merged-sketch-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final file = File('${tmp.path}/sketch.bin');
    await SketchStore(file).save(d);
    final open = Sketch();
    expect(await SketchStore(file).open(open), isTrue);
    exact(open);
    d.undo();
    expect(d.layerCount, 2);
    expect(d.selectedLayerCount, 2);
    expect(d.layerGroup(0), group);
    expect(d.layerClip(1), 0);
    expect(d.layerPixel(1, 28, 0), 0x7f432911);
    expect(d.layerPixel(0, 2047, 1791), 0x90007000 + 223);
    d.redo();
    exact(d);
    d
      ..start(const Offset(75, 60), 1, 0, 0)
      ..finish()
      ..undo()
      ..undo();
    expect(d.layerCount, 2);
    d.redo();
    exact(d);
  });
  test('Earlier resize retains the exact map through compact merge and branch swaps', () async {
    final s = Sketch(width: 190, height: 150)..addLayer();
    s.addImportedTiles(0, {0: _tile(0xff903078)});
    s.addImportedTiles(1, {0: Uint32List(Sketch.tilePixels)..[5] = 0xff111111});
    final before = s.encode();
    expect(s.resizeCanvas(195, 162, offsetX: 4, offsetY: 6), isTrue);
    expect(await s.mergeWithStorage(index: 1, canceled: () => false), isTrue);
    final after = s.encode();
    s
      ..undo()
      ..undo();
    expect(s.encode(), before);
    s
      ..redo()
      ..redo();
    expect(s.encode(), after);
    s.undo();
    s.setLayerVisible(1, false);
    expect(s.switchBranch(s.branches.first), isTrue);
    expect(s.encode(), after);
  });
  test(
    'Cancel, stale selection and reduced headroom never publish partial layers',
    () async {
      final s = Sketch(width: 1280, height: 1280)
        ..addLayer()
        ..toggleLayerSelection(0);
      final tile = _tile(0xff118822);
      s.addImportedTiles(0, {for (var i = 0; i < 90; i++) i: tile});
      final token = s.undoToken;
      var stop = false;
      expect(
        await s.mergeWithStorage(
          canceled: () => stop,
          progress: (n, total) {
            stop = n > 90;
          },
        ),
        false,
      );
      expect(s.undoToken, token);
      expect(s.selectedLayerCount, 2);
      expect(
        await s.mergeWithStorage(
          canceled: () => false,
          progress: (n, total) {
            s.selectLayer(0);
          },
        ),
        false,
      );
      expect(s.selectedLayerCount, 1);
      expect(s.layerCount, 2);
      expect(s.layerPixel(0, 0, 0), 0xff118822);
      expect(s.undoToken, token);
    },
  );
  test(
    'Lossless storage refuses incompressible data without trimming history',
    () async {
      final d = Sketch(width: 1536, height: 1536)
        ..addLayer()
        ..toggleLayerSelection(0)
        ..layerMemoryAllowance = 1;
      final random = Random(47);
      final keys = {
        for (int i = 0; i < 134; i++)
          i: Uint32List.fromList(
            List.generate(Sketch.tilePixels, (_) => random.nextInt(1 << 32)),
          ),
      };
      d.addImportedTiles(0, keys);
      final token = d.undoToken;
      await expectLater(
        d.mergeWithStorage(canceled: () => false),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'reason',
            contains('lossless compression'),
          ),
        ),
      );
      expect(d.undoToken, token);
      expect(d.selectedLayerCount, 2);
      for (final tile in keys.entries) {
        expect(identical(d.rawPaintTile(tile.key, 0), tile.value), isTrue);
      }
    },
  );
}
