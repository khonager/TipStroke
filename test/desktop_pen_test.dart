import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/gesture_panel.dart';
import 'package:ink_lab/tip_adjustments.dart';
import 'package:ink_lab/tablet_buttons.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  setUp(() => rootBundle.evict('assets/brushes/android_presets.json'));
  Future<GestureOptions> loaded(WidgetTester t, CanvasSnapshot view) async {
    final dynamic editor = t.state(find.byType(DrawingPage));
    for (var i = 0; i < 300 && editor.brushPrefs == null; i++) {
      await view.cycle();
    }
    expect(editor.brushPrefs, isNotNull, reason: editor.error as String?);
    final options = editor.brushPrefs.gestures as GestureOptions;
    expect(view.paper.widget.gestures, same(options));
    return options;
  }

  testWidgets(
    'Windows pen contact, barrel, eraser signal and inverted end stay distinct',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 512, height: 512));
      try {
        final doc = view.paper.widget.doc as Sketch;
        final options = await loaded(t, view);
        options.primary = PenShortcut.eraser;
        options.secondary = PenShortcut.undo;
        final center = view.screen(256, 256);
        // Windows Ink normalizes pressure to 0..1024. Its eraser signal (5)
        // and physical inversion are independent in Flutter's Windows runner.
        final down = PointerDownEvent(
          pointer: 81,
          kind: PointerDeviceKind.stylus,
          position: center,
          pressure: 720,
          pressureMin: 0,
          pressureMax: 1024,
          buttons: kStylusContact,
        );
        await t.sendEventToBinding(down);
        expect(view.paper.pressure(view.paper.lastPenEvent), 720 / 1024);
        await t.sendEventToBinding(
          PointerUpEvent(pointer: 81, kind: down.kind, position: center),
        );
        await view.settleInk();
        final ink = doc.read(256, 256);
        expect(ink >>> 24, greaterThan(0));
        expect(doc.undoCount, 1);

        Future<void> button(int buttons) async {
          final gesture = await t.startGesture(
            center,
            kind: down.kind,
            buttons: buttons,
          );
          await gesture.moveBy(const Offset(14, 0));
          await gesture.moveBy(const Offset(16, 0));
          await gesture.up();
          await view.settleInk();
        }

        for (final tool in [DrawingTool.eraser, DrawingTool.pen]) {
          await button(kStylusContact | kPrimaryStylusButton);
          expect(doc.tool, tool);
          expect(doc.read(256, 256), ink);
          expect(doc.undoCount, 1);
        }
        const signal = kStylusContact | kSecondaryStylusButton;
        Future<TestGesture> inverted(Offset point) => t.startGesture(
          point,
          kind: PointerDeviceKind.invertedStylus,
          buttons: signal,
        );
        expect(options.penEnd, PenEnd.erase);
        final end = await inverted(center);
        expect(doc.tool, DrawingTool.eraser);
        await end.up();
        await view.settleInk();
        expect(doc.tool, DrawingTool.pen);
        expect(doc.read(256, 256) >>> 24, lessThan(ink >>> 24));
        expect(doc.undoCount, 2);
        await button(signal);
        expect(doc.read(256, 256), ink);
        expect(doc.undoCount, 1);

        options.penEnd = PenEnd.disabled;
        final ignored = await inverted(center);
        await ignored.moveTo(view.screen(320, 256));
        await ignored.up();
        await view.settleInk();
        expect(doc.read(256, 256), ink);
        expect(doc.read(320, 256), 0);
        expect(doc.undoCount, 1);
        options.penEnd = PenEnd.draw;
        await (await inverted(view.screen(320, 256))).up();
        await view.settleInk();
        expect(doc.read(320, 256), isNot(0));
        expect(doc.undoCount, 2);
      } finally {
        await view.close();
      }
    },
    variant: windows,
  );

  testWidgets(
    'Windows driver mappings consume only assigned clicks and key presses',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 512, height: 512));
      try {
        final doc = view.paper.widget.doc as Sketch;
        final options = await loaded(t, view);
        const delta = Offset(12, 9);
        Future<void> mouse(int buttons) async {
          final gesture = await t.startGesture(
            view.screen(256, 256),
            kind: PointerDeviceKind.mouse,
            buttons: buttons,
          );
          await gesture.moveBy(delta);
          await gesture.up();
          await view.settleInk();
        }

        final start = view.paper.pan as Offset;
        options.tabletButtons['Mouse right'] = PenShortcut.eraser;
        await mouse(kSecondaryMouseButton);
        expect(doc.tool, DrawingTool.eraser);
        expect(view.paper.pan, start);
        options.tabletButtons['Ctrl + F9'] = PenShortcut.eraser;
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyDownEvent(LogicalKeyboardKey.f9);
        await t.sendKeyRepeatEvent(LogicalKeyboardKey.f9);
        final simultaneous = await t.startGesture(
          view.screen(256, 256),
          kind: PointerDeviceKind.stylus,
        );
        await t.sendKeyUpEvent(LogicalKeyboardKey.f9);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await simultaneous.moveBy(delta);
        await simultaneous.up();
        await view.settleInk();
        expect(doc.undoCount, 0);
        expect(doc.tool, DrawingTool.pen);
        options.tabletButtons.remove('Mouse right');
        for (final button in [kSecondaryMouseButton, kMiddleMouseButton]) {
          final before = view.paper.pan as Offset;
          await mouse(button);
          expect(view.paper.pan, before + delta);
          expect(doc.undoCount, 0);
        }
        await mouse(kPrimaryMouseButton);
        expect(doc.read(256, 256), isNot(0));
        expect(doc.undoCount, 1);
      } finally {
        await view.close();
      }
    },
    variant: windows,
  );

  testWidgets(
    'learn distinguishes pen signals from driver mouse and keyboard, restore and remove',
    (t) async {
      final options = GestureOptions();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showGestureSettings(context, options, TipAdjustments()),
                child: const Text('Settings'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Gestures and pen'));
      await t.pumpAndSettle();
      final assign = find.text('Assign tablet button');
      final pad = find.byKey(const ValueKey('tablet-button-pad'));
      Future<void> learn() async {
        await t.scrollUntilVisible(
          assign,
          128,
          scrollable: find.byType(Scrollable).first,
        );
        await t.ensureVisible(assign);
        await t.pumpAndSettle();
        await t.tap(assign);
        await t.pumpAndSettle();
        expect(pad, findsOneWidget);
      }

      Future<void> send(PointerDeviceKind kind, int buttons) async {
        final gesture = await t.startGesture(
          t.getCenter(pad),
          kind: kind,
          buttons: buttons,
        );
        await gesture.up();
        await t.pumpAndSettle();
      }

      Future<void> choose(String label) async {
        await t.tap(find.widgetWithText(SimpleDialogOption, label));
        await t.pumpAndSettle();
      }

      await learn();
      await send(PointerDeviceKind.mouse, kPrimaryMouseButton);
      expect(pad, findsOneWidget);
      await send(PointerDeviceKind.mouse, kSecondaryMouseButton);
      await choose('Undo');
      await learn();
      await send(
        PointerDeviceKind.stylus,
        kStylusContact | kPrimaryStylusButton,
      );
      await choose('Redo');
      await learn();
      await send(
        PointerDeviceKind.stylus,
        kStylusContact | kSecondaryStylusButton,
      );
      await choose('Pick color');
      await learn();
      await send(
        PointerDeviceKind.invertedStylus,
        kStylusContact | kSecondaryStylusButton,
      );
      await choose('Use the selected tool');
      await learn();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.f9);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await choose('Next pinned tip');
      await learn();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      final copy = GestureOptions()..restore(options.toJson());
      expect(copy.tabletButtons, {
        'Mouse right': PenShortcut.undo,
        'Ctrl + F9': PenShortcut.nextTip,
      });
      expect(copy.primary, PenShortcut.redo);
      expect(copy.secondary, PenShortcut.pick);
      expect(copy.penEnd, PenEnd.draw);
      await t.ensureVisible(find.byTooltip('Remove binding').first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Remove binding').first);
      await t.pumpAndSettle();
      expect(options.tabletButtons, {'Ctrl + F9': PenShortcut.nextTip});
      expect(t.takeException(), isNull);
    },
    variant: windows,
  );

  testWidgets(
    'Linux hover press then contact switches once, cancel releases the shortcut',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 512, height: 512));
      try {
        final options = await loaded(t, view);
        options.primary = PenShortcut.eraser;
        final doc = view.paper.widget.doc as Sketch;
        final point = view.screen(256, 256);
        const pen = PointerDeviceKind.stylus;
        await t.sendEventToBinding(
          PointerDownEvent(
            pointer: 91,
            kind: pen,
            position: point,
            buttons: kPrimaryStylusButton,
          ),
        );
        expect(doc.tool, DrawingTool.eraser);
        await t.sendEventToBinding(
          PointerMoveEvent(
            pointer: 91,
            kind: pen,
            position: point,
            buttons: kStylusContact | kPrimaryStylusButton,
          ),
        );
        await t.sendEventToBinding(
          PointerCancelEvent(pointer: 91, kind: pen, position: point),
        );
        await view.settleInk();
        expect(doc.tool, DrawingTool.eraser);
        expect(doc.undoCount, 0);
        final next = await t.startGesture(
          point,
          kind: pen,
          buttons: kStylusContact | kPrimaryStylusButton,
        );
        await next.up();
        expect(doc.tool, DrawingTool.pen);
        final ink = await t.startGesture(point, kind: pen);
        await ink.up();
        await view.settleInk();
        expect(doc.undoCount, 1);
      } finally {
        await view.close();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  test('no ambiguity for secondary mouse button, unreported inputs or primary click', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final pair in [
      (kPrimaryMouseButton, null),
      (kSecondaryMouseButton, 'Mouse right'),
      (kMiddleMouseButton, 'Mouse middle'),
      (kBackMouseButton, 'Mouse back'),
      (kForwardMouseButton, 'Mouse forward'),
    ]) {
      expect(
        TabletButtons.signal(
          PointerDownEvent(kind: PointerDeviceKind.mouse, buttons: pair.$1),
        ),
        pair.$2,
      );
    }
    expect(
      TabletButtons.signal(
        const PointerDownEvent(
          kind: PointerDeviceKind.touch,
          buttons: kSecondaryMouseButton,
        ),
      ),
      isNull,
    );
    expect(
      (GestureOptions()..restore({'penEnd': 'future'})).penEnd,
      PenEnd.erase,
    );
  });
}
