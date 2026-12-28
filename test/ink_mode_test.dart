import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/app_accents.dart' show AppAccents;
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/processing_trail.dart';
import 'package:ink_lab/sketch.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;
import 'wet_paint_test.dart' show paintTip, stripe;

RevealPoint sample(double x, double pressure) => (
  point: Offset(x, 48),
  pressure: pressure,
  tilt: .3,
  direction: .2,
  speed: x * 3,
  micros: x.toInt(),
);

Future<Uint8List> overlay(WidgetTester t, ProcessingTrail trail) async {
  final recorder = ui.PictureRecorder();
  trail.paint(ui.Canvas(recorder), 1);
  final picture = recorder.endRecording();
  return (await t.runAsync(() async {
    final image = await picture.toImage(420, 96);
    final data = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    return data;
  }))!;
}

void main() {
  testWidgets(
    'frame first submits feedback before raster, cancel or fence is final',
    (t) async {
      final tip = (await t.runAsync(paintTip))!;
      final first = sample(80, .7);
      Sketch setup() => stripe(blue: 0)
        ..libraryBrush = tip
        ..size = 72;
      final trail = ProcessingTrail(() {});
      final doc = setup()..inkMode = InkMode.frame;
      void contact() {
        doc.strokeSpeed = first.speed;
        trail.contact(
          doc,
          first,
          (limit) => doc.start(
            first.point,
            first.pressure,
            first.tilt,
            first.direction,
            colorSeed: 5,
            deadline: limit,
          ),
        );
        expect(doc.hasPendingStamps, isTrue);
        expect(doc.tiles, isEmpty);
      }

      contact();
      expect((await overlay(t, trail)).any((x) => x != 0), isTrue);
      doc.cancel();
      await t.pump();
      expect(doc.tiles, isEmpty);
      expect(trail.pending, isFalse);
      contact();
      final next = sample(220, .64);
      trail.add(doc, next);
      trail.release(() {
        doc.finish();
      });
      expect(doc.tiles, isEmpty);
      trail.finish();
      expect(doc.undoCount, 1);
      await t.pump();
      final ref = setup()
        ..strokeSpeed = first.speed
        ..start(
          first.point,
          first.pressure,
          first.tilt,
          first.direction,
          colorSeed: 5,
        )
        ..strokeSpeed = next.speed
        ..extend(next.point, next.pressure, next.tilt, next.direction)
        ..finish();
      expect(pixels(doc), pixels(ref));
      expect((await overlay(t, trail)).every((x) => x == 0), isTrue);
    },
  );

  testWidgets(
    'color trace is pressure sensitive, clipped and absent from paint and history',
    (t) async {
      final tip = (await t.runAsync(paintTip))!..minWidth = .1;
      final doc = stripe(blue: 0)
        ..inkMode = InkMode.preview
        ..libraryBrush = tip
        ..color = 0xff00ff00
        ..size = 56
        ..selection = const ui.Rect.fromLTWH(20, 0, 290, 96)
        ..start(const Offset(42, 48), .25, 0, 0);
      doc.inkMode = InkMode.baseline;
      expect(doc.inkMode, InkMode.preview);
      final original = pixels(doc);
      final trail = ProcessingTrail(() {}, budgetMicros: 0)
        ..add(doc, sample(110, .25))
        ..add(doc, sample(255, 1))
        ..add(doc, sample(370, 1));
      final data = await overlay(t, trail);
      int alpha(int x, int y) => data[4 * (420 * y + x) + 3];
      expect(alpha(110, 48), greaterThan(0));
      expect(alpha(110, 58), 0);
      expect(alpha(255, 58), greaterThan(0));
      expect(alpha(330, 48), 0);
      expect(pixels(doc), original);
      expect(doc.undoCount, 0);
      expect(doc.read(255, 48), 0);
      doc.cancel();
      expect((await overlay(t, trail)).every((x) => x == 0), true);
      doc.inkMode = InkMode.sliced;
      expect(doc.inkMode, InkMode.sliced);
      doc.start(const Offset(22, 22), 1, 0, 0);
      expect((await overlay(t, trail)).every((x) => x == 0), true);
      await t.pump();
      expect(trail.pending, false);
      doc.cancel();
      expect(pixels(doc).every((p) => p == 0), true);
    },
  );

  testWidgets(
    'independent guide reaches raw input without painting or joining strokes',
    (t) async {
      final tip = (await t.runAsync(paintTip))!;
      final doc = stripe(blue: 0)
        ..libraryBrush = tip
        ..size = 512;
      final trail = ProcessingTrail(() {});
      final start = sample(40, 1);
      trail.contact(doc, start, (deadline) {
        doc.start(start.point, 1, .3, .2, deadline: deadline);
      });
      expect(trail.add(doc, sample(100, 1)), isFalse);
      final next = FollowingStroke(1, sample(240, 1));
      next.samples.add(sample(290, 1));
      trail.following.add(next);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      trail.paint(canvas, 1, includeGuide: false);
      expect(trail.paintGuide(canvas, doc, 1, const Offset(370, 48)), isTrue);
      final picture = recorder.endRecording();
      final bytes = (await t.runAsync(() async {
        final image = await picture.toImage(420, 96);
        final data = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        picture.dispose();
        return data;
      }))!;
      int alpha(int x, int y) => bytes[4 * (420 * y + x) + 3];
      expect(alpha(65, 48), greaterThan(0));
      expect(alpha(170, 48), 0, reason: 'different contacts must not join');
      expect(
        alpha(340, 48),
        greaterThan(0),
        reason: 'raw tip leads filtered input',
      );
      expect(alpha(340, 50), 0);
      expect(doc.tiles, isEmpty);
      expect(doc.undoCount, 0);
      trail.discardFollowing();
      trail.clear();
      doc.cancel();
      await t.pump();
    },
  );

  testWidgets('restricted ink shows a single thin accent guide', (t) async {
    final tip = (await t.runAsync(paintTip))!;
    final doc = stripe()
      ..setAlphaLocked(0, true)
      ..color = 0xff00ff00
      ..inkMode = InkMode.preview
      ..libraryBrush = tip
      ..size = 72
      ..start(const Offset(42, 48), 1, 0, 0);
    expect(doc.canTraceInk, false);
    final original = pixels(doc);
    final trail = ProcessingTrail(() {}, budgetMicros: 0)
      ..add(doc, sample(290, 1));
    final data = await overlay(t, trail);
    // The line straddles two pixels. rawRgba stores premultiplied channels.
    const accent = AppAccents.canvasAccent;
    const i = 4 * (420 * 48 + 210);
    final alpha = data[i + 3];
    expect(alpha, greaterThan(0));
    expect(data[i], closeTo(accent.r * alpha, 2));
    expect(data[i + 1], closeTo(accent.g * alpha, 2));
    expect(data[i + 2], closeTo(accent.b * alpha, 2));
    expect(data[4 * (420 * 49 + 210) + 3], 0);
    expect(doc.color, 0xff00ff00);
    expect(pixels(doc), original);
    trail.clear();
    doc.cancel();
    await t.pump();
  });

  testWidgets(
    'all modes retain every sample of wet dual bursts, undo and replay',
    (t) async {
      final tip = (await t.runAsync(paintTip))!
        ..secondary = (await t.runAsync(() => roundStamp(15, .31)))!
        ..independentMask = true;
      tip.dynamics!.values.addAll({
        'speedSpacing': .1,
        'spacingJitter': .2,
        'wetVariation': .4,
      });
      Sketch setup(InkMode mode) => stripe()
        ..inkMode = mode
        ..libraryBrush = tip
        ..size = 21
        ..color = 0xffff4200
        ..start(const Offset(24, 48), .4, .3, 0, colorSeed: 7);
      final path = List.generate(
        48,
        (i) => sample(31 + i * 7.0, .3 + (i % 7) / 10),
      );
      final expected = setup(InkMode.baseline);
      for (final p in path) {
        expected
          ..strokeSpeed = p.speed
          ..extend(p.point, p.pressure, p.tilt, p.direction);
      }
      expected.finish();
      for (final mode in InkMode.values) {
        final doc = setup(mode);
        final trail = ProcessingTrail(() {}, budgetMicros: 0);
        for (final p in path) {
          trail.add(doc, p);
        }
        int commits = 0;
        trail.release(() {
          doc.finish();
          commits++;
        });
        await t.pump();
        trail.finish();
        await t.pump();
        expect(commits, 1);
        expect(trail.pending, false);
        expect((await overlay(t, trail)).every((v) => v == 0), true);
        expect(pixels(doc), pixels(expected));
        final edit = doc.editLastStroke()!;
        final preview = edit.preview();
        await t.pumpAndSettle();
        expect(await preview, true);
        expect(pixels(doc), pixels(expected));
        edit.cancel();
        doc.undo();
        expect(pixels(doc), pixels(stripe()));
        doc.redo();
        expect(pixels(doc), pixels(expected));
      }
    },
  );
}
