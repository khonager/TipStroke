import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/timeline_panel.dart';

import 'support/canvas_snapshot.dart';

GuideTake capture(Sketch doc, {int start = 0, int duration = 2000000}) {
  final track = doc.guides;
  track.begin(start, 0xffff3030);
  track.contact(1, const Offset(1, 2), start: true);
  track.seek(start + duration ~/ 2);
  track.contact(1, const Offset(51, 2), end: true);
  track.seek(start + duration * 3 ~/ 4);
  track.contact(2, const Offset(5, 10), start: true);
  track.seek(start + duration);
  track.contact(2, const Offset(55, 10), end: true);
  final clip = track.finish()!;
  doc.changeGuide(null, clip);
  track.seek(null);
  return clip;
}

void main() {
  test(
    'selected paint moves across tile boundaries and undoes as one edit',
    () async {
      final doc = Sketch(width: 256, height: 128)
        ..setFps(12)
        ..setExposure(12);
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..[120] = 0xff115511
          ..[20] = 0xffff1133,
      });
      doc.selection = const Rect.fromLTWH(116, 0, 10, 5);
      expect(doc.captureMotionSelection(), isTrue);
      final track = doc.guides
        ..begin(0, 0xffff3030)
        ..contact(1, const Offset(121, 2), start: true)
        ..seek(1000000)
        ..contact(1, const Offset(181, 2), end: true);
      final take = track.finish()!;
      doc.changeGuide(null, take);
      final count = doc.undoCount;
      expect(await track.subject!.apply(take, 4), isTrue);
      track.reset();
      expect(doc.undoCount, count + 1);
      expect(track.takes.single.visible, isFalse);
      expect(doc.frameCount, 4);
      expect(doc.layerCount, 2);
      expect(doc.layerPixel(1, 120, 0), 0xff115511);
      for (var i = 0; i < 4; i++) {
        doc.selectFrame(i);
        expect(doc.layerPixel(0, 120, 0), 0);
        expect(doc.layerPixel(0, 20, 0), 0xffff1133);
        expect(doc.layerPixel(1, 120 + 20 * i, 0), 0xff115511);
      }
      final reopened = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(reopened.layerPixel(1, 180, 0), 0xff115511);
      doc.undo();
      expect(doc.layerCount, 1);
      expect(track.takes.single.visible, isTrue);
      expect(doc.frameCount, 1);
      expect(doc.frameExposure(0), 12);
      expect(doc.layerPixel(0, 120, 0), 0xff115511);
      expect(doc.selection, const Rect.fromLTWH(116, 0, 10, 5));
      doc.redo();
      doc.selectFrame(3);
      expect(doc.layerPixel(1, 180, 0), 0xff115511);
      expect(doc.layerPixel(0, 120, 0), 0);
    },
  );

  testWidgets('record a drag, preview the selected drawing and apply it', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final seed = Sketch(width: 256, height: 256)..setFps(24);
    final box = Uint32List(Sketch.tilePixels);
    for (var y = 55; y < 74; y++) {
      box.fillRange(y * 128 + 55, y * 128 + 74, 0xff112233);
    }
    seed.addImportedTiles(0, {0: box});
    await view.open(seed);
    final doc = view.paper.widget.doc as Sketch;
    doc.selection = const Rect.fromLTWH(54, 54, 20, 20);
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pump();
    Future<void> tap(String tooltip) async {
      await t.tap(find.byTooltip(tooltip));
      await t.pumpAndSettle();
    }

    await tap('Expand timeline');
    await tap('Frame actions');
    await t.tap(find.text('Motion guides'));
    await t.pumpAndSettle();
    await t.tap(find.text('Move selection'));
    await t.pumpAndSettle();
    expect(doc.guides.subject, isNotNull);
    await t.tap(find.byTooltip('Record motion guide'));
    await t.pump();
    final stroke = await t.startGesture(view.screen(64, 64));
    await t.pump(const Duration(seconds: 1));
    await stroke.moveTo(view.screen(164, 64));
    await stroke.up();
    await tap('Stop guide recording');
    expect(doc.frameCount, 1);
    expect(doc.layerPixel(0, 64, 64), 0xff112233);
    expect(doc.guides.takes, isEmpty);
    expect(find.text('24 frames'), findsOneWidget);
    await t.tap(find.text('24 frames'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '6');
    await t.tap(find.widgetWithText(FilledButton, 'Apply'));
    await t.pumpAndSettle();
    expect(find.text('6 frames'), findsOneWidget);
    await t.tap(find.text('24 project fps'));
    await t.pumpAndSettle();
    await t.tap(find.text('12 fps'));
    await t.tap(find.widgetWithText(FilledButton, 'Apply'));
    await t.pumpAndSettle();
    expect(doc.fps, 24);
    await t.tap(find.byKey(const ValueKey('motion scrub')));
    await t.pumpAndSettle();
    expect(doc.guides.gesture!.pose!.offset.dx, closeTo(50, 2));
    await t.tap(find.text('Smooth'));
    await t.pumpAndSettle();
    while (doc.guides.gesture!.pose!.offset.dx > 0) {
      await tap('Previous guide drawing');
    }
    await tap('Next guide drawing');
    final pixels = await view.pixels();
    int pixel(double x) {
      final point = view.screen(x, 70);
      return pixels(point.dx.round(), point.dy.round());
    }

    expect(
      pixel(64),
      0xffffffff,
      reason: 'preview must hide the stationary original',
    );
    expect(pixel(84), 0x112233ff);
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(doc.layerCount, 2);
    expect(doc.frameCount, 6);
    expect(doc.fps, 12);
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 260));
    expect(doc.selectedFrame, 3);
    await t.tap(find.byTooltip('Pause animation'));
    await t.pumpAndSettle();
    doc.selectFrame(5);
    expect(doc.layerPixel(1, 164, 64), 0xff112233);
    await view.close();
  });

  test(
    'selection motion keeps video timing and restores the rest of a hold',
    () async {
      final asset = VideoAsset('film', 'Scene', 'video', 'scene.mp4', 3000000);
      final doc = Sketch(width: 128, height: 128)
        ..setFps(24)
        ..setVideoEdit(
          VideoEdit(
            {'film': asset},
            [VideoClip('part', 'film', 'Scene', 0, 3000000)],
          ),
        )
        ..setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 2500000)
        ..addImportedTiles(0, {
          0: Uint32List(Sketch.tilePixels)..[2 * 128 + 1] = 0xff225588,
        })
        ..seekVideo(500000)
        ..selection = const Rect.fromLTWH(0, 0, 5, 5);
      expect(doc.captureMotionSelection(), isTrue);
      final take = capture(doc, start: 500000);
      expect(await doc.guides.subject!.apply(take, 4), isTrue);
      doc.guides.reset();
      doc.seekVideo(250000);
      expect(doc.layerPixel(0, 1, 2), 0xff225588);
      expect(doc.layerPixel(1, 1, 2), 0);
      doc.seekVideo(1000000);
      expect(doc.layerPixel(0, 1, 2), 0);
      expect(doc.layerPixel(1, 26, 2), 0xff225588);
      doc.undo();
      expect(doc.videoPositionUs, 500000);
      expect(doc.layerPixel(0, 1, 2), 0xff225588);
      expect(doc.layerCount, 1);
    },
  );

  test('trim idle time while preserving original samples and video sync', () {
    for (final video in [true, false]) {
      final track = MotionGuides()
        ..begin(1000000, 0xffff3030)
        ..seek(1400000)
        ..contact(1, const Offset(2, 4), start: true)
        ..seek(2000000)
        ..contact(1, const Offset(2, 4), end: true)
        ..seek(2800000);
      final take = track.finish(trimIdle: true, syncVideo: video)!;
      expect(take.at, video ? 1400000 : 1000000);
      expect(take.position(take.at), const Offset(2, 4));
      expect(take.length, 600000);
      expect(take.duration, 1800000);
      expect(take.edit(begin: 0, end: take.duration).length, 1800000);
    }
  });

  test('path smoothing reduces jitter without bridging separate strokes', () {
    final track = MotionGuides()
      ..begin(0, 0xffff3030)
      ..contact(1, Offset.zero, start: true)
      ..seek(50000)
      ..contact(1, const Offset(2, 8))
      ..seek(100000)
      ..contact(1, const Offset(4, 0), end: true)
      ..seek(150000)
      ..contact(2, const Offset(50, 50), start: true)
      ..seek(200000);
    final raw = track.finish()!;
    final smooth = raw.smooth();
    expect(smooth.position(50000)!.dy, lessThan(8));
    expect(raw.position(50000)!.dy, 8);
    expect(smooth.position(0), Offset.zero);
    expect(smooth.position(125000), const Offset(4, 0));
    expect(smooth.position(150000), const Offset(50, 50));
    expect(smooth.samples.map((s) => s.us), raw.samples.map((s) => s.us));
  });

  test(
    'preview counts existing drawings and matches uneven generated holds',
    () {
      final doc = Sketch()
        ..setFps(24)
        ..setExposure(3)
        ..addFrame();
      final take = capture(doc, duration: 1000000);
      final times = doc.guideDrawingTimes(take, 5);
      expect(times.length, 6);
      expect(times[1], 125000);
      expect(doc.makeGuideFrames(take, 5), isTrue);
      expect([
        for (var i = 0; i < doc.frameCount; i++)
          doc.tickAtFrame(i) * 1000000 ~/ doc.fps,
      ], times);
    },
  );

  test(
    'bulk video deletion leaves timestamps intact and restores the cursor',
    () {
      final asset = VideoAsset('film', 'Scene', 'video', 'scene.mp4', 3000000);
      final doc = Sketch()
        ..setFps(24)
        ..setVideoEdit(
          VideoEdit(
            {'film': asset},
            [VideoClip('part', 'film', 'Scene', 0, 3000000)],
          ),
        );
      final take = capture(doc, start: 500000, duration: 1000000);
      final times = doc.guideDrawingTimes(take, 4);
      doc.makeGuideFrames(take, 4);
      expect([
        for (var i = 1; i < doc.frameCount; i++) doc.frameSourceTimeUs(i),
      ], times);
      doc.seekVideo(790000);
      final before = doc.undoCount;
      expect(
        doc.deleteFrames({doc.frameId(1), doc.frameId(2), doc.frameId(4)}),
        isTrue,
      );
      expect(doc.undoCount, before + 1);
      expect(doc.videoPositionUs, 1000000);
      expect(doc.frameSourceTimeUs(1), 1000000);
      expect(doc.drawingFrameAtUs(790000), -1);
      doc.undo();
      expect(doc.videoPositionUs, 790000);
      expect(doc.selectedFrame, 2);
      expect(doc.frameCount, 5);
      doc.redo();
      expect(doc.videoPositionUs, 1000000);
      expect(doc.frameCount, 2);
    },
  );

  testWidgets('slow recording follows media time and commits before closing', (
    t,
  ) async {
    final asset = VideoAsset('film', 'Scene', 'video', 'scene.mp4', 3000000);
    final doc = Sketch()
      ..setFps(24)
      ..setVideoEdit(
        VideoEdit(
          {'film': asset},
          [VideoClip('part', 'film', 'Scene', 0, 3000000)],
        ),
      )
      ..seekVideo(500000);
    final key = GlobalKey<TimelinePanelState>();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => TimelinePanel(
              key: key,
              doc: doc,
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
    await t.tap(find.byTooltip('Frame actions'));
    await t.pumpAndSettle();
    await t.tap(find.text('Motion guides'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Recording speed'));
    await t.pumpAndSettle();
    await t.tap(find.text('0.5× speed'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Record motion guide'));
    await t.pump();
    doc.guides.contact(1, const Offset(1, 2), start: true);
    await t.pump(const Duration(seconds: 1));
    expect(doc.videoPositionUs, 1000000);
    doc.guides.contact(1, const Offset(3, 4), end: true);
    key.currentState!.finishMotion();
    await t.pumpAndSettle();
    expect(doc.guides.takes.single.at, 500000);
    expect(doc.guides.takes.single.duration, 500000);
    expect(doc.frameCount, 1);
    expect(doc.guides.speed, 1);
    expect(doc.guides.recording, false);
  });

  test(
    'split takes keep independent timing through the gallery store',
    () async {
      final directory = await Directory.systemTemp.createTemp('guides');
      addTearDown(() => directory.delete(recursive: true));
      final store = SketchStore(File('${directory.path}/sketch'));
      final doc = Sketch();
      final take = capture(doc);
      doc.splitGuide(take, 750000);
      expect(doc.guides.takes.first.until, 750000);
      final second = doc.guides.takes.last;
      expect(second.position(750000), take.position(750000));
      doc.changeGuide(second, second.edit(at: 3000000));
      await store.save(doc);
      final reopened = Sketch();
      await store.open(reopened);
      expect(reopened.guides.takes.length, 2);
      expect(
        reopened.guides.takes.last.position(3000000),
        take.position(750000),
      );
      expect(reopened.frameCount, 1);
      doc.undo();
      doc.undo();
      expect(doc.guides.takes.single, same(take));
    },
  );

  test('a cut inside an existing video hold preserves both sides', () {
    final asset = VideoAsset('film', 'Scene', 'video', 'scene.mp4', 3000000);
    final doc = Sketch(width: 128, height: 128)
      ..setFps(24)
      ..setVideoEdit(
        VideoEdit(
          {'film': asset},
          [VideoClip('part', 'film', 'Scene', 0, 3000000)],
        ),
      );
    doc.setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 2500000);
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)..[0] = 0xffff0000,
    });
    final take = capture(doc, start: 515000, duration: 1000000);
    expect(doc.makeGuideFrames(take, 4), isTrue);
    expect(doc.videoPositionUs, 515000);
    expect(doc.frameSourceTimeUs(doc.frameCount - 1), 1515000);
    doc.seekVideo(2200000);
    expect(doc.read(0, 0), 0xffff0000);
    doc.undo();
    expect(doc.frameCount, 1);
    expect(doc.frameDurationUs(0), 2500000);
  });

  test('timestamped takes interpolate within strokes, trim and move without generating paint', () {
    final doc = Sketch()..setFps(24);
    final clip = capture(doc);
    expect(clip.position(500000), const Offset(26, 2));
    expect(clip.position(1300000), const Offset(51, 2));
    expect(clip.position(1750000), const Offset(30, 10));
    expect(doc.frameCount, 1);
    expect(doc.allocatedTileCount, 0);
    final cut = clip.edit(
      begin: 500000,
      end: 1500000,
      at: 1000000,
      opacity: .6,
      style: GuideStyle.point,
    );
    doc.changeGuide(clip, cut);
    expect(cut.position(999999), isNull);
    expect(cut.position(1000000), const Offset(26, 2));
    expect(cut.position(2000000), isNull);
    expect(doc.snapshotForCanvasPreview().timeline, isNull);
    final reopened = Sketch()..restoreFromDisk(doc.snapshotForDisk());
    expect(reopened.guides.takes.single.json, cut.json);
    expect(reopened.compositeTile(0), isNull);
    doc.undo();
    expect(doc.guides.takes.single, same(clip));
    doc.redo();
    expect(doc.guides.takes.single, same(cut));
  });

  test('six drawings per second preserve project rate and one undo restores the timeline', () {
    final doc = Sketch()..setFps(24);
    final take = capture(doc);
    final steps = doc.undoCount;
    expect(doc.makeGuideFrames(take, 6), true);
    expect(doc.frameCount, 12);
    expect(doc.totalTicks, 48);
    expect(doc.fps, 24);
    expect(doc.frameExposure(1), 4);
    expect(doc.undoCount, steps + 1);
    doc.undo();
    expect(doc.frameCount, 1);
    expect(doc.totalTicks, 1);
    expect(doc.guides.takes.single, same(take));
    doc.redo();
    expect(doc.frameCount, 12);
    expect(doc.makeGuideFrames(take, 6), false);
  });

  test(
    'splitting a held cel preserves artwork, duration and existing drawings',
    () {
      final doc = Sketch(width: 128, height: 128)
        ..setFps(12)
        ..setExposure(24);
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)..[0] = 0xffff0000,
      });
      doc.addFrame();
      final id = doc.frameId(1);
      final take = capture(doc, start: 500000, duration: 1000000);
      expect(doc.makeGuideFrames(take, 4), true);
      expect(doc.totalTicks, 25);
      expect(doc.frameId(doc.frameCount - 1), id);
      expect(doc.read(0, 0), 0xffff0000);
      doc.selectFrame(3);
      expect(doc.read(0, 0), 0xffff0000);
      doc.undo();
      expect(doc.selectedFrame, 1);
      expect(doc.frameCount, 2);
      expect(doc.frameExposure(0), 24);
    },
  );

  test('video guide frames use media times and restore the cursor on undo', () {
    final asset = VideoAsset('film', 'Scene', 'video', 'scene.mp4', 3000000);
    final doc = Sketch()
      ..setFps(24)
      ..setVideoEdit(
        VideoEdit(
          {'film': asset},
          [VideoClip('part', 'film', 'Scene', 0, 3000000)],
        ),
      );
    doc.seekVideo(750000);
    final clip = capture(doc, start: 1000000, duration: 1000000);
    expect(doc.makeGuideFrames(clip, 4), true);
    expect(doc.videoPositionUs, 1000000);
    expect(doc.frameCount, 5);
    expect(doc.frameSourceTimeUs(2), 1250000);
    expect(doc.frameDurationUs(2), 250000);
    expect(doc.drawingFrameAtUs(2000000), -1);
    doc.undo();
    expect(doc.videoPositionUs, 750000);
    expect(doc.frameCount, 1);
    doc.redo();
    expect(doc.frameCount, 5);
  });

  testWidgets(
    'record, trim, position, change style and generate on a narrow phone',
    (t) async {
      final doc = Sketch()..setFps(24);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: StatefulBuilder(
                builder: (_, refresh) => TimelinePanel(
                  doc: doc,
                  change: () => refresh(() {}),
                  preview: () => refresh(() {}),
                  playing: (_) => refresh(() {}),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String tooltip) async {
        await t.tap(find.byTooltip(tooltip));
        await t.pumpAndSettle();
      }

      Future<void> frameAction(String label) async {
        await tap('Frame actions');
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('Expand timeline');
      await frameAction('Motion guides');
      await t.tap(find.byTooltip('Record motion guide'));
      await t.pump();
      doc.guides.contact(1, const Offset(20, 20), start: true);
      await t.pump(const Duration(seconds: 2));
      doc.guides.contact(1, const Offset(70, 20), end: true);
      await tap('Stop guide recording');
      expect(doc.frameCount, 1);
      expect(doc.guides.takes.single.duration, 2000000);
      final original = doc.guides.takes.single;
      await tap('Guide actions');
      await t.tap(find.text('Record again from start'));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byTooltip('Stop guide recording'));
      await t.pumpAndSettle();
      expect(doc.guides.takes.single, same(original));
      final range = t.widget<RangeSlider>(find.byType(RangeSlider));
      const cut = RangeValues(500000, 1500000);
      range.onChanged!(cut);
      range.onChangeEnd!(cut);
      await t.pumpAndSettle();
      expect(doc.guides.takes.single.length, 1000000);
      await t.tap(find.text('Position'));
      await t.pumpAndSettle();
      final move = t.widget<Slider>(find.byType(Slider).last);
      move.onChanged!(1000000);
      move.onChangeEnd!(1000000);
      await t.pumpAndSettle();
      expect(doc.guides.takes.single.at, 1000000);
      await t.tap(find.text('Style'));
      await t.pumpAndSettle();
      await tap('Guide style');
      await t.tap(find.text('point'));
      await t.pumpAndSettle();
      expect(doc.guides.takes.single.style, GuideStyle.point);
      await t.tap(find.text('Frames'));
      await t.pumpAndSettle();
      expect(find.text('6 drawings'), findsOneWidget);
      expect(doc.guides.spacingTimes.length, 6);
      await tap('Next guide drawing');
      expect(doc.guides.previewSample, doc.guides.spacingTimes[1]);
      await tap('Previous guide drawing');
      expect(doc.guides.previewSample, doc.guides.spacingTimes.first);
      await tap('Drawing rate');
      await t.tap(find.text('4 fps'));
      await t.pump();
      await t.tap(find.text('Apply').last);
      await t.pumpAndSettle();
      expect(doc.guides.spacingTimes.length, 4);
      expect(doc.frameCount, 1);
      await tap('Drawing rate');
      await t.tap(find.text('6 fps'));
      await t.pump();
      await t.tap(find.text('Apply').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Generate'));
      await t.pumpAndSettle();
      expect(doc.totalTicks, 48);
      expect(doc.frameCount, 7);
      expect(doc.guides.spacingTimes, isEmpty);
      await frameAction('Hide motion guides');
      expect(doc.guides.muted, isTrue);
      await frameAction('Show motion guides');
      expect(doc.guides.muted, isFalse);
    },
  );

  testWidgets(
    'the editor routes a moving pointer to a guide without painting',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256)..setFps(24));
      final dynamic editor = t.state(find.byType(DrawingPage));
      final Sketch doc = editor.doc;
      await t.tap(find.byTooltip('Expand timeline'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Frame actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Motion guides'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Record motion guide'));
      await t.pump();
      final stroke = await t.startGesture(t.getCenter(view.canvas));
      await t.pump(const Duration(milliseconds: 500));
      await stroke.moveBy(const Offset(35, 0));
      await stroke.up();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byTooltip('Stop guide recording'));
      await t.pumpAndSettle();
      expect(doc.guides.takes.single.samples.length, greaterThan(1));
      expect(doc.allocatedTileCount, 0);
      expect(doc.frameCount, 1);
      await view.close();
    },
  );
}
