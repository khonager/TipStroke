import 'dart:typed_data';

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
  test('Hard Mix reveals the byte from each earlier opaque visit', () async {
    // The opaque half advances the secondary. The grey half then reads it.
    // Standard resolves every visit. Interrupt the other path inside dabs.
    final mask = await roundStamp(84, .02)
      ..opacity = .059
      ..dynamics = StampDynamics({'opacityJitter': .16, 'scatter': .07});
    final primary = await roundStamp(74, .02)
      ..shape = 'IMAGE'
      ..angle = 0
      ..shapeWidth = 4
      ..shapeHeight = 1
      ..shapePixels = Uint8List.fromList([71, 135, 255, 255])
      ..smoothShape = false
      ..opacity = .056
      ..secondary = mask
      ..independentMask = true
      ..combineMode = 20;
    Sketch render(LibraryBrush tip, {bool eager = false, bool large = false}) {
      final s = Sketch(width: large ? 640 : 256, height: large ? 512 : 112)
        ..sliceLargeStamps = !eager
        ..tool = DrawingTool.pen
        ..libraryBrush = tip
        ..size = large ? 462 : 74;
      final deadline = eager ? null : () => true;
      final origin = large ? const Offset(200, 200) : Offset.zero;
      void drain() {
        while (s.hasPendingStamps) {
          s.resumeStamps(deadline);
        }
      }

      s.start(origin + const Offset(57, 56), 1, .17, 0,
          colorSeed: 2121, deadline: deadline);
      drain();
      // Pass bit 31, leave the journal, then return to the original blocks.
      s.extend(origin + const Offset(195, 59), .91, .22, .06, deadline: deadline);
      drain();
      s.extend(origin + const Offset(47, 49), .8, .16, .22, deadline: deadline);
      drain();
      s.finish();
      return s;
    }

    for (final build in [true, false]) {
      mask.studio.buildUp = build;
      mask.opacity = build ? .059 : .55;
      for (final interval in [.02, .16, .6]) {
        primary.spacing = interval;
        final expected = pixels(render(primary, eager: true));
        final copy = decodeBrushFile(encodeBrushFile([primary])).brushes.single;
        final result = render(copy);
        final actual = pixels(result);
        expect(actual, expected, reason: 'build $build, spacing $interval');
        result.undo();
        expect(pixels(result).every((v) => v == 0), isTrue);
        result.redo();
        expect(pixels(result), expected);
        copy.secondary!.opacity = 1;
        expect(pixels(render(copy)), isNot(actual));
      }
    }
    // More than 48 blocks forces FIFO reuse while visit bits are live.
    primary.spacing = .15;
    expect(pixels(render(primary, large: true)),
        pixels(render(primary, large: true, eager: true)));
  });

  test('recycling secondary tiles clears coverage and generations', () async {
    final tip = await roundStamp(64, .1)
      ..secondary = await roundStamp(30, 2)
      ..combineMode = 1
      ..independentMask = true;
    final s = Sketch(width: 4352, height: 64)
      ..tool = DrawingTool.pen
      ..libraryBrush = tip
      ..size = 64;
    s.start(const Offset(32, 32), 1, 0, 0);
    s.extend(const Offset(4300, 32), 1, 0, 0);
    s.finish();
    for (int x = 32; x < 4250; x += 60) {
      expect(s.read(x, 32), isNonZero, reason: 'mark at $x');
      expect(s.read(x + 30, 32), 0, reason: 'gap after $x');
    }
  });

  test('smooth secondary taps match the reference sampler at interior and clamped borders', () async {
    final mask = await roundStamp(12, 1)
      ..shape = 'IMAGE'
      ..shapeWidth = 4
      ..shapeHeight = 3
      ..shapePixels = Uint8List.fromList([
        0,
        0,
        31,
        80,
        0,
        0,
        0,
        249,
        200,
        16,
        128,
        255,
      ])
      ..smoothShape = true
      ..angle = 0;
    final b = await roundStamp(20, 1)
      ..secondary = mask
      ..independentMask = true
      ..combineMode = 1;
    final s = Sketch(width: 64, height: 64)
      ..tool = DrawingTool.pen
      ..libraryBrush = b
      ..size = 20;
    s.start(const Offset(32, 32), 1, 0, 0);
    s.finish();
    for (int y = 26; y < 38; y++)
      for (int x = 26; x < 38; x++) {
        final alpha = mask.shapeAt((x - 31.5) / 6, (y - 31.5) / 6);
        expect(
          s.read(x, y) >>> 24,
          closeTo((alpha * 255).round(), 1),
          reason: '$x,$y',
        );
      }
  });
  test(
    'seeded spacing responds to pressure and speed on either path',
    () async {
      final b = await roundStamp(20, 1.2);
      expect(line(b).read(44, 32), isNonZero);
      for (final key in ['pressureSpacing', 'speedSpacing']) {
        b.dynamics = StampDynamics({key: 1});
        final spaced = line(b, speed: 2500);
        expect(spaced.read(44, 32), 0);
        expect(spaced.read(68, 32), isNonZero);
      }
      b.dynamics = StampDynamics({'spacingJitter': .6});
      final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(pixels(line(copy)), pixels(line(b, step: 160)));
      expect(pixels(line(copy)), isNot(pixels(line(b, seed: 1))));
      final primary = await roundStamp(20, .1)
        ..secondary = copy
        ..combineMode = 1
        ..independentMask = true;
      final result = pixels(line(primary));
      copy.dynamics = StampDynamics({});
      expect(result, isNot(pixels(line(primary))));
    },
  );
  test(
    'release response only narrows and fades paint after pressure falls',
    () async {
      final b = await roundStamp(20, 2)
        ..minWidth = 1
        ..minOpacity = 1
        ..dynamics = StampDynamics({'releaseWidth': 1, 'releaseAlpha': 1});
      final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      final s = Sketch(width: 200, height: 64)
        ..tool = DrawingTool.pen
        ..libraryBrush = copy
        ..size = 20
        ..retainLastStroke = true;
      s.start(const Offset(20, 32), .25, 0, 0);
      s.extend(const Offset(60, 32), 1, 0, 0);
      s.extend(const Offset(100, 32), .25, 0, 0);
      s.finish();
      expect(s.read(20, 38), isNonZero);
      expect(s.read(100, 38), 0);
      expect(s.read(100, 32) >>> 24, inInclusiveRange(1, 100));
      final before = pixels(s);
      final edit = s.editLastStroke()!;
      expect(await edit.preview(), true);
      expect(pixels(s), before);
      edit.cancel();
    },
  );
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
