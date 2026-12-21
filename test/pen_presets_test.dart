import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/stroke_filter.dart';

void main() {
  test(
    'the stabilized round filter has the same response across sample rates',
    () {
      Offset step(List<int> times) {
        final filter = StrokeFilter()..start(Offset.zero, Duration.zero);
        var point = Offset.zero;
        for (final ms in times) {
          point = filter.sample(
            const Offset(100, 0),
            Duration(milliseconds: ms),
          );
        }
        return point;
      }

      final filtered = step([48]);
      expect(filtered.dx, closeTo(63.21, .01));
      expect(step([8, 16, 24, 32, 40, 48]).dx, closeTo(filtered.dx, .001));
    },
  );

  test('speed taper uses raw pen motion with either smoothing setting', () {
    for (final ms in [0.0, 30.0]) {
      final filter = StrokeFilter()..start(Offset.zero, Duration.zero);
      filter.sample(
        const Offset(20, 0),
        const Duration(milliseconds: 10),
        milliseconds: ms,
      );
      expect(filter.speed, 2000);
      filter.sample(
        const Offset(25, 0),
        const Duration(milliseconds: 20),
        milliseconds: ms,
      );
      expect(filter.speed, 500);
      filter.start(const Offset(5, 5), const Duration(seconds: 1));
      expect(filter.speed, 0);
    }
  });

  testWidgets(
    'pen presets expose the tilt reported during contact and retain it after lift',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('lab-tilt-');
      addTearDown(() => dir.deleteSync(recursive: true));
      await tester.pumpWidget(
        MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/sketch'))),
      );
      for (
        var i = 0;
        i < 70 &&
            find.byKey(const ValueKey('drawing-surface')).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      expect(find.byKey(const ValueKey('drawing-surface')), findsOneWidget);
      await tester.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open tip library'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse library'), findsOneWidget);
      await tester.tap(find.byTooltip('Manage library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other library tools'));
      await tester.pumpAndSettle();
      expect(tester.widget<BrushShelf>(find.byType(BrushShelf)).builtIns, isEmpty);
      for (final name in ['Sketch pencil', ...penNibLabels.values]) {
        expect(find.text(name), findsNothing);
      }
      await tester.tap(find.byKey(const ValueKey('pencil-v1')));
      await tester.pumpAndSettle();
      await tester.longPress(find.bySemanticsIdentifier('editor-current-tip'));
      await tester.pump();
      expect(find.byKey(const ValueKey('tip-Size')), findsOneWidget);
      expect(find.byKey(const ValueKey('tip-Opacity')), findsOneWidget);
      expect(find.text('Touch pen to measure tilt'), findsOneWidget);
      expect(find.byTooltip('Tips · Pencil'), findsOneWidget);
      final p = tester.getCenter(find.byKey(const ValueKey('drawing-surface')));
      const kind = PointerDeviceKind.stylus;
      await tester.sendEventToBinding(
        PointerDownEvent(pointer: 9, position: p, kind: kind, tilt: 0),
      );
      await tester.pump();
      expect(find.text('Pen tilt 0°'), findsOneWidget);
      await tester.sendEventToBinding(
        PointerMoveEvent(
          pointer: 9,
          position: p + const Offset(8, 0),
          kind: kind,
          tilt: math.pi / 3,
        ),
      );
      await tester.pump();
      await tester.sendEventToBinding(
        PointerUpEvent(
          pointer: 9,
          position: p + const Offset(8, 0),
          kind: kind,
        ),
      );
      await tester.pump();
      expect(find.text('Pen tilt 60°'), findsOneWidget);
      // Allow the autosave started on lift to reach disk before teardown.
      for (int i = 0; i < 50 && !File('${dir.path}/sketch').existsSync(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
    },
  );
}
