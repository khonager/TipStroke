import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/world/paint_patch.dart';
import 'package:ink_lab/world/paint_stream.dart';

const side = Sketch.tileSize;
typedef Cell = (int, int);
typedef Cells = Map<Cell, Uint32List>;
const offset = Offset(-10240.25, 12808.75);

WorldStroke path(
  List<Offset> points, {
  double width = 52,
  String media = 'wash',
  int seed = 986,
}) => WorldStroke(
  brush: paintPresets().singleWhere((v) => v.id == 'paint-$media-v1'),
  color: 0xecf92716,
  opacity: .83,
  width: width,
  seed: seed,
  samples: [
    for (final (i, p) in points.indexed)
      (
        point: p,
        pressure: i % 6 == 4 ? 0.0 : 1 - (i % 4) * .16,
        tilt: i % 5 * .12,
        direction: i * .3,
        speed: i % 4 * 12.5,
        micros: 7325 * i,
      ),
  ],
);
Cells background(Offset p) {
  final x = (p.dx / side).floor(), y = (p.dy / side).floor();
  return {
    (x, y): Uint32List.fromList([
      for (int i = 0; i < Sketch.tilePixels; i++)
        i % 9 == 0
            ? 0xffef9204
            : i % 5 == 1
            ? 0x5016fae2
            : 0xff125af9,
    ]),
    (x - 1, y - 1): Uint32List(Sketch.tilePixels)
      ..fillRange(0, Sketch.tilePixels, 0x7564f162),
  };
}

class Transaction {
  Transaction(this.source);
  final Cells source;
  final Cells staged = {};
  final read = <Cell>{};
  int writes = 0;
  Uint32List? previous(int x, int y) => staged[(x, y)] ?? source[(x, y)];
  Future<Uint32List?> frozen(int x, int y) async {
    read.add((x, y));
    return source[(x, y)];
  }

  Future<Uint32List?> latest(int x, int y) async => previous(x, y);
  Future<void> stage(int x, int y, Uint32List tile) async {
    writes++;
    staged[(x, y)] = tile;
  }

  Future<void> run(WorldStroke contact, {int? lease, void Function()? check}) =>
      lease == null
      ? streamWorldStroke(
          contact,
          readTile: frozen,
          readStaged: latest,
          writeTile: stage,
          check: check,
        )
      : streamWashForTest(
          contact,
          readTile: frozen,
          readStaged: latest,
          writeTile: stage,
          lease: lease,
          check: check,
        );
}

void compareTile(Uint32List? a, Uint32List? b, Cell key) {
  if (identical(a, b)) return;
  for (var i = 0; i < Sketch.tilePixels; i++) {
    if ((a?[i] ?? 0) != (b?[i] ?? 0)) {
      fail(
        'Tile $key pixel $i expected ${(a?[i] ?? 0).toRadixString(16)} got ${(b?[i] ?? 0).toRadixString(16)}',
      );
    }
  }
}

// Native renderer is the oracle even when the bounding box is larger than
// the original 256-tile contiguous scratch. Compare all touched and blank
// cells, including hidden RGB at zero opacity.
void matchNative(WorldStroke stroke, Transaction txn) {
  final r = stroke.bounds;
  final a = r.left ~/ side, b = r.top ~/ side;
  final sketch =
      Sketch.forTipPreview(
          width: r.width.toInt(),
          height: r.height.toInt(),
          documentPixelsPerSample: 1,
          documentOrigin: r.topLeft,
        )
        ..inkMode = InkMode.baseline
        ..tool = DrawingTool.pen
        ..libraryBrush = stroke.brush
        ..color = stroke.color
        ..size = stroke.width
        ..tipOpacity = stroke.opacity;
  sketch.tips.useScreenSize = false;
  sketch.addImportedTiles(0, {
    for (final e in txn.source.entries)
      if (r.contains(
        Offset(e.key.$1 * side.toDouble(), e.key.$2 * side.toDouble()),
      ))
        (e.key.$2 - b) * sketch.columns + (e.key.$1 - a): e.value,
  });
  for (final (i, p) in stroke.samples.indexed) {
    sketch.strokeSpeed = p.speed;
    if (i == 0) {
      sketch.start(
        p.point - r.topLeft,
        p.pressure,
        p.tilt,
        p.direction,
        colorSeed: stroke.seed,
      );
    } else {
      sketch.extend(p.point - r.topLeft, p.pressure, p.tilt, p.direction);
    }
  }
  sketch.finish();
  for (int i = 0; i < sketch.tileCount; i++) {
    final x = a + i % sketch.columns, y = b + i ~/ sketch.columns;
    compareTile(sketch.rawPaintTile(i, 0), txn.previous(x, y), (x, y));
  }
  for (final (x, y) in txn.staged.keys) {
    expect(
      r.contains(Offset(x * side.toDouble(), y * side.toDouble())),
      isTrue,
    );
  }
}

void main() {
  test('private continuation tracks the native reservoir source', () {
    String reservoir(String file) =>
        File(file)
            .readAsStringSync()
            .split('class _PaintReservoir {')
            .last
            .trim();
    expect(
      reservoir('lib/world/paint_stream.dart'),
      reservoir('lib/wet_paint.dart'),
    );
  });
  test(
    'signed ordinary Wash and bristle contacts still use exact Sketch pixels',
    () async {
      for (final tip in ['wash', 'flat-bristle']) {
        final s = path([
          offset,
          offset + const Offset(250, 120),
          offset - const Offset(112, -78),
        ], media: tip);
        final t = Transaction(background(offset));
        expect(s.fitsPatch, isTrue);
        await t.run(s);
        matchNative(s, t);
        expect(t.writes, isPositive);
      }
    },
  );
  test('continuation preserves pre-stroke pigment and self-overlap across lease splits', () async {
    final points = [
      offset,
      offset,
      offset + const Offset(425.12, 384.75),
      offset,
      offset - const Offset(73, 42.2),
      offset + const Offset(103, 172),
    ];
    for (final width in [5.0, 48.5, 131.0]) {
      final s = path(points, width: width);
      final source = background(offset);
      final t = Transaction(source);
      await t.run(s, lease: 6);
      expect(t.writes, greaterThan(t.staged.length));
      matchNative(s, t);
      for (final e in background(offset).entries) {
        compareTile(e.value, source[e.key], e.key);
      }
    }
  });
  test('one diagonal contact across a large sparse square matches all native tiles', () async {
    final s = path([
      for (int i = 0; i <= 100; i++)
        offset + Offset(i * 73.2, i * 69 + math.sin(i) * 95),
    ], width: 72);
    final t = Transaction({
      ...background(offset),
      ...background(s.samples[56].point),
    });
    expect(s.fitsPatch, isFalse);
    await t.run(s);
    matchNative(s, t);
    final dense = (s.bounds.width ~/ side) * (s.bounds.height ~/ side);
    expect(t.read.length, lessThan(dense ~/ 8));
    print(
      'WET_DIAGONAL nativeCells=$dense reads=${t.read.length} changed=${t.staged.length} writes=${t.writes}',
    );
  });
  test('one wide Wash splits inside a dab, preserving reservoir at each strip boundary', () async {
    final s = path([offset, offset + const Offset(525, 95)], width: 680);
    final t = Transaction(background(offset));
    await t.run(s, lease: 12);
    matchNative(s, t);
  });
  test('2048px overlapping Wash dabs match native across more than 256 bounding cells', () async {
    final s = path([offset, offset + const Offset(420, 28)], width: 2048);
    final t = Transaction(background(offset));
    expect(s.fitsPatch, isFalse);
    await t.run(s);
    matchNative(s, t);
    expect(t.writes, greaterThan(t.staged.length));
    print('WET_2048 changed=${t.staged.length} writes=${t.writes}');
  });
  test('32k contact beyond the former limit matches two lease sizes and cancellation is observed', () async {
    final s = path([
      for (int i = 0; i <= 320; i++)
        offset + Offset(i * 100, 38 * math.sin(i * .5)),
    ], width: 42);
    final source = <Cell, Uint32List>{
      for (int i = 0; i < 320; i += 23) ...background(s.samples[i].point),
    };
    final a = Transaction(source), b = Transaction(source);
    final watch = Stopwatch()..start();
    await a.run(s);
    watch.stop();
    expect(a.staged.keys.map((p) => p.$1).toSet().length, greaterThan(230));
    await b.run(s, lease: 16);
    expect(b.staged.keys.toSet(), a.staged.keys.toSet());
    for (final entry in a.staged.entries)
      compareTile(entry.value, b.staged[entry.key], entry.key);
    final c = Transaction(source);
    await expectLater(
      c.run(
        s,
        check: () {
          if (c.writes > 3) throw StateError('cancelled');
        },
      ),
      throwsStateError,
    );
    expect(c.writes, 4);
    expect(c.read.length, lessThan(a.read.length));
    print(
      'WET_32K elapsedMs=${watch.elapsedMilliseconds} reads=${a.read.length} changed=${a.staged.length} writes=${a.writes}',
    );
  });
  test('extreme signed tile coordinates and one-row strip splits retain exact pigment', () async {
    const remote = Offset(-4294967296.0, 4294967296.0);
    final s = path([
      remote,
      remote + const Offset(.01, .01),
      remote + const Offset(3, -2),
    ], width: 5);
    final t = Transaction(background(remote));
    await t.run(s, lease: 1);
    expect(t.writes, greaterThan(t.staged.length));
    matchNative(s, t);
  });
  test(
    'a modified Wash cannot masquerade as a supported continuation',
    () async {
      final s = path([offset, offset + const Offset(13537, 9251)]);
      final altered = WorldStroke(
        brush: s.brush..hardness = .03,
        samples: s.samples,
        seed: s.seed,
        color: s.color,
        width: s.width,
      );
      final txn = Transaction({});
      await expectLater(txn.run(altered), throwsUnsupportedError);
      expect(txn.read, isEmpty);
      expect(txn.writes, isZero);
    },
  );
  test('oversize unsupported media fail before reading or staging', () async {
    final s = path([
      offset,
      offset + const Offset(13920, 5111),
    ], media: 'flat-bristle');
    final t = Transaction(background(offset));
    await expectLater(t.run(s), throwsUnsupportedError);
    expect(t.read, isEmpty);
    expect(t.staged, isEmpty);
  });
}
