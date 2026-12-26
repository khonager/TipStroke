import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show ListTile, TextButton;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/processing_trail.dart';
import 'package:ink_lab/progress_settings.dart';
import 'package:ink_lab/sketch.dart';

import 'studio_texture_test.dart' show pixels;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

const _pen = PointerDeviceKind.stylus;

Future<Sketch> _open(
  WidgetTester t,
  CanvasSnapshot view,
  InkMode mode, {
  double size = 44,
}) async {
  await view.open(Sketch(width: 384, height: 240));
  await t.pumpAndSettle();
  final GestureOptions gestures = view.paper.widget.gestures;
  gestures
    ..drag = FingerDrag.draw
    ..primary = PenShortcut.none
    ..hold = PenShortcut.none;
  final Sketch doc = view.paper.widget.doc;
  doc
    ..inkMode = mode
    ..tool = DrawingTool.pen
    ..libraryBrush = ((await t.runAsync(paintTip))!..stabilization = 0)
    ..size = size
    ..color = 0xff291366;
  await t.pump();
  return doc;
}

Future<void> _tap(
  WidgetTester t,
  Offset at, {
  PointerDeviceKind kind = _pen,
}) async {
  final pen = await t.startGesture(at, kind: kind);
  await pen.up();
}

void main() {
  testWidgets(
    'rendering panel observes a release without fencing the next pen',
    (t) async {
      final view = CanvasSnapshot(t);
      final doc = await _open(t, view, InkMode.viewport, size: 320);
      doc.activeBrush!.spacing = .1;
      final standard = find.widgetWithText(ListTile, InkMode.baseline.label);
      final pending = find.text('Finishing strokes…');
      Future<void> inspect() async {
        await t.tap(find.byTooltip('Canvas actions'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 160));
        await t.ensureVisible(find.text('Brush rendering'));
        await t.pump();
        await t.tap(find.text('Brush rendering'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        await t.pump();
        expect(view.paper.viewportPending, isTrue);
        expect(pending, findsOneWidget);
        expect(t.widget<ListTile>(standard).enabled, isFalse);
        expect(
          t
              .widget<TextButton>(
                find.widgetWithText(TextButton, 'Eight-stroke test'),
              )
              .onPressed,
          isNull,
        );
        expect(find.text('Compare last stroke'), findsNothing);
        expect(find.textContaining(' moves'), findsNothing);
      }

      try {
        // Cross the entire document several times before the first frame.
        // Keep the first lift expensive enough to span both route transitions.
        final pen = await t.startGesture(view.screen(65, 54), kind: _pen);
        for (var i = 0; i < 48; i++) {
          await pen.moveTo(view.screen(i.isEven ? 310 : 65, 54));
        }
        await pen.up();
        await inspect();
        await t.binding.handlePopRoute();
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        await t.pump();
        expect(pending, findsNothing);
        expect(view.paper.viewportPending, isTrue);
        await _tap(t, view.screen(148, 222));
        expect(view.paper.processingIncompatibleHits, 0);
        expect(view.paper.processingCapacityHits, 0);
        await inspect();
        for (var i = 0; i < 600 && view.paper.viewportPending == true; i++) {
          if (view.paper.orderedInk.busy == true) {
            await view.cycle();
          } else {
            await t.pump(const Duration(milliseconds: 16));
          }
        }
        await t.pumpAndSettle();
        expect(pending, findsNothing);
        expect(doc.undoCount, 2);
        expect(doc.inkMode, InkMode.viewport);
        expect(t.widget<ListTile>(standard).enabled, isTrue);
        expect(find.textContaining('0 moves'), findsOneWidget);
        await t.ensureVisible(standard);
        await t.pumpAndSettle();
        await t.tap(standard);
        await t.pumpAndSettle();
        expect(doc.inkMode, InkMode.baseline);
        final after = pixels(doc);
        doc.undo();
        doc.redo();
        expect(pixels(doc), after);
      } finally {
        await view.close();
      }
    },
  );

  testWidgets(
    'pen, primary mouse and finger cross the paper edge without losing pending paint',
    (t) async {
      final view = CanvasSnapshot(t);
      List<int>? serial;
      for (final mode in [InkMode.baseline, InkMode.viewport]) {
        final doc = await _open(t, view, mode);
        try {
          await _tap(t, view.screen(120, 164));
          await _tap(t, view.screen(45, -4));
          expect(view.paper.queuedPenSamples, 0);
          // Held, unassigned barrel button, ordinary pen, mouse and finger.
          for (final (i, kind) in [
            _pen,
            _pen,
            PointerDeviceKind.mouse,
            PointerDeviceKind.touch,
          ].indexed) {
            final x = 90.0 + i * 63;
            final gesture = await t.startGesture(
              view.screen(x, -7),
              kind: kind,
              buttons: i == 0
                  ? kStylusContact | kPrimaryStylusButton
                  : kPrimaryButton,
            );
            await gesture.moveTo(
              view.screen(x, -20),
              timeStamp: const Duration(milliseconds: 6),
            );
            await gesture.moveTo(
              view.screen(x, 30),
              timeStamp: const Duration(milliseconds: 11),
            );
            await gesture.moveTo(
              view.screen(x, 79),
              timeStamp: const Duration(milliseconds: 15),
            );
            await gesture.up(timeStamp: const Duration(milliseconds: 20));
            if (mode == InkMode.viewport) {
              expect(doc.undoCount, 0);
              expect(view.paper.queuedPenSamples, 4 * (i + 1));
            }
          }
          await _tap(t, view.screen(234, 175), kind: PointerDeviceKind.mouse);
          expect(view.paper.processingCapacityHits, 0);
          expect(view.paper.processingIncompatibleHits, 0);
          await t.pumpAndSettle();
          expect(doc.undoCount, 6);
          expect(doc.read(90, 0), isNot(0));
          expect(
            doc.read(45, 0),
            0,
            reason: 'desk tap should leave no permanent mark',
          );
          serial ??= pixels(doc);
          expect(pixels(doc), serial);
        } finally {
          await view.close();
        }
      }
    },
  );

  testWidgets(
    'only the first excess tap reports capacity, and a full queue still pans',
    (t) async {
      final view = CanvasSnapshot(t);
      final doc = await _open(t, view, InkMode.viewport, size: 7);
      try {
        // Keep autosave and history, but avoid encoding 129 replay frames
        // for this queue limit check. The sustained test records normally.
        final dynamic editor = t.state(find.byType(DrawingPage));
        editor.recording?.settings = const ProgressSettings(
          limitMB: ProgressSettings.off,
        );
        const count = ProcessingTrail.maxFollowers + 1;
        final initial = doc.contactId;
        Offset dot(int i) =>
            Offset(60.0 + (i % 13) * 21, 40.0 + (i ~/ 13) * 17);
        for (int i = 0; i < count; i++) {
          final at = dot(i);
          final pen = await t.startGesture(
            view.screen(at.dx, at.dy),
            kind: _pen,
          );
          if (i == count - 1) {
            final palm = await t.startGesture(view.screen(110, 78));
            await palm.up();
          }
          await pen.up();
        }
        expect(view.paper.queuedPenSamples, count - 1);
        await _tap(t, view.screen(148, -1));
        expect(view.paper.processingCapacityHits, 0);
        expect(view.paper.processingIncompatibleHits, 0);
        await _tap(t, view.screen(320, 205));
        expect(view.paper.processingCapacityHits, 1);
        final Offset before = view.paper.pan;
        final pan = await t.startGesture(
          t.getCenter(view.canvas),
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await pan.moveBy(const Offset(11, 8));
        await pan.up();
        expect((view.paper.pan as Offset).dx, closeTo(before.dx + 11, .01));
        expect(view.paper.processingCapacityHits, 1);
        expect(view.paper.processingIncompatibleHits, 0);
        expect(doc.contactId, initial + 1);
        expect(doc.undoCount, 0);
        await t.pump();
        expect(find.textContaining('Ink queue full'), findsOneWidget);
        await t.pumpAndSettle();
        expect(doc.wetStroke, isFalse);
        expect(view.paper.queuedPenSamples, 0);
        expect(doc.contactId, initial + count);
        for (int i = 0; i < count; i++) {
          final at = dot(i);
          expect(
            doc.read(at.dx.toInt(), at.dy.toInt()),
            isNot(0),
            reason: 'missing dot $i',
          );
        }
        expect(doc.read(320, 205), 0);
      } finally {
        await view.close();
      }
    },
  );

  for (final command in [false, true]) {
    testWidgets(
      'a pending ${command ? "layer action" : "tool change"} is not queue saturation',
      (t) async {
        final view = CanvasSnapshot(t);
        final doc = await _open(t, view, InkMode.viewport);
        try {
          await _tap(t, view.screen(101, 98));
          if (command) await t.tap(find.byTooltip('Layers'));
          await _tap(
            t,
            view.screen(167, 91),
            kind: command ? _pen : PointerDeviceKind.invertedStylus,
          );
          expect(doc.undoCount, 0);
          expect(view.paper.processingIncompatibleHits, 1);
          expect(view.paper.processingCapacityHits, 0);
          await t.pump();
          expect(
            find.textContaining(
              command ? 'An action is waiting' : 'before using this tool',
            ),
            findsOneWidget,
          );
          expect(find.textContaining('queue full'), findsNothing);
          await t.pumpAndSettle();
          expect(doc.undoCount, 1);
          if (command) {
            await t.tap(find.byTooltip('Close layers'));
            await t.pumpAndSettle();
          }
        } finally {
          await view.close();
        }
      },
    );
  }

  testWidgets('lifted Viewport ink does not paint the desk outside the page', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await _open(t, view, InkMode.viewport, size: 320);
    try {
      final p = view.screen(192, -30);
      final before = await view.pixels();
      final pen = await t.startGesture(view.screen(192, 5), kind: _pen);
      for (int i = 0; i < 32; i++) {
        await pen.moveTo(view.screen(i.isEven ? 230 : 150, 6));
      }
      await pen.up();
      await t.pump();
      await t.pump();
      expect(view.paper.viewportPending, isTrue);
      final boundary =
          view.boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final x = p.dx.floor(), y = p.dy.floor();
      final pixel = await t.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        final result = bytes!.getUint32((y * image.width + x) * 4);
        image.dispose();
        return result;
      });
      expect(pixel, before(x, y));
      await t.pumpAndSettle();
      expect(doc.undoCount, 1);
      expect(doc.read(192, 0), isNot(0));
    } finally {
      await view.close();
    }
  });

  testWidgets(
    'rotated pending and following feedback stay on paper and inside the selection',
    (t) async {
      final tip = (await t.runAsync(paintTip))!;
      RevealPoint point(double x, double y) => (
        point: Offset(x, y),
        pressure: 1,
        tilt: 0,
        direction: 0,
        speed: 0,
        micros: 0,
      );
      for (final selected in [false, true]) {
        final doc = Sketch(width: 80, height: 64)
          ..inkMode = InkMode.viewport
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = 16
          ..selection = selected ? const ui.Rect.fromLTRB(20, 10, 60, 54) : null
          ..start(const Offset(-12, 20), 1, 0, 0);
        final trail = ProcessingTrail(() {}, budgetMicros: 0);
        trail.add(doc, point(92, 20));
        final follower = FollowingStroke(1, point(-12, 43));
        follower.samples.add(point(92, 43));
        trail.following.add(follower);
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)
          ..translate(90, 20)
          ..rotate(math.pi / 2);
        trail.paint(canvas, 1);
        trail.paintFollowing(canvas, doc, 1);
        final picture = recorder.endRecording();
        final data = await t.runAsync(() async {
          final image = await picture.toImage(120, 120);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          return bytes!;
        });
        picture.dispose();
        int alpha(int x, int y) =>
            data!.getUint8(((20 + x) * 120 + 89 - y) * 4 + 3);
        for (final y in [20, 43]) {
          expect(alpha(42, y), greaterThan(0));
          expect(alpha(10, y), selected ? 0 : greaterThan(0));
          expect(alpha(72, y), selected ? 0 : greaterThan(0));
          expect(alpha(-7, y), 0);
          expect(alpha(85, y), 0);
        }
        trail.discardFollowing();
        trail.clear();
        doc.cancel();
        await t.pump();
        expect(doc.tiles, isEmpty);
      }
    },
  );
}
