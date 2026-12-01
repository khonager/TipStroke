import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/main.dart';

void main() {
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
      final g = GestureOptions()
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
      expect(restored.holdMs, 1500);
      expect(restored.fillAnimationMs, 1250);
      restored.restore({'fillAnimationMs': 99999});
      expect(restored.fillAnimationMs, 5000);
    },
  );
  testWidgets(
    'a two-finger undo cancels provisional touch ink and reverses only the finished stroke',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('ts-gesture-');
      addTearDown(() => dir.deleteSync(recursive: true));
      await tester.pumpWidget(
        MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/lab'))),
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
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
    },
  );
}
