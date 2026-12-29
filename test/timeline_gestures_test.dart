import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/timeline_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('range edits preserve ids, holds and cels across undo and redo', () {
    final s = Sketch(width: 64, height: 64);
    for (var i = 0; i < 4; i++) {
      if (i > 0) s.addFrame();
      s.setExposure(i + 1);
      s.tool = DrawingTool.pen;
      s.color = 0xff110000 + i;
      s.start(const Offset(20, 20), 1, 0, 0);
      s.finish();
    }
    final ids = List.generate(4, s.frameId);
    expect(s.moveFrames(1, 2, 3), isTrue);
    expect(List.generate(4, s.frameId), [ids[0], ids[3], ids[1], ids[2]]);
    s.undo();
    expect(List.generate(4, s.frameId), ids);
    s.duplicateFrames(1, 2);
    expect(s.frameCount, 6);
    expect(s.read(20, 20), 0xff110001);
    s.selectFrame(4);
    expect(s.read(20, 20), 0xff110002);
    expect(s.totalTicks, 15);
    s.setFrameDurations(3, 4, 8);
    expect(s.totalTicks, 26);
    s.undo();
    expect(s.totalTicks, 15);
    s.undo();
    expect(s.frameCount, 4);
    expect(s.selectedFrame, 3);
    s.redo();
    expect(s.read(20, 20), 0xff110001);
  });

  Future<Sketch> mount(WidgetTester t, {int count = 6}) async {
    final s = Sketch(width: 32, height: 32)..setFps(12);
    for (var i = 1; i < count; i++) {
      s.addFrame();
    }
    s.selectFrame(0);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => TimelinePanel(
              doc: s,
              change: () => refresh(() {}),
              preview: () => refresh(() {}),
              playing: (_) => refresh(() {}),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    return s;
  }

  testWidgets('timeline folds in place, reverses and restores the strip', (t) async {
    final doc = await mount(t, count: 35);
    final panel = find.byType(TimelinePanel);
    final list = find.descendant(of: panel, matching: find.byType(ListView));
    final full = t.getRect(panel);
    await t.drag(list, const Offset(-260, 0));
    await t.pumpAndSettle();
    double scroll() => t.widget<ListView>(list).controller!.offset;
    final offset = scroll();
    expect(offset, greaterThan(0));
    final selected = doc.selectedFrame;
    Future<void> toggle(String action) async {
      await t.tap(find.byTooltip('$action timeline'));
      await t.pump();
    }

    await toggle('Collapse');
    await t.pump(const Duration(milliseconds: 100));
    final middle = t.getRect(panel);
    expect(middle.top, full.top);
    expect(middle.height, lessThan(full.height));
    expect(list.hitTestable(), findsNothing);
    await toggle('Expand');
    expect(t.getRect(panel), middle);
    await t.pump(const Duration(milliseconds: 40));
    expect(t.getSize(panel).height, greaterThan(middle.height));
    await t.pumpAndSettle();
    expect(t.getRect(panel), full);
    await toggle('Collapse');
    await t.pumpAndSettle();
    final compact = t.getRect(panel);
    expect(compact.height, lessThan(middle.height));
    expect(list, findsNothing);
    await toggle('Expand');
    await t.pump(const Duration(milliseconds: 90));
    expect(t.getSize(panel).height, greaterThan(compact.height));
    expect(t.getSize(panel).height, lessThan(full.height));
    expect(t.getTopLeft(panel).dy, full.top);
    await t.pumpAndSettle();
    expect(scroll(), closeTo(offset, .01));
    expect(doc.selectedFrame, selected);
    await t.tap(find.byTooltip('Frame actions'));
    await t.pumpAndSettle();
    expect(find.text('Select frames'), findsOneWidget);
    await t.tapAt(const Offset(2, 2));
    await t.pumpAndSettle();
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpAndSettle();
    await toggle('Collapse');
    expect(t.getRect(panel), compact);
    await toggle('Expand');
    expect(t.getRect(panel), full);
  });

  testWidgets('drag takes over a moving panel and cancellation restores its target', (t) async {
    await mount(t);
    final panel = find.byType(TimelinePanel);
    double height() => t.getSize(panel).height;
    final full = height();
    await t.tap(find.byTooltip('Collapse timeline'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 95));
    final moving = height();
    final drag = await t.startGesture(t.getCenter(find.byTooltip('Expand timeline')));
    // This standalone panel is top docked, so downward opens.
    await drag.moveBy(const Offset(0, 21));
    await t.pump();
    expect(height(), closeTo(moving + 21, 1));
    await t.pump(const Duration(milliseconds: 300));
    expect(height(), closeTo(moving + 21, 1));
    await drag.cancel();
    await t.pumpAndSettle();
    expect(height(), lessThan(moving));
    final compact = height();

    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpAndSettle();
    final open = await t.startGesture(t.getCenter(find.byTooltip('Expand timeline')));
    await open.moveBy(Offset(0, (full - compact) * .7));
    await t.pump();
    expect(height(), closeTo(compact + (full - compact) * .7, 1));
    await open.up();
    await t.pump();
    expect(height(), full);
  });

  testWidgets('a short fast flick wins over the nearest endpoint', (t) async {
    await mount(t);
    Future<void> flick(String action, double delta) async {
      final finger = await t.startGesture(t.getCenter(find.byTooltip('$action timeline')));
      for (var i = 1; i <= 4; i++) {
        await finger.moveBy(Offset(0, delta), timeStamp: Duration(milliseconds: 8 * i));
      }
      await finger.up(timeStamp: const Duration(milliseconds: 34));
      await t.pumpAndSettle();
    }
    await flick('Collapse', -7);
    expect(find.byTooltip('Expand timeline'), findsOneWidget);
    await flick('Expand', 7);
    expect(find.byTooltip('Collapse timeline'), findsOneWidget);
  });

  testWidgets('folding during playback keeps the same running transport', (t) async {
    final doc = await mount(t, count: 24);
    final panel = find.byType(TimelinePanel);
    final state = t.state<TimelinePanelState>(panel);
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    for (final action in ['Collapse', 'Expand']) {
      final before = doc.selectedFrame;
      await t.tap(find.byTooltip('$action timeline'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      expect(t.state(panel), same(state));
      expect(state.running, isTrue);
      expect(doc.selectedFrame, isNot(before));
    }
    await t.tap(find.byTooltip('Pause animation'));
    await t.pumpAndSettle();
  });

  testWidgets('Frame actions aligns both layer actions with neighboring labels', (t) async {
    final doc = await mount(t);
    for (final shared in [false, true]) {
      await t.tap(find.byTooltip('Frame actions'));
      await t.pumpAndSettle();
      final action = find.text(
        shared ? 'Stop showing layer on all frames' : 'Show layer on all frames',
      );
      await t.ensureVisible(action);
      await t.pumpAndSettle();
      for (final label in ['Move cel to new layer', 'Record permanent ink at project FPS']) {
        expect(t.getTopLeft(action).dx, t.getTopLeft(find.text(label)).dx);
      }
      await t.tap(action);
      await t.pumpAndSettle();
      expect(doc.isTimelineBackground(doc.activeLayer), !shared);
    }
    doc.undo();
    expect(doc.isTimelineBackground(doc.activeLayer), isTrue);
  });

  Future<void> pinch(WidgetTester t, Offset center, double scale) async {
    const radius = Offset(60, 0);
    final left = await t.startGesture(center - radius);
    final right = await t.startGesture(center + radius);
    await t.pump(const Duration(milliseconds: 550));
    await left.moveTo(center - radius * scale);
    await right.moveTo(center + radius * scale);
    await t.pump();
    await right.up();
    await left.up();
    await t.pumpAndSettle();
  }

  testWidgets(
    'pinch anchors a held frame in a scrollable strip without editing or selecting',
    (t) async {
      final s = await mount(t, count: 32);
      s.selectFrame(4);
      s.setExposure(2);
      s.selectFrame(0);
      await t.tap(find.byTooltip('Collapse timeline'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Expand timeline'));
      await t.pumpAndSettle();
      final held = find.widgetWithText(ChoiceChip, '5 ×2');
      final anchor = t.getCenter(held);
      final width = t.getSize(held).width;
      final height = t.getSize(find.byType(TimelinePanel)).height;
      await pinch(t, anchor, 2);
      expect(t.getSize(held).width, closeTo(width * 2, .1));
      expect(t.getCenter(held).dx, closeTo(anchor.dx, .5));
      expect(t.getSize(find.byType(TimelinePanel)).height, height);
      expect(find.text('Hold last frame'), findsNothing);
      expect(find.byTooltip('Delete frame'), findsNothing);
      expect(s.selectedFrame, 0);
      expect(s.totalTicks, 33);
      await pinch(t, anchor, .5);
      expect(t.getCenter(held).dx, closeTo(anchor.dx, .5));
      expect(t.getSize(held).width, closeTo(width, .1));
      await t.tap(held);
      await t.pumpAndSettle();
      expect(s.selectedFrame, 4);
    },
  );

  testWidgets(
    'short strips fill the viewport, manual zoom only refits at the limit',
    (t) async {
      final s = await mount(t, count: 2);
      final list = find.byType(ListView);
      final plus = find.byTooltip('Add blank frame');
      final first = find.widgetWithText(ChoiceChip, '1');
      double width() => t.getSize(find.byType(ChoiceChip).first).width;
      void fills() {
        expect(t.getRect(plus).right, closeTo(t.getRect(list).right - 8, .1));
        expect(t.getRect(first).left, closeTo(t.getRect(list).left + 8, .1));
      }

      fills();
      final initial = width();
      expect(initial, greaterThan(300));
      await t.tap(plus);
      await t.pumpAndSettle();
      expect(width(), lessThan(initial));
      fills();
      final fit = width();
      await pinch(t, t.getCenter(list), 1.05);
      expect(width(), closeTo(fit * 1.05, .1));
      await t.tap(find.byTooltip('Duplicate frame'));
      await t.pumpAndSettle();
      expect(width(), closeTo(fit * 1.05, .1));
      await pinch(t, t.getCenter(list), .9);
      final partial = width();
      await t.tap(find.byTooltip('Duplicate frame'));
      await t.pumpAndSettle();
      expect(width(), closeTo(partial, .1));
      await pinch(t, t.getCenter(list), .25);
      fills();
      final reset = width();
      await t.tap(plus);
      await t.pumpAndSettle();
      expect(s.frameCount, 6);
      expect(width(), lessThan(reset));
      fills();
    },
  );

  testWidgets(
    'long strips scroll by default and stay fully fitted after reaching minimum zoom',
    (t) async {
      final s = await mount(t, count: 24);
      final list = find.byType(ListView);
      final plus = find.byTooltip('Add blank frame');
      final first = find.widgetWithText(ChoiceChip, '1');
      expect(t.getSize(first).width, 54);
      expect(plus.hitTestable(), findsNothing);
      await pinch(t, t.getCenter(list), .25);
      expect(plus.hitTestable(), findsOneWidget);
      expect(t.getRect(plus).right, closeTo(t.getRect(list).right - 8, .1));
      final width = t.getSize(first).width;
      await t.tap(plus);
      await t.pumpAndSettle();
      expect(s.frameCount, 25);
      expect(t.getSize(first).width, lessThan(width));
      expect(t.getRect(plus).right, closeTo(t.getRect(list).right - 8, .1));
    },
  );

  testWidgets('very long sequences fit without subpixel thumbnail widgets', (
    t,
  ) async {
    final s = await mount(t, count: 150);
    final center = t.getCenter(find.byType(ListView));
    await pinch(t, center, .05);
    expect(find.byKey(const ValueKey('frame-overview')), findsOneWidget);
    expect(find.byTooltip('Add blank frame').hitTestable(), findsOneWidget);
    await pinch(t, center, 4);
    expect(find.byType(ChoiceChip), findsWidgets);
    expect(s.selectedFrame, 0);
    expect(s.totalTicks, 150);
  });

  testWidgets('zoom survives collapse and duration drag uses scaled ticks', (
    t,
  ) async {
    final s = await mount(t);
    final frame = find.widgetWithText(ChoiceChip, '3');
    final width = t.getSize(frame).width;
    await pinch(t, t.getCenter(frame), 1.15);
    expect(t.getSize(frame).width, closeTo(width * 1.15, .1));
    await t.tap(find.byTooltip('Collapse timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    expect(t.getSize(frame).width, closeTo(width * 1.15, .1));
    await t.tap(frame);
    await t.pumpAndSettle();
    final grip = find.byKey(const ValueKey('frame-duration'));
    await t.drag(grip, Offset(t.getSize(frame).width, 0));
    await t.pumpAndSettle();
    expect(s.frameHoldTicks(2), 2);
  });

  testWidgets(
    'a slow vertical swipe works across the rail and leaves the current drawing alone',
    (t) async {
      final s = await mount(t);
      final rail = find.byKey(const ValueKey('animation-time-scrubber'));
      await t.drag(rail, const Offset(0, -72));
      await t.pumpAndSettle();
      expect(find.byTooltip('Expand timeline'), findsOneWidget);
      expect(s.selectedFrame, 0);
      await t.timedDrag(
        rail,
        const Offset(0, 60),
        const Duration(milliseconds: 600),
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Collapse timeline'), findsOneWidget);
      expect(s.selectedFrame, 0);
    },
  );

  testWidgets(
    'the outline and actions follow the stopped frame, including after scrubbing',
    (t) async {
      final s = await mount(t);
      Finder frame(int i) => find.widgetWithText(ChoiceChip, '$i');
      final panel = find.byType(TimelinePanel);
      // This fixture is top aligned. Check the strip relative to the bottom
      // edge where it is docked in the editor, including during playback.
      Rect preview() => t.getRect(frame(2)).shift(-t.getBottomLeft(panel));
      final idle = t.getSize(panel).height;
      final slot = preview();
      expect(idle, lessThanOrEqualTo(108));
      await t.tap(frame(2));
      await t.pumpAndSettle();
      expect(t.getSize(panel).height, greaterThan(idle));
      expect(preview(), slot);
      expect(t.getRect(find.text('Frame 2')).bottom, lessThan(t.getRect(frame(2)).top));
      await t.tap(find.byTooltip('Play animation'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 175));
      await t.tap(find.byTooltip('Pause animation'));
      await t.pumpAndSettle();
      expect(s.selectedFrame, 3);
      expect(t.widget<ChoiceChip>(frame(4)).selected, isTrue);
      expect(t.widget<ChoiceChip>(frame(2)).selected, isFalse);
      expect(find.text('Frame 4'), findsOneWidget);
      expect(preview(), slot);
      final slider = find.byKey(const ValueKey('animation-time-scrubber'));
      await t.tapAt(t.getRect(slider).centerLeft + const Offset(5, 0));
      await t.pumpAndSettle();
      expect(s.selectedFrame, 0);
      expect(t.widget<ChoiceChip>(frame(1)).selected, isTrue);
      expect(find.text('Frame 1'), findsOneWidget);
    },
  );

  testWidgets('swiping previews seeks and only the active right edge resizes', (
    t,
  ) async {
    final s = await mount(t);
    Finder frame(int i) => find.widgetWithText(ChoiceChip, '$i');
    final grip = find.byKey(const ValueKey('frame-duration'));
    expect(grip, findsNothing);
    await t.tap(frame(2));
    await t.pumpAndSettle();
    final rect = t.getRect(frame(2));
    expect(t.getRect(grip).right, closeTo(rect.right, 1));
    await t.drag(frame(2), t.getCenter(frame(4)) - t.getCenter(frame(2)));
    await t.pumpAndSettle();
    expect(s.selectedFrame, 3);
    expect(s.totalTicks, 6);
    final drag = await t.startGesture(t.getCenter(grip));
    await drag.moveBy(Offset(rect.width, 0));
    await t.pump();
    expect(t.getRect(grip).right, closeTo(t.getRect(frame(5)).left - 6, 1));
    expect(s.totalTicks, 6);
    await drag.up();
    await t.pumpAndSettle();
    expect(s.frameHoldTicks(3), 2);
    await t.drag(grip, Offset(-rect.width, 0));
    await t.pumpAndSettle();
    expect(s.frameHoldTicks(3), 1);
  });

  testWidgets('a pair of holds sets playback and batch edit bounds', (t) async {
    final s = await mount(t);
    for (final n in ['4', '2']) {
      await t.longPress(find.widgetWithText(ChoiceChip, n));
      await t.pumpAndSettle();
    }
    expect(find.text('3 frames'), findsOneWidget);
    expect(s.selectedFrame, 0);
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 270));
    expect(s.selectedFrame, 1);
    await t.tap(find.byTooltip('Pause animation'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Duplicate selected frames'));
    await t.pumpAndSettle();
    expect(s.frameCount, 9);
    s.undo();
    expect(s.frameCount, 6);
  });

  testWidgets(
    'hold and slide commits once, scrub rate is temporary, play holds change mode',
    (t) async {
      final s = await mount(t);
      final fps = find.byKey(const ValueKey('timeline-fps'));
      final g = await t.startGesture(t.getCenter(fps));
      await t.pump(const Duration(milliseconds: 550));
      await g.moveBy(const Offset(0, -36));
      await t.pump();
      expect(find.text('18 FPS'), findsOneWidget);
      expect(s.fps, 12);
      await g.up();
      await t.pumpAndSettle();
      expect(s.fps, 18);
      final slider = t.widget<Slider>(
        find.byKey(const ValueKey('animation-time-scrubber')),
      );
      slider.onChangeStart!(0);
      await t.pump(const Duration(milliseconds: 100));
      slider.onChanged!(3);
      await t.pump();
      expect(find.text('30 FPS'), findsOneWidget);
      slider.onChangeEnd!(3);
      await t.pumpAndSettle();
      expect(find.text('18 FPS'), findsOneWidget);
      await t.longPress(find.byTooltip('Play animation'));
      await t.pumpAndSettle();
      await t.tap(find.byType(CheckedPopupMenuItem<PlaybackMode>).last);
      await t.pumpAndSettle();
      expect(s.playbackMode, PlaybackMode.pingPong);
    },
  );

  testWidgets('tap exposes duration and deletion, plus appends independently', (
    t,
  ) async {
    final s = await mount(t);
    expect(find.byTooltip('Delete frame'), findsNothing);
    await t.tap(find.widgetWithText(ChoiceChip, '2'));
    await t.pumpAndSettle();
    final duration = find.byKey(const ValueKey('frame-duration'));
    await t.drag(duration, const Offset(85, 0));
    await t.pumpAndSettle();
    expect(s.frameHoldTicks(1), greaterThan(1));
    await t.tap(find.byTooltip('Delete frame'));
    await t.pumpAndSettle();
    expect(s.frameCount, 5);
    await t.tap(find.byTooltip('Add blank frame'));
    await t.pumpAndSettle();
    expect(s.selectedFrame, 5);
  });
}
