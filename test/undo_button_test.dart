import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/undo_button.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('a tap undoes one, holding repeats and release preserves redo', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128));
    final doc = view.paper.widget.doc as Sketch;
    for (final x in [15.0, 40.0, 65.0, 90.0, 115.0]) {
      await t.tapAt(view.screen(x, 50), kind: PointerDeviceKind.stylus);
      await t.pump();
    }
    expect(doc.undoCount, 5);
    final button = find.byTooltip('Undo');
    await t.tap(button);
    await t.pump();
    expect(doc.undoCount, 4);
    final held = await t.startGesture(t.getCenter(button));
    await t.pump(kLongPressTimeout);
    await t.pump();
    expect(doc.undoCount, 3);
    await t.pump(const Duration(milliseconds: 190));
    expect(doc.undoCount, 2);
    await t.pump(const Duration(milliseconds: 190));
    expect(doc.undoCount, 1);
    await held.up();
    await t.pump(const Duration(seconds: 1));
    expect(doc.undoCount, 1);
    expect(doc.redoCount, 4);
    await t.tap(find.byTooltip('Redo'));
    await t.pump();
    expect(doc.undoCount, 2);
    await view.close();
  });

  testWidgets(
    'cancellation and empty history stop a hold without queued steps',
    (t) async {
      var count = 4;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => UndoButton(
                icon: const Icon(Icons.undo),
                onPressed: count == 0 ? null : () => update(() => count--),
              ),
            ),
          ),
        ),
      );
      Future<TestGesture> start() async {
        final gesture = await t.startGesture(
          t.getCenter(find.byTooltip('Undo')),
          kind: PointerDeviceKind.stylus,
        );
        await t.pump(kLongPressTimeout);
        await t.pump();
        return gesture;
      }

      final first = await start();
      expect(count, 3);
      await t.pump(const Duration(seconds: 2));
      expect(count, 2);
      await first.cancel();
      await t.pump(const Duration(seconds: 1));
      expect(count, 2);
      final second = await start();
      await t.pump(const Duration(milliseconds: 200));
      expect(count, 0);
      await t.pumpAndSettle();
      await second.up();
      await t.pump();
      expect(count, 0);
    },
  );
}
