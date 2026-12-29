import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/viewport_ink.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp;
import 'wet_paint_test.dart' show paintTip;
import 'studio_texture_test.dart' show pixels;

RevealPoint _point(double x, double y, double pressure, int i) => (
  point: Offset(x, y),
  pressure: pressure,
  tilt: .25,
  direction: .3,
  speed: i * 500.0,
  micros: i * 9000,
);
final _input = [
  _point(35, 77, .34, 0),
  _point(58, 103, .71, 1),
  _point(110, 127, .96, 2),
  _point(172, 63, .67, 3),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('viewport clips, snaps to the paper and caps temporary pixels only', () {
    for (final area in [
      const Rect.fromLTRB(101.4, 34.6, 1200, 1799),
      const Rect.fromLTWH(0, 0, 16384, 16384),
      const Rect.fromLTWH(22, 22, 71, 42),
    ]) {
      for (final occupied in [false, true]) {
        for (final density in [.02, .9, 2.0, 5.0]) {
          final grid = ViewportGrid.fit(area, density, occupied: occupied)!;
          expect(grid.step * density, greaterThanOrEqualTo(1));
          expect(grid.count, lessThanOrEqualTo(occupied ? 1 : 4));
          expect(grid.bounds.intersect(area), area);
          expect(grid.project(grid.origin), Offset.zero);
        }
      }
    }
    expect(ViewportGrid.fit(Rect.zero, 1, occupied: false), isNull);
    const view = Rect.fromLTWH(0, 0, 896, 640);
    expect(
      ViewportGrid.fit(view, 1, occupied: false, diameter: 65536)!.count,
      1,
    );
    expect(
      ViewportGrid.fit(view, 1, occupied: false, diameter: 1024)!.count,
      4,
    );
  });

  test('projected dabs preserve seeded stations, pressure and travel at different scales', () async {
    for (final name in ['texture', 'light', 'wet', 'dual']) {
      final tip = name == 'wet' ? await paintTip() : await texturedTip();
      if (name == 'light') {
        tip
          ..linearEmission = true
          ..stampBlend = LayerBlendMode.add;
        tip.studio.buildUp = true;
      }
      if (name == 'dual') {
        tip
          ..secondary = await roundStamp(53, .31)
          ..independentMask = true;
      }
      tip.dynamics!.values.addAll({
        'speedSpacing': .18,
        'spacingJitter': .33,
        'sizeJitter': .12,
      });
      const diameter = 88.0, ink = 0xffda471b;
      final ref = Sketch(width: 224, height: 200)
        ..tool = DrawingTool.pen
        ..color = ink
        ..libraryBrush = tip
        ..size = diameter;
      for (final (i, p) in _input.indexed) {
        ref.strokeSpeed = p.speed;
        if (i == 0) {
          ref.start(p.point, p.pressure, p.tilt, p.direction, colorSeed: 6);
        } else {
          ref.extend(p.point, p.pressure, p.tilt, p.direction);
        }
      }
      ref.finish();
      for (final density in [1.0, .5, .25, .125]) {
        final grid = ViewportGrid.fit(
          Offset.zero & ref.documentSize,
          density,
          occupied: false,
        )!;
        final raster = ViewportRaster(grid, tip, diameter, ink, 6, null);
        raster.advance(_input, true, () => true);
        int turns = 0;
        while (raster.more) {
          raster.advance([], false, () => true);
          expect(++turns, lessThan(500));
        }
        expect(raster.done, isTrue);
        expect(
          raster.paint.guideIndex,
          ref.guideIndex,
          reason: '$name at $density',
        );
        expect(raster.dirty(), isNotEmpty);
        expect(raster.dirty(), isEmpty);
        if (density == 1)
          expect(pixels(raster.paint), pixels(ref), reason: name);
      }
    }
  });

  test('occupied grid picks up only painted samples and returns just changed pigment', () async {
    final ref = Sketch(width: 420, height: 256)
      ..tool = DrawingTool.pen
      ..size = 24
      ..color = 0xff0000ff
      ..start(const Offset(96, 24), 1, 0, 0)
      ..extend(const Offset(96, 208), 1, 0, 0)
      ..finish();
    final before = pixels(ref);
    final grid = ViewportGrid.fit(
      const Rect.fromLTWH(64, 24, 256, 200),
      1,
      occupied: true,
    )!;
    final original = grid.sampleBase(ref)!;
    expect(grid.step, 2);
    expect(original[22 * 128 + 16], 0xff0000ff);
    final raster = ViewportRaster(
      grid,
      await paintTip(),
      28,
      0xffff0000,
      4,
      original,
    );
    raster.advance(
      [_point(75, 96, 1, 0), _point(255, 96, 1, 1)],
      true,
      () => false,
    );
    expect(raster.paint.read(27, 36) & 255, greaterThan(0));
    final bytes = raster.dirty()[0]!;
    expect(bytes[4 * (22 * 128 + 16) + 3], 0);
    expect(bytes.any((x) => x != 0), isTrue);
    expect(pixels(ref), before);
    expect(ViewportRaster.overlay(0xff45adbc, 0xff45adbc), 0);
    expect(ViewportRaster.overlay(0, 0x82344455), 0x82344455);
  });

  test('worker actually paints a prior-free stroke before the first exact dab and never writes to the layer', () async {
    final tip = await texturedTip();
    final first = _input.first;
    final doc = Sketch(width: 224, height: 200)
      ..inkMode = InkMode.viewport
      ..libraryBrush = tip
      ..size = 96
      ..tool = DrawingTool.pen
      ..color = 0xff04df32
      ..start(
        first.point,
        first.pressure,
        first.tilt,
        first.direction,
        colorSeed: 5,
        deadline: () => true,
      );
    int updates = 0;
    final worker = ViewportInk.start(
      doc,
      Offset.zero & doc.documentSize,
      1,
      first,
      () => updates++,
    )!;
    addTearDown(worker.dispose);
    for (final p in _input.skip(1)) {
      worker.add(p);
    }
    worker.lift(null);
    expect(doc.tiles, isEmpty);
    ByteData? actual;
    for (int i = 0; i < 250; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final recorder = PictureRecorder();
      final drew = worker.paint(Canvas(recorder), doc);
      final picture = recorder.endRecording();
      if (drew) {
        final image = await picture.toImage(224, 200);
        actual = await image.toByteData();
        image.dispose();
      }
      picture.dispose();
      if (actual != null && actual.buffer.asUint8List().any((v) => v != 0))
        break;
    }
    expect(updates, greaterThan(0));
    expect(actual, isNotNull);
    expect(actual!.buffer.asUint8List().any((v) => v != 0), isTrue);
    expect(doc.tiles, isEmpty);
    expect(doc.undoCount, 0);
    worker.dispose();
    final n = updates;
    doc.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 15));
    expect(updates, n);
    final recorder = PictureRecorder();
    expect(worker.paint(Canvas(recorder), doc), isFalse);
    recorder.endRecording().dispose();
    expect(doc.tiles, isEmpty);
  });
}
