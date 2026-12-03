import 'dart:async';
import 'support/canvas_snapshot.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/video_renderer.dart';

VideoEdit fixture() {
  final red = VideoAsset('red', 'A', 'video', 'red.mp4', 15000000),
      blue = VideoAsset('blue', 'B', 'image', 'blue.png', 3000000);
  return VideoEdit(
    {'red': red, 'blue': blue},
    [
      VideoClip(
        'clip-A',
        'red',
        'Clip A',
        3000000,
        5000000,
        keys: const [
          ClipKey(0, ClipPose(x: -.5), ClipEasing.smooth),
          ClipKey(4000000, ClipPose(x: .5)),
        ],
      ),
      VideoClip('clip-B', 'blue', 'Clip B', 0, 3000000, transitionUs: 1000000),
    ],
  );
}

Future<Uint8List> solid(int color) async {
  final recorder = ui.PictureRecorder(), c = ui.Canvas(recorder);
  c.drawColor(ui.Color(color), ui.BlendMode.src);
  final p = recorder.endRecording(), im = await p.toImage(8, 8);
  final b = await im.toByteData(format: ui.ImageByteFormat.png);
  im.dispose();
  p.dispose();
  return b!.buffer.asUint8List();
}

void main() {
  testWidgets('a slow paused video seek never replaces the newer canvas frame', (tester) async {
    const channel = MethodChannel('dev.tipstroke/media');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final requests = <int, Completer<Uint8List>>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'frame') return null;
      final ms = call.arguments['ms'] as int;
      return (requests[ms] ??= Completer<Uint8List>()).future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final doc = Sketch(width: 128, height: 128)..setVideoEdit(fixture());
    final view = CanvasSnapshot(tester);
    await view.open(doc);
    final paper = view.paper;
    final live = paper.widget.doc as Sketch;
    expect(requests, contains(3000));
    live.seekVideo(200000);
    paper.requestMedia();
    final red = (await tester.runAsync(() => solid(0xffff0000)))!;
    requests[3000]!.complete(red);
    for (var i = 0; i < 40 && !requests.containsKey(3200); i++) {
      await view.cycle();
    }
    expect(requests, contains(3200));
    expect(paper.mediaImage, isNull);
    expect(live.previewBase, isNull);
    requests[3200]!.complete(red);
    for (var i = 0; i < 40 && paper.mediaImage == null; i++) {
      await view.cycle();
    }
    expect(paper.mediaImage, isNotNull);
    expect(live.previewBase, isNotNull);
  });

  test(
    'video export samples the source or drawing rate and preserves its playhead',
    () async {
      final asset = VideoAsset(
        'v',
        'Video',
        'video',
        'v.mp4',
        2000000,
        nativeMetadata: {'frameRate': 59.94},
      );
      final doc = Sketch(width: 32, height: 32)
        ..setVideoEdit(
          VideoEdit({'v': asset}, [VideoClip('c', 'v', 'Clip', 0, 2000000)]),
        )
        ..setFps(12)
        ..seekVideo(500000);
      final project = Directory.systemTemp;
      final gif = timelineSource(doc, project: project);
      final video = timelineSource(
        doc,
        project: project,
        format: ClipFormat.mp4,
      );
      final drawing = timelineSource(
        doc,
        project: project,
        timing: VideoExportTiming.drawing,
      );
      expect((gif.fps, gif.count), (50, 100));
      expect((video.fps, video.count), (60, 120));
      expect((drawing.fps, drawing.count), (12, 24));
      expect((await video.frame(60)).videoPositionUs, 1000000);
      expect((await drawing.frame(12)).videoPositionUs, 1000000);
      expect(doc.videoPositionUs, 500000);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'source trim/split preserve the keyframe curve; ripple, timeline bounds and crossfade limits',
    () {
      final edit = fixture();
      expect(edit.durationUs, 7000000);
      final first = edit.clips.first;
      expect(first.poseAt(1000000).x, closeTo(-.34375, 1e-9));
      final trim = first.trim(4000000, 7000000);
      expect(trim.keys.first.timeUs, -1000000);
      expect(trim.poseAt(0).x, first.poseAt(1000000).x);
      final split = edit.split(0, 2000000, 'split');
      expect(split.clips.length, 3);
      expect(split.clips[1].sourceInUs, 5000000);
      expect(split.clips[1].poseAt(1000000).x, first.poseAt(3000000).x);
      expect(split.durationUs, edit.durationUs);
      expect(edit.startUs(1), 4000000);
      final mix = edit.samples(4500000);
      expect(mix.map((v) => v.opacity), [.5, .5]);
      expect(mix.map((v) => v.localUs), [4500000, 500000]);
      final reordered = edit.move(1, 0);
      expect(reordered.clips.first.transitionUs, 0);
      expect(reordered.clips.first.id, 'clip-B');
      expect(reordered.remove(1)!.remove(0), null);
      expect(() => first.trim(0, 20000000).trim(-1, 2), throwsFormatException);
    },
  );

  test(
    'video track and playhead survive reopened sketch and incremental document',
    () async {
      final dir = Directory.systemTemp.createTempSync('tipstroke-clips');
      addTearDown(() => dir.deleteSync(recursive: true));
      final doc = Sketch(width: 16, height: 16)
        ..setVideoEdit(fixture())
        ..seekVideo(4500000);
      final store = SketchStore(File('${dir.path}/sketch.bin'));
      await store.save(doc);
      final opened = Sketch();
      expect(await store.open(opened), true);
      expect(opened.videoEdit!.json, doc.videoEdit!.json);
      expect(opened.videoPositionUs, 4500000);
      expect(opened.videoDirectory!.path, dir.path);
      final binary = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(binary.videoEdit!.durationUs, 7000000);
      doc.setVideoEdit(fixture().remove(0));
      doc.undo();
      expect(doc.videoPositionUs, 4500000);
      expect(doc.videoEdit!.clips.length, 2);
      expect(
        () => VideoAsset('asset', 'test', 'video', '../file.mp4', 50),
        throwsFormatException,
      );
    },
  );

  test(
    'real canvas compositor blends transformed overlapping clips and seeks source at native offset',
    () async {
      final redImage = await solid(0xffff0000),
          blueImage = await solid(0xff0000ff);
      final dir = Directory.systemTemp.createTempSync('tipstroke-video-render');
      addTearDown(() => dir.deleteSync(recursive: true));
      final media = await Directory('${dir.path}/media').create();
      await File('${media.path}/blue.png').writeAsBytes(blueImage);
      final positions = <int>[];
      const platform = MethodChannel('dev.tipstroke/media');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform, (call) async {
            positions.add(call.arguments['ms'] as int);
            return redImage;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(platform, null),
      );
      final edit = fixture();
      final doc = Sketch(width: 8, height: 8)
        ..setVideoEdit(
          edit.replace(
            0,
            VideoClip('clip-A', 'red', 'Clip A', 3000000, 5000000),
          ),
        );
      final bytes = await videoFrameRgba(doc, dir, 4500000, 8, 8);
      expect(positions, [7500]);
      final off = 4 * (4 * 8 + 4);
      expect(bytes![off], closeTo(128, 2));
      expect(bytes[off + 2], closeTo(128, 2));
      expect(bytes[off + 3], greaterThanOrEqualTo(253));
      final moved = doc.videoEdit!.replace(
        1,
        doc.videoEdit!.clips[1].withKey(const ClipKey(0, ClipPose(x: 2))),
      );
      doc.setVideoEdit(moved);
      final outside = await videoFrameRgba(doc, dir, 6000000, 8, 8);
      expect(outside!.every((v) => v == 0), true);
    },
  );
}
