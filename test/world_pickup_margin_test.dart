import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/viewport_ink.dart';
import 'package:ink_lab/world/paint_patch.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/world_pad.dart';

const _center = Offset(56, 0);
const _area = Rect.fromLTWH(-104, -120, 320, 240);

// Put blue entirely outside the visible area and beyond the first tile
// boundary on its right. Move it farther away in the control to keep the
// contact ID (and thus the red brush's variation seed) identical.
Future<void> _blue(WorldBook book, double shift) => book.wash(
  WorldStroke(
    brush: paintPresets().singleWhere((b) => b.id == 'paint-wash-v1'),
    color: 0xff0000ff,
    seed: 1,
    width: 96,
    samples: [
      for (var i = 0; i < 10; i++)
        (
          point: Offset(
            306 + shift + 32 * (i ~/ 2),
            (i ~/ 2).isEven == i.isEven ? -200 : 200,
          ),
          pressure: 1.0,
          tilt: 0.0,
          direction: 0.0,
          speed: 0.0,
          micros: i * 100000,
        ),
    ],
  ),
);

Future<({Uint8List held, Uint8List finalPixels})> _drag(
  WidgetTester t,
  double shift,
) async {
  final book = WorldBook();
  addTearDown(book.dispose);
  await t.runAsync(() => _blue(book, shift));
  expect(book.nativePixel(306 + shift.toInt(), 0) >>> 24, greaterThan(0));
  expect(book.nativePixel(255, 0), 0);
  final pad = GlobalKey<WorldPadState>(), shot = GlobalKey();
  await t.pumpWidget(
    MediaQuery(
      data: const MediaQueryData(devicePixelRatio: 1),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox.fromSize(
            size: _area.size,
            child: RepaintBoundary(
              key: shot,
              child: WorldPad(
                key: pad,
                book: book,
                initialCenter: _center,
                width: 512,
                wash: true,
                color: 0xffff0000,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final state = pad.currentState!;
  Future<void> wait(bool Function() ready) async {
    for (int n = 0; n < 800; n++) {
      await t.pump(const Duration(milliseconds: 16));
      if (ready()) return;
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
    }
    fail('Timed out preparing live pigment or committing the wash.');
  }

  Future<Uint8List> pixels() async => (await t.runAsync(() async {
    final boundary =
        shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      return Uint8List.sublistView(data!);
    } finally {
      image.dispose();
    }
  }))!;

  await wait(() => !state.refreshing);
  expect(state.visibleArea, _area);
  final origin = t.getCenter(find.byKey(pad)) - _center;
  final start = origin + const Offset(210, 0);
  final end = origin - const Offset(90, 0);
  await t.sendEventToBinding(
    PointerDownEvent(
      kind: PointerDeviceKind.stylus,
      pointer: 7,
      position: start,
      pressure: 1,
    ),
  );
  await t.sendEventToBinding(
    PointerMoveEvent(
      kind: PointerDeviceKind.stylus,
      pointer: 7,
      buttons: kPrimaryButton,
      position: end,
      delta: end - start,
      pressure: 1,
      timeStamp: const Duration(milliseconds: 200),
    ),
  );
  await wait(() => state.liveWashReady);
  expect(state.drawing, isTrue);
  expect(book.length, 1);
  expect(book.nativePixel(0, 0), 0);
  final held = await pixels();
  await t.sendEventToBinding(
    PointerUpEvent(
      kind: PointerDeviceKind.stylus,
      pointer: 7,
      position: end,
      timeStamp: const Duration(milliseconds: 210),
    ),
  );
  await wait(() => !state.pending && !state.refreshing && !book.busy);
  expect(book.length, 2);
  final finalPixels = await pixels();
  await t.pumpWidget(const SizedBox.shrink());
  return (held: held, finalPixels: finalPixels);
}

void main() {
  testWidgets('Held wash picks up pigment beyond the viewport at full pressure', (
    t,
  ) async {
    final near = await _drag(t, 0), far = await _drag(t, 1024);
    int mixed(Uint8List a, Uint8List b) {
      var count = 0;
      for (var i = 0; i < a.length; i += 4) {
        if (a[i] < b[i] && a[i + 2] > b[i + 2]) count++;
      }
      return count;
    }

    final previewMix = mixed(near.held, far.held);
    final finalMix = mixed(near.finalPixels, far.finalPixels);
    var changed = 0, peak = 0;
    for (var i = 0; i < near.held.length; i++) {
      final error = (near.held[i] - near.finalPixels[i]).abs();
      if (error != 0) changed++;
      if (error > peak) peak = error;
    }
    final sample = (120 * 320 + 104) * 4;
    String rgba(Uint8List p) => p.sublist(sample, sample + 4).toString();
    debugPrint(
      'PICKUP mixed held=$previewMix final=$finalMix changedChannels=$changed peak=$peak '
      'at (0,0) held=${rgba(near.held)} final=${rgba(near.finalPixels)} control=${rgba(far.held)}',
    );
    expect(finalMix, greaterThan(1000));
    expect(previewMix, greaterThan(1000));
    expect(peak, lessThanOrEqualTo(1));
  });

  test('No unfinished scanline of a later wash dab reaches the live image', () {
    final grid = ViewportGrid.world(_area, 1, 224);
    final brush = paintPresets().singleWhere((b) => b.id == 'paint-wash-v1');
    final raster = ViewportRaster(
      grid,
      brush,
      224,
      0xff2277ff,
      39,
      null,
      pigment: {},
    );
    final samples = [
      for (final x in [-20.0, 140.0])
        (
          point: Offset(x, 0),
          pressure: 1.0,
          tilt: 0.0,
          direction: 0.0,
          speed: 170.0,
          micros: x < 0 ? 0 : 100000,
        ),
    ];
    var incomplete = 0, published = 0;
    for (int i = 0; i < 1500; i++) {
      final previous = raster.paint.guideIndex;
      raster.advance(i == 0 ? samples : [], i == 0, () => true);
      final changes = raster.dirty();
      if (previous > 0 &&
          raster.more &&
          previous == raster.paint.guideIndex &&
          changes.isNotEmpty) {
        incomplete++;
      }
      if (changes.isNotEmpty) published++;
      if (raster.done) break;
    }
    expect(raster.done, isTrue);
    expect(published, greaterThan(1));
    expect(
      incomplete,
      0,
      reason: 'The visible image may advance only by complete impressions.',
    );
  });

  test('Pickup uses spare native tiles without coarsening huge contacts', () {
    final full = ViewportGrid.world(_area, 1, 512);
    expect(full.step, 1);
    expect(full.count, 42);
    expect(full.bounds.contains(_area.inflate(258).topLeft), isTrue);
    expect(full.bounds.contains(_area.inflate(258).bottomRight), isTrue);
    for (final zoom in [1 / 4096, 1.0, 4096.0]) {
      for (final size in [
        const Size(320, 240),
        const Size(2800, 320),
        const Size(320, 2800),
      ]) {
        final frame = Rect.fromCenter(
          center: const Offset(-1e8, 1e8),
          width: size.width / zoom,
          height: size.height / zoom,
        );
        final grid = ViewportGrid.world(frame, zoom, 65536);
        expect(grid.count, inInclusiveRange(1, 64));
        expect(grid.columns, inInclusiveRange(1, 16));
        expect(grid.count ~/ grid.columns, inInclusiveRange(1, 16));
        expect(grid.bounds.intersect(frame), frame);
      }
    }
    expect(ViewportGrid.world(_area, 1, 65536).step, 1);
  });
}
