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
  test('source-over preserves byte rounding at and below opaque alpha', () {
    for (final background in [0xff2080c9, 0xfe2080c9, 0x042080c9]) {
      for (final pigment in [0xff71da91, 0x8071da91]) {
        for (int i = 1; i <= 255; i++) {
          final coverage = i / 255;
          final sa = (pigment >>> 24) / 255 * coverage;
          final da = (background >>> 24) / 255 * (1 - sa);
          final a = sa + da;
          var expected = (a * 255).round() << 24;
          for (final shift in [0, 8, 16]) {
            final c = (pigment >> shift & 255) * sa +
                (background >> shift & 255) * da;
            expected |= (c / a).round() << shift;
          }
          expect(Sketch.blend(background, pigment, coverage), expected);
        }
      }
    }
    // Replacing division by reciprocal multiplication loses this half byte.
    expect(Sketch.blend(0x042080c9, 0xff71da91, 12 / 255) & 255, 159);
  });

  test('linear emission respects coverage, pigment and the selected blend', () {
    int emit(int dst, int src, double a, {bool add = true}) =>
        compositeLinearLight(dst, src, a, add: add);
    expect(emit(0, 0xff00ba33, .5), 0x8000ba33);
    expect(emit(0x80112233, 0xff00ff00, 0), 0x80112233);
    for (final add in [true, false]) {
      int over(double amount) => emit(0xfed401ff, 0xa8fb7de4, amount, add: add);
      expect(over(-.1), 0xfed401ff);
      expect(over(1.25), over(1));
      expect(over(.65), isNot(over(1)));
    }
    expect(emit(0xffff0000, 0xff00ff00, 1), 0xffffff00);
    expect(emit(0xffffffff, 0xff000000, 1), 0xffffffff);
    expect(emit(0, 0xff000000, 1), 0xff000000);
    expect(emit(0x80ff0000, 0xff00ff00, .5) >>> 24, 255);
    expect(emit(0x80ff0000, 0xff00ff00, .5, add: false) >>> 24, 192);
    expect(emit(0xff008000, 0xff008000, 1), 0xff00b000);
    expect(emit(0xff008000, 0xff008000, 1, add: false), isNot(0xff00b000));
  });

  test('gamma-correct stamps preserve saturated ink, brighten pastels and add across lifts', () async {
    final result = await convertProcreate(
      'arbitrary.brush',
      File('test/fixtures/procreate/Emitter.brush').readAsBytesSync(),
    );
    final b = result.pack.brushes.single;
    expect(b.linearEmission, isTrue);
    expect(b.luminanceBlend, isFalse);
    final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
    expect(copy.linearEmission, isTrue);
    final plain = draw(copy, 1);
    final previous = decodeBrushFile(encodeBrushFile([copy])).brushes.single
      ..linearEmission = false
      ..luminanceBlend = true;
    expect(draw(previous, 1).read(200, 64) & 255, greaterThan(200));
    previous.linearEmission = true;
    final optedIn = decodeBrushFile(encodeBrushFile([previous])).brushes.single;
    expect(draw(optedIn, 1).read(200, 64), plain.read(200, 64));
    expect(optedIn.luminanceBlend, isTrue);
    expect(plain.read(200, 64) & 0xffffff, 0xff0000);
    expect(
      plain.compositePixel(200, 64, baseColor: 0xffffffff) & 255,
      lessThan(10),
    );
    final doc = Sketch(width: 400, height: 128)
      ..tool = DrawingTool.pen
      ..libraryBrush = copy
      ..size = 84
      ..retainLastStroke = true;
    void line(int c, Offset from, Offset to, {bool cancel = false}) {
      doc.color = c;
      doc.start(from, 1, 0, 0, colorSeed: 9);
      doc.extend(to, 1, 0, 0);
      if (cancel) {
        doc.cancel();
      } else {
        doc.finish();
      }
    }

    for (final (i, c) in [
      0xffff0000,
      0xff000000,
      0xffd3e5d3,
      0xff004000,
    ].indexed) {
      final x = 60.0 + i * 90;
      line(c, Offset(x, 5), Offset(x, 123));
    }
    expect(doc.read(150, 64) & 0xffffff, 0);
    expect(doc.read(240, 64) & 255, greaterThan(220));
    final dark = doc.read(330, 64);
    expect(dark & 0xff00ff, 0);
    line(0xff00ff00, const Offset(4, 64), const Offset(396, 64), cancel: true);
    expect(doc.read(330, 64), dark);
    line(0xff00ff00, const Offset(4, 64), const Offset(396, 64));
    final crossing = doc.read(60, 64);
    expect(crossing >> 16 & 255, 255);
    expect(crossing >> 8 & 255, greaterThan(180));
    expect(crossing & 255, 0);
    expect(doc.read(330, 64) >> 8 & 255, greaterThan(dark >> 8 & 255));
    final edit = doc.editLastStroke()!;
    expect(await edit.preview(), true);
    expect(doc.read(60, 64), crossing);
    edit.cancel();
    doc.undo();
    expect(doc.read(330, 64), dark);
    doc.redo();
    expect(doc.read(60, 64), crossing);
  });

  test(
    'stamp lightness retains a saturated halo while the core approaches white',
    () async {
      final result = await convertProcreate(
        'synthetic.brush',
        File('test/fixtures/procreate/Emitter.brush').readAsBytesSync(),
      );
      final b = result.pack.brushes.single;
      expect(b.stampBlend, LayerBlendMode.add);
      // Simulate a package saved by the original converter.
      b.linearEmission = false;
      b.luminanceBlend = true;
      expect(b.package()['stamp'], isNot(contains('linearEmission')));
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
