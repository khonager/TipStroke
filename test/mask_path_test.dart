import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

import 'stamp_color_test.dart' show spectrum;
import 'studio_texture_test.dart' show pixels;

Future<LibraryBrush> roundStamp(double size, double spacing) async =>
    await spectrum()
      ..dynamics = StampDynamics({})
      ..shape = 'ROUND'
      ..grainType = 'NONE'
      ..aspect = 1
      ..hardness = 1
      ..opacity = 1
      ..flow = 1
      ..size = size
      ..spacing = spacing;

Sketch line(
  LibraryBrush b, {
  int step = 1,
  double pressure = 1,
  double speed = 0,
  int seed = 13,
}) {
  final s = Sketch(width: 200, height: 64)
    ..retainLastStroke = true
    ..tool = DrawingTool.pen
    ..libraryBrush = b
    ..size = 20
    ..strokeSpeed = speed;
  s.start(const Offset(20, 32), pressure, 0, 0, colorSeed: seed);
  for (int x = 20 + step; x <= 180; x += step) {
    s.strokeSpeed = speed;
    s.extend(Offset(x.toDouble(), 32), pressure, 0, 0);
  }
  s.finish();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'mask spacing places marks every 24 px across input and tile boundaries',
    () async {
      final b = await roundStamp(20, .1)
        ..secondary = await roundStamp(12, 2)
        ..combineMode = 1
        ..independentMask = true;
      final s = line(b);
      for (int x = 20; x < 170; x += 24) {
        expect(s.read(x, 32), isNonZero, reason: 'center $x');
        expect(s.read(x + 12, 32), 0, reason: 'gap $x');
      }
      final a = pixels(s);
      expect(pixels(line(b, step: 160)), a);
      final edit = s.editLastStroke()!;
      expect(await edit.preview(), true);
      expect(pixels(s), a);
      edit.cancel();
      s.undo();
      expect(s.tiles, isEmpty);
      s.redo();
      expect(pixels(s), a);
      final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(pixels(line(copy)), a);
      copy.secondary!.spacing = .5;
      expect(line(copy).read(32, 32), isNonZero);
      b.independentMask = false;
      final legacy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(legacy.independentMask, isFalse);
      expect(line(legacy).read(32, 32), isNonZero);
    },
  );
  test(
    'secondary scatter, strength and combination affect coverage independently',
    () async {
      final b = await roundStamp(20, .1)
        ..secondary = await roundStamp(12, 2)
        ..combineMode = 1
        ..independentMask = true;
      final a = pixels(line(b));
      b.secondary!.dynamics = StampDynamics({'scatter': .7, 'count': 3});
      expect(pixels(line(b)), isNot(a));
      b.secondary!.dynamics = StampDynamics({});
      b.combineMode = 7;
      final cut = line(b);
      expect(cut.read(20, 32), 0);
      expect(cut.read(32, 32), isNonZero);
      b.secondary!.flow = 0;
      expect(line(b).read(20, 32), isNonZero);
    },
  );
}
