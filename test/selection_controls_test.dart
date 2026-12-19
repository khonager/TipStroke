import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('phone keeps Deselect available outside the selection panel', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 64, height: 64));
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pumpAndSettle();
    final doc = view.paper.widget.doc as Sketch;
    final select = find.byKey(const ValueKey('dock-select'));
    await t.tap(select);
    await t.pumpAndSettle();
    await t.tap(find.text('Select all'));
    await t.pumpAndSettle();
    await t.tap(select);
    await t.pumpAndSettle();
    expect(find.text('Deselect').hitTestable(), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('dock-eraser')));
    await t.pumpAndSettle();
    expect(doc.region, isNotNull);
    await t.tap(find.text('Deselect'));
    await t.pumpAndSettle();
    expect(doc.region, isNull);
    expect(doc.tool, DrawingTool.eraser);
    await view.close();
  });

  testWidgets(
    'selection tools combine gestures, cancel a draft, constrain an ellipse and close a polygon',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'selection-controls',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      await tester.pumpWidget(
        MaterialApp(
          home: DrawingPage(
            sketchFile: File('${directory.path}/sketch'),
            brushDirectory: directory,
          ),
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (var i = 0; i < 80 && surface.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.tap(find.byKey(const ValueKey('dock-select')));
      await tester.pumpAndSettle();
      final widget = tester.widget<CustomPaint>(
        find.descendant(of: surface, matching: find.byType(CustomPaint)).first,
      );
      final Sketch doc = (widget.painter as dynamic).doc as Sketch;
      final center = tester.getCenter(surface);
      Future<void> choose(String label) async {
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
      }

      Future<void> pick(String menu, String item) async {
        await choose(menu);
        await tester.tap(
          find.ancestor(
            of: find.text(item).last,
            matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> drag(Offset a, Offset b, {bool cancel = false}) async {
        final gesture = await tester.startGesture(
          a,
          kind: PointerDeviceKind.stylus,
        );
        await gesture.moveTo(b);
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.up();
        }
        await tester.pump();
      }

      expect(find.byTooltip('Copy to layer'), findsNothing);
      expect(find.byTooltip('Modify selection'), findsNothing);
      expect(find.text('Rectangle'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      await pick('Selection shape', 'Lasso');
      expect(find.text('Lasso'), findsOneWidget);
      await pick('Selection shape', 'Rectangle');
      await pick('More selection actions', 'Reference strokes');
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<int>, doc.layerName(0)),
      );
      await tester.pumpAndSettle();
      expect(doc.isReferenceLayer(0), isTrue);
      await pick('More selection actions', 'Reference strokes');
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, 'Off'));
      await tester.pumpAndSettle();
      expect(doc.hasReferenceLayer, isFalse);

      await drag(center - const Offset(50, 40), center - const Offset(15, 10));
      final left = doc.selection!.center;
      expect(find.byTooltip('Selection shape'), findsNothing);
      expect(find.byTooltip('Copy to layer'), findsOneWidget);
      await choose('More selection actions');
      for (final item in [
        'Cut to layer',
        'Erase selected pixels',
        'Shadow pull',
        'Invert selection',
      ]) {
        expect(find.text(item), findsOneWidget);
      }
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await choose('Modify selection');
      await pick('Selection operation', 'Add');
      await drag(center + const Offset(10, 10), center + const Offset(60, 50));
      final right = doc.selection!.bottomRight - const Offset(4, 4);
      expect(doc.region!.contains(left.dx.floor(), left.dy.floor()), true);
      expect(doc.region!.contains(right.dx.floor(), right.dy.floor()), true);
      final before = doc.region;
      await choose('Modify selection');
      await pick('Selection operation', 'Subtract');
      await drag(
        center - const Offset(48, 38),
        center - const Offset(20, 12),
        cancel: true,
      );
      expect(doc.region, same(before));
      await choose('Finish modifying selection');
      await tester.tap(find.byTooltip('Deselect'));
      await tester.pump();
      await pick('More selection actions', 'Reselect previous area');
      expect(doc.region, same(before));
      await tester.tap(find.byTooltip('Deselect'));
      await tester.pump();
      expect(find.text('New'), findsOneWidget);
      await pick('Selection shape', 'Ellipse');
      final stylus = await tester.startGesture(
        center,
        kind: PointerDeviceKind.stylus,
      );
      await stylus.moveTo(center + const Offset(45, 18));
      final finger = await tester.startGesture(
        center + const Offset(65, 65),
        kind: PointerDeviceKind.touch,
      );
      await stylus.up();
      await finger.up();
      await tester.pump();
      final square = doc.selection!;
      expect((square.width - square.height).abs(), lessThanOrEqualTo(1));
      expect(
        doc.region!.contains(square.left.floor() + 1, square.top.floor() + 1),
        false,
      );
      await choose('Modify selection');
      await pick('Selection shape', 'Polygon');
      for (final delta in [
        const Offset(-45, -20),
        const Offset(30, -20),
        const Offset(15, 25),
        const Offset(-45, -20),
      ]) {
        await tester.tapAt(center + delta);
        await tester.pump();
      }
      expect(doc.selection!.width, greaterThan(square.width));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
