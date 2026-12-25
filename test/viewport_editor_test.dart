import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat, Rect;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

const _bench = bool.fromEnvironment('TIPSTROKE_VIEW_BENCH');
const _step = Duration(milliseconds: 16);
const _modes = [InkMode.baseline, InkMode.viewport];

Uint32List _layer(Sketch doc) {
  final data = Uint32List(doc.width * doc.height);
  int i = 0;
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      data[i++] = doc.read(x, y);
    }
  }
  return data;
}

void _sameLayer(Sketch doc, Uint32List expected, String phase) {
  int i = 0;
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      if (doc.read(x, y) != expected[i++]) fail('$phase differs at ($x, $y)');
    }
  }
}

Future<void> _zoomAndRotate(WidgetTester t, CanvasSnapshot view) async {
  final center = t.getCenter(view.canvas);
  final start = view.paper.zoom as double;
  final a = await t.startGesture(center - const Offset(42, 0));
  final b = await t.startGesture(center + const Offset(42, 0));
  await a.moveTo(center - const Offset(124, 38));
  await b.moveTo(center + const Offset(124, 38));
  await t.pump();
  await a.up();
  await b.up();
  await t.pumpAndSettle();
  expect(view.paper.zoom, greaterThan(start * 2));
  expect((view.paper.rotation as double).abs(), greaterThan(.1));
}

// Crop the already submitted picture without advancing a frame. A changed
// green pixel here measures visible feedback, which may precede tile paint.
Future<Uint8List> _crop(
  WidgetTester t,
  CanvasSnapshot view,
  Offset contact,
) async {
  final layer = t.renderObject<RenderRepaintBoundary>(
    find.byKey(view.boundaryKey),
  );
  final bounds = Rect.fromCenter(
    center: layer.globalToLocal(contact),
    width: 40,
    height: 40,
  );
  return (await t.runAsync(() async {
    final image = await (layer.debugLayer! as OffsetLayer).toImage(bounds);
    final data = (await image.toByteData(format: ImageByteFormat.rawRgba))!
        .buffer
        .asUint8List();
    image.dispose();
    return data;
  }))!;
}

int _green(Uint8List pixels, Uint8List before) {
  int n = 0;
  for (int i = 0; i < pixels.length; i += 4) {
    final green = pixels[i + 1];
    if (green > pixels[i] + 4 &&
        green > pixels[i + 2] + 4 &&
        green - pixels[i] > before[i + 1] - before[i] + 4)
      n++;
  }
  return n;
}

Future<void> _stroke(
  WidgetTester t,
  CanvasSnapshot view,
  int pointer, {
  bool cancel = false,
  String? report,
  bool readback = false,
}) async {
  final dynamic paper = view.paper;
  final Sketch doc = paper.widget.doc;
  final transferred = paper.processingViewportFrames as int;
  int workerFrames() => (paper.processingViewportFrames as int) - transferred;
  final x = doc.width / 2, y = doc.height / 2;
  final start = view.screen(x, y);
  final points = [
    view.screen(x + 25, y - 14),
    view.screen(x - 26, y + 13),
    view.screen(x + 39, y + 8),
  ];
  final before = readback ? await _crop(t, view, start) : null;
  final rss = report == null ? 0 : ProcessInfo.currentRss;
  int peak = rss, first = 0, prior = 0, gap = 0, frames = 0;
  int firstVisible = 0, firstGreen = 0, firstTile = 0;
  int workerFrame = 0, workerGreen = 0;
  final watch = Stopwatch();
  void frame(Duration _) {
    final now = watch.elapsedMicroseconds;
    if (++frames == 1) first = now;
    if (now - prior > gap) gap = now - prior;
    prior = now;
    if (report != null) {
      final memory = ProcessInfo.currentRss;
      if (memory > peak) peak = memory;
    }
  }

  Future<void> pump() async {
    // The test clock alone cannot deliver isolate messages or async images.
    // Give both modes the same real-time yield, included in host timings.
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await t.pump(_step);
    final workerArrived = workerFrames() > 0 && workerFrame == 0;
    if (workerArrived) workerFrame = frames;
    if (before == null) return;
    if (firstTile == 0 && doc.read(x.toInt(), y.toInt()) != 0)
      firstTile = frames;
    if (firstVisible == 0 || workerArrived) {
      final n = _green(await _crop(t, view, start), before);
      if (frames == 1) firstGreen = n;
      if (workerArrived) workerGreen = n;
      if (n > 0 && firstVisible == 0) firstVisible = frames;
    }
  }

  const pen = PointerDeviceKind.stylus;
  final base = Duration(seconds: pointer);
  SchedulerBinding.instance.addPostFrameCallback(frame);
  watch.start();
  await t.sendEventToBinding(
    PointerDownEvent(
      pointer: pointer,
      kind: pen,
      position: start,
      pressureMin: 0,
      pressureMax: 1,
      pressure: .92,
      tilt: .18,
      timeStamp: base,
    ),
  );
  final down = watch.elapsedMicroseconds;
  var previous = start;
  for (final (i, point) in points.indexed) {
    await t.sendEventToBinding(
      PointerMoveEvent(
        pointer: pointer,
        kind: pen,
        position: point,
        delta: point - previous,
        pressureMin: 0,
        pressureMax: 1,
        pressure: const [.43, .75, .96][i],
        tilt: .1 + .2 * i,
        timeStamp: base + Duration(milliseconds: 4 + i * 5),
      ),
    );
    previous = point;
  }
  await pump();
  expect(doc.wetStroke, isTrue);
  // The separate readback trial allows time for a worker transfer before
  // lift. Timed passes always lift right after the first pump.
  if (readback) {
    for (int i = 0; i < 10; ++i) {
      SchedulerBinding.instance.addPostFrameCallback(frame);
      await pump();
    }
  }
  final lift = watch.elapsedMicroseconds;
  if (cancel) {
    await t.sendEventToBinding(
      PointerCancelEvent(
        pointer: pointer,
        kind: pen,
        position: previous,
        timeStamp: base + _step * frames,
      ),
    );
  } else {
    await t.sendEventToBinding(
      PointerUpEvent(
        pointer: pointer,
        kind: pen,
        position: previous,
        timeStamp: base + _step * frames,
      ),
    );
  }
  do {
    SchedulerBinding.instance.addPostFrameCallback(frame);
    await pump();
  } while (doc.wetStroke && frames < 500);
  final total = watch.elapsedMicroseconds;
  expect(doc.wetStroke, isFalse);
  expect(doc.hasPendingStamps, isFalse);
  if (before != null) {
    for (int i = 0; i < 10 && firstVisible == 0; i++) {
      SchedulerBinding.instance.addPostFrameCallback(frame);
      await pump();
    }
    print(
      'VIEW_INK $report first_green=$firstGreen/1600 visible_frame=$firstVisible center_tile_after_pump=$firstTile worker_frame=$workerFrame worker_green=$workerGreen worker_count=${workerFrames()}',
    );
    expect(firstVisible, greaterThan(0));
  } else if (report != null) {
    print(
      'VIEW_TIME $report down_us=$down first_us=$first max_gap_us=$gap total_us=$total after_lift_us=${total - lift} callbacks=$frames worker_count=${workerFrames()} rss_start=$rss rss_max=$peak',
    );
  }
}

Future<void> _compare(
  WidgetTester t, {
  required bool dual,
  required bool bench,
}) async {
  // Keep reference buffers out of the process RSS between timed passes.
  final references = Directory.systemTemp.createTempSync('viewport-layers');
  addTearDown(() => references.deleteSync(recursive: true));
  final inputs = <String, List<Object>>{};
  for (final mode in _modes) {
    final view = CanvasSnapshot(t);
    await view.open(
      Sketch(width: bench ? 896 : 512, height: bench ? 640 : 384)
        ..setBackground(0xffffffff, 0),
    );
    await t.pumpAndSettle();
    final Sketch doc = view.paper.widget.doc;
    doc
      ..inkMode = mode
      ..tool = DrawingTool.pen
      ..color = 0xff12de3b;
    int pointer = 77;
    for (final zoomed in [false, true]) {
      if (zoomed) await _zoomAndRotate(t, view);
      for (final size in [96, 65536]) {
        final tip = dual
            ? (await t.runAsync(paintTip))!
            : (await t.runAsync(texturedTip))!;
        tip
          ..spacing = .14
          ..flow = .9
          ..stabilization = 0;
        if (dual) {
          tip
            ..secondary = (await t.runAsync(() => roundStamp(size * .8, .29)))!
            ..independentMask = true;
          tip.dynamics!.values['wetVariation'] = .24;
        }
        doc
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = size.toDouble();
        await t.pump();
        expect(doc.inkMode, mode);
        expect(doc.tiles, isEmpty);
        final initial = doc.undoCount;
        if (!bench && zoomed && size > 96) {
          await _stroke(t, view, pointer++, cancel: true);
          await t.pumpAndSettle();
          expect(doc.tiles, isEmpty);
          expect(doc.undoCount, initial);
        }
        final label =
            '${dual ? "dual" : "image"} size=$size zoom=${view.paper.zoom} rotation=${view.paper.rotation}';
        for (final pass in bench ? [-1, 0, 1, 2] : [0]) {
          final key = '$zoomed-$size-$pass';
          final report = bench ? '${mode.name} $label pass=$pass' : null;
          await _stroke(
            t,
            view,
            pointer++,
            report: report,
            readback: bench && pass == -1,
          );
          expect(doc.undoCount, initial + 1);
          final captured = InkReplay.last(
            doc,
            doc.contactId,
            doc.artworkRevision,
          )!;
          final events = <Object>[
            captured.seed,
            for (final p in captured.accepted)
              (p.point, p.pressure, p.tilt, p.speed, p.direction),
          ];
          expect(
            captured.accepted.map((p) => p.pressure),
            containsAll([.92, .43, .75, .96]),
          );
          expect(captured.accepted.any((p) => p.speed > 0), isTrue);
          final file = File('${references.path}/$key');
          final Uint32List expected;
          if (mode == InkMode.baseline) {
            inputs[key] = events;
            expected = _layer(doc);
            file.writeAsBytesSync(expected.buffer.asUint8List());
          } else {
            expected = Uint32List.sublistView(file.readAsBytesSync());
            expect(
              events,
              inputs.remove(key),
              reason: '$label accepted inputs',
            );
          }
          expect(expected.any((pixel) => pixel != 0), isTrue);
          _sameLayer(doc, expected, '$label $mode');
          if (!bench) {
            final edit = doc.editLastStroke()!;
            final ready = edit.preview();
            await t.pumpAndSettle();
            expect(await ready, isTrue);
            _sameLayer(doc, expected, '$label replay');
            edit.cancel();
          }
          doc.undo();
          expect(doc.tiles, isEmpty);
          view.paper.paintRevision.value++;
          if (bench) {
            for (int n = 0; n < 12; n++) await view.cycle();
          }
          await t.pumpAndSettle();
        }
      }
    }
    await view.close();
  }
}

void main() {
  for (final hold in [false, true]) {
    testWidgets(
      'no empty frame on a short viewport mark (lift after first frame: $hold)',
      (t) async {
        final view = CanvasSnapshot(t);
        await view.open(Sketch(width: 384, height: 384));
        final Sketch doc = view.paper.widget.doc;
        final tip = (await t.runAsync(() => roundStamp(40, .2)))!;
        doc
          ..inkMode = InkMode.viewport
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = 72
          ..color = 0xff04dc22;
        await t.pumpAndSettle();
        final position = view.screen(192, 192);
        final before = await _crop(t, view, position);
        final pen = await t.startGesture(
          position,
          kind: PointerDeviceKind.stylus,
        );
        final coverage = <int>[];
        if (hold) {
          await t.pump(_step);
          coverage.add(_green(await _crop(t, view, position), before));
        }
        await pen.up();
        for (int i = 0; i < 6; i++) {
          await t.pump(_step);
          coverage.add(_green(await _crop(t, view, position), before));
        }
        expect(coverage, everyElement(greaterThan(0)));
        expect(doc.wetStroke, isFalse);
        doc.undo();
        view.paper.paintRevision.value++;
        await t.pumpAndSettle();
        expect(_green(await _crop(t, view, position), before), 0);
        await view.close();
      },
    );
  }
  for (final dual in [false, true]) {
    final name = dual ? 'wet dual' : 'seeded image';
    testWidgets(
      'Viewport matches Standard for $name at fit and rotated zoom',
      (t) => _compare(t, dual: dual, bench: false),
    );
    testWidgets(
      'viewport benchmark $name',
      (t) => _compare(t, dual: dual, bench: true),
      skip: !_bench,
      timeout: Timeout(Duration(minutes: 3)),
    );
  }
}
