import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_cases.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;

// Cross the second tile row and include a subpixel move rejected by extend.
final _points = [
  for (final (i, x) in [18.0, 92.0, 92.01, 139.5, 221.0, 302.0].indexed)
    (
      point: Offset(x, i == 2 ? 124 : 122 + 2.0 * i),
      pressure: .54 + .08 * i,
      tilt: .05 * i,
      direction: -.1 * i,
      speed: 70.0 + 33 * i,
      micros: i * 8100,
    ),
];

Sketch _paper(LibraryBrush tip, {bool large = false}) {
  final doc = Sketch(width: large ? 6145 : 320, height: large ? 129 : 178)
    ..inkMode = InkMode.viewport
    ..retainLastStroke = true
    ..tool = DrawingTool.pen
    ..libraryBrush = LibraryBrush.fromPackage(tip.package())
    ..tipOpacity = .84
    ..size = large ? 65536 : 68;
  doc.tips.useScreenSize = true;
  return doc;
}

void _begin(Sketch doc) {
  final p = _points.first;
  doc
    ..strokeSpeed = p.speed
    ..start(
      p.point,
      p.pressure,
      p.tilt,
      p.direction,
      canvasScale: 1.25,
      deadline: () => true,
    );
  expect(doc.hasPendingStamps || doc.awaitingBearing, isTrue);
}

void _serial(Sketch doc, List<RevealPoint> input) {
  if (doc.hasPendingStamps) doc.resumeStamps();
  for (final p in input.skip(1)) {
    doc
      ..strokeSpeed = p.speed
      ..extend(p.point, p.pressure, p.tilt, p.direction);
  }
  expect(doc.finish(), isTrue);
}

Future<bool> _submit(OrderedInk worker, Sketch doc, List<RevealPoint> input) {
  final result = Completer<bool>();
  expect(worker.submit(doc, input, result.complete), isTrue);
  expect(worker.busy, isTrue);
  return result.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final variant in ['wet', 'dual', 'darken', 'multiply', 'hard mix', 'additive']) {
    test(
      'ordered $variant contacts preserve pixels, history and replay',
      () async {
        final tip = paintPresets().first;
        if (const {'dual', 'darken', 'multiply', 'hard mix'}.contains(variant)) {
          final dual = inkCases(
            [],
            stress: false,
          ).firstWhere((c) => c.id == 'dual-96').brush;
          tip
            ..secondary = dual.secondary!
            ..independentMask = true;
          if (variant != 'dual') {
            tip.combineMode = switch (variant) {
              'darken' => 19,
              'hard mix' => 20,
              _ => 1,
            };
            tip.secondary!
              ..flow = 1
              ..size = 13;
          }
        } else if (variant == 'additive') {
          tip
            ..dynamics = StampDynamics({'sizeJitter': .12})
            ..stampBlend = LayerBlendMode.add
            ..linearEmission = true;
          expect(tip.emitsLinearLight, isTrue);
        }
        final doc = _paper(tip), ref = _paper(tip);
        // Cross existing paint in both rows, including a second lease packet.
        for (final paper in [doc, ref]) {
          paper.addImportedTiles(0, {
            for (int k = 0; k < paper.tileCount; k++)
              k: Uint32List.fromList([
                for (int j = 0; j < Sketch.tilePixels; j++)
                  if (j % Sketch.tileSize < 36) 0xa00e866b else 0,
              ]),
          });
        }
        final original = pixels(doc);
        final firstTile = doc.rawPaintTile(0, 0);
        final worker = OrderedInk();
        addTearDown(worker.stop);
        final stages = <List<int>>[];
        for (final color in [0xff243bce, 0xffd92216]) {
          doc.color = ref.color = color;
          _begin(ref);
          _serial(ref, _points);
          stages.add(pixels(ref));
          _begin(doc);
          final before = doc.undoToken;
          expect(await _submit(worker, doc, _points), isTrue);
          expect(doc.undoToken, same(before));
          if (stages.length == 1) {
            expect(
              doc.snapshotForDisk().layers.first.tiles[0],
              same(firstTile),
            );
          }
          expect(doc.finish(), isTrue);
          expect(doc.undoCount, stages.length);
          expect(doc.editableStrokeCount, stages.length);
          expect(pixels(doc), stages.last);
          final mark = InkReplay.last(doc, doc.contactId, doc.artworkRevision)!;
          expect(mark.seed, ref.guideSeed);
          expect(mark.count, _points.length - 1);
          final replay = mark.scratch(InkMode.baseline);
          final p = mark.accepted.first;
          replay
            ..strokeSpeed = p.speed
            ..start(
              p.point,
              p.pressure,
              p.tilt,
              p.direction,
              colorSeed: mark.seed,
            );
          _serial(replay, mark.accepted.toList());
          final result = mark.measure(replay);
          expect(result.changed, greaterThan(0));
          expect(result.different, 0);
        }
        expect(worker.completed, 2);
        expect(worker.sent, greaterThan(4));
        expect(worker.reused, greaterThan(0));
        expect(worker.fallbacks, 0);
        final edit = doc.editLastStroke()!;
        expect(await edit.preview(), isTrue);
        expect(pixels(doc), stages.last);
        edit.cancel();
        doc.undo();
        expect(pixels(doc), stages.first);
        doc.undo();
        expect(doc.rawPaintTile(0, 0), same(firstTile));
        expect(pixels(doc), original);
        for (final expected in stages) {
          doc.redo();
          expect(pixels(doc), expected);
        }
      },
    );
  }

  for (final trial in [false, true]) {
  test('wet Hard Mix spans retain rims, grain holes and old pigment (mask trial $trial)', () async {
    final worker = OrderedInk();
    final groups = <int>[];
    if (trial) {
      worker.onTimeline = (_) {};
      worker.onMaskTrial = groups.add;
    }
    addTearDown(worker.stop);
    final tip = paintPresets().first
      ..hardness = 1
      ..minWidth = .93
      ..aspect = .72
      ..angle = .31
      ..secondary = await roundStamp(9, .11)
      ..independentMask = true
      ..combineMode = 20
      ..grainDepth = .9
      ..grainScale = 41
      ..grainOnCanvas = false
      ..smoothGrain = false;
    tip.dynamics!.values.addAll({
      'grainBrightness': .75,
      'grainContrast': -.1,
      'grainOffset': .5,
      'grainTurn': .26,
      'sizeJitter': .13,
    });
    tip.secondary!.dynamics!.values.addAll({
      'opacityJitter': .15,
      'scatter': .08,
    });
    final doc = _paper(tip), ref = _paper(tip);
    for (final paper in [doc, ref]) {
      paper.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)..fillRange(0, 8192, 0x831439c1),
        1: Uint32List(Sketch.tilePixels)..fillRange(4096, 14336, 0xffd16952),
      });
    }
    final stages = [pixels(ref)];
    // First a neutral Multiply texture. A single dark texel in the
    // replacement then makes the unabridged sampler necessary. The long
    // third path crosses the 32-generation prefix on untextured paint.
    for (final (low, size) in [(90, 311.0), (0, 233.0), (90, 107.0)]) {
      setBrushSource(tip, (
        width: 2,
        height: 2,
        coverage: Uint8List.fromList([low, 113, 204, 252]),
      ), grain: true);
      if (size == 107) tip.grainType = 'NONE';
      for (final paper in [doc, ref]) {
        paper
          ..libraryBrush = LibraryBrush.fromPackage(tip.package())
          ..size = size
          ..color = low == 0 ? 0xff2bb927 : 0xffb32548;
      }
      _begin(ref);
      _serial(ref, _points);
      stages.add(pixels(ref));
      _begin(doc);
      expect(await _submit(worker, doc, _points), isTrue);
      expect(doc.finish(), isTrue);
      expect(pixels(doc), stages.last);
    }
    expect(worker.completed, 3);
    expect(worker.fallbacks, 0);
    for (var i = 2; i >= 0; i--) {
      doc.undo();
      expect(pixels(doc), stages[i]);
    }
    for (final stage in stages.skip(1)) {
      doc.redo();
      expect(pixels(doc), stage);
    }
    if (trial) expect(groups, contains(greaterThan(0)));
  });
  }

  for (final mode in [1, 19, 20]) {
    test(
      'fixed grains preserve secondary history across eviction in mode $mode',
      () async {
        // Doubling each axis and repeating each texel preserves nearest
        // sampling at the same period while forcing the general sampler.
        Future<LibraryBrush> grid(bool secondary, int scale) async {
          final b = await roundStamp(secondary ? 49 : 64, secondary ? .15 : .08)
            ..grainScale = 8
            ..grainDepth = 1
            ..smoothGrain = false
            ..grainOnCanvas = true
            ..minWidth = .88;
          final n = 8 * scale;
          setBrushSource(b, (
            width: n,
            height: n,
            coverage: Uint8List.fromList(
              List.generate(n * n, (i) {
                final x = i % n ~/ scale, y = i ~/ n ~/ scale;
                if (secondary) return [0, 86, 255, 192][(x + 3 * y) % 4];
                return (x + y) % 3 == 0 ? 255 : 0;
              }),
            ),
          ), grain: true);
          return b;
        }

        Future<Sketch> target(int scale, int width, int height) async {
          final brush = await grid(false, scale)
            ..secondary = await grid(true, scale)
            ..independentMask = true
            ..combineMode = mode;
          brush.studio.buildUp = true;
          return Sketch(width: width, height: height)
            ..tool = DrawingTool.pen
            ..inkMode = InkMode.viewport
            ..libraryBrush = brush
            ..size = 440
            ..retainLastStroke = true;
        }

        final worker = OrderedInk();
        addTearDown(worker.stop);
        for (final (width, height) in [(320, 178), (640, 512)]) {
          final doc = await target(1, width, height),
              ref = await target(2, width, height);
          final controls = [
            ..._points,
            for (final (i, x) in [511.0, 572.0, 232.0, 42.0].indexed)
              (
                point: Offset(x, i.isEven ? 375.0 : 132.0),
                pressure: .77,
                tilt: .25,
                direction: .12,
                speed: 432.0,
                micros: 63000 + i * 13000,
              ),
          ];
          _begin(ref);
          _serial(ref, controls);
          _begin(doc);
          expect(await _submit(worker, doc, controls), true);
          expect(doc.finish(), true);
          final expected = pixels(ref);
          expect(expected.any((p) => p != 0), true);
          expect(pixels(doc), expected);
          if (width > 320) expect(worker.peakTiles, greaterThan(12));
          doc.undo();
          expect(doc.tiles, isEmpty);
          doc.redo();
          expect(pixels(doc), expected);
        }
        expect(worker.completed, 2);
        expect(worker.fallbacks, 0);
      },
    );
  }

  test(
    '98 planned tiles fall back with the original tap still pending',
    () async {
      final worker = OrderedInk();
      addTearDown(worker.stop);
      final doc = _paper(paintPresets().first, large: true);
      _begin(doc);
      final tap = [_points.first];
      expect(await _submit(worker, doc, tap), isFalse);
      expect(worker.fallbacks, 1);
      expect(worker.received, 0);
      expect(doc.undoCount, 0);
      expect(doc.tiles, isEmpty);
      expect(doc.hasPendingStamps, isTrue);
      _serial(doc, tap);
      expect(doc.tiles.length, 98);
      doc.undo();
      expect(doc.tiles, isEmpty);
    },
  );

  test('stop, cancel and invalidation never publish stale work', () async {
    final worker = OrderedInk();
    addTearDown(worker.stop);
    final doc = _paper(paintPresets().first);
    _begin(doc);
    expect(
      worker.submit(doc, _points, (_) => fail('stopped job replied')),
      isTrue,
    );
    worker.stop();
    doc.cancel();
    for (final invalidate in [
      () => doc.cancel(),
      () => doc.tool = DrawingTool.eraser,
      () => doc.generation++,
    ]) {
      doc.tool = DrawingTool.pen;
      _begin(doc);
      final result = _submit(worker, doc, _points);
      invalidate();
      expect(await result, isFalse);
      expect(doc.tiles, isEmpty);
      expect(doc.undoCount, 0);
      doc.cancel();
    }
  });

  test(
    'memory pressure interrupts a job and leaves it ready to resume locally',
    () async {
      final worker = OrderedInk();
      addTearDown(worker.stop);
      final doc = _paper(paintPresets().first);
      _begin(doc);
      final result = _submit(worker, doc, _points);
      doc.reportMemoryPressure();
      expect(await result, isFalse);
      expect(doc.tiles, isEmpty);
      expect(doc.hasPendingStamps, isTrue);
      expect(worker.submit(doc, _points, (_) => fail('not admitted')), isFalse);
      expect(worker.busy, isFalse);
      _serial(doc, _points);
      expect(doc.undoCount, 1);
      final ref = _paper(paintPresets().first);
      _begin(ref);
      _serial(ref, _points);
      expect(pixels(doc), pixels(ref));
    },
  );
}
