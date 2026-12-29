import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/vector_objects.dart';
import 'package:ink_lab/vector_source.dart';

VectorSource _paths(String content) => VectorSource.importSvg(
  '<svg viewBox="0 0 200 200">$content</svg>',
  const Size(200, 200),
);

const _square = '<rect x="10" y="10" width="60" height="60" fill="#124461"/>';
const _line =
    '<path d="M30 40 L155 40" stroke="#4a6" stroke-width="6" fill="none"/>';
const _curve =
    '<path d="M0 120 C50 40 150 40 200 120" fill="none" stroke="#f30" stroke-width="4"/>';
const _donut =
    '<path d="M10 10H100V100H10Z M30 30H80V80H30Z" fill="#f00" fill-rule="evenodd"/>';
PixelSelection _pick(double x, double y, [double side = 1]) =>
    PixelSelection.rectangle(Rect.fromLTWH(x, y, side, side));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a sparse eraser sweep intersects whole fills, curves and hairlines between events', () {
    final source = _paths(
      _square +
          _line +
          _curve +
          '<path d="M0 170H200" fill="none" stroke="#abc" stroke-width="0.1"/>',
    );
    expect(sweptPaths(source, const [Offset(63, 0), Offset(63, 195)], .25), {
      0,
      1,
      2,
      3,
    });
    expect(
      sweptPaths(source, const [Offset(0, 171), Offset(200, 171)], .9),
      isEmpty,
    );
    expect(sweptPaths(source, const [Offset(0, 171), Offset(200, 171)], 1), {
      3,
    });
    expect(sweptPaths(source, const [Offset(100, 42)], 1), {1});
    expect(sweptPaths(source, const [Offset(100, 42), Offset(100, 42)], 1), {
      1,
    });
    expect(
      sweptPaths(source, const [
        Offset(11, 20),
        Offset(51, 20),
        Offset(11, 20),
      ], 2),
      {0},
    );
    expect(sweptPaths(source, const [], 4), isEmpty);
    expect(
      sweptPaths(_paths(_donut), const [Offset(45, 60), Offset(60, 60)], 8),
      isEmpty,
    );
    expect(
      sweptPaths(_paths(_donut), const [Offset(45, 60), Offset(74, 60)], 8),
      {0},
    );
  });

  test('transparent channels do not obscure underlying shapes', () {
    final source = _paths(
      _square +
          '<path d="M10 10H80V70H10Z" fill="#f00" fill-opacity="0" stroke="#123" stroke-opacity="0.5" stroke-width="8"/>' +
          '<path d="M10 16H180" stroke="#000" stroke-opacity="0" stroke-width="12" fill="none"/>',
    );
    expect(hitPath(source, const Offset(20, 16)), 0);
    expect(hitPath(source, const Offset(120, 16)), isNull);
    expect(hitPath(source, const Offset(80, 55)), 1);
    expect(selectedPaths(source, _pick(35, 40)), {0});
    expect(selectedPaths(source, _pick(78, 40)), {1});
  });

  test(
    'frontmost painted path wins, empty areas and fill holes pass through',
    () {
      final source = _paths(_square + _line + _donut);
      expect(hitPath(source, const Offset(12, 12)), 2);
      expect(hitPath(source, const Offset(36, 40)), 1);
      expect(hitPath(source, const Offset(45, 45)), 0);
      expect(hitPath(source, const Offset(73, 50)), isNull);
      expect(hitPath(source, const Offset(73, 50), tolerance: 7.1), 2);
      expect(hitPath(source, const Offset(130, 44)), isNull);
      expect(hitPath(source, const Offset(130, 44), tolerance: 1.1), 1);
      expect(hitPath(source, const Offset(157.7, 40)), 1);
      expect(hitPath(source, const Offset(157.7, 42.7)), isNull);
      expect(hitPath(source, const Offset(100.1, 12)), isNull);
      final ring = _paths(_donut);
      expect(selectedPaths(ring, _pick(33, 33)), isEmpty);
      expect(selectedPaths(ring, _pick(29, 29, 3)), {0});
      expect(pathBounds(ring, {}), isNull);
    },
  );

  test(
    'selection honours holes, sparse masks and stroke width at a crossing',
    () {
      final source = _paths(_square + _line);
      final hole = _pick(
        0,
        0,
        180,
      ).combined(_pick(8, 8, 66), SelectionOperation.subtract);
      expect(selectedPaths(source, hole), {1});
      expect(selectedPaths(source, _pick(72, 42.8)), {1});
      expect(selectedPaths(source, _pick(73, 43.2)), isEmpty);
      expect(selectedPaths(source, _pick(39, 40)), {0, 1});
      expect(selectedPaths(source, _pick(72, 10, 0)), isEmpty);
      expect(selectedPaths(source, null), {0, 1});
      expect(
        selectedPaths(
          source,
          PixelSelection.coverage([
            const Rect.fromLTWH(72, 72, 8, 7),
            const Rect.fromLTWH(4, 2, 1, 2),
          ]),
        ),
        isEmpty,
      );
      expect(
        selectedPaths(
          source,
          PixelSelection.coverage([
            const Rect.fromLTWH(140, 41, 1, 2),
            const Rect.fromLTWH(4, 2, 1, 2),
          ]),
        ),
        {1},
      );
      expect(pathBounds(source, {1}), const Rect.fromLTRB(27, 37, 158, 43));
      expect(pathBounds(source, {0, 1}), source.bounds);
    },
  );

  test(
    'long thin lines, multiple subpaths and close segments require no raster',
    () {
      final source = _paths(
        '<path d="M-999999 90L999999 90 M0 100 L30 100 L30 180 Z M50 190L150 190" fill="none" stroke="#abc" stroke-width=".125"/>',
      );
      expect(hitPath(source, const Offset(25.759, 90.035)), 0);
      expect(hitPath(source, const Offset(25.759, 90.101)), isNull);
      expect(selectedPaths(source, _pick(32, 90)), {0});
      expect(hitPath(source, const Offset(15, 140)), 0);
      expect(hitPath(source, const Offset(25, 145)), isNull);
      expect(hitPath(source, const Offset(25, 155)), isNull);
      expect(pathBounds(source, {0})!.left, lessThan(-999999));
    },
  );

  test('cubic hits use the curve, not its control polygon or its hull', () {
    final source = _paths(_curve);
    final tester = VectorHitTester(source);
    expect(tester.hit(const Offset(100, 60)), 0);
    expect(tester.hit(const Offset(100, 41)), isNull);
    expect(tester.hit(const Offset(100, 81)), isNull);
    expect(
      selectedPaths(
        source,
        PixelSelection.ellipse(const Rect.fromLTWH(97, 59, 6, 1)),
      ),
      {0},
    );
    expect(selectedPaths(source, _pick(99, 67)), isEmpty);
    expect(selectedPaths(source, _pick(99, 61.75)), {0});
  });

  test('copy and delete preserve stacking, identity of untouched geometry and handles', () {
    final source = _paths(_square + _line + _curve);
    final before = source.frame().marks.map((m) => m.svg()).toList();
    final subset = copyPaths(source, {2, 0})!;
    expect(subset.frame().marks.map((m) => m.svg()), [before[0], before[2]]);
    expect(removePaths(source, {1})!.metadata, subset.metadata);
    expect(removePaths(source, {0, 1, 2}), isNull);
    expect(removePaths(source, {}), same(source));
    expect(copyPaths(source, {}), isNull);
    final pose = PixelTransform(
      center: const Offset(40, 100),
      degrees: 37,
      scale: 1.5,
      scaleX: 2,
      scaleY: 2,
      flipX: true,
      offset: const Offset(17, 9),
    );
    final next = transformPaths(source, {2}, pose);
    final m = next.frame().marks;
    expect(m.first.svg(), before.first);
    expect(m[1].svg(), before[1]);
    expect(m.last.commands, ['M', 'C']);
    expect(m.last.points, source.frame().marks.last.points.map(pose.forward));
    expect(m.last.width, 12);
    expect(VectorSource.read(next.metadata)!.metadata, next.metadata);
    expect(source.frame().marks.map((m) => m.svg()), before);
    expect(
      () => transformPaths(source, {
        1,
      }, PixelTransform(center: Offset.zero, scaleY: 2)),
      throwsArgumentError,
    );
  });
}
