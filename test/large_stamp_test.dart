import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/processing_trail.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'large seeded texture resumes in place and preserves editable replay',
    () async {
      final tip = await texturedTip();
      for (final size in [16, 96, 512, 1024, 4096, 65536]) {
        Sketch draw(bool sliced) {
          final s = Sketch(width: 336, height: 232)
            ..sliceLargeStamps = sliced
            ..tool = DrawingTool.pen
            ..libraryBrush = tip
            ..size = size.toDouble()
            ..retainLastStroke = true;
          bool spent() => true;
          final deadline = sliced ? spent : null;
          s.start(
            const Offset(154, 120),
            1,
            .3,
            0,
            colorSeed: 13,
            deadline: deadline,
          );
          expect(s.hasPendingStamps, sliced && size >= 512);
          void drain() {
            int steps = 0;
            while (s.hasPendingStamps) {
              s.resumeStamps(deadline);
              expect(++steps, lessThan(3000));
            }
          }

          drain();
          s.extend(const Offset(226, 138), .7, .8, .4, deadline: deadline);
          drain();
          s.finish();
          return s;
        }

        final expected = pixels(draw(false)), s = draw(true);
        expect(pixels(s), expected, reason: '$size px');
        final edit = s.editLastStroke()!;
        expect(await edit.preview(), true);
        expect(pixels(s), expected);
        edit.cancel();
        s.undo();
        expect(pixels(s).every((v) => v == 0), true);
        s.redo();
        expect(pixels(s), expected);
      }
    },
  );
  test(
    'wet delayed dual with copies and count resumes once per pickup',
    () async {
      final tip = await paintTip()
        ..secondary = await roundStamp(16, .15)
        ..independentMask = true;
      tip.dynamics!
        ..followDirection = true
        ..pathRotation = .45
        ..values['count'] = 2;
      Sketch draw(bool sliced) {
        final s = Sketch(width: 330, height: 230)
          ..sliceLargeStamps = sliced
          ..tool = DrawingTool.pen
          ..size = 92
          ..color = 0xff0033cc
          ..start(const Offset(90, 100), 1, 0, 0)
          ..finish();
        s.aids.mirrorCopies = 2;
        s
          ..selection = const Rect.fromLTWH(14, 10, 292, 190)
          ..libraryBrush = tip
          ..color = 0xffff2211
          ..size = 590
          ..start(const Offset(72, 116), 1, .2, 0, colorSeed: 5);
        expect(s.awaitingBearing, true);
        s.extend(
          const Offset(258, 147),
          .8,
          .6,
          .4,
          deadline: sliced ? () => true : null,
        );
        expect(s.hasPendingStamps, sliced);
        var steps = 0;
        while (s.hasPendingStamps) {
          s.resumeStamps(() => true);
          expect(++steps, lessThan(500));
        }
        s.finish();
        return s;
      }

      final expected = pixels(draw(false));
      expect(expected.any((p) => ((p >> 16) & 255) > 0), true);
      expect(pixels(draw(true)), expected);
    },
  );
  test('cancel discards suspended tap and forced finish drains it', () async {
    final tip = await paintTip();
    tip.dynamics!
      ..followDirection = true
      ..pathRotation = 1;
    final s = Sketch(width: 360, height: 256)
      ..sliceLargeStamps = true
      ..tool = DrawingTool.pen
      ..libraryBrush = tip
      ..size = 2048;
    void tap() {
      s.start(const Offset(154, 120), 1, .3, 0, colorSeed: 13);
      s.stampTap(() => true);
      expect(s.hasPendingStamps, true);
    }

    tap();
    s.cancel();
    s.resumeStamps();
    expect(pixels(s).every((v) => v == 0), true);
    expect(s.undoCount, 0);
    tap();
    s.finish();
    final expected = pixels(s);
    expect(expected.every((v) => v != 0), true);
    s.undo();
    s
      ..start(const Offset(154, 120), 1, .3, 0, colorSeed: 13)
      ..finish();
    expect(pixels(s), expected);
  });
  testWidgets(
    'queued motion after suspended Add contact survives a command fence',
    (t) async {
      final tip = (await t.runAsync(texturedTip))!;
      tip
        ..linearEmission = true
        ..stampBlend = LayerBlendMode.add;
      tip.studio.buildUp = true;
      expect(tip.emitsLinearLight, true);
      Sketch create() => Sketch(width: 338, height: 230)
        ..sliceLargeStamps = true
        ..tool = DrawingTool.pen
        ..libraryBrush = tip
        ..size = 512
        ..color = 0xff32ce40;
      final s = create(), ref = create();
      final trail = ProcessingTrail(() {}, budgetMicros: 0);
      RevealPoint point(double x, double speed) => (
        point: Offset(x, 110),
        pressure: 1.0,
        tilt: .4,
        direction: .2,
        speed: speed,
        micros: x.toInt(),
      );
      final a = point(132, 0), b = point(186, 430);
      trail.contact(
        s,
        a,
        (deadline) => s.start(
          a.point,
          a.pressure,
          a.tilt,
          a.direction,
          colorSeed: 21,
          deadline: deadline,
        ),
      );
      expect(trail.sliced, true);
      trail.add(s, b);
      await t.pump();
      int commits = 0;
      trail.release(() {
        commits++;
        s.finish();
      });
      trail.finish();
      await t.pump();
      ref
        ..start(a.point, a.pressure, a.tilt, a.direction, colorSeed: 21)
        ..strokeSpeed = b.speed
        ..extend(b.point, b.pressure, b.tilt, b.direction)
        ..finish();
      expect(pixels(s), pixels(ref));
      expect(s.undoCount, 1);
      expect(commits, 1);
    },
  );
  testWidgets('editor releases a huge tap as one undoable stroke', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 768, height: 512));
    final Sketch s = view.paper.widget.doc;
    final tip = (await t.runAsync(paintTip))!;
    s
      ..sliceLargeStamps = true
      ..tool = DrawingTool.pen
      ..libraryBrush = tip
      ..size = 4096
      ..color = 0xff1144cc;
    for (final cancel in [true, false]) {
      final pen = await t.startGesture(
        view.screen(342, 229),
        kind: PointerDeviceKind.stylus,
      );
      if (cancel) {
        await pen.cancel();
      } else {
        await pen.up();
      }
      for (int i = 0; i < 160 && s.wetStroke; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      await t.pump();
      expect(s.wetStroke, false);
      expect(s.undoCount, cancel ? 0 : 1);
      if (!cancel) {
        expect(s.read(342, 229), isNot(0));
        s.undo();
      }
      expect(pixels(s).every((v) => v == 0), true);
    }
    await view.close();
  });
}
