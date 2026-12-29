import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/undo_button.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets(
    'held undo retracts a stroke while a tap restores pixels immediately',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(
        Sketch(width: 256, height: 128)..setBackground(0xffffffff, 1),
      );
      final doc = view.paper.widget.doc as Sketch;
      doc
        ..tool = DrawingTool.pen
        ..libraryBrush = null
        ..nib = InkNib.direct
        ..changeTipSize(12)
        ..color = 0xffef3020;
      final start = view.screen(40, 64), end = view.screen(214, 64);
      final pen = await t.startGesture(start, kind: PointerDeviceKind.stylus);
      for (var x = 48.0; x <= 224; x += 8) {
        await pen.moveTo(view.screen(x, 64));
      }
      await pen.up();
      await t.pump();
      expect(doc.undoTrails(), isNotEmpty);
      int pixel(int Function(int, int) image, Offset p) =>
          image(p.dx.floor(), p.dy.floor());
      final painted = await view.pixels();
      expect(pixel(painted, start), 0xef3020ff);
      expect(pixel(painted, end), 0xef3020ff);
      final undo = find.byTooltip('Undo');
      final held = await t.startGesture(t.getCenter(undo));
      await t.pump(kLongPressTimeout);
      await t.pump();
      await t.pump(const Duration(milliseconds: 72));
      expect(doc.read(40, 64), 0);
      final halfway = await view.pixels();
      expect(pixel(halfway, start), 0xef3020ff);
      expect(pixel(halfway, end), 0xffffffff);
      await held.up();
      await t.pump(const Duration(milliseconds: 100));
      expect(pixel(await view.pixels(), start), 0xffffffff);
      await t.tap(find.byTooltip('Redo'));
      await t.pump();
      expect(pixel(await view.pixels(), end), 0xef3020ff);
      await t.tap(undo);
      await t.pump();
      expect(view.paper.fillFeedback.animation.isAnimating, isFalse);
      expect(pixel(await view.pixels(), start), 0xffffffff);
      await view.close();
    },
  );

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
