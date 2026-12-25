import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/procedural_sources.dart';

Future<LibraryBrush> atomizer() async => (await convertProcreate(
  'test.brush',
  File('test/fixtures/procreate/Atomizer.brush').readAsBytesSync(),
)).pack.brushes.single;

void main() {
  test(
    'cloud stamps retain translucent volume and mist keeps a light floor',
    () {
      final shape = proceduralSource('Sample-Cloud.png', 'cloud').coverage;
      final mist = proceduralSource('Sample-Clouds.png', 'mist').coverage;
      double average(List<int> pixels) =>
          pixels.reduce((a, b) => a + b) / (255 * pixels.length);
      expect(average(shape), inInclusiveRange(.04, .25));
      expect(shape.any((v) => v > 130), isTrue);
      expect(average(mist), inInclusiveRange(.65, .95));
      expect(mist.every((v) => v > 125), isTrue);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();
  test('smooth repeat preserves bilinear weights across negative seams', () {
    for (final (w, h) in [(1, 1), (4, 8), (3, 5), (8, 7)]) {
      final data = Uint8List.fromList(
        List.generate(w * h, (i) => (i * 73) % 256),
      );
      final tile = StampGrainTile(data, w, h, 12.5, smooth: true);
      for (int k = -400; k <= 400; k++) {
        final x = k * .37, y = k * .71;
        final u = x / 12.5 * w - .5, v = y / 12.5 * h - .5;
        final i = u.floor(), j = v.floor(), tx = u - i, ty = v - j;
        double row(int r) =>
            data[(r % h) * w + i % w] * (1 - tx) +
            data[(r % h) * w + (i + 1) % w] * tx;
        expect(tile.sample(x, y), (row(j) * (1 - ty) + row(j + 1) * ty) / 255);
      }
    }
  });
  test(
    'mask filtering clamps shape edges, wraps grain and remains optional',
    () async {
      final b = await atomizer();
      expect(b.smoothShape, isTrue);
      expect(b.smoothGrain, isTrue);
      final src = (
        width: 2,
        height: 2,
        coverage: Uint8List.fromList([0, 255, 0, 255]),
      );
      setBrushSource(b, src, grain: false);
      setBrushSource(b, src, grain: true);
      b.grainScale = 2;
      b.grainDepth = 1;
      expect(b.shapeAt(0, 0), .5);
      expect(b.shapeAt(-1, 0), 0);
      expect(b.shapeAt(1, 0), 1);
      expect(b.textureAt(-2, 0), .5);
      expect(b.textureAt(2, 0), .5);
      b.smoothShape = false;
      b.smoothGrain = false;
      expect(b.textureAt(2, 0), 0);
      final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(copy.shapeAt(0, 0), 1);
      expect(copy.textureAt(0, 0), 0);
      expect(copy.package()['stamp'], isNot(contains('smoothShape')));
    },
  );
  test(
    'spray accumulates a continuous center and a particulate rim at two sizes',
    () async {
      final original = await atomizer();
      final b = decodeBrushFile(encodeBrushFile([original])).brushes.single;
      for (final d in [44, 180]) {
        double last = 0;
        for (final pressure in [.25, .6, 1.0]) {
          final s = Sketch(width: 820, height: 280)
            ..tool = DrawingTool.pen
            ..libraryBrush = b
            ..size = d.toDouble()
            ..color = 0xffff0000;
          s.start(const Offset(120, 140), pressure, 0, 0);
          for (int x = 121; x < 700; x++) {
            s.extend(Offset(x.toDouble(), 140), pressure, 0, 0);
          }
          s.finish();
          final profile = [
            for (int y = 0; y < 280; y++)
              [for (int x = 210; x < 610; x++) (s.read(x, y) >>> 24) / 255],
          ];
          final center = profile[140];
          final rim = profile[140 + (.33 * d).round()];
          double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
          expect(mean(center), greaterThan(last));
          last = mean(center);
          expect(center.where((a) => a < .15).length, lessThan(10));
          expect(mean(rim), inInclusiveRange(.005, .5));
          expect(rim.any((a) => a > mean(rim) + .12 * mean(center)), isTrue);
          expect(mean(profile[0]), 0);
        }
        expect(last, greaterThan(.8));
      }
    },
  );
}
