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
    },
  );
}
