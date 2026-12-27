import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_cases.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';

import 'shape_rows_test.dart'
    show matchPixels, sampleStroke, shapeFixture, surface;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'magnified dry paint matches Standard through pauses and replay',
    () async {
      final tip = await shapeFixture(41);
      final doc = surface(tip, InkMode.viewport)..retainLastStroke = true;
      final ref = surface(tip, InkMode.baseline);
      for (final size in [96, 512, 2048, 65536]) {
        tip.grainOnCanvas = size != 512;
        for (final s in [ref, doc]) {
          s.color = size == 2048 ? 0xffd29922 : 0xff1439b9;
          sampleStroke(s, size, split: s == doc);
        }
        expect(ref.usedShapeRows, isFalse);
        expect(doc.usedShapeRows, isFalse);
        matchPixels(ref, doc);
      }
      final edit = doc.editLastStroke()!;
      expect(await edit.preview(), isTrue);
      matchPixels(ref, doc);
      edit.cancel();
      doc.undo();
      ref.undo();
      matchPixels(ref, doc);
      doc.redo();
      ref.redo();
      matchPixels(ref, doc);
    },
  );

  test(
    'leased magnified stamps preserve grain contrast, reflection and replay',
    () async {
      final worker = OrderedInk();
      addTearDown(worker.stop);
      for (final size in [512, 2048, 65536]) {
        final tip = await shapeFixture(31)
          ..smoothGrain = size == 512
          ..grainOnCanvas = size == 2048;
        tip.dynamics!
          ..flipX = true
          ..flipY = true
          ..values.addAll({
            'grainContrast': .41,
            'grainBrightness': -.12,
            'grainVariation': .3,
          });
        final ref = surface(tip, InkMode.baseline);
        final doc = surface(tip, InkMode.viewport)..retainLastStroke = true;
        final input = [
          for (final (i, x) in [-13.0, 120.0, 265.0].indexed)
            (
              point: Offset(x, 212.3),
              pressure: .68 + i * .12,
              tilt: .31,
              direction: -.2,
              speed: i * 83.0,
              micros: i * 8100,
            ),
        ];
        final p = input.first;
        for (final s in [ref, doc]) {
          s
            ..size = size.toDouble()
            ..strokeSpeed = p.speed
            ..start(
              p.point,
              p.pressure,
              p.tilt,
              p.direction,
              colorSeed: 227,
              deadline: s == doc ? () => true : null,
            );
        }
        for (final q in input.skip(1)) {
          ref
            ..strokeSpeed = q.speed
            ..extend(q.point, q.pressure, q.tilt, q.direction);
        }
        expect(ref.finish(), isTrue);
        final result = Completer<bool>();
        expect(worker.submit(doc, input, result.complete), isTrue);
        expect(await result.future, isTrue);
        expect(doc.finish(), isTrue);
        matchPixels(ref, doc);
        final edit = doc.editLastStroke()!;
        expect(await edit.preview(), isTrue);
        matchPixels(ref, doc);
        edit.cancel();
      }
      expect(worker.completed, 3);
    },
  );

  test(
    'eight ordered large texture contacts match Standard at each lift',
    () async {
      final job = inkPhaseCases([]).singleWhere((c) => c.id == 'large-texture');
      final worker = OrderedInk();
      addTearDown(worker.stop);
      Sketch paper(InkMode mode) => Sketch(width: job.width, height: job.height)
        ..inkMode = mode
        ..retainLastStroke = true
        ..tool = DrawingTool.pen
        ..libraryBrush = job.brush
        ..size = job.size.toDouble()
        ..color = job.color;
      final ref = paper(InkMode.baseline), doc = paper(InkMode.viewport);
      for (int i = 0; i < job.points.length; i += 30) {
        final input = job.points.sublist(i, i + 30), first = input.first;
        for (final s in [ref, doc]) {
          s
            ..strokeSpeed = first.speed
            ..start(
              first.point,
              first.pressure,
              first.tilt,
              first.direction,
              colorSeed: job.seed,
              canvasScale: .75,
              deadline: s == doc ? () => true : null,
            );
        }
        for (final p in input.skip(1)) {
          ref
            ..strokeSpeed = p.speed
            ..extend(p.point, p.pressure, p.tilt, p.direction);
        }
        expect(ref.finish(), isTrue);
        final result = Completer<bool>();
        expect(worker.submit(doc, input, result.complete), isTrue);
        expect(await result.future, isTrue);
        expect(doc.finish(), isTrue);
        matchPixels(ref, doc);
      }
      expect(worker.completed, 8);
      expect(worker.fallbacks, 0);
      expect(doc.undoCount, 8);
      doc.undo();
      ref.undo();
      matchPixels(ref, doc);
      doc.redo();
      ref.redo();
      matchPixels(ref, doc);
    },
  );
}
