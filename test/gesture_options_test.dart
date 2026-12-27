import 'dart:io';
import 'package:ink_lab/drawing_time.dart';
import 'support/canvas_snapshot.dart';
import 'support/pending_io.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/gesture_panel.dart';
import 'package:ink_lab/tip_adjustments.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  testWidgets('Privacy policy opens locally from Settings', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showGestureSettings(context, GestureOptions(), TipAdjustments()),
        child: const Text('Open'),
      ))),
    ));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.text('About and privacy'));
    await t.pumpAndSettle();
    final policy = find.text('Privacy policy');
    await t.scrollUntilVisible(policy, 160, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(policy);
    for (var i = 0; i < 80 && find.byType(SelectableText).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
      await t.pump();
    }
    await t.pumpAndSettle();
    final text = t.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(text, contains('TipStroke privacy policy'));
    expect(text, contains('original photographs'));
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.byType(SelectableText), findsNothing);
  });

  testWidgets('iPad offers Pencil overrides and preserves the system default', (t) async {
    final options = GestureOptions();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showGestureSettings(context, options, TipAdjustments()),
        child: const Text('Open'),
      ))),
    ));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Gestures and pen'));
    await t.pumpAndSettle();
    final inApp = find.text('Rotate in TipStroke');
    await t.ensureVisible(inApp);
    await t.pumpAndSettle();
    expect(options.rotateInApp, isFalse);
    await t.tap(inApp);
    await t.pumpAndSettle();
    expect((GestureOptions()..restore(options.toJson())).rotateInApp, isTrue);
    expect(options.rotationLocked, isFalse);
    final system = find.text('Use iPadOS Pencil actions');
    await t.scrollUntilVisible(system, 160, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    expect(options.systemPencilActions, isTrue);
    expect(find.text('Apple Pencil double-tap'), findsNothing);
    await t.tap(system);
    await t.pumpAndSettle();
    expect(find.text('Apple Pencil double-tap'), findsOneWidget);
    expect(find.text('Apple Pencil Pro squeeze'), findsOneWidget);
    final restored = GestureOptions()..restore(options.toJson());
    expect(restored.systemPencilActions, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('fill slider increases from 0.01× to 1×', (tester) async {
    final options = GestureOptions();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showGestureSettings(context, options, TipAdjustments()),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drawing'));
    await tester.pumpAndSettle();
    final slider = find.byWidgetPredicate(
      (w) => w is Slider && w.divisions == 99,
    );
    await tester.scrollUntilVisible(
      slider,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Fill animation 0.5×'), findsOneWidget);
    final rect = tester.getRect(slider);
    await tester.tapAt(rect.centerLeft + const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(find.text('Fill animation 0.01×'), findsOneWidget);
    expect(options.fillAnimationMs, 25000);
    await tester.tapAt(rect.centerRight - const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(find.text('Fill animation 1×'), findsOneWidget);
    expect(options.fillAnimationMs, 0);
  });

  test('fill speed defaults to half speed and round trips every step', () {
    final options = GestureOptions();
    expect(options.fillSpeed, .5);
    for (var step = 1; step <= 100; step++) {
      options.fillSpeed = step / 100;
      final restored = GestureOptions()..restore(options.toJson());
      expect(
        restored.fillAnimationMs,
        step >= 50 ? (100 - step) * 10 : (25000 / step).round(),
      );
      expect((restored.fillSpeed * 100).round(), step);
    }
  });

  test(
    'a pan, a slow hold and a cancelled contact cannot trigger a tap shortcut',
    () {
      final chord = TouchChord();
      void down() {
        chord.down(1, Offset.zero, Duration.zero);
        chord.down(2, const Offset(20, 0), const Duration(milliseconds: 10));
      }

      int end({int ms = 80, bool cancel = false}) {
        expect(chord.up(1, Duration(milliseconds: ms), cancelled: cancel), 0);
        return chord.up(2, Duration(milliseconds: ms));
      }

      down();
      expect(end(), 2);
      down();
      chord.move(1, const Offset(20, 0));
      expect(end(), 0);
      down();
      expect(end(ms: 500), 0);
      down();
      expect(end(cancel: true), 0);
      down();
      chord.down(3, const Offset(10, 15), const Duration(milliseconds: 15));
      expect(chord.up(3, const Duration(milliseconds: 50)), 0);
      expect(end(), 3);
    },
  );
  test(
    'preferences retain gesture assignments and clamp out-of-range delays',
    () {
      expect(GestureOptions().returnOnEmptyErase, isTrue);
      expect(GestureOptions().oneStrokeEraser, isFalse);
      final g = GestureOptions()
        ..oneStrokeEraser = true
        ..returnOnEmptyErase = false
        ..drag = FingerDrag.navigate
        ..fillAnimationMs = 1250
        ..two = PenShortcut.pick
        ..secondary = PenShortcut.redo
        ..rejectPalm = false;
      final restored = GestureOptions()
        ..restore({...g.toJson(), 'holdMs': 99999});
      expect(restored.drag, FingerDrag.navigate);
      expect(restored.two, PenShortcut.pick);
      expect(restored.secondary, PenShortcut.redo);
      expect(restored.rejectPalm, false);
      expect(restored.oneStrokeEraser, isTrue);
      expect(restored.returnOnEmptyErase, isFalse);
      expect(restored.holdMs, 1500);
      expect(restored.fillAnimationMs, 1250);
      restored.restore({'fillAnimationMs': 99999});
      expect(restored.fillAnimationMs, 25000);
    },
  );
  testWidgets(
    'one-finger shortcuts preview color and complete a moved contact only once',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('ts-drag-settings-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final clock = DrawingTime(dir);
      await tester.pumpWidget(
        MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/lab'), drawingTime: clock)),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      final dynamic editor = tester.state(find.byType(DrawingPage));
      for (
        int i = 0;
        i < 80 && (surface.evaluate().isEmpty || editor.brushPrefs == null);
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      final doc = editor.doc as Sketch;
      final gestures = editor.brushPrefs.gestures as GestureOptions;
      final p = tester.getCenter(surface);
      final q = p + const Offset(32, 0);
      await tester.dragFrom(p, const Offset(20, 0));
      await tester.pump();
      expect(doc.canUndo, isTrue);
      gestures.drag = FingerDrag.undo;
      await tester.tapAt(p);
      expect(doc.canUndo, isTrue);
      final cancelled = await tester.startGesture(p);
      await cancelled.moveTo(q);
      await cancelled.cancel();
      expect(doc.canUndo, isTrue);
      await tester.dragFrom(p, const Offset(24, 0));
      await tester.pump();
      expect(doc.canUndo, isFalse);
      gestures.drag = FingerDrag.redo;
      await tester.dragFrom(p, const Offset(24, 0));
      await tester.pump();
      expect(doc.canUndo, isTrue);
      gestures.drag = FingerDrag.pick;
      doc.color = 0xff29ab42;
      final original = doc.color;
      final preview = find.byKey(const ValueKey('finger-color-preview'));
      final pick = await tester.startGesture(p);
      await pick.moveTo(q);
      await tester.pump();
      expect(preview, findsOneWidget);
      final lens = find.byType(RawMagnifier);
      final magnifier = tester.widget<RawMagnifier>(lens);
      expect(magnifier.magnificationScale, 5);
      expect(tester.getCenter(lens) + magnifier.focalPointOffset, q);
      expect(tester.getCenter(lens).dy, lessThan(q.dy));

      expect(doc.color, original);
      final second = await tester.startGesture(p + const Offset(0, 42));
      await tester.pump();
      expect(preview, findsNothing);
      await second.up();
      await pick.up();
      expect(doc.color, original);
      final finalPick = await tester.startGesture(p);
      await finalPick.moveTo(q);
      await tester.pump();
      expect(preview, findsOneWidget);
      final sampled =
          (tester.widget<DecoratedBox>(preview).decoration as BoxDecoration)
              .color!
              .toARGB32();
      await finalPick.up();
      await tester.pump();
      expect(doc.color, sampled);
      expect(doc.color, isNot(original));
      expect(preview, findsNothing);
      gestures.drag = FingerDrag.draw;
      final undoBeforeHold = doc.undoCount;
      doc.color = original;
      final held = await tester.startGesture(p);
      await tester.pump(Duration(milliseconds: gestures.holdMs + 1));
      expect(preview, findsOneWidget);
      await held.moveTo(q);
      await tester.pump();
      expect(doc.color, original);
      await held.up();
      await tester.pump();
      expect(doc.color, sampled);
      expect(doc.undoCount, undoBeforeHold);
      await CanvasSnapshot(tester).close();
      await finishIO(tester, clock.pause());
    },
  );
  testWidgets(
    'a two-finger undo cancels provisional touch ink and reverses only the finished stroke',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('ts-gesture-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final clock = DrawingTime(dir);
      await tester.pumpWidget(
        MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/lab'), drawingTime: clock)),
      );
      final canvas = find.byKey(const ValueKey('drawing-surface'));
      for (var i = 0; i < 70 && canvas.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      final p = tester.getCenter(canvas);
      await tester.dragFrom(p, const Offset(20, 0));
      await tester.pump();
      bool enabled(IconData icon) =>
          tester
              .widget<IconButton>(find.widgetWithIcon(IconButton, icon))
              .onPressed !=
          null;
      expect(enabled(Icons.undo), true);
      expect(enabled(Icons.redo), false);
      final a = await tester.createGesture(
            pointer: 21,
            kind: PointerDeviceKind.touch,
          ),
          b = await tester.createGesture(
            pointer: 22,
            kind: PointerDeviceKind.touch,
          );
      await a.down(p);
      await b.down(p + const Offset(12, 1));
      await a.up();
      await b.up();
      await tester.pump();
      expect(enabled(Icons.undo), false);
      expect(enabled(Icons.redo), true);
      await CanvasSnapshot(tester).close();
      await finishIO(tester, clock.pause());
    },
  );
}
