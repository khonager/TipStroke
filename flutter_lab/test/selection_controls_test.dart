import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';

void main() {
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

      expect(find.byTooltip('Copy to layer'), findsOneWidget);
      expect(find.byTooltip('Cut to layer'), findsOneWidget);
      await choose('Reference strokes');
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<int>, doc.layerName(0)),
      );
      await tester.pumpAndSettle();
      expect(doc.isReferenceLayer(0), isTrue);
      await choose('Reference strokes');
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, 'Off'));
      await tester.pumpAndSettle();
      expect(doc.hasReferenceLayer, isFalse);

      await drag(center - const Offset(50, 40), center - const Offset(15, 10));
      final left = doc.selection!.center;
      await choose('Add to selection');
      await drag(center + const Offset(10, 10), center + const Offset(60, 50));
      final right = doc.selection!.bottomRight - const Offset(4, 4);
      expect(doc.region!.contains(left.dx.floor(), left.dy.floor()), true);
      expect(doc.region!.contains(right.dx.floor(), right.dy.floor()), true);
      final before = doc.region;
      await choose('Subtract from selection');
      await drag(
        center - const Offset(48, 38),
        center - const Offset(20, 12),
        cancel: true,
      );
      expect(doc.region, same(before));
      await tester.tap(find.byTooltip('Deselect'));
      await tester.pump();
      await choose('Reselect previous area');
      expect(doc.region, same(before));
      await tester.tap(find.byTooltip('Deselect'));
      await tester.pump();
      await choose('New selection');
      await choose('Ellipse selection');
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
      await choose('Polygon selection');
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
