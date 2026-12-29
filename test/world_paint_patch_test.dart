import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/world/paint_patch.dart';

LibraryBrush _preset([String id = 'wash']) =>
    paintPresets().singleWhere((t) => t.id == 'paint-$id-v1');

RevealPoint _point(double x, double y, [int i = 0]) => (
  point: Offset(x, y),
  pressure: 1 - (i % 4) * .17,
  tilt: .13 * (i % 6),
  direction: .3 * i,
  micros: i * 9200,
  speed: .08 * (i % 5),
);

final _path = [
  for (int i = 0; i < 17; i++) _point(-241.5 + i * 27, (i % 5) * 11 - 21.25, i),
];

int _pigment(int x, int y) => x >= -182 && x < -117 && y >= -64 && y < 65
    ? (x < -151 ? 0xff1538ef : 0x802145ed)
    : 0;

int _clear(int x, int y) => 0;
typedef _Surface = int Function(int, int);

_Surface _replace(WorldPaintPatch patch, _Surface base) {
  final r = patch.bounds;
  return (x, y) => x >= r.left && y >= r.top && x < r.right && y < r.bottom
      ? patch.pixel(x, y)
      : base(x, y);
}

// Ordinary full Sketch, with origin translated by integral paper periods.
const _ox = -512, _oy = -256;
Sketch _reference() {
  final doc = Sketch(width: 1024, height: 512)
    ..inkMode = InkMode.baseline
    ..tool = DrawingTool.pen;
  doc.tips.useScreenSize = false;
  final background = <int, Uint32List>{};
  const side = Sketch.tileSize;
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      final pixel = _pigment(x + _ox, y + _oy);
      if (pixel == 0) continue;
      final tile = y ~/ side * doc.columns + x ~/ side;
      (background[tile] ??= Uint32List(
        Sketch.tilePixels,
      ))[y % side * side + x % side] = pixel;
    }
  }
  doc.addImportedTiles(0, background);
  return doc;
}

void _draw(Sketch doc, WorldStroke s, LibraryBrush original) {
  doc
    ..libraryBrush = original
    ..size = s.width
    ..tipOpacity = s.opacity
    ..color = s.color;
  for (int i = 0; i < s.samples.length; i++) {
    final p = s.samples[i];
    final pos = p.point.translate(-_ox.toDouble(), -_oy.toDouble());
    doc.strokeSpeed = p.speed;
    if (i == 0) {
      doc.start(pos, p.pressure, p.tilt, p.direction, colorSeed: s.seed);
    } else {
      doc.extend(pos, p.pressure, p.tilt, p.direction);
    }
  }
  doc.finish();
}

void _match(Sketch doc, _Surface actual) {
  int differing = 0;
  String? first;
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      final expected = doc.layerPixel(0, x, y);
      final observed = actual(x + _ox, y + _oy);
      if (expected == observed) continue;
      differing++;
      first ??=
          'at (${x + _ox},${y + _oy}) expected ${expected.toRadixString(16)}, got ${observed.toRadixString(16)}';
    }
  }
  expect(differing, 0, reason: first);
}

void main() {
  test('Wash crosses origin, picks up prior pigment and replaces exact layer bytes through undo and redo', () {
    final doc = _reference();
    final wash = WorldStroke(
      brush: _preset(),
      samples: _path,
      seed: 992,
      color: 0xffe21714,
      width: 96,
    );
    final a = wash.bake(backdrop: _pigment);
    expect(a.bounds.left, lessThan(-190));
    expect(a.bounds.right, greaterThan(170));
    expect(a.byteLength, a.bounds.width * a.bounds.height * 4);
    expect(a.pixel(a.bounds.right.toInt(), 0), 0);
    final first = _replace(a, _pigment);
    _draw(doc, wash, _preset());
    _match(doc, first);
    final dry = wash.bake(backdrop: _clear);
    expect([
      for (int x = -116; x < 0; x++) a.pixel(x, 0) != dry.pixel(x, 0),
    ], contains(true));

    final reverse = WorldStroke(
      brush: _preset(),
      samples: _path.reversed.toList(),
      seed: 43,
      color: 0xff20863a,
      width: 67,
      opacity: .67,
    );
    final b = reverse.bake(backdrop: first);
    final second = _replace(b, first);
    _draw(doc, reverse, _preset());
    _match(doc, second);
    doc.undo();
    _match(doc, first);
    doc.redo();
    _match(doc, second);
  });
  test('Real rotating flat bristles and a one-sample Wash stay inside padded footprint', () {
    for (final id in ['flat-bristle', 'wash']) {
      final s = WorldStroke(
        brush: _preset(id),
        samples: id == 'wash'
            ? [_point(-128.5, 0)]
            : [_point(-127.5, -32), _point(0, 72, 1), _point(130, 5, 2)],
        seed: 71,
        color: 0xff5d7810,
        width: 256,
      );
      final patch = s.bake(backdrop: _pigment);
      expect(patch.bounds.isEmpty, isFalse);
      expect(s.bounds.intersect(patch.bounds), patch.bounds);
      final doc = _reference();
      _draw(doc, s, _preset(id));
      _match(doc, _replace(patch, _pigment));
    }
  });
  test(
    'Snapshot survives source and tip edits, seed controls wet variation',
    () {
      final tip = _preset(), path = [..._path];
      WorldStroke make(int seed) => WorldStroke(
        brush: tip,
        samples: path,
        seed: seed,
        color: 0xff911800,
        width: 69,
      );
      final stroke = make(952), other = make(953);
      final a = stroke.bake(backdrop: _clear);
      path.clear();
      tip.opacity = .02;
      stroke.brush.opacity = .1;
      expect(stroke.samples, _path);
      expect(stroke.brush.opacity, 1);
      expect(stroke.samples.clear, throwsUnsupportedError);
      final b = stroke.bake(backdrop: _clear), c = other.bake(backdrop: _clear);
      expect(a.bounds, b.bounds);
      var differences = 0, seedDifferences = 0;
      for (int y = -90; y < 90; y++) {
        for (int x = -320; x < 320; x++) {
          if (a.pixel(x, y) != b.pixel(x, y)) differences++;
          if (a.pixel(x, y) != c.pixel(x, y)) seedDifferences++;
        }
      }
      expect(differences, 0);
      expect(seedDifferences, greaterThan(0));
    },
  );
  test('Zero opacity has no changed pixels; dual tips reject before reading pigment', () {
    WorldStroke stroke(LibraryBrush tip) => WorldStroke(
      brush: tip,
      samples: _path,
      seed: 42,
      color: 0xff010203,
      width: 38,
      opacity: 0,
    );
    final empty = stroke(_preset()).bake(backdrop: _pigment);
    expect(empty.bounds, Rect.zero);
    expect(empty.byteLength, 0);
    expect(empty.pixel(0, 0), 0);
    final dual = stroke(_preset()..secondary = _preset('flat-bristle'));
    expect(
      () => dual.bake(backdrop: (x, y) => fail('unsupported tip read pixels')),
      throwsUnsupportedError,
    );
  });
  test('Sparse far-away contacts keep signed coordinates; invalid or oversized strokes reject before sampling', () {
    final wash = _preset();
    WorldStroke make(double width, List<RevealPoint> samples) => WorldStroke(
      brush: wash,
      samples: samples,
      seed: 4,
      color: 0xff690568,
      width: width,
    );
    final remote = make(32, [_point(-1000000, 900000)]);
    final patch = remote.bake(backdrop: _clear);
    expect(patch.pixel(-1000000, 900000), isNonZero);
    expect(patch.byteLength, lessThan(64 * 64 * 4));
    expect(() => make(32, []), throwsArgumentError);
    expect(() => make(32, [_point(double.nan, 0)]), throwsArgumentError);
    for (final s in [
      make(65536, _path),
      make(80, [_point(0, 0), _point(2300, 2300)]),
      make(40, [_point(-99999, 0), _point(122, 1)]),
    ]) {
      expect(
        () => s.bake(backdrop: (x, y) => fail('sampled before scratch check')),
        throwsUnsupportedError,
      );
    }
  });
}
