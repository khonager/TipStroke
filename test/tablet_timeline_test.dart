import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/display_rotation.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/timeline_panel.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets(
    'portrait tablet timeline clears tips, sliders and selection through physical turns',
    (t) async {
      final turns = StreamController<int>.broadcast();
      final active = ValueNotifier(true);
      final directory = Directory.systemTemp.createTempSync('tablet-timeline');
      addTearDown(turns.close);
      addTearDown(active.dispose);
      addTearDown(() => directory.deleteSync(recursive: true));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      t.view.padding = const FakeViewPadding(left: 14, bottom: 20);
      addTearDown(t.view.reset);
      final file = File('${directory.path}/sketch');
      final doc = Sketch(width: 128, height: 128);
      for (var i = 1; i < 10; i++) {
        doc.addFrame();
      }
      await t.runAsync(() => SketchStore(file).save(doc));
      final view = CanvasSnapshot(t);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          builder: (_, child) => EditorDisplay(
            active: active,
            rotation: turns.stream,
            child: child!,
          ),
          home: StationaryViewport(
            child: DrawingPage(brushDirectory: directory, sketchFile: file),
          ),
        ),
      );
      final tip = find.byKey(const ValueKey('tip-button-ink-v1'));
      final timeline = find.byType(TimelinePanel);
      for (
        var i = 0;
        i < 160 && (tip.evaluate().isEmpty || timeline.evaluate().isEmpty);
        i++
      ) {
        await view.cycle();
      }
      final state = t.state<TimelinePanelState>(timeline);
      final surface = t.renderObject(view.canvas);
      Rect bounds(Finder finder) {
        final box = t.renderObject<RenderBox>(finder);
        return MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
      }

      Future<void> check({bool selecting = false}) async {
        await t.pumpAndSettle();
        expect(t.state(timeline), same(state));
        expect(t.renderObject(view.canvas), same(surface));
        final strip = bounds(timeline);
        for (final finder in [
          find.byType(CanvasDock),
          find.byType(CanvasHeader),
          if (selecting) find.byTooltip('Selection shape'),
        ]) {
          expect(
            strip.overlaps(bounds(finder)),
            isFalse,
            reason: '$finder overlaps the timeline',
          );
        }
        for (final finder in [
          find.byTooltip('Play animation'),
          find.byKey(const ValueKey('dock-select')),
          find.byKey(const ValueKey('dock-tools')),
          find.byTooltip('Colors'),
          if (selecting) find.byTooltip('Select all'),
        ]) {
          expect(finder.hitTestable(), findsOneWidget);
        }
      }

      turns.add(1);
      await check();
      final dock = find.byType(CanvasDock);
      expect(bounds(timeline).left, greaterThan(bounds(dock).right));
      final list = find.descendant(
        of: timeline,
        matching: find.byType(ListView),
      );
      final selected = find.widgetWithText(ChoiceChip, '10');
      expect(
        bounds(list).bottom,
        greaterThanOrEqualTo(bounds(selected).bottom - .01),
      );
      await t.longPress(tip);
      await check();
      expect(
        find.byKey(const ValueKey('tip-Size')).hitTestable(),
        findsOneWidget,
      );
      expect(bounds(timeline).left, greaterThan(bounds(dock).right));
      await t.tap(find.byTooltip('Expand timeline'));
      await check();
      await t.tap(find.widgetWithText(ChoiceChip, '4'));
      await t.pumpAndSettle();
      expect(state.doc.selectedFrame, 3);
      await t.tap(find.byKey(const ValueKey('dock-select')));
      await check(selecting: true);
      turns.add(3);
      await check(selecting: true);
      expect(
        bounds(timeline).right,
        lessThan(bounds(find.byTooltip('Selection shape')).left),
      );
      await t.tap(find.byTooltip('Collapse timeline'));
      await check(selecting: true);
      final scrubber = find.descendant(
        of: timeline,
        matching: find.byType(Slider),
      );
      await t.tap(scrubber);
      await t.pumpAndSettle();
      expect(state.doc.selectedFrame, isNot(3));
      t.view.physicalSize = const Size(840, 600);
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await check(selecting: true);
      expect(bounds(timeline).height, greaterThan(450));
      await t.tap(find.byTooltip('Timeline options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Motion guides'));
      await t.pumpAndSettle();
      for (final turn in [3, 1]) {
        turns.add(turn);
        await t.pumpAndSettle();
        expect(
          find.byTooltip('Record motion guide').hitTestable(),
          findsOneWidget,
        );
        expect(bounds(timeline).overlaps(bounds(dock)), isFalse);
        expect(
          bounds(timeline).overlaps(bounds(find.byTooltip('Select all'))),
          isFalse,
        );
      }
      await t.tap(find.byTooltip('Close motion guides'));
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(600, 900);
      turns.add(0);
      await check(selecting: true);
      expect(
        bounds(timeline).bottom,
        lessThan(bounds(find.byTooltip('Selection shape')).top),
      );
      await t.tap(find.byTooltip('Expand timeline'));
      await check(selecting: true);
      await view.close();
    },
  );
}
