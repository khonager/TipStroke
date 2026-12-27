import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart' show CanvasHeader;
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';

import 'mask_path_test.dart' show roundStamp;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

const _contacts = 12;
const _moves = 11;
const _diameter = int.fromEnvironment(
  'TIPSTROKE_BURST_SIZE',
  defaultValue: 112,
);
const _width = int.fromEnvironment('TIPSTROKE_BURST_WIDTH');

Future<Sketch> _open(WidgetTester t, CanvasSnapshot view, InkMode mode) async {
  await view.open(Sketch(width: 384, height: 240));
  await t.pumpAndSettle();
  final middle = t.getCenter(view.canvas);
  final a = await t.startGesture(middle - const Offset(90, 0));
  final b = await t.startGesture(middle + const Offset(90, 0));
  await a.moveTo(middle - const Offset(108, 18));
  await b.moveTo(middle + const Offset(108, 18));
  await a.up();
  await b.up();
  await t.pumpAndSettle();
  expect(view.paper.rotation, greaterThan(.1));
  final tip = (await t.runAsync(paintTip))!
    ..stabilization = .2
    ..spacing = .16
    ..secondary = (await t.runAsync(() => roundStamp(56, .22)))!
    ..independentMask = true;
  tip.dynamics!.values.addAll({
    'wetVariation': .19,
    'speedSpacing': .42,
    'speedOpacity': .46,
    'spacingJitter': .18,
  });
  final Sketch doc = view.paper.widget.doc;
  doc
    ..inkMode = mode
    ..tool = DrawingTool.pen
    ..libraryBrush = tip
    ..size = _diameter.toDouble()
    ..color = 0xffb02916;
  if (_width > 0) {
    await t.binding.setSurfaceSize(Size(_width.toDouble(), 900));
    await t.pumpAndSettle();
  }
  await t.pump();
  return doc;
}

Future<void> _stroke(
  WidgetTester t,
  CanvasSnapshot view,
  int index,
  List<int> dispatch, {
  bool cancel = false,
}) async {
  Future<void> send(PointerEvent event) async {
    final watch = Stopwatch()..start();
    await t.sendEventToBinding(event);
    dispatch.add(watch.elapsedMicroseconds);
  }

  final id = 101 + index;
  const kind = PointerDeviceKind.stylus;
  final y = 60.0 + (index * 7 % _contacts) * 10;
  final dx = index.isEven ? 15.0 : -15.0;
  final x = index.isEven ? 110.0 : 275.0;
  var at = Duration(milliseconds: 1000 + index * 96);
  var p = view.screen(x, y);
  await send(
    PointerDownEvent(
      pointer: id,
      kind: kind,
      position: p,
      timeStamp: at,
      buttons: kStylusContact,
      pressureMin: 0,
      pressureMax: 1,
      pressure: .73,
      tilt: .14,
      orientation: .3,
    ),
  );
  for (int i = 1; i <= _moves; i++) {
    final next = view.screen(x + dx * i, y + (i.isOdd ? 14 : -3));
    at += Duration(milliseconds: 4 + i % 5);
    await send(
      PointerMoveEvent(
        pointer: id,
        kind: kind,
        position: next,
        delta: next - p,
        timeStamp: at,
        buttons: kStylusContact,
        pressureMin: 0,
        pressureMax: 1,
        pressure: .4 + .05 * i,
        tilt: .12 + .02 * i,
        orientation: .3 + .01 * i,
      ),
    );
    p = next;
  }
  at += const Duration(milliseconds: 4);
  await send(
    cancel
        ? PointerCancelEvent(
            pointer: id,
            kind: kind,
            position: p,
            timeStamp: at,
          )
        : PointerUpEvent(pointer: id, kind: kind, position: p, timeStamp: at),
  );
}

Uint32List _pixels(Sketch doc) {
  final result = Uint32List(doc.width * doc.height);
  var i = 0;
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      result[i++] = doc.read(x, y);
    }
  }
  return result;
}

void _match(Sketch doc, Uint32List expected, int stage) {
  var i = 0;
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      if (doc.read(x, y) != expected[i++]) {
        fail('After $stage contacts, pixel ($x,$y) differs from Standard');
      }
    }
  }
}

void main() {
  testWidgets(
    'Viewport keeps twelve rotated wet dual contacts off the input callback',
    (t) async {
      final view = CanvasSnapshot(t);
      final doc = await _open(t, view, InkMode.viewport);
      CanvasHeader controls() =>
          t.widget<CanvasHeader>(find.byType(CanvasHeader));
      expect(controls().undo, isNull);
      final first = doc.contactId;
      final dispatch = <int>[], gaps = <int>[];
      final stages = <Uint32List>[];
      int? forcedAt;
      late int queued, afterCancel, afterPan, editable;
      try {
        // Host timing is diagnostic. Without pumping, any completed stroke
        // proves a synchronous drain regardless of machine speed.
        for (int i = 0; i < _contacts; i++) {
          await _stroke(t, view, i, dispatch);
          if (doc.undoCount != 0 ||
              doc.contactId != first + 1 ||
              !doc.wetStroke) {
            forcedAt ??= i + 1;
          }
        }
        queued = view.paper.queuedPenSamples as int;
        await _stroke(t, view, _contacts, dispatch, cancel: true);
        afterCancel = view.paper.queuedPenSamples as int;
        final Offset before = view.paper.pan;
        final pan = await t.startGesture(
          t.getCenter(view.canvas),
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await pan.moveBy(const Offset(15, 9));
        await pan.up();
        expect((view.paper.pan as Offset).dx, closeTo(before.dx + 15, .001));
        expect((view.paper.pan as Offset).dy, closeTo(before.dy + 9, .001));
        afterPan = doc.undoCount;
        final elapsed = Stopwatch()..start();
        var last = 0;
        for (int i = 0; i < 500 && doc.undoCount < _contacts; i++) {
          // A post-frame callback alone does not request a frame. Otherwise
          // idle worker time can accumulate callbacks on one later frame.
          SchedulerBinding.instance.scheduleFrame();
          SchedulerBinding.instance.addPostFrameCallback((_) {
            final now = elapsed.elapsedMicroseconds;
            gaps.add(now - last);
            last = now;
          });
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await t.pump(const Duration(milliseconds: 16));
        }
        final drain = elapsed.elapsedMicroseconds;
        final OrderedInk worker = view.paper.orderedInk;
        expect(worker.completed, _contacts);
        expect(worker.reused, greaterThan(0));
        expect(worker.fallbacks, 0);
        expect(view.paper.processingCapacityHits, 0);
        expect(gaps, isNotEmpty, reason: 'all ink drained synchronously');
        gaps.sort();
        dispatch.sort();
        print(
          'INK_SUSTAINED host contacts=$_contacts events=${dispatch.length} '
          'diameter=$_diameter width=$_width '
          'forced_at=$forcedAt committed_before_pump=$afterPan '
          'worker=${worker.completed} reused=${worker.reused} '
          'worker_us=${worker.turnaroundUs} raster_us=${worker.rasterUs} '
          'apply_us=${worker.applyUs} plan_us=${worker.planUs} '
          'dispatch_p95_us=${dispatch[dispatch.length * 95 ~/ 100]} '
          'dispatch_peak_us=${dispatch.last} callbacks=${gaps.length} '
          'gap_p95_us=${gaps[gaps.length * 95 ~/ 100]} gap_peak_us=${gaps.last} drain_us=$drain',
        );
        expect(doc.wetStroke, isFalse);
        expect(view.paper.queuedPenSamples, 0);
        expect(doc.undoCount, _contacts);
        await t.pumpAndSettle();
        expect(controls().undo, isNotNull);
        expect(controls().redo, isNull);
        // Large brushes can exhaust the populated-tile edit budget even
        // though every stroke is individually undoable. Compare to Standard.
        editable = doc.editableStrokeCount;
        expect(editable, greaterThan(0));
        for (int i = _contacts; i > 0; i--) {
          stages.add(_pixels(doc));
          doc.undo();
        }
        expect(doc.tiles, isEmpty);
        for (int i = 1; i <= _contacts; i++) {
          doc.redo();
          _match(doc, stages[_contacts - i], i);
        }
      } finally {
        await view.close();
      }

      final serial = await _open(t, view, InkMode.baseline);
      try {
        for (int i = 0; i < _contacts; i++) {
          await _stroke(t, view, i, []);
          await t.pumpAndSettle();
          _match(serial, stages[_contacts - i - 1], i + 1);
        }
        expect(editable, serial.editableStrokeCount);
      } finally {
        await view.close();
      }
      expect(
        forcedAt,
        isNull,
        reason: 'contact $forcedAt synchronously finished prior ink',
      );
      expect(queued, (_contacts - 1) * (_moves + 1));
      expect(afterCancel, queued);
      expect(afterPan, 0);
    },
  );
}
