import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/timeline_panel.dart';

Sketch videoSketch() {
  final asset = VideoAsset('red', 'Reference', 'video', 'red.mp4', 1000000);
  return Sketch(width: 16, height: 16)
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..setFps(10)
    ..setVideoEdit(
      VideoEdit({'red': asset}, [VideoClip('clip', 'red', 'Clip', 0, 1000000)]),
    );
}

void dot(Sketch doc) {
  doc.start(const Offset(6, 6), 1, 0, 0);
  expect(doc.finish(), isTrue);
}

void main() {
  test('changing the video drawing grid preserves the first single drawing hold', () {
    final doc = videoSketch();
    dot(doc);
    expect(doc.frameDurationUs(0), 100000);
    doc.setFps(30);
    expect(doc.frameDurationUs(0), 100000);
    expect(doc.drawingFrameAtUs(99999), 0);
    expect(doc.drawingFrameAtUs(100000), -1);
  });

  test('attaching media preserves held paint frames, exact boundaries and undo', () {
    final doc = Sketch(width: 16, height: 16)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..setFps(12);
    doc.color = 0xff224466;
    dot(doc);
    doc.setExposure(2);
    doc.addFrame();
    doc.color = 0xff884422;
    dot(doc);
    final edit = videoSketch().videoEdit!;
    doc.setVideoEdit(edit);
    expect(doc.read(6, 6), 0xff224466);
    expect(doc.frameSourceTimeUs(1), 166666);
    doc.seekVideo(166665);
    expect(doc.read(6, 6), 0xff224466);
    doc.seekVideo(166666);
    expect(doc.read(6, 6), 0xff884422);
    doc.seekVideo(249999);
    expect(doc.mediaDrawingActive, isTrue);
    doc.seekVideo(250000);
    expect(doc.mediaDrawingActive, isFalse);
    expect(doc.drawingCoverage.spans, [(startUs: 0, endUs: 250000)]);
    final image = doc.snapshotForDisk();
    // Early Flutter builds stored ordinary frame exposures but omitted
    // individual source times when attaching the first clip.
    for (final frame in image.timeline!['frames'] as List) {
      frame.remove('sourceTimeUs');
      frame.remove('durationUs');
    }
    final reopened = Sketch()..restoreFromDisk(image);
    reopened.seekVideo(249999);
    expect(reopened.read(6, 6), 0xff884422);
    expect(reopened.drawingCoverage.spans, doc.drawingCoverage.spans);
    doc.undo();
    expect(doc.videoEdit, isNull);
    expect(doc.frameSourceTimeUs(1), isNull);
    expect(doc.selectedFrame, 1);
    expect(doc.frameExposure(0), 2);
    doc.redo();
    expect(doc.frameSourceTimeUs(1), 166666);
    expect(doc.drawingCoverage.spans, reopened.drawingCoverage.spans);
  });

  test(
    'painted holds stop at empty markers and navigation wraps to the first gap',
    () {
      final doc = videoSketch()..setMediaDurationTicks(9);
      dot(doc);
      doc
        ..seekVideo(300000)
        ..addMediaDrawing()
        ..setMediaDurationTicks(2)
        ..seekVideo(600000)
        ..addMediaDrawing()
        ..setMediaDurationTicks(4);
      dot(doc);
      final coverage = doc.drawingCoverage;
      expect(coverage.spans, [
        (startUs: 0, endUs: 300000),
        (startUs: 600000, endUs: 1000000),
      ]);
      expect(coverage.nextUndrawn(0, 10), 300000);
      expect(coverage.nextUndrawn(900000, 10), 300000);
      for (var position = 0; position < 1000000; position += 7919) {
        final next = (position ~/ 100000 + 1) * 100000;
        final expected = next < 300000 || next >= 600000 ? 300000 : next;
        expect(coverage.nextUndrawn(position, 10), expected);
      }
      expect(coverage.painted, {doc.frameId(0), doc.frameId(2)});
      doc
        ..seekVideo(300000)
        ..setMediaDurationTicks(3);
      dot(doc);
      expect(doc.drawingCoverage.spans, [(startUs: 0, endUs: 1000000)]);
      expect(doc.drawingCoverage.nextUndrawn(0, 10), isNull);
      doc.undo();
      expect(doc.drawingCoverage.nextUndrawn(0, 10), 300000);
      doc.redo();
      final restored = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(restored.drawingCoverage.spans, doc.drawingCoverage.spans);
    },
  );

  test(
    'drawing at a fractional cursor retains the playhead through frame undo and redo',
    () {
      final doc = videoSketch()
        ..setFps(12)
        ..seekVideo(249999);
      dot(doc);
      expect(doc.frameSourceTimeUs(doc.selectedFrame), 166666);
      expect(doc.videoPositionUs, 249999);
      expect(doc.mediaDrawingActive, isTrue);
      doc
        ..undo()
        ..undo();
      expect(doc.frameCount, 1);
      expect(doc.videoPositionUs, 249999);
      expect(doc.mediaDrawingActive, isFalse);
      doc
        ..redo()
        ..redo();
      expect(doc.videoPositionUs, 249999);
      expect(doc.read(6, 6), isNot(0));
      doc.seekVideo(250000);
      expect(doc.mediaDrawingActive, isFalse);
      dot(doc);
      expect(doc.frameSourceTimeUs(doc.selectedFrame), 250000);
    },
  );

  test(
    'fill and selection in a sub-tick gap preserve the earlier drawing',
    () async {
      final doc = videoSketch()
        ..setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 20000);
      dot(doc);
      final original = doc.read(6, 6);
      doc
        ..seekVideo(45000)
        ..selection = const Rect.fromLTWH(3, 3, 9, 9);
      expect(doc.mediaDrawingActive, isFalse);
      expect(doc.read(6, 6), 0);
      expect(doc.canTransformSelection(), isFalse);
      expect(doc.moveSelection(1, 1), isFalse);
      expect(doc.clear(), isFalse);
      doc
        ..selection = null
        ..color = 0xff123456;
      expect(await doc.fillAt(10, 10), isTrue);
      expect(doc.frameSourceTimeUs(doc.selectedFrame), 45000);
      expect(doc.frameDurationUs(doc.selectedFrame), 55000);
      expect(doc.videoPositionUs, 45000);
      expect(doc.read(10, 10), doc.color);
      doc.seekVideo(0);
      expect(doc.read(6, 6), original);
      expect(doc.read(15, 15), 0);
    },
  );

  test(
    'painting a shared background does not mark any source frames as painted',
    () {
      final doc = videoSketch()
        ..setTimelineBackground(0, true)
        ..seekVideo(510000);
      dot(doc);
      expect(doc.frameCount, 1);
      expect(doc.read(6, 6), isNot(0));
      expect(doc.drawingCoverage.painted, isEmpty);
    },
  );

  test('adjacent 24 fps drawings cover every microsecond before the next tick', () {
    final doc = videoSketch()..setFps(24);
    for (var tick = 0; tick < 24; tick++) {
      doc.seekVideo(tick * 1000000 ~/ 24);
      if (tick > 0) expect(doc.addMediaDrawing(), isTrue);
      dot(doc);
    }
    expect(doc.drawingCoverage.spans, [(startUs: 0, endUs: 1000000)]);
    expect(doc.drawingCoverage.nextUndrawn(0, 24), isNull);
  });

  test('next undrawn advances a full drawing tick at fractional frame times', () {
    final coverage = videoSketch().drawingCoverage;
    for (final fps in [12, 24, 30]) {
      var cursor = 0;
      for (var tick = 1; tick < fps; tick++) {
        final next = coverage.nextUndrawn(cursor, fps);
        expect(next, tick * 1000000 ~/ fps);
        cursor = next!;
      }
      expect(coverage.nextUndrawn(cursor, fps), 0);
    }
  });

  test('deleting a video drawing and undoing restores the cursor inside its hold', () {
    final doc = videoSketch();
    doc.seekVideo(300000);
    expect(doc.addMediaDrawing(), isTrue);
    final removed = doc.frameId(doc.selectedFrame);
    doc.seekVideo(700000);
    expect(doc.addMediaDrawing(), isTrue);
    final next = doc.frameId(doc.selectedFrame);
    doc.seekVideo(345678);
    expect(doc.frameId(doc.selectedFrame), removed);
    expect(doc.deleteFrame(), isTrue);
    expect(doc.videoPositionUs, 700000);
    expect(doc.mediaDrawingActive, isTrue);
    expect(doc.frameId(doc.selectedFrame), next);
    doc.undo();
    expect(doc.videoPositionUs, 345678);
    expect(doc.frameId(doc.selectedFrame), removed);
    doc.redo();
    expect(doc.videoPositionUs, 700000);
    expect(doc.frameId(doc.selectedFrame), next);
  });

  testWidgets('expanded video step buttons seek adjacent drawing boundaries', (t) async {
    final doc = videoSketch()..setFps(24);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, refresh) => TimelinePanel(
        doc: doc, change: () => refresh(() {}), preview: () => refresh(() {}),
        playing: (_) => refresh(() {}),
      ),
    ))));
    final panel = find.byType(TimelinePanel);
    final compact = t.getRect(panel);
    final button = t.getCenter(find.byTooltip('Expand timeline'));
    await t.tapAt(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final midway = t.getRect(panel);
    expect(midway.top, compact.top);
    expect(midway.height, greaterThan(compact.height));
    expect(t.getRect(find.byTooltip('Collapse timeline')).contains(button), isTrue);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Video and audio'));
    await t.pumpAndSettle();
    await t.tap(find.text('Drawing frames'));
    await t.pumpAndSettle();
    expect(t.getSize(panel).height, greaterThan(midway.height));
    Finder step(String label) => find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == label,
    );
    final previous = step('Previous drawing step');
    final next = step('Next drawing step');
    expect(t.widget<IconButton>(previous).onPressed, isNull);
    for (final (button, expected) in [(next, 41666), (next, 83333), (previous, 41666)]) {
      await t.tap(button);
      await t.pump();
      expect(doc.videoPositionUs, expected);
    }
    doc.seekVideo(999998);
    await t.tap(next);
    await t.pump();
    expect(doc.videoPositionUs, 999999);
    expect(t.widget<IconButton>(next).onPressed, isNull);
    await t.tap(previous);
    await t.pump();
    expect(doc.videoPositionUs, 958333);
  });

  testWidgets('play resumes near the end and replays after the final position', (t) async {
    final doc = videoSketch()
      ..setPlaybackMode(PlaybackMode.once)
      ..seekVideo(999000);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, refresh) => TimelinePanel(
        doc: doc, change: () => refresh(() {}), preview: () => refresh(() {}),
        playing: (_) => refresh(() {}),
      ),
    ))));
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    expect(doc.videoPositionUs, 999000);
    await t.pump(const Duration(milliseconds: 1));
    expect(doc.videoPositionUs, 999999);
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    expect(doc.videoPositionUs, 0);
  });

  testWidgets('scrubbing a video reveals its drawing thumbnail in both directions', (t) async {
    final doc = videoSketch()..setFps(60);
    for (var tick = 1; tick < 60; tick++) {
      doc.seekVideo(tick * 1000000 ~/ 60);
      doc.addMediaDrawing();
    }
    doc.seekVideo(0);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, refresh) => TimelinePanel(
        doc: doc, change: () => refresh(() {}), preview: () => refresh(() {}),
        playing: (_) => refresh(() {}),
      ),
    ))));
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Video and audio'));
    await t.pumpAndSettle();
    await t.tap(find.text('Drawing frames'));
    await t.pumpAndSettle();
    final slider = t.widget<Slider>(find.byType(Slider));
    for (final (us, frame) in [(990000.0, 60), (0.0, 1)]) {
      slider.onChanged!(us);
      await t.pump();
      expect(doc.selectedFrame, frame - 1);
      final selected = find.byWidgetPredicate((w) => w is ChoiceChip && w.selected);
      expect(t.getRect(find.byType(ListView)).contains(t.getCenter(selected)), isTrue);
    }
  });

  testWidgets('scrubbing a playing video pauses at the chosen position', (
    t,
  ) async {
    final doc = videoSketch();
    final playback = <bool>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => TimelinePanel(
              doc: doc,
              change: () => refresh(() {}),
              preview: () => refresh(() {}),
              playing: (playing) {
                playback.add(playing);
                refresh(() {});
              },
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(doc.videoPositionUs, greaterThan(0));
    await t.tapAt(t.getCenter(find.byType(Slider)));
    await t.pumpAndSettle();
    expect(playback, [true, false]);
    final chosen = doc.videoPositionUs;
    expect(chosen, closeTo(500000, 3000));
    await t.pump(const Duration(milliseconds: 250));
    expect(doc.videoPositionUs, chosen);
    expect(find.byTooltip('Play animation'), findsOneWidget);
  });

  testWidgets(
    'timeline navigates gaps and editing FPS preserves exact source holds',
    (t) async {
      final doc = videoSketch()
        ..setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 337777);
      dot(doc);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => TimelinePanel(
                doc: doc,
                change: () => setState(() {}),
                preview: () => setState(() {}),
                playing: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('10 fps · Hold 3'), findsNothing);
      await t.tap(find.byTooltip('Expand timeline'));
      await t.pumpAndSettle();
    await t.tap(find.byTooltip('Video and audio'));
    await t.pumpAndSettle();
    await t.tap(find.text('Drawing frames'));
    await t.pumpAndSettle();
      await t.tap(find.text('10 fps · Hold 3'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField).first, '20');
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(doc.frameDurationUs(0), 337777);
      expect(doc.fps, 20);
      await t.tap(find.byTooltip('Next undrawn'));
      await t.pumpAndSettle();
      expect(doc.videoPositionUs, 337777);
      expect(doc.mediaDrawingActive, isFalse);
      expect(find.text('20 fps · No drawing here'), findsOneWidget);
      final extend = find.widgetWithIcon(IconButton, Icons.add).last;
      final shorten = find.widgetWithIcon(IconButton, Icons.remove).first;
      expect(t.widget<IconButton>(extend).onPressed, isNull);
      expect(t.widget<IconButton>(shorten).onPressed, isNull);
      await t.tap(find.byType(ChoiceChip).first);
      await t.pumpAndSettle();
      await t.ensureVisible(extend);
      await t.tap(extend);
      await t.pump();
      expect(doc.frameDurationUs(0), 400000);
      await t.ensureVisible(shorten);
      await t.tap(shorten);
      await t.pump();
      expect(doc.frameDurationUs(0), 350000);
      doc.undo();
      doc.undo();
      expect(doc.frameDurationUs(0), 337777);
    },
  );
}
