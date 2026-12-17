// Flutter application entry point for the device codec smoke test.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:tipstroke_media/tipstroke_media.dart';
import 'package:ink_lab/mp4_export.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/media_import.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'recorded_brush_scene.dart';
import 'texture_preview_smoke.dart';

Future<void> checkSavedVideoExport(
  Directory project,
  File input,
  int durationMs,
) async {
  final media = await Directory('${project.path}/media').create();
  await input.copy('${media.path}/source.mp4');
  final duration = durationMs * 1000;
  final asset = VideoAsset(
    'source',
    'Source',
    'video',
    'source.mp4',
    duration,
    nativeMetadata: {'frameRate': 6},
  );
  final doc = Sketch(width: 66, height: 66)
    ..setVideoEdit(
      VideoEdit(
        {'source': asset},
        [VideoClip('clip', 'source', 'Source', 0, duration)],
      ),
    )
    ..setFps(6)
    ..setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 500000)
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..color = 0xff12ea10
    ..size = 26
    ..start(const Offset(33, 33), 1, 0, 0)
    ..finish()
    ..seekVideo(1400000);
  final store = SketchStore(File('${project.path}/sketch.bin'));
  await store.save(doc);
  final result = File('${project.path}/gallery.mp4');
  await store.withAnimationFrames((drawing, read) {
    if (read == null) throw StateError('Expected paged source-video export');
    final source = timelineSource(
      drawing,
      project: project,
      readFrame: read,
      format: ClipFormat.mp4,
    );
    return writeClipMp4(result, source);
  });
  for (final (ms, expected) in [(200, 1), (750, 0), (1400, 2)]) {
    final frame = img.decodePng(await MediaDecoder.frame(result.path, ms, 66));
    if (frame == null)
      throw StateError('Could not decode gallery export at $ms ms');
    final pixel = frame.getPixel(33, 33);
    final channels = [pixel.r, pixel.g, pixel.b];
    if (channels[expected] < 150 ||
        channels[expected] - channels[(expected + 1) % 3] < 60 ||
        channels[expected] - channels[(expected + 2) % 3] < 60) {
      throw StateError('Unexpected gallery export color at $ms ms: $pixel');
    }
  }
}

Future<String> checkMovingVideoLayers(Directory project, File movie) async {
  final media = await Directory('${project.path}/media').create();
  await movie.copy('${media.path}/base.mp4');
  await movie.copy('${media.path}/actor.mp4');
  final doc = Sketch(width: 256, height: 256)..setFps(24);
  final anchor = doc.layerId(0);
  doc.addLayer();
  // Give every frame its own drawing above the moving blue actor.
  for (var i = 0; i < 24; i++) {
    if (i > 0) doc.addFrame();
    doc
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 20
      ..color = 0xff00ff00
      ..start(Offset(36.0 + 8 * i, 128), 1, 0, 0)
      ..finish();
  }
  final assets = {
    for (final id in ['base', 'actor'])
      id: VideoAsset(id, id, 'video', '$id.mp4', 2000000,
          nativeMetadata: {'frameRate': 6}),
  };
  doc.setVideoEdit(VideoEdit(assets, [
    VideoClip('back', 'base', 'Background', 0, 1000000),
    VideoClip('front', 'actor', 'Actor', 1000000, 1000000,
        abovePaintLayer: anchor, keys: const [
      ClipKey(0, ClipPose(x: -.375, scale: .25)),
      ClipKey(1000000, ClipPose(x: .375, scale: .25)),
    ]),
  ], overlayStarts: {'front': 0}));
  final store = SketchStore(File('${project.path}/scene.bin'));
  await store.save(doc);
  final file = File('${project.path}/moving-layers.mp4');
  final start = ProcessInfo.currentRss;
  var peak = start, rendered = 0;
  final watch = Stopwatch()..start();
  await store.withAnimationFrames((drawing, read) async {
    if (read == null) throw StateError('Expected paged paint frames.');
    final source = timelineSource(drawing, project: project, readFrame: read,
        format: ClipFormat.mp4);
    await writeClipMp4(file, source, progress: (done, total) {
      rendered = done;
      final rss = ProcessInfo.currentRss;
      if (rss > peak) peak = rss;
    });
  });
  watch.stop();
  if (rendered != 24) throw StateError('Expected 24 frames, got $rendered.');
  for (final i in [3, 10, 18]) {
    final ms = ((i + .15) * 1000 / 24).round();
    final frame = img.decodePng(await MediaDecoder.frame(file.path, ms, 256))!;
    final x = 32 + 8 * i;
    final actor = frame.getPixel(x, 109);
    final ink = frame.getPixel(x + 4, 128);
    final back = frame.getPixel(128, 24);
    if (actor.b - actor.r < 100 || ink.g - ink.b < 100 ||
        ink.g - ink.r < 100 || back.r - back.b < 100) {
      throw StateError('Wrong media order or cel at $ms ms: $back, $actor, $ink');
    }
  }
  return '24 changing paint cels and two video layers at 256x256: '
      '${watch.elapsedMilliseconds} ms export, $start bytes starting RSS, '
      '$peak bytes sampled peak RSS';
}

Future<void> checkProgressSpeed(Directory project) async {
  final doc = Sketch(width: 64, height: 64)..setBackground(0xffcc2222, 1);
  final recording = ProgressRecording(Directory('${project.path}/sketch.bin.progress'));
  await recording.open(doc);
  for (var step = 1; step < 24; step++) {
    if (step == 12) doc.setBackground(0xff2222cc, 1);
    recording.capture(doc);
  }
  await recording.drained;
  if (recording.count != 24) throw StateError('Expected 24 progress steps');
  for (final speed in [ProgressExportSpeed.quarter, ProgressExportSpeed.quadruple, const ProgressExportSpeed.custom(5)]) {
    final movie = File('${project.path}/progress-${speed.fps}.mp4');
    await writeClipMp4(movie, progressSource(recording, 64, 64, speed: speed));
    final metadata = await MediaDecoder.videoInfo(movie.path);
    final expectedMs = speed.seconds == null ? 24000 ~/ speed.fps : speed.seconds! * 1000;
    // AVFoundation reports the average rate. Its 502 ms timeline for a
    // 24-frame, 48 fps movie rounds to 47.84 fps.
    if (metadata.frameRate == null || (metadata.frameRate! / speed.fps - 1).abs() > .005 ||
        (metadata.durationMs - expectedMs).abs() > 1000 / speed.fps + 2) {
      throw StateError('Unexpected ${speed.label} progress movie timing: $metadata');
    }
    for (final early in [true, false]) {
      final time = early ? expectedMs ~/ 4 : expectedMs * 3 ~/ 4;
      final frame = img.decodePng(await MediaDecoder.frame(movie.path, time, 64))!;
      final color = frame.getPixel(32, 32);
      if ((early ? color.r - color.b : color.b - color.r) < 100) {
        throw StateError('Wrong progress step in ${speed.label} movie at $time ms');
      }
    }
  }
}

Future<void> checkLongTimeline(Directory project, File movie) async {
  final incoming = await ImportedClip.read(movie, 'Episode.mp4');
  await incoming.copyInto(project);
  final actorFile = File('${project.path}/actor.png');
  final pixels = img.Image(width: 8, height: 8, numChannels: 4)..clear(img.ColorRgba8(255, 0, 255, 255));
  await actorFile.writeAsBytes(img.encodePng(pixels));
  final actor = await ImportedClip.read(actorFile, 'Actor.png');
  await actor.copyInto(project);
  final edit = actor.appendTo(incoming.appendTo(null), overlayAt: 599000000);
  final moving = actor.clip.withKey(const ClipKey(0, ClipPose(x: -.25, scale: .25)))
      .withKey(const ClipKey(1000000, ClipPose(x: .25, scale: .25)));
  final doc = Sketch(width: 32, height: 32)..setFps(24);
  void mark(double x, int color) {
    doc..tool = DrawingTool.pen..nib = InkNib.direct..size = 3..color = color
      ..start(Offset(x + .5, 16.5), 1, 0, 0)..finish();
    if (doc.read(x.toInt(), 16) != color) throw StateError('Reference mark must have an opaque center.');
  }
  mark(8, 0xff00ffff);
  doc.setTimelineBackground(0, true);
  final anchor = doc.layerId(0);
  doc.addLayer();
  mark(27, 0xffffff00);
  doc.setTimelineBackground(1, true);
  doc.setVideoEdit(edit.replace(1, moving.placedAbove(anchor)));
  doc.seekVideo(600000000);
  final store = SketchStore(File('${project.path}/sketch.bin'));
  await store.save(doc);
  await store.withAnimationFrames((reopened, read) async {
    if (reopened.frameCount != 1 || reopened.videoPositionUs != 600000000) {
      throw StateError('The sparse 20-minute scene did not reopen at its saved time.');
    }
    final source = timelineSource(reopened, project: project, readFrame: read, format: ClipFormat.mp4);
    if (source.count != 28800) throw StateError('Unexpected frame count: ${source.count}');
    for (final (index, channel) in [(28776, 2), (24, 0), (14376, 1), (14400, 1), (14472, 1), (28776, 2)]) {
      final rgba = await source.renderVideo!(index, 32, 32);
      if (index == 14376 || index == 14400 || index == 14472) {
        final x = index == 14376 ? 8 : 24;
        final at = 4 * (16 * 32 + x);
        final magenta = rgba[at] > 230 && rgba[at + 1] < 30 && rgba[at + 2] > 230;
        if (magenta != (index != 14472)) {
          throw StateError('The moving actor has the wrong visibility or pose at frame $index.');
        }
      }
      const lower = 4 * (16 * 32 + 8), upper = 4 * (16 * 32 + 27);
      if (rgba[upper] != 255 || rgba[upper+1] != 255 || rgba[upper+2] != 0 ||
          (index != 14376 && (rgba[lower] != 0 || rgba[lower+1] != 255 || rgba[lower+2] != 255))) {
        throw StateError('Incorrect layer samples at frame $index: lower ${rgba.sublist(lower, lower+4)}, upper ${rgba.sublist(upper, upper+4)}.');
      }
      const center = 4 * (16 * 32 + 16);
      if (rgba[center + channel] < 160 || rgba[center + (channel + 1) % 3] > 80 ||
          rgba[center + (channel + 2) % 3] > 80) {
        throw StateError('Incorrect composited episode color at frame $index.');
      }
    }
  });
}

Future<String> checkFullHdSeeks(Directory project, File movie) async {
  final incoming = await ImportedClip.read(movie, 'Moving episode.mp4');
  if (incoming.width != 1920 || incoming.height != 1080 ||
      (incoming.clip.durationUs - 1200000000).abs() > 42000) {
    throw StateError('Unexpected 1080p episode dimensions or duration.');
  }
  await incoming.copyInto(project);
  final doc = Sketch(width: 1920, height: 1080)
    ..setFps(24)
    ..setVideoEdit(incoming.appendTo(null))
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 10
    ..color = 0xff00ff00
    ..start(const Offset(960.5, 400.5), 1, 0, 0)
    ..finish();
  doc.setTimelineBackground(0, true);
  final store = SketchStore(File('${project.path}/sketch.bin'));
  await store.save(doc);
  final start = ProcessInfo.currentRss;
  var peak = start;
  final elapsed = <int>[];
  await store.withAnimationFrames((drawing, read) async {
    final source = timelineSource(drawing, project: project, readFrame: read, format: ClipFormat.mp4);
    if (source.count != 28800) throw StateError('Unexpected full-HD frame count.');
    for (final index in [12, 14436, 28764, 36, 14412, 28788]) {
      final clock = Stopwatch()..start();
      final rgba = await source.renderVideo!(index, 1920, 1080);
      elapsed.add(clock.elapsedMilliseconds);
      final rss = ProcessInfo.currentRss;
      if (rss > peak) peak = rss;
      final x = index % 48 == 12 ? 560 : 1280;
      final actor = 4 * (540 * 1920 + x);
      final back = 4 * (540 * 1920 + (1840 - x));
      const paint = 4 * (400 * 1920 + 960);
      if (rgba.length != 1920 * 1080 * 4 || rgba[actor] < 210 ||
          rgba[actor + 1] < 210 || rgba[back] > 45 || rgba[back + 2] < 80 ||
          rgba[paint + 1] < 240 || rgba[paint] > 15) {
        throw StateError('Wrong moving subject, paper or paint at full-HD frame $index.');
      }
    }
  });
  return '20-minute 1920x1080 moving source: six paged composite seeks in $elapsed ms, '
      '$start bytes starting RSS, $peak bytes sampled peak RSS';
}

// Full-length encoder trial. The hold and the midpoint pose change exercise
// frame reuse and invalidation through the same export used by the gallery.
Future<String> checkEpisodeExport(Directory project) async {
  final media = await Directory('${project.path}/media').create();
  final still = img.Image(width: 8, height: 8)..clear(img.ColorRgb8(255, 0, 255));
  await File('${media.path}/actor.png').writeAsBytes(img.encodePng(still));
  final asset = VideoAsset('p', 'Actor', 'image', 'actor.png', 1000000);
  final clip = VideoClip('c', 'p', 'Actor', 0, 1200000000, keys: const [
    ClipKey(0, ClipPose(x: -.25, scale: .25), ClipEasing.hold),
    ClipKey(600000000, ClipPose(x: .25, scale: .25)),
  ]);
  final doc = Sketch(width: 1920, height: 1080)
    ..setFps(24)
    ..setVideoEdit(VideoEdit({'p': asset}, [clip]));
  final store = SketchStore(File('${project.path}/sketch.bin'));
  await store.save(doc);
  final file = File('${project.path}/episode.mp4');
  final clock = Stopwatch()..start();
  final startRss = ProcessInfo.currentRss;
  int peak = startRss, last = 0;
  await store.withAnimationFrames((drawing, read) async {
    final source = timelineSource(drawing, project: project, readFrame: read, format: ClipFormat.mp4);
    if (source.count != 28800) throw StateError('Expected 28,800 output frames');
    await writeClipMp4(file, source, progress: (done, total) {
      last = done;
      if (done == 1 || done % 120 == 0) {
        final rss = ProcessInfo.currentRss;
        if (rss > peak) peak = rss;
      }
    });
  });
  final output = await MediaDecoder.videoInfo(file.path);
  if (output.width != doc.width || output.height != doc.height) {
    throw StateError('Expected full-HD episode, got ${output.width} × ${output.height}.');
  }
  final ms = output.durationMs;
  if (last != 28800 || (ms - 1200000).abs() > 100) {
    throw StateError('Incomplete episode: $last frames, $ms ms');
  }
  for (final (ms, x) in [(500, 48), (600500, 144), (1199500, 144)]) {
    final frame = img.decodePng(await MediaDecoder.frame(file.path, ms, 192));
    if (frame == null) throw StateError('Missing episode frame at $ms');
    bool magenta(int at) {
      final p = frame.getPixel(at, 54);
      return p.r > 180 && p.b > 180 && p.g < 70;
    }
    if (!magenta(x) || magenta(192 - x)) throw StateError('Incorrect actor pose at $ms');
  }
  return '20-minute 1920x1080 held-photo MP4: $last frames, ${await file.length()} bytes, '
      '${clock.elapsedMilliseconds} ms export and verification, '
      '$startRss bytes starting RSS, $peak bytes sampled peak RSS';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final root = await getApplicationSupportDirectory();
  final report = File('${root.path}/codec-smoke.txt');
  try {
    final temporary = await root.createTemp('recorded-brush-input-');
    try {
      final pixels = await recordedBrushScene(temporary);
      await File(
        '${root.path}/brush-scene.argb',
      ).writeAsBytes(pixels, flush: true);
    } finally {
      await temporary.delete(recursive: true);
    }
    const n = 65;
    Uint8List solid(int r, int b) {
      final color = Uint8List(n * n * 4);
      for (int i = 0; i < color.length; i += 4) {
        color[i] = r;
        color[i + 2] = b;
        color[i + 3] = 255;
      }
      return color;
    }

    final red = solid(230, 10), blue = solid(10, 230);
    final frames = Stream.fromIterable([
      for (int i = 0; i < 6; i++) red,
      for (int i = 0; i < 6; i++) blue,
    ]);
    final mp4 = await encodeMp4(width: n, height: n, fps: 6, frames: frames);
    final movie = File('${root.path}/codec-smoke.mp4');
    await movie.writeAsBytes(mp4, flush: true);
    final ms = await MediaDecoder.durationMs(movie.path);
    if (ms < 1500 || ms > 2550)
      throw StateError('Unexpected encoded duration: $ms');
    final metadata = await MediaDecoder.videoInfo(movie.path);
    final rate = metadata.frameRate;
    if (metadata.durationMs != ms ||
        metadata.width != 66 ||
        metadata.height != 66 ||
        rate == null ||
        (rate - 6).abs() > .05) {
      throw StateError(
        'Unexpected movie dimensions, duration or frame rate: $metadata',
      );
    }
    for (final entry in [(200, true), (1400, false), if (Platform.isAndroid) (ms - 1, false)]) {
      final image = img.decodePng(
        await MediaDecoder.frame(movie.path, entry.$1, 66),
      );
      if (image == null || image.width != 66 || image.height != 66)
        throw StateError('Incorrect size at ${entry.$1} ms');
      final pixel = image.getPixel(32, 32);
      if (entry.$2 ? pixel.r <= pixel.b + 32 : pixel.b <= pixel.r + 32)
        throw StateError('Incorrect video color at ${entry.$1}: $pixel');
    }
    if (Platform.isAndroid) {
      // The final picture is blue at 0.6 s; silent audio continues to 20 s.
      final path = '${root.path}/video-with-longer-audio.mp4';
      final late = img.decodePng(await MediaDecoder.frame(path, 19170, 32));
      if (late == null || late.width != 32 ||
          late.getPixel(16, 16).b <= late.getPixel(16, 16).r + 32) {
        throw StateError('The 19.17 s seek did not hold the final blue picture');
      }
    }
    final project = await root.createTemp('saved-video-export-');
    try {
      await checkSavedVideoExport(project, movie, ms);
      await checkProgressSpeed(project);
    } finally {
      await project.delete(recursive: true);
    }
    final episode = await root.createTemp('long-timeline-');
    try {
      await checkLongTimeline(episode, File('${root.path}/three-colors-20min.mp4'));
    } finally {
      await episode.delete(recursive: true);
    }
    final layers = await root.createTemp('moving-video-layers-');
    late final String layersReport;
    try {
      layersReport = await checkMovingVideoLayers(layers, movie);
    } finally {
      await layers.delete(recursive: true);
    }
    String episodeReport = '';
    if (const bool.fromEnvironment('TIPSTROKE_EPISODE_EXPORT')) {
      final scratch = await root.createTemp('full-episode-export-');
      try {
        final moving = await scratch.createTemp('full-hd-seeks-');
        final seeks = await checkFullHdSeeks(moving, File('${root.path}/motion-episode.mp4'));
        episodeReport = '$seeks; ${await checkEpisodeExport(scratch)}';
      } finally {
        await scratch.delete(recursive: true);
      }
    }
    final texture = await checkTexturePlayback(movie, ms);
    if (Platform.isAndroid) {
      final saved = await const MethodChannel('dev.tipstroke/media').invokeMethod<bool>(
        'saveFileFromPath', {'path': movie.path, 'name': 'tipstroke-codec-export.mp4', 'mime': 'video/mp4'},
      );
      if (saved != true) throw StateError('The Files export did not finish.');
    }
    await report.writeAsString(
      'passed $ms ms ${mp4.length} bytes, native photo copy and outside pen stroke reopened, paged gallery MP4 preserved paint and video gaps, 20-minute scene reopened and sought across 28,800 frames, $layersReport, $episodeReport $texture',
      flush: true,
    );
  } catch (e, stack) {
    await report.writeAsString('FAILED $e\n$stack', flush: true);
  }
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Text(await report.readAsString()),
    ),
  );
}
