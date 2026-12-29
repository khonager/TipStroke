import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

Future<Sketch> _open(WidgetTester t, CanvasSnapshot view, InkMode mode) async {
  await view.open(Sketch(width: 384, height: 240));
  await t.pumpAndSettle();
  final Sketch doc = view.paper.widget.doc;
  final tip = (await t.runAsync(paintTip))!
    ..stabilization = .20
    ..spacing = .15
    ..secondary = (await t.runAsync(() => roundStamp(48, .19)))!
    ..independentMask = true;
  tip.dynamics!.values.addAll({
    'wetVariation': .19,
    'speedSpacing': .42,
    'speedOpacity': .46,
    'spacingJitter': .18,
  });
  doc
    ..inkMode = mode
    ..tool = DrawingTool.pen
    ..libraryBrush = tip
    ..size = 88
    ..color = 0xffda5020;
  await t.pump();
  return doc;
}

Future<void> _stroke(
  WidgetTester t,
  CanvasSnapshot view,
  int id, {
  bool cancel = false,
  bool hold = false,
  int count = 6,
  int pauseAt = 0,
}) async {
  const kind = PointerDeviceKind.stylus;
  var p = view.screen(75, 55.0 + id * 26);
  var at = Duration(milliseconds: 1000 + id * 200);
  await t.sendEventToBinding(
    PointerDownEvent(
      pointer: id,
      kind: kind,
      position: p,
      pressure: .74,
      tilt: .18,
      orientation: .12,
      timeStamp: at,
      buttons: kStylusContact,
    ),
  );
  for (int i = 1; i <= count; i++) {
    if (i == pauseAt) await t.pumpAndSettle();
    final next = view.screen(
      75 + 205 * i / count,
      55.0 + id * 26 + (i.isOdd ? 12 : 0),
    );
    at += Duration(milliseconds: 3 + i % 5);
    await t.sendEventToBinding(
      PointerMoveEvent(
        pointer: id,
        kind: kind,
        position: next,
        delta: next - p,
        pressure: .25 + i / count * .7,
        tilt: .38,
        orientation: .2 + i / count * .3,
        timeStamp: at,
        buttons: kStylusContact,
      ),
    );
    p = next;
  }
  if (hold) return;
  at += const Duration(milliseconds: 4);
  await t.sendEventToBinding(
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

void main() {
  for (final mode in [InkMode.baseline, InkMode.sliced]) {
    testWidgets(
      '$mode large guide follows input before any raster and commits in order',
      (t) async {
        final view = CanvasSnapshot(t);
        final doc = await _open(t, view, mode);
        doc.size = 512;
        final indicator = find.byKey(const ValueKey('ink-progress'));
        final key = find.byKey(const ValueKey('pending-ink-guide'));
        final progress = view.paper.widget.inkProgress;
        final paper = view.paper;
        final revision = paper.paintRevision.value;
        await _stroke(t, view, 1, count: 56, hold: true);
        expect(key, findsOneWidget);
        expect(
          paper.paintRevision.value - revision,
          lessThan(4),
          reason: 'move-only input must not invalidate the tile painter',
        );
        expect(doc.tiles, isEmpty);
        expect(doc.undoCount, 0);
        expect(progress.value, isNull);
        await t.sendEventToBinding(
          PointerCancelEvent(
            pointer: 1,
            kind: PointerDeviceKind.stylus,
            position: view.screen(280, 81),
          ),
        );
        await t.pump(const Duration(milliseconds: 240));
        expect(indicator, findsNothing);
        expect(doc.tiles, isEmpty);

        await _stroke(t, view, 2);
        await _stroke(t, view, 3, cancel: true);
        await _stroke(t, view, 4);
        await _stroke(t, view, 5);
        expect(paper.queuedPenSamples, 14);
        expect(
          doc.undoCount,
          0,
          reason: 'next down cannot drain earlier contacts',
        );
        expect(paper.viewportPending, isTrue);
        expect(indicator, findsNothing);
        await t.pump(const Duration(milliseconds: 240));
        expect(indicator, findsOneWidget);
        expect(progress.value.total, 3);
        expect(progress.value.completed, doc.undoCount);
        await view.settleInk();
        expect(indicator, findsNothing);
        expect(doc.undoCount, 3);
        expect(paper.orderedInk.completed, 0);
        final finalPixels = pixels(doc);
        final lastSeed = doc.guideSeed;
        doc.undo();
        expect(pixels(doc), isNot(finalPixels));
        doc.redo();
        expect(pixels(doc), finalPixels);
        await view.close();

        final serial = await _open(t, view, mode);
        serial.size = 512;
        // The first contact started a real transaction and consumed a seed.
        // The cancelled follower never reached the raster in the burst above.
        await _stroke(t, view, 1, count: 56, cancel: true);
        await t.pump(const Duration(milliseconds: 240));
        for (final id in [2, 4, 5]) {
          await _stroke(t, view, id);
          await view.settleInk();
        }
        expect(serial.guideSeed, lastSeed);
        expect(pixels(serial), finalPixels);
        await view.close();
      },
    );
  }

  testWidgets(
    'lifted Standard guide commits through app pause without a frame',
    (t) async {
      final view = CanvasSnapshot(t);
      final doc = await _open(t, view, InkMode.baseline);
      doc.size = 360;
      await _stroke(t, view, 1);
      await _stroke(t, view, 2);
      expect(doc.undoCount, 0);
      final saved = view.paper.whenDry();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      try {
        await t.pump(const Duration(seconds: 2));
        expect(doc.wetStroke, false);
        expect(doc.undoCount, 2);
        expect(await saved, isTrue);
        expect(view.paper.widget.inkProgress.value, isNull);
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        await view.close();
      }
    },
  );

  testWidgets(
    'long contacts cross the in-memory queue window without forcing paint',
    (t) async {
      final view = CanvasSnapshot(t);
      List<int>? expected;
      for (final mode in [InkMode.baseline, InkMode.viewport]) {
        final doc = await _open(t, view, mode);
        doc.size = 16;
        for (int i = 1; i <= 2; i++) {
          await _stroke(t, view, i, count: 2103);
          if (mode == InkMode.viewport) expect(doc.undoCount, 0);
        }
        for (int frame = 0; frame < 400 && doc.wetStroke; frame++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(doc.wetStroke, isFalse);
        expect(doc.undoCount, 2);
        await t.pumpAndSettle();
        expected ??= pixels(doc);
        expect(pixels(doc), expected);
        doc.undo();
        doc.redo();
        expect(pixels(doc), expected);
        await view.close();
      }
    },
  );

  testWidgets(
    'Viewport accepts rapid consecutive wet dual strokes before the first commit, with separate undo, replay and reopen',
    (t) async {
      final view = CanvasSnapshot(t);
      final reference = await _open(t, view, InkMode.baseline);
      final stages = <List<int>>[];
      for (int id = 1; id <= 3; id++) {
        await _stroke(t, view, id);
        await t.pumpAndSettle();
        stages.add(pixels(reference));
      }
      await view.close();
      final doc = await _open(t, view, InkMode.viewport);
      final file = t.widget<DrawingPage>(find.byType(DrawingPage)).sketchFile!;
      for (int id = 1; id <= 3; id++) {
        await _stroke(t, view, id);
        expect(
          doc.undoCount,
          0,
          reason: 'stroke $id unexpectedly drained prior ink',
        );
        expect(view.paper.queuedPenSamples, 7 * (id - 1));
        expect(doc.wetStroke, true);
      }
      await t.pumpAndSettle();
      expect(doc.undoCount, 3);
      expect(doc.editableStrokeCount, 3);
      expect(view.paper.queuedPenSamples, 0);
      expect(pixels(doc), stages.last);
      final edit = doc.editLastStroke()!;
      final replay = edit.preview();
      await t.pumpAndSettle();
      expect(await replay, isTrue);
      expect(pixels(doc), stages.last);
      edit.cancel();
      for (final expected in stages.reversed) {
        expect(pixels(doc), expected);
        doc.undo();
      }
      expect(doc.tiles, isEmpty);
      for (final expected in stages) {
        doc.redo();
        expect(pixels(doc), expected);
      }
      await view.close();
      final reloaded = Sketch();
      expect(await t.runAsync(() => SketchStore(file).open(reloaded)), true);
      expect(pixels(reloaded), stages.last);
    },
  );

  testWidgets(
    'cancelling a queued contact preserves the predecessor, commands fence remaining ink',
    (t) async {
      final view = CanvasSnapshot(t);
      final doc = await _open(t, view, InkMode.viewport);
      await _stroke(t, view, 1);
      await _stroke(t, view, 2, cancel: true);
      expect(doc.undoCount, 0);
      expect(view.paper.queuedPenSamples, 0);
      await _stroke(t, view, 3);
      expect(view.paper.queuedPenSamples, 7);
      await t.tap(find.byTooltip('Layers'));
      expect(doc.undoCount, 0);
      expect(doc.wetStroke, true);
      await t.pumpAndSettle();
      expect(doc.undoCount, 2);
      expect(doc.wetStroke, isFalse);
      expect(view.paper.queuedPenSamples, 0);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();
      await view.close();
    },
  );

  testWidgets(
    'palm while a follower is down does not drain, cancellation and close remain safe',
    (t) async {
      final view = CanvasSnapshot(t);
      final doc = await _open(t, view, InkMode.viewport);
      await _stroke(t, view, 1);
      await _stroke(t, view, 2, hold: true);
      final palm = await t.startGesture(view.screen(80, 115), pointer: 30);
      await palm.up();
      expect(doc.undoCount, 0);
      expect(view.paper.queuedPenSamples, 7);
      await t.sendEventToBinding(
        PointerCancelEvent(
          pointer: 2,
          kind: PointerDeviceKind.stylus,
          position: view.screen(280, 107),
        ),
      );
      await _stroke(t, view, 3);
      final file = t.widget<DrawingPage>(find.byType(DrawingPage)).sketchFile!;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(doc.undoCount, 0);
      // Exercise the timer without relying on any further frame callbacks.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 1));
      expect(doc.wetStroke, false);
      expect(doc.undoCount, 2);
      expect(view.paper.queuedPenSamples, 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      await view.close();
      final reloaded = Sketch();
      expect(await t.runAsync(() => SketchStore(file).open(reloaded)), true);
      expect(pixels(reloaded), pixels(doc));
    },
  );

  testWidgets('six contacts never force unbounded work on input', (t) async {
    final view = CanvasSnapshot(t);
    final doc = await _open(t, view, InkMode.viewport);
    for (int i = 1; i <= 6; i++) {
      await _stroke(t, view, i, count: 1);
      expect(doc.undoCount, 0);
    }
    expect(view.paper.queuedPenSamples, 10);
    await t.pumpAndSettle();
    expect(doc.undoCount, 6);
    expect(view.paper.queuedPenSamples, 0);
    await view.close();
  });

  for (final count in [0, 6, 132]) {
    testWidgets(
      'queued gesture keeps exact samples through tap, takeover or capacity $count',
      (t) async {
        final view = CanvasSnapshot(t);
        List<int>? expected;
        for (final mode in [InkMode.baseline, InkMode.viewport]) {
          final doc = await _open(t, view, mode);
          await _stroke(t, view, 1);
          await _stroke(t, view, 2, count: count, pauseAt: count == 6 ? 4 : 0);
          if (mode == InkMode.viewport && count != 6) expect(doc.undoCount, 0);
          await t.pumpAndSettle();
          expect(doc.undoCount, 2);
          expect(view.paper.queuedPenSamples, 0);
          expected ??= pixels(doc);
          expect(pixels(doc), expected);
          await view.close();
        }
      },
    );
  }
}
