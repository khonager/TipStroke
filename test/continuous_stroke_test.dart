import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';

LibraryBrush tip(String id) => LibraryBrush.parse(
  File('assets/brushes/android_presets.json').readAsStringSync(),
).singleWhere((b) => b.id == id);

Sketch page(LibraryBrush brush) => Sketch(width: 384, height: 128)
  ..tool = DrawingTool.pen
  ..libraryBrush = brush
  ..size = 96
  ..strokeSpeed = 3600;

List<int> pixels(Sketch doc) => [
  for (int y = 0; y < doc.height; y++)
    for (int x = 0; x < doc.width; x++) doc.read(x, y),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fast airbrush has one falloff across input samples and tile seams', () {
    final brush = tip('airbrush-v1')
      ..opacity = 1
      ..speedTaper = 1
      ..spacing = 2;
    final doc = page(brush);
    doc.start(const Offset(20.5, 64.5), 1, 0, 0);
    for (final x in [57.5, 101.5, 214.5, 333.5]) {
      doc.extend(Offset(x, 64.5), 1, 0, 0);
    }
    doc.finish();
    // At full taper the radius is 96 * .35 / 2. Compare against
    // the ideal radial falloff at every pixel between the two caps.
    const r = 16.8;
    for (int offset = 0; offset <= 18; offset++) {
      final f = ((1 - offset / r) / (1 - brush.hardness)).clamp(0, 1);
      final expected = (255 * f * f * (r + .5 - offset).clamp(0, 1)).round();
      expect(
        [for (int x = 20; x <= 333; x++) doc.read(x, 64 + offset) >>> 24],
        everyElement(expected),
        reason: 'row $offset',
      );
    }
  });

  test('line coverage is independent of sample density and stored spacing', () {
    for (final id in [
      'ink-v1',
      'airbrush-v1',
      'hard-airbrush-v1',
      'jetpack-round-v1',
    ]) {
      final brush = tip(id)
        ..opacity = .62
        ..speedTaper = 1;
      Sketch stroke(int count, double spacing) {
        brush.spacing = spacing;
        final doc = page(brush);
        doc.start(const Offset(26.5, 64.5), .8, 0, 0);
        for (int i = 1; i <= count; i++) {
          doc.extend(Offset(26.5 + 320 * i / count, 64.5), .8, 0, 0);
        }
        doc.finish();
        return doc;
      }

      final sparse = stroke(1, 2);
      expect(pixels(sparse), pixels(stroke(80, .02)), reason: id);
      final alpha = (255 * brush.opacityAt(.8)).round();
      expect(
        [for (int x = 27; x <= 346; x++) sparse.read(x, 64) >>> 24],
        everyElement(alpha),
        reason: id,
      );
    }
  });

  test(
    'pressure changes width and opacity continuously without enabling stamps',
    () {
      final b = tip('jetpack-round-v1')
        ..spacing = 2
        ..minWidth = .1
        ..minOpacity = .2
        ..opacity = 1
        ..widthExponent = 1
        ..opacityExponent = 1;
      expect(b.usesStamps, isFalse);
      final doc = page(b);
      doc.start(const Offset(32.5, 64.5), 0, 0, 0);
      doc.extend(const Offset(352.5, 64.5), 1, 0, 0);
      doc.finish();
      for (int i = 0; i <= 320; i++) {
        final alpha = doc.read(32 + i, 64) >>> 24;
        expect(
          (alpha - (255 * (.2 + .8 * i / 320)).round()).abs(),
          lessThanOrEqualTo(1),
        );
      }
      expect(doc.read(80, 84), 0);
      expect(doc.read(280, 84), isNot(0));
    },
  );

  test('tapered round silhouette agrees with densely sampled centers', () {
    final b = tip('jetpack-round-v1')
      ..minWidth = .1
      ..widthExponent = 1
      ..opacity = 1
      ..minOpacity = 1;
    final doc = page(b);
    const a = Offset(63.5, 28.5), z = Offset(287.5, 80.5);
    doc.start(a, 0, 0, 0);
    doc.extend(z, 1, 0, 0);
    doc.finish();
    for (int x = 60; x <= 300; x += 9) {
      double closest(int y) {
        var distance = double.infinity;
        for (int j = 0; j <= 2048; j++) {
          final t = j / 2048, radius = 48 * (.1 + .9 * t);
          final dx = x + .5 - (a.dx + (z.dx - a.dx) * t),
              dy = y + .5 - (a.dy + (z.dy - a.dy) * t);
          distance = math.min(distance, math.sqrt(dx * dx + dy * dy) - radius);
        }
        return distance;
      }

      for (int y = 0; y < 128; y += 3) {
        final expected = (255 * (.5 - closest(y)).clamp(0, 1)).round();
        expect(
          (expected - (doc.read(x, y) >>> 24)).abs(),
          lessThanOrEqualTo(1),
          reason: '$x,$y',
        );
      }
    }
  });

  test(
    'separate marks require intent and survive preference and file round trips',
    () {
      for (final id in [
        'ink-v1',
        'pencil-v1',
        'airbrush-v1',
        'jetpack-round-v1',
      ]) {
        final b = tip(id)..spacing = 2;
        if (b.configurableInk) b.inkTexture = 'SOFT';
        for (final separate in [false, true, false]) {
          b.separateStamps = separate;
          final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
          expect(copy.usesStamps, separate);
          final restored = tip(id)..restore(copy.preferences());
          expect(restored.usesStamps, separate);
          final doc = page(restored);
          doc.start(const Offset(32.5, 64.5), 1, 0, 0);
          doc.extend(const Offset(352.5, 64.5), 1, 0, 0);
          doc.finish();
          expect(doc.read(128, 64) == 0, separate, reason: id);
          expect(doc.read(224, 64), isNot(0));
        }
      }
      for (final id in [
        'jetpack-stamp-v1',
        'jetpack-soft-v1',
        'manga-dots-10-v1',
      ]) {
        expect(tip(id).usesStamps, isTrue);
      }
    },
  );

  test(
    'changing width, tilt and speed replays exactly over existing paint',
    () async {
      final b = tip('jetpack-round-v1')
        ..tiltSize = 1
        ..minWidth = .05
        ..opacity = .48
        ..speedTaper = 1;
      final doc = page(b)..retainLastStroke = true;
      doc.start(const Offset(160, 20), 1, 0, 0);
      doc.extend(const Offset(160, 122), 1, 0, 0);
      doc.finish();
      final before = pixels(doc);
      doc.color = 0xff4deb67;
      doc.start(const Offset(30, 40), 1, 0, 0);
      doc.strokeSpeed = 400;
      doc.extend(const Offset(144, 64), .8, .34, 0);
      doc.changeTipSize(24);
      doc.strokeSpeed = 2900;
      doc.extend(const Offset(340, 92), .45, .05, 0);
      doc.finish();
      final after = pixels(doc);
      expect(after, isNot(before));
      final edit = doc.editLastStroke()!;
      expect(await edit.preview(), isTrue);
      expect(pixels(doc), after);
      edit.cancel();
      doc.undo();
      expect(pixels(doc), before);
      doc.redo();
      expect(pixels(doc), after);
    },
  );

  test(
    'selection and mirror copies clip consistently, cancellation restores both',
    () {
      final doc = page(tip('airbrush-v1'));
      doc.aids.mirrorCopies = 2;
      doc.region = PixelSelection.rectangle(
        const Rect.fromLTRB(40, 0, 344, 128),
      );
      doc.start(const Offset(-15, 64), 1, 0, 0);
      doc.extend(const Offset(90, 64), 1, 0, 0);
      expect(doc.read(39, 64), 0);
      expect(doc.read(344, 64), 0);
      expect(doc.read(40, 64), isNot(0));
      expect(doc.read(343, 64), doc.read(40, 64));
      doc.cancel();
      expect(pixels(doc), everyElement(0));
    },
  );
}
