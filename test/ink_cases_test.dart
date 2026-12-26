import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_cases.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';

LibraryBrush _custom(String name, int i) => LibraryBrush.fromPackage(
  paintPresets().first.package()
    ..['name'] = name
    ..['id'] = 'user-$i'
    ..['shapeOrigin'] = 'Embedded',
);

Sketch _paint(InkCase c, InkMode mode) {
  final doc = Sketch(width: c.width, height: c.height)
    ..inkMode = mode
    ..tool = DrawingTool.pen
    ..libraryBrush = c.brush
    ..size = c.size.toDouble()
    ..color = c.color;
  for (final (i, p) in c.points.indexed) {
    doc.strokeSpeed = p.speed;
    if (i == 0) {
      doc.start(p.point, p.pressure, p.tilt, p.direction, colorSeed: c.seed);
    } else {
      doc.extend(p.point, p.pressure, p.tilt, p.direction);
    }
  }
  expect(doc.finish(), isTrue, reason: c.id);
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'phase cases use a fixed native fallback and anonymous installed Wet Mix',
    () {
      final local = _custom('Private Wet Mix name', 17);
      final builtin = inkPhaseCases([]);
      final jobs = inkPhaseCases([local]);
      expect(builtin[1].id, 'native-oil');
      expect(jobs[1].id, 'installed-wet');
      expect(phaseLabel(jobs[1].id), 'Installed Wet Mix');
      expect(identical(jobs[1].brush, local), isFalse);
      expect(jobs.map((c) => c.size), [512, 512, 2048]);
      for (final job in jobs) {
        expect(job.zoom, 1);
        expect(job.points, builtin.first.points);
        expect(job.points.length, 8 * 30);
        for (int i = 0; i < 8; i++) {
          expect(job.points[i * 30].micros, i * 31 * 16000);
          expect(job.points[i * 30 + 29].micros, (i * 31 + 29) * 16000);
        }
      }
    },
  );
  test('empty installs exercise wet, dual and cached dry rendering', () {
    final cases = inkCases([], stress: false);
    expect(cases.length, inInclusiveRange(6, 8));
    expect(cases.map((c) => c.size), containsAll([16, 96, 512, 65536]));
    expect(
      cases.any((c) => c.brush.independentMask && c.brush.secondary != null),
      isTrue,
    );
    expect(cases.any((c) => c.brush.dynamics!.wetPaint), isTrue);
    expect(cases.any((c) => c.zoom > 1 && c.rotation != 0), isTrue);
    for (final c in cases) {
      final baseline = _paint(c, InkMode.baseline);
      final cached = _paint(c, InkMode.throughput);
      expect(cached.usedShapeRows, c.id.startsWith('texture-'), reason: c.id);
      for (int y = 0; y < c.height; y++) {
        for (int x = 0; x < c.width; x++) {
          if (cached.read(x, y) != baseline.read(x, y))
            fail('${c.id}: different pixel at $x,$y');
        }
      }
    }
  });

  test(
    'repeatable relative times and coordinates remain inside the rotated view',
    () {
      final cases = inkCases([], stress: true);
      final repeated = inkCases([], stress: true);
      expect(cases.map((c) => c.id).toSet(), hasLength(cases.length));
      expect(cases.any((c) => c.points.length > 9), isTrue);
      for (final (index, c) in cases.indexed) {
        final again = repeated[index];
        expect(c.id, again.id);
        expect(c.brush.package(), again.brush.package());
        expect(c.points, again.points);
        expect(c.color, again.color);
        expect(c.seed, again.seed);
        expect(c.points.first.micros, 0);
        expect(c.points.first.speed, 0);
        expect(c.points.map((p) => p.pressure).toSet().length, greaterThan(3));
        expect(c.points.map((p) => p.tilt).toSet().length, greaterThan(3));
        var last = -1;
        for (final p in c.points) {
          expect(p.micros, greaterThan(last));
          last = p.micros;
          expect(p.pressure, inInclusiveRange(0, 1));
          expect(p.direction.isFinite, isTrue);
          if (last > 0) expect(p.speed, greaterThan(0));
          final u = (p.point - Offset(c.width / 2, c.height / 2)) * c.zoom;
          final cos = math.cos(c.rotation), sin = math.sin(c.rotation);
          expect((u.dx * cos - u.dy * sin).abs(), lessThan(c.width / 2));
          expect((u.dy * cos + u.dx * sin).abs(), lessThan(c.height / 2));
        }
      }
    },
  );

  test(
    'named examples are only selected and installed components stay isolated',
    () {
      final pair = _custom('My own texture', 11)
        ..secondary = _custom('Custom mask', 12)
        ..independentMask = true;
      final brushes = [
        pair,
        _custom('Paper Daisy', 1)..spacing = .29,
        _custom('Light Pen', 2)..flow = .36,
        _custom('WHEATGRASS', 3)..hardness = .07,
        for (int i = 30; i < 80; i++) _custom('Wash $i', i),
      ];
      final before = brushes.map((b) => b.package()).toList();
      final quick = inkCases(brushes, stress: false);
      expect(quick.length, 8);
      for (final original in brushes.skip(1).take(3)) {
        final chosen = quick.singleWhere((c) => c.brush.id == original.id);
        expect(chosen.brush, isNot(same(original)));
        expect(chosen.brush.package(), original.package());
      }
      final active = _custom('Unsaved settings', 45)..flow = .123;
      final longer = inkCases(brushes, active: active, stress: true);
      expect(longer.length, lessThanOrEqualTo(23));
      expect(
        longer.where((c) => c.brush.id == active.id).first.brush.flow,
        .123,
      );
      final copies = longer.where((c) => c.brush.id == pair.id).toList();
      expect(copies.length, 2);
      copies.first.brush.secondary!.flow = .1;
      copies.first.brush.dynamics!.values['charge'] = .002;
      expect(copies.last.brush.package(), pair.package());
      expect(brushes.map((b) => b.package()).toList(), before);
    },
  );

  test(
    'active custom stamp and generic imports are usable without the stock set',
    () {
      final active = _custom('Custom pastel', 9)..spacing = .25;
      final local = _custom('Other pen', 9);
      final generic = _custom('Unnamed set', 15);
      final continuous = _custom('Line', 16)..separateStamps = false;
      final cases = inkCases(
        [local, generic, continuous],
        stress: false,
        active: active,
      );
      expect(
        cases.singleWhere((c) => c.brush.id == active.id).brush.package(),
        active.package(),
      );
      expect(cases.any((c) => c.brush.id == generic.id), isTrue);
      expect(cases.any((c) => c.brush.id == continuous.id), isFalse);
    },
  );
}
