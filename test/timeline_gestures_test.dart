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

  Future<Sketch> mount(WidgetTester t) async {
    final s = Sketch(width: 32, height: 32)..setFps(12);
    for (var i = 1; i < 6; i++) {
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
