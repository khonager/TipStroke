import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_adjustment_stamp.dart';
import 'package:ink_lab/tip_controls.dart';

import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'bookmarks survive a preferences reload, scoped by tip and unit',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-marks');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(dir);
      final doc = Sketch()
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..tips = prefs.tips;
      final id = doc.adjustmentId;
      for (var i = 1; i <= 9; i++) {
        doc.tips.toggle('size:px:$id', i.toDouble());
      }
      doc.tips.toggle('opacity:$id', .8);
      await prefs.save();
      final saved = await BrushPreferences.load(dir);
      expect(saved.tips.marks('size:px:$id'), [2, 3, 4, 5, 6, 7, 8, 9]);
      expect(saved.tips.marks('size:dp:$id'), isEmpty);
      expect(saved.tips.marks('opacity:$id'), [.8]);
      doc.tool = DrawingTool.eraser;
      expect(saved.tips.marks('opacity:${doc.adjustmentId}'), isEmpty);
    },
  );
  for (final vertical in [true, false]) {
    testWidgets(
      'thumb toggles marks and drags snap on both tracks vertical=$vertical',
      (t) async {
        final doc = Sketch(width: 128, height: 128)
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..changeTipSize(64)
          ..tipOpacity = .43;
        final drag = TipPanelDrag();
        var saves = 0;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  height: vertical ? 440 : 44,
                  width: vertical ? 44 : 440,
                  child: StatefulBuilder(
                    builder: (_, update) => TipControls(
                      doc: doc,
                      vertical: vertical,
                      drag: drag,
                      onPreview: (_) {},
                      onFinished: () => saves++,
                      onChanged: () => update(() {}),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        for (final size in [true, false]) {
          final key = '${size ? "size:px" : "opacity"}:${doc.adjustmentId}';
          final finder = find.byKey(
            ValueKey(size ? 'tip-Size' : 'tip-Opacity'),
          );
          final box = t.getRect(finder);
          final start = vertical ? box.bottomCenter : box.centerLeft;
          final axis = vertical ? const Offset(0, -1) : const Offset(1, 0);
          final at =
              start +
              axis *
                  (16 +
                      (size ? .5 : .4) *
                          ((vertical ? box.height : box.width) - 32));
          await t.tapAt(at);
          await t.pump();
          expect(doc.tips.marks(key), [size ? 64 : .43]);
          await t.tapAt(at + axis * 40);
          await t.pump();
          final gesture = await t.startGesture(at + axis * 40);
          await gesture.moveTo(at + axis * 3);
          await t.pump();
          await gesture.up();
          await t.pump();
          expect(size ? doc.size : doc.tipOpacity, size ? 64 : .43);
          await t.tapAt(at);
          await t.pump();
          expect(doc.tips.marks(key), isEmpty);
        }
        expect(saves, 8);
      },
    );
  }
  testWidgets(
    'switching tips shows a temporary full-size dab until timeout or touch',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final ink = find.byKey(const ValueKey('tip-button-ink-v1'));
      for (var i = 0; i < 80 && ink.hitTestable().evaluate().isEmpty; i++) {
        await view.cycle();
      }
      await t.binding.setSurfaceSize(const Size(360, 780));
      await t.pump();
      final doc = view.paper.widget.doc as Sketch;
      doc.color = 0xffee1010;
      final history = doc.undoToken;
      await t.tap(ink);
      await t.pump();
      expect(find.text('Ink'), findsOneWidget);
      expect(find.byType(TipAdjustmentStamp), findsOneWidget);
      expect(find.textContaining('${doc.size.round()} px  ·'), findsOneWidget);
      final center = t.getCenter(view.canvas);
      final pixels = await view.pixels();
      expect(pixels(center.dx.floor(), center.dy.floor()), 0xee1010ff);
      expect(doc.read(128, 128), 0);
      expect(doc.undoToken, same(history));
      await t.pump(const Duration(milliseconds: 901));
      expect(find.text('Ink'), findsOneWidget); // The group title remains.
      expect(find.byType(TipAdjustmentStamp), findsNothing);

      await t.tap(find.byKey(const ValueKey('tip-button-pencil-v1')));
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(ink);
      await t.pump(const Duration(milliseconds: 450));
      await t.pump();
      expect(find.text('Ink'), findsNWidgets(2));
      expect(find.byType(TipAdjustmentStamp), findsOneWidget);
      final touch = await t.startGesture(center);
      await t.pump();
      expect(find.text('Ink'), findsOneWidget); // The group title remains.
      expect(find.byType(TipAdjustmentStamp), findsNothing);
      await touch.up();
      await t.pump();
      await view.close();
    },
  );
}
