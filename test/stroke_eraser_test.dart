import 'package:ink_lab/tip_group_picker.dart';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

Sketch canvas() => Sketch(width: 256, height: 256)
  ..retainLastStroke = true
  ..tool = DrawingTool.pen
  ..size = 8;

void line(Sketch doc, double y, {bool vertical = false}) {
  doc.start(vertical ? Offset(y, 10) : Offset(10, y), 1, 0, 0);
  doc.extend(vertical ? Offset(y, 240) : Offset(240, y), 1, 0, 0);
  expect(doc.finish(), isTrue);
}

void main() {
  test(
    'tap removes the older line across tiles and preserves later paint',
    () async {
      final doc = canvas();
      line(doc, 64);
      doc.color = 0xff449922;
      line(doc, 150, vertical: true);
      final top = doc.read(150, 64);
      final erase = doc.beginStrokeErase(const Offset(20, 64))!;
      expect(await erase.preview(), true);
      expect(doc.read(220, 64), 0);
      expect(doc.read(150, 64), top);
      expect(await erase.finish(), true);
      expect(doc.editableStrokeCount, 1);
      expect(await doc.beginStrokeErase(const Offset(150, 64))!.finish(), true);
      expect(doc.read(150, 64), 0);
      doc.undo();
      expect(doc.read(150, 64), top);
      doc.undo();
      expect(doc.read(220, 64), isNot(0));
      doc.redo();
      expect(doc.read(220, 64), 0);
    },
  );

  test('equal ink at a crossing favors the newest pen path', () async {
    final doc = canvas();
    line(doc, 64);
    line(doc, 64, vertical: true);
    expect(await doc.beginStrokeErase(const Offset(64, 64))!.finish(), true);
    expect(doc.read(64, 200), 0);
    expect(doc.read(200, 64), isNot(0));
  });

  for (final pixel in PixelTip.values) {
    test('replay keeps ${pixel.label} on its grid', () async {
      final doc = canvas();
      line(doc, 64);
      doc.choosePixelTip(pixel);
      doc.color = 0xff228844;
      line(doc, 100, vertical: true);
      final before = List.generate(256, (y) => doc.read(100, y));
      expect(await doc.beginStrokeErase(const Offset(30, 64))!.finish(), true);
      for (var y = 0; y < 256; y++) {
        if ((y - 64).abs() > 10) expect(doc.read(100, y), before[y]);
      }
      expect(
        await doc.beginStrokeErase(const Offset(100, 100))!.finish(),
        true,
      );
      expect(doc.read(100, 100), 0);
    });
  }

  test('stationary contact removes only the top mark at a crossing', () async {
    final doc = canvas();
    line(doc, 64);
    final ink = doc.read(64, 64);
    doc.color = 0xff8234ff;
    line(doc, 64, vertical: true);
    const point = Offset(64, 64);
    final erase = doc.beginStrokeErase(point)!;
    await erase.preview();
    erase.extend(point);
    expect(await erase.finish(), true);
    expect(doc.read(64, 64), ink);
    expect(doc.read(64, 200), 0);
  });

  test(
    'sweep catches skipped samples, cancels cleanly and commits as one undo',
    () async {
      final doc = canvas();
      for (final y in [40.0, 80.0, 160.0]) {
        line(doc, y);
      }
      final count = doc.undoCount;
      StrokeErase sweep() =>
          doc.beginStrokeErase(const Offset(30, 10))!
            ..extend(const Offset(30, 100));
      final erase = sweep();
      await erase.preview();
      erase.cancel();
      expect(doc.read(30, 40), isNot(0));
      expect(doc.undoCount, count);
      expect(await sweep().finish(), true);
      expect(doc.undoCount, count + 1);
      expect(doc.read(30, 40), 0);
      expect(doc.read(30, 80), 0);
      expect(doc.read(30, 160), isNot(0));
      doc.undo();
      expect(doc.read(30, 80), isNot(0));
      expect(doc.read(30, 40), isNot(0));
    },
  );

  test(
    'frame insertion and drawing on another cel preserve independent marks',
    () async {
      final doc = canvas();
      line(doc, 60);
      doc.addFrame();
      expect(doc.beginStrokeErase(const Offset(30, 60)), isNull);
      line(doc, 60);
      doc.selectFrame(0);
      expect(doc.editableStrokeCount, 1);
      expect(await doc.beginStrokeErase(const Offset(30, 60))!.finish(), true);
      expect(doc.read(30, 60), 0);
      doc.selectFrame(1);
      expect(doc.read(30, 60), isNot(0));
      expect(doc.editableStrokeCount, 1);
      expect(await doc.beginStrokeErase(const Offset(30, 60))!.finish(), true);
      expect(doc.read(30, 60), 0);
      doc.undo();
      expect(doc.read(30, 60), isNot(0));
    },
  );

  test(
    'empty space, frame change and unavailable history never erase pixels',
    () async {
      final doc = canvas();
      doc.addFrame();
      line(doc, 60);
      expect(await doc.beginStrokeErase(const Offset(30, 90))!.finish(), false);
      final erase = doc.beginStrokeErase(const Offset(30, 60))!;
      await erase.preview();
      doc.selectFrame(0);
      expect(await erase.finish(), false);
      doc.selectFrame(1);
      doc.clearStrokeSession();
      expect(doc.beginStrokeErase(const Offset(30, 60)), isNull);
      expect(doc.read(30, 60), isNot(0));
    },
  );

  testWidgets(
    'Stroke eraser is a tool independent of the regular eraser',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final doc = view.paper.widget.doc as Sketch;
      await t.tap(find.byKey(const ValueKey('tip-button-category:Pens & Pencils')));
      await t.pumpAndSettle();
      final center = view.screen(128, 128);
      await t.tapAt(center, kind: PointerDeviceKind.stylus);
      await t.pump();
      expect(doc.editableStrokeCount, 1);
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      await t.tap(find.text('Stroke eraser'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Drawing tools · Stroke eraser'), findsOneWidget);
      final pen = await t.startGesture(center, kind: PointerDeviceKind.stylus);
      await t.pump();
      expect(doc.read(128, 128), 0);
      await pen.up();
      await t.pumpAndSettle();
      expect(doc.undoCount, 2);
      final button = find.byKey(const ValueKey('dock-eraser'));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(doc.tool, DrawingTool.eraser);
      expect(view.paper.widget.drawingAction, isNull);
      await t.tap(button);
      await t.pumpAndSettle();
      final picker = t.widget<TipGroupPicker>(find.byType(TipGroupPicker));
      expect(picker.groupData.erasing, isTrue);
      expect(picker.active, 'jetpack-round-v1');
      expect(find.text('Stroke eraser'), findsNothing);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.byType(TipGroupPicker), findsNothing);
      await view.close();
    },
  );
}
