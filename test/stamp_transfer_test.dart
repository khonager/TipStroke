import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

import 'stamp_color_test.dart' show spectrum;
import 'studio_texture_test.dart' show pixels;

Sketch run(LibraryBrush b, {bool underpaint = false}) {
  final s = Sketch(width: 200, height: 100)
    ..tool = DrawingTool.pen
    ..size = 36
    ..color = 0xff0000ff
    ..retainLastStroke = true;
  if (underpaint) {
    s.start(const Offset(24, 50), 1, 0, 0);
    s.finish();
  }
  s.libraryBrush = b;
  s.color = 0xffff0000;
  s.size = 36;
  s.start(const Offset(24, 50), .45, .2, 0);
  for (int x = 25; x < 170; x++) {
    s.strokeSpeed = x * 10.0;
    s.extend(Offset(x.toDouble(), 50), .45, .2, 0);
  }
  s.finish();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'transfer modes change buildup and replay across tile boundaries',
    () async {
      final b = await spectrum()
        ..flow = .28
        ..spacing = .14
        ..dynamics = StampDynamics({});
      final alpha = <int>{};
      for (final mode in LibraryBrush.transfers) {
        b.transfer = mode;
        final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
        expect(copy.transfer, mode);
        final s = run(copy);
        alpha.add(s.read(132, 50) >>> 24);
        final before = pixels(s);
        final edit = s.editLastStroke()!;
        expect(await edit.preview(), true);
        expect(pixels(s), before);
        edit.cancel();
      }
      expect(alpha.length, greaterThanOrEqualTo(5));
    },
  );
  test(
    'wet pigment crosses the source edge, replay and undo keep it local',
    () async {
      final b = await spectrum()
        ..flow = .7
        ..spacing = .1
        ..transfer = 'Intense blending'
        ..dynamics = StampDynamics({
          'pull': .9,
          'dilution': .35,
          'grade': .2,
          'charge': .5,
          'attack': .25,
          'wetEdge': .2,
          'burnEdge': .2,
        });
      final s = run(b, underpaint: true);
      expect(s.read(45, 50) & 255, greaterThan(0));
      final before = pixels(s);
      expect(
        pixels(
          run(
            decodeBrushFile(encodeBrushFile([b])).brushes.single,
            underpaint: true,
          ),
        ),
        before,
      );
      final edit = s.editLastStroke()!;
      expect(await edit.preview(), true);
      expect(pixels(s), before);
      edit.cancel();
      s.undo();
      expect(s.read(132, 50), 0);
      s.redo();
      expect(pixels(s), before);
    },
  );
  test(
    'startup, speed and tilt respond without disappearing on stationary input',
    () {
      final motion = StampDynamics({
        'entryLength': 2,
        'taperWidth': 1,
        'taperAlpha': .5,
        'speedOpacity': 1,
        'speedGrowth': .5,
        'leanOpacity': .6,
      });
      dynamic dab(double x, double speed, double tilt) =>
          motion.dab(1, 30, x, 0, 0xffff0000, speed: speed, tilt: tilt);
      final tap = dab(0, 0, 0);
      expect(tap.opacity, greaterThan(0));
      expect(dab(80, 0, 0).size, greaterThan(tap.size));
      expect(dab(80, 2300, 0).opacity, greaterThan(dab(80, 0, 0).opacity));
      expect(dab(80, 2300, 1).opacity, greaterThan(dab(80, 2300, 0).opacity));
    },
  );
}
