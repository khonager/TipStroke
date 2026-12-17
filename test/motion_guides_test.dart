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
    await t.tap(find.byTooltip('Motion guides'));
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

      await tap('Expand timeline');
      await tap('Motion guides');
      await t.tap(find.byTooltip('Record motion guide'));
      await t.pump();
      doc.guides.contact(1, const Offset(20, 20), start: true);
      await t.pump(const Duration(seconds: 2));
      doc.guides.contact(1, const Offset(70, 20), end: true);
      await tap('Stop guide recording');
      expect(doc.frameCount, 1);
      expect(doc.guides.takes.single.duration, 2000000);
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
      await t.tap(find.text('Generate'));
      await t.pumpAndSettle();
      expect(doc.totalTicks, 48);
      expect(doc.frameCount, 7);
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
      await t.tap(find.byTooltip('Motion guides'));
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
