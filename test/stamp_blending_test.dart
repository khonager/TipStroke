import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/layer_blend.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

Sketch draw(LibraryBrush b, double p, {double size = 84}) {
  final s = Sketch(width: 400, height: 128)
    ..tool = DrawingTool.pen
    ..libraryBrush = b
    ..color = 0xffff0000
    ..size = size;
  s.start(const Offset(60, 64), p, 0, 0);
  for (int x = 61; x < 340; x++) {
    s.extend(Offset(x.toDouble(), 64), p, 0, 0);
  }
  s.finish();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'stamp lightness retains a saturated halo while the core approaches white',
    () async {
      final result = await convertProcreate(
        'synthetic.brush',
        File('test/fixtures/procreate/Emitter.brush').readAsBytesSync(),
      );
      final b = result.pack.brushes.single;
      expect(b.stampBlend, LayerBlendMode.add);
      expect(b.luminanceBlend, isTrue);
      final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      int prior = 0, lastLight = -1;
      for (final p in [.25, .6, 1.0]) {
        final s = draw(b, p), replay = draw(copy, p);
        final row = [for (int i = 0; i < 128; i++) s.read(200, i)];
        expect(row, [for (int i = 0; i < 128; i++) replay.read(200, i)]);
        final width = row.where((c) => c >>> 24 > 20).length;
        expect(width, greaterThan(prior));
        prior = width;
        final center = row[64];
        expect(center >>> 24, greaterThan(200));
        expect(center & 255, greaterThan(lastLight));
        lastLight = center & 255;
        if (p == 1) expect(lastLight, greaterThan(200));
        for (final paper in [0xff161621, 0xffffffff]) {
          final edge = s.compositePixel(
            200,
            64 + (p * 13).round(),
            baseColor: paper,
          );
          expect((edge >> 16 & 255) - (edge & 255), greaterThan(20));
        }
        s.undo();
        expect(s.read(200, 64), 0);
        s.redo();
        expect(s.read(200, 64), center);
      }
      copy.dynamics!.values['lightnessJitter'] = .45;
      final varied = decodeBrushFile(encodeBrushFile([copy])).brushes.single;
      expect(varied.dynamics!.value('lightnessJitter'), .45);
      varied.dynamics!.values['lightnessJitter'] = 0;
      expect(varied.package()['stamp'], isNot(contains('lightnessJitter')));
      copy.dynamics!.values['lightnessJitter'] = 0;
      copy.luminanceBlend = false;
      expect(draw(copy, 1).read(200, 64) & 255, 0);
      copy.stampBlend = LayerBlendMode.normal;
      expect(copy.package()['stamp'], isNot(contains('paintBlend')));
    },
  );
  test('blend uses active pixels and leaves the legacy path and zero alpha unchanged', () {
    for (final m in stampBlends.keys) {
      expect(
        compositeStampPixel(0xff502010, 0xff335588, .42, m, false),
        compositeLayerPixel(0xff502010, 0xff335588, .42, m),
      );
      expect(
        compositeStampPixel(0xff502010, 0xff335588, 0, m, true),
        0xff502010,
      );
    }
    expect(
      compositeStampPixel(0xffff0000, 0xffff0000, 1, LayerBlendMode.add, true) &
          255,
      greaterThan(0),
    );
    expect(
      compositeStampPixel(
            0xffff0000,
            0xffff0000,
            1,
            LayerBlendMode.screen,
            true,
          ) &
          255,
      greaterThan(0),
    );
  });
  test('lightness and darkness jitter are deterministic and opt-in', () {
    final d = StampDynamics({'lightnessJitter': .7, 'darknessJitter': .4});
    int color(int seed) => d.dab(seed, 10, 0, 0, 0xff990000).color;
    expect(color(40), color(40));
    expect({for (int i = 0; i < 8; i++) color(i)}.length, greaterThan(3));
    expect(StampDynamics({}).package, isNot(contains('lightnessJitter')));
  });
}
