import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/display_rotation.dart';
import 'package:ink_lab/main.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('tablet portrait keeps each rotated preview inside its tip', (
    tester,
  ) async {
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
    Finder slot(String name) => find.byKey(ValueKey('tip-button-$name-v1'));
    for (int i = 0; i < 120 && slot('pencil').evaluate().isEmpty; i++) {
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

    for (final turn in [1, 3]) {
      turns.add(turn);
      await layout();
      final previews = <Rect>[];
      for (final name in ['ink', 'pencil', 'airbrush']) {
        final button = slot(name);
        final sample = find.descendant(
          of: button,
          matching: find.byType(BrushSpecimen),
        );
        final frame = bounds(button);
        final mark = bounds(sample);
        expect(frame.topLeft.dy + 5, lessThanOrEqualTo(mark.top + .01));
        expect(mark.bottom, lessThanOrEqualTo(frame.bottom - 5 + .01));
        expect(mark.height, greaterThanOrEqualTo(36));
        previews.add(mark);
      }
      expect(previews[1].top - previews[0].bottom, greaterThanOrEqualTo(9.99));
    }
    turns.add(0);
    await layout();
    expect(tester.getSize(slot('ink')).height, 44);
    tester.view.physicalSize = const Size(800, 1280);
    await layout();
    expect(tester.getSize(slot('ink')).width, 54);
    tester.view.physicalSize = const Size(393, 852);
    await layout();
    expect(tester.getSize(slot('ink')).width, 46);
    await view.close();
  });
}
