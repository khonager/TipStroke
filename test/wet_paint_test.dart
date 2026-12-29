import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;
import 'support/canvas_snapshot.dart';

Future<LibraryBrush> paintTip() async => await roundStamp(20, .18)
  ..transfer = 'Intense blending'
  ..flow = .6
  ..minOpacity = 1
  ..minWidth = 1
  ..dynamics = StampDynamics({
    'wetPaint': true,
    'dilution': .6,
    'charge': .35,
    'pull': .9,
  });

Sketch stripe({int blue = 0xff0000ff}) {
  final s = Sketch(width: 420, height: 96)
    ..tool = DrawingTool.pen
    ..retainLastStroke = true;
  if (blue != 0) {
    s
      ..color = blue
      ..size = 40
      ..start(const Offset(90, 12), 1, 0, 0)
      ..extend(const Offset(90, 84), 1, 0, 0)
      ..finish();
  }
  return s;
}

Sketch stroke(
  LibraryBrush tip, {
  Sketch? doc,
  double pressure = 1,
  int seed = 7,
  int step = 1,
  double speed = 300,
}) {
  final s = doc ?? stripe();
  s
    ..libraryBrush = tip
    ..size = 20
    ..color = 0xffff0000
    ..strokeSpeed = speed
    ..start(const Offset(20, 48), pressure, 0, 0, colorSeed: seed);
  for (int x = 20 + step; x <= 400; x += step) {
    s
      ..strokeSpeed = speed
      ..extend(Offset(x.toDouble(), 48), pressure, 0, 0);
  }
  s.finish();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('pickup carries blue across the edge, recharges on lift and preserves alpha', () async {
    final b = await paintTip();
    final a = stroke(b);
    expect(a.read(128, 48) & 255, greaterThan(0));
    expect(a.read(128, 48) >> 16 & 255, greaterThan(0));
    expect(a.read(90, 48) >>> 24, 255);
    expect(a.read(38, 48) & 255, 0);
    final half = stroke(b, doc: stripe(blue: 0x400000ff));
    expect(half.read(128, 48) & 255, lessThan(a.read(128, 48) & 255));
    a
      ..start(const Offset(30, 18), 1, 0, 0)
      ..finish();
    expect(a.read(30, 18) & 255, 0);
    final fresh = stripe(blue: 0)
      ..libraryBrush = b
      ..size = 20
      ..color = 0xffff0000
      ..start(const Offset(30, 18), 1, 0, 0)
      ..finish();
    expect(a.read(30, 18), fresh.read(30, 18));
    b.dynamics!.values['pull'] = 0;
    expect(stroke(b).read(128, 48) & 255, 0);
  });
  test(
    'depletion, load, dilution, attack and seeded water have distinct effects',
    () async {
      final b = await paintTip();
      Sketch blank([double pressure = 1, int seed = 7]) =>
          stroke(b, doc: stripe(blue: 0), pressure: pressure, seed: seed);
      final first = blank();
      expect(
        first.read(40, 48) >>> 24,
        greaterThan(first.read(385, 48) >>> 24),
      );
      final v = b.dynamics!.values;
      v['charge'] = 1;
      expect(
        blank().read(385, 48) >>> 24,
        greaterThan(first.read(385, 48) >>> 24),
      );
      v['charge'] = .35;
      v['dilution'] = .95;
      expect(blank().read(40, 48) >>> 24, lessThan(first.read(40, 48) >>> 24));
      v['attack'] = .9;
      expect(
        blank().read(40, 48) >>> 24,
        greaterThan(blank(.2).read(40, 48) >>> 24),
      );
      v['wetVariation'] = .5;
      expect(pixels(blank()), pixels(blank()));
      expect(pixels(blank()), isNot(pixels(blank(1, 8))));
    },
  );
  test('paper and lower layers never tint an empty layer, selection excludes pickup', () async {
    final b = await paintTip();
    final expected = pixels(stroke(b, doc: stripe(blue: 0)));
    for (final paper in [0xffffffff, 0xff111111]) {
      final s = stripe()
        ..setBackground(paper, 1)
        ..addLayer();
      expect(pixels(stroke(b, doc: s)), expected);
    }
    final clipped = stripe()
      ..region = PixelSelection.rectangle(const Rect.fromLTWH(115, 0, 300, 96));
    stroke(b, doc: clipped);
    expect(clipped.read(90, 48), 0xff0000ff);
    expect(clipped.read(128, 48) & 255, 0);
    final locked = stripe()..setAlphaLocked(0, true);
    stroke(b, doc: locked);
    expect(locked.read(128, 48), 0);
    expect(locked.read(90, 48) >>> 24, 255);
  });
  test('dual and fast path agree with selected coverage, exchange and editable replay', () async {
    final b = await texturedTip();
    b.dynamics = StampDynamics({
      'wetPaint': true,
      'pull': 1,
      'grade': .7,
      'charge': .5,
      'dilution': .5,
      'wetVariation': .2,
      'grainTurn': .1,
    });
    for (final dual in [false, true]) {
      if (dual) {
        b
          ..secondary = await roundStamp(16, .23)
          ..independentMask = true
          ..combineMode = 1;
      }
      final s = stroke(b);
      final expected = pixels(s);
      final selected = stripe()
        ..region = PixelSelection.rectangle(const Rect.fromLTWH(0, 0, 420, 96));
      expect(pixels(stroke(b, doc: selected)), expected);
      final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(copy.dynamics!.wetPaint, isTrue);
      expect(pixels(stroke(copy)), expected);
      final edit = s.editLastStroke()!;
      expect(await edit.preview(), isTrue);
      expect(pixels(s), expected);
      edit.cancel();
      s.undo();
      expect(pixels(s), pixels(stripe()));
      s.redo();
      expect(pixels(s), expected);
    }
  });
  test(
    'speed alone does not refill paint, explicit speed dynamics still apply',
    () async {
      final b = await paintTip();
      expect(
        pixels(stroke(b, speed: 30)),
        pixels(stroke(b, speed: 2200, step: 5)),
      );
      b.dynamics!.values['speedOpacity'] = -.6;
      expect(
        pixels(stroke(b, speed: 30)),
        isNot(pixels(stroke(b, speed: 2200))),
      );
    },
  );
  testWidgets(
    'live stylus carries pigment through the editor and undoes cleanly',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(stripe());
      final Sketch s = view.paper.widget.doc;
      final b = await t.runAsync(paintTip);
      s
        ..tool = DrawingTool.pen
        ..libraryBrush = b!
        ..size = 20
        ..color = 0xffff0000;
      final pen = await t.startGesture(
        view.screen(20, 48),
        kind: PointerDeviceKind.stylus,
      );
      for (int i = 1; i <= 15; i++) {
        await pen.moveTo(view.screen(20 + i * 10.0, 48));
        await t.pump(const Duration(milliseconds: 16));
      }
      await pen.up();
      await t.pump();
      expect(s.read(128, 48) & 255, greaterThan(0));
      s.undo();
      expect(s.read(128, 48), 0);
      await view.close();
    },
  );
}
