import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/display_rotation.dart';
import 'package:ink_lab/main.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets(
    'tablet previews stay across the dock in both window orientations',
    (tester) async {
      final turns = StreamController<int>.broadcast();
      final active = ValueNotifier(true);
      final directory = Directory.systemTemp.createTempSync('tablet-dock');
      addTearDown(turns.close);
      addTearDown(active.dispose);
      addTearDown(() => directory.deleteSync(recursive: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final view = CanvasSnapshot(tester);
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => EditorDisplay(
            active: active,
            rotation: turns.stream,
            child: child!,
          ),
          home: StationaryViewport(
            child: DrawingPage(
              brushDirectory: directory,
              sketchFile: File('${directory.path}/sketch'),
            ),
          ),
        ),
      );
      EditorDisplay.setAppRotation(
        tester.element(find.byType(StationaryViewport).first), true,
      );
      await tester.pump();
      Finder slot(String name) => find.byKey(ValueKey('tip-button-category:$name'));
      for (int i = 0; i < 120 && slot('Pens & Pencils').evaluate().isEmpty; i++) {
        await view.cycle();
      }
      Rect bounds(Finder finder) {
        final box = tester.renderObject<RenderBox>(finder);
        return MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
      }

      Future<void> layout() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      for (final size in [const Size(1280, 800), const Size(800, 1280)]) {
        tester.view.physicalSize = size;
        final rail = size.width > size.height;
        for (final turn in [0, 1, 2, 3, 0]) {
          turns.add(turn);
          await layout();
          final previews = <Rect>[];
          for (final name in ['Pens & Pencils', 'Light & Fire', 'Airbrushes']) {
            final button = slot(name);
            final sample = find.descendant(
              of: button,
              matching: find.byType(BrushSpecimen),
            );
            // The viewport is fixed to the glass, so check the long axis
            // against the physical strip even after the controls turn.
            final frame = bounds(button);
            final mark = bounds(sample);
            expect(rail ? frame.height : frame.width, closeTo(44, .01));
            expect(rail ? mark.height : mark.width, closeTo(24, .01));
            expect(rail ? mark.width : mark.height, greaterThanOrEqualTo(36));
            expect(frame.deflate(4.99).contains(mark.topLeft), isTrue);
            expect(frame.deflate(4.99).contains(mark.bottomRight), isTrue);
            previews.add(mark);
          }
          expect(previews[0].overlaps(previews[1]), isFalse);
        }
      }
      tester.view.physicalSize = const Size(393, 852);
      await layout();
      expect(tester.getSize(slot('Light & Fire')).width, 46);
      await view.close();
    },
  );
}
