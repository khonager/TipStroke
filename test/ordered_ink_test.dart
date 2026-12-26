import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_cases.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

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
  for (final variant in ['wet', 'dual', 'darken', 'multiply', 'additive']) {
    test(
      'ordered $variant contacts preserve pixels, history and replay',
      () async {
        final tip = paintPresets().first;
        if (variant == 'dual' || variant == 'darken' || variant == 'multiply') {
          final dual = inkCases(
            [],
            stress: false,
          ).firstWhere((c) => c.id == 'dual-96').brush;
          tip
            ..secondary = dual.secondary!
            ..independentMask = true;
          if (variant != 'dual') {
            tip.combineMode = variant == 'darken' ? 19 : 1;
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
