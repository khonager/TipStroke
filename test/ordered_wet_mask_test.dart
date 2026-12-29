import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (label, dual, round) in [
    ('sparse visits to a dense mask', true, false),
    ('unit-grid wet paint', false, false),
    ('feathered wet interiors', false, true),
  ]) {
    test(
      'ordered $label survives clipping, turns and repeated visits',
      () async {
        final worker = OrderedInk();
        addTearDown(worker.stop);
        final tip = paintPresets()[dual || round ? 0 : 1];
        if (dual) {
          tip
            ..hardness = 1
            ..minWidth = 1
            ..aspect = .85
            ..angle = .17
            ..secondary = await roundStamp(9, .11)
            ..independentMask = true
            ..combineMode = 20;
          tip.secondary!.dynamics!.values.addAll({
            'opacityJitter': .25,
            'scatter': .16,
          });
        }
        final input = [
          for (final (i, x) in [
            18.0,
            92.0,
            221.0,
            302.0,
            183.0,
            17.0,
            106.0,
            -33.0,
          ].indexed)
            (
              point: Offset(x, 75.0 + i * 12),
              pressure: .52 + i * .05,
              tilt: .23,
              direction: .1,
              speed: 102.0 + i * 20,
              micros: i * 8100,
            ),
        ];
        final doc = Sketch(width: 320, height: 178)..inkMode = InkMode.viewport;
        final ref = Sketch(width: 320, height: 178);
        final stages = [pixels(ref)];
        // Cross both worker limits, then revisit partially painted rims.
        for (final (size, spacing) in [
          (151.0, .16),
          (196.0, .043),
          (512.0, .12),
          if (round) (65536.0, .16),
        ]) {
          if (round) {
            tip
              ..angle = .67
              ..aspect = size == 512 ? 1 : .34
              ..hardness = size == 196 ? .33 : .78;
          }
          tip
            ..spacing = spacing
            ..smoothShape = size != 196;
          final first = input.first;
          for (final paper in [doc, ref]) {
            paper
              ..tool = DrawingTool.pen
              ..libraryBrush = LibraryBrush.fromPackage(tip.package())
              ..size = size
              ..tipOpacity = .84
              ..color = size == 196 ? 0xff2385af : 0xffb64d27
              ..strokeSpeed = first.speed
              ..start(
                first.point,
                first.pressure,
                first.tilt,
                first.direction,
                colorSeed: 91,
                deadline: paper == doc ? () => true : null,
              );
          }
          for (final p in input.skip(1)) {
            ref
              ..strokeSpeed = p.speed
              ..extend(p.point, p.pressure, p.tilt, p.direction);
          }
          expect(ref.finish(), isTrue);
          stages.add(pixels(ref));
          final result = Completer<bool>();
          expect(worker.submit(doc, input, result.complete), isTrue);
          expect(await result.future, isTrue);
          expect(doc.finish(), isTrue);
          expect(pixels(doc), stages.last);
        }
        expect(worker.completed, round ? 4 : 3);
        expect(worker.fallbacks, 0);
        for (final stage in stages.reversed.skip(1)) {
          doc.undo();
          expect(pixels(doc), stage);
        }
        for (final stage in stages.skip(1)) {
          doc.redo();
          expect(pixels(doc), stage);
        }
      },
    );
  }
}
