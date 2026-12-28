import 'app_accents.dart' show AppAccents;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'background_export.dart';
import 'export_destination.dart';
import 'gallery_vault.dart' show VaultShield;
import 'mp4_export.dart';
import 'page_orientation.dart';
import 'progress_recording.dart';
import 'sketch.dart';
import 'soundtrack.dart';
import 'tip_icon.dart';
import 'video_renderer.dart';

part 'clip_preview.dart';

enum ClipFormat {
  gif('Animated GIF', 'gif', 'image/gif'),
  sequence('PNG sequence (ZIP)', 'zip', 'application/zip'),
  mp4('MP4 video', 'mp4', 'video/mp4');

  const ClipFormat(this.label, this.extension, this.mime);
  final String label, extension, mime;
}

typedef ClipSource = ({
  List<AudioSourceClip> audio,
  PlaybackMode playbackMode,
  int count,
  int fps,
  int width,
  int height,
  Future<Sketch> Function(int) frame,
  int Function(int) ticks,
  Future<Uint8List> Function(int, int, int)? renderVideo,
  bool Function(int, int)? sameRenderedFrame,
});

class ProgressExportSpeed {
  static const quarter = ProgressExportSpeed._('0.25×', 3);
  static const half = ProgressExportSpeed._('0.5×', 6);
  static const normal = ProgressExportSpeed._('1×', ProgressRecording.framesPerSecond);
  static const doubleSpeed = ProgressExportSpeed._('2×', 24);
  static const quadruple = ProgressExportSpeed._('4×', 48);
  static const values = [quarter, half, normal, doubleSpeed, quadruple];
  static const maxSeconds = 3600;

  const ProgressExportSpeed._(this.label, this.fps) : seconds = null;
  const ProgressExportSpeed.custom(int duration)
      : assert(duration > 0 && duration <= maxSeconds),
        label = 'Custom duration',
        fps = 30,
        seconds = duration;
  final String label;
  final int fps;
  final int? seconds;
}

class ProgressSpeedPicker extends StatelessWidget {
  const ProgressSpeedPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.steps,
  });
  final ProgressExportSpeed value;
  final ValueChanged<ProgressExportSpeed>? onChanged;
  final int? steps;

  Future<void> chooseDuration(BuildContext context) async {
    final form = GlobalKey<FormState>();
    var input = (value.seconds ?? 30).toString();
    final seconds = await showDialog<int>(
      context: context,
      builder: (context) {
        void apply() {
          if (form.currentState!.validate()) Navigator.pop(context, int.parse(input));
        }
        return AlertDialog(
          scrollable: true,
          title: const Text('Custom duration'),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              initialValue: input,
              selectAllOnFocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: steps == null ? 'Seconds per drawing' : 'Seconds',
              ),
              onChanged: (v) => input = v.trim(),
              onFieldSubmitted: (_) => apply(),
              validator: (_) {
                final n = int.tryParse(input, radix: 10);
                return n == null || n < 1 || n > ProgressExportSpeed.maxSeconds
                    ? 'Enter 1–3600 whole seconds'
                    : null;
              },
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: apply, child: const Text('Apply')),
          ],
        );
      },
    );
    if (context.mounted && seconds != null) {
      onChanged?.call(ProgressExportSpeed.custom(seconds));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Playback'),
      DropdownButton<int>(
        isExpanded: true,
        value: value.seconds == null ? value.fps : 0,
        items: [
          for (final speed in ProgressExportSpeed.values)
            DropdownMenuItem(
              value: speed.fps,
              child: Text('${speed.label} · ${speed.fps} steps/s'),
            ),
          DropdownMenuItem(
            value: 0,
            child: Text(value.seconds == null ? 'Custom duration…' : 'Custom · ${value.seconds} s'),
          ),
        ],
        onChanged: onChanged == null ? null : (fps) {
          if (fps == 0) {
            chooseDuration(context);
          } else {
            onChanged!(ProgressExportSpeed.values.firstWhere((v) => v.fps == fps));
          }
        },
      ),
      if (steps != null && value.seconds == null)
        Text('Duration · ${(steps! / value.fps).toStringAsFixed(2)} s'),
      if (value.seconds != null && steps == null) const Text('Per drawing'),
    ],
  );
}

enum VideoExportTiming {
  smooth('Smooth video + held drawings'),
  drawing('Video at drawing FPS');

  const VideoExportTiming(this.label);
  final String label;
}

class VideoTimingPicker extends StatelessWidget {
  const VideoTimingPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final VideoExportTiming value;
  final ValueChanged<VideoExportTiming>? onChanged;

  @override
  Widget build(BuildContext context) => DropdownButton<VideoExportTiming>(
    value: value,
    isExpanded: true,
    items: [
      for (final timing in VideoExportTiming.values)
        DropdownMenuItem(value: timing, child: Text(timing.label)),
    ],
    onChanged: onChanged == null ? null : (v) => onChanged!(v!),
  );
}

/// Keep at most 16 MiB of decoded stills while exporting moving photos.
Future<T> withExportPhotoFrames<T>(
  Future<T> Function(ClipPlacementFrames) encode,
) async {
  final frames = ClipPlacementFrames(
    onlyStills: true,
    maxEntries: 2,
    maxPixelsPerImage: 2 * 1024 * 1024,
  );
  try {
    return await encode(frames);
  } finally {
    frames.dispose();
  }
}

// Apply the final page orientation once, after compositing all media and
// fitting historical sheets. Individual recording frames may have older turns.
ClipSource _oriented(ClipSource raw, int turns) {
  if (turns == 0) return raw;
  return (
    playbackMode: raw.playbackMode,
    count: raw.count,
    fps: raw.fps,
    width: turns.isOdd ? raw.height : raw.width,
    height: turns.isOdd ? raw.width : raw.height,
    frame: raw.frame,
    ticks: raw.ticks,
    audio: raw.audio,
    sameRenderedFrame: raw.sameRenderedFrame,
    renderVideo: (index, width, height) async {
      final page = PageOrientation(
        turns.isOdd ? height : width,
        turns.isOdd ? width : height,
        turns,
      );
      if (raw.renderVideo == null) {
        // Ordinary animation writes directly into the oriented output buffer.
        return renderClipFrame(
          await raw.frame(index), page.width, page.height, turns: turns,
        );
      }
      final rgba = await raw.renderVideo!(index, page.width, page.height);
      return compute(_turnFrame, (page, rgba));
    },
  );
}

Uint8List _turnFrame((PageOrientation, Uint8List) input) {
  final (page, rgba) = input;
  final source = Uint32List.sublistView(rgba);
  final result = Uint32List(source.length);
  var i = 0;
  for (var y = 0; y < page.displayHeight; y++) {
    for (var x = 0; x < page.displayWidth; x++) {
      final (sx, sy) = page.source(x, y);
      result[i++] = source[sy * page.width + sx];
    }
  }
  return result.buffer.asUint8List();
}

ClipSource timelineSource(
  Sketch document, {
  Directory? project,
  VideoExportTiming timing = VideoExportTiming.smooth,
  ClipFormat format = ClipFormat.gif,
  Future<Sketch> Function(int)? readFrame,
  ClipPlacementFrames? photoFrames,
}) {
  // Work on a copy so export never changes the visible cel or edit history.
  final copy = readFrame == null
      ? (Sketch()
          ..restoreFromDisk(document.snapshotForDisk())
          ..pendingVideoSources.addAll(document.pendingVideoSources))
      : document;
  final media = copy.videoEdit;
  if (media != null) {
    if (project == null)
      throw StateError('The media files for this project are unavailable.');
    double rate = copy.fps.toDouble();
    if (timing == VideoExportTiming.smooth) {
      final activeAssets = media.clips.map((clip) => clip.assetId).toSet();
      for (final id in activeAssets) {
        final asset = media.assets[id]!;
        final fps = asset.frameRate ?? (asset.kind == 'gif'
            ? 50.0
            : asset.kind == 'video'
            ? 30.0
            : rate);
        rate = math.max(rate, fps);
      }
    }
    final fps = rate.round().clamp(
      1,
      format == ClipFormat.gif
          ? 50
          : format == ClipFormat.mp4
          ? 60
          : 120,
    );

    final forward = math.max(1, (media.durationUs * fps / 1000000).ceil());
    final count = copy.playbackMode == PlaybackMode.pingPong
        ? math.max(1, 2 * (forward - 1))
        : forward;
    int time(int index) {
      final frame = copy.playbackMode.position(index, forward);
      return math.min(media.durationUs - 1, (frame * 1000000 / fps).round());
    }
    int? lastCel;
    Future<Sketch>? lastPainting;
    Future<Sketch> frame(int index) async {
      final position = time(index);
      if (readFrame != null) {
        final cel = document.drawingFrameAtUs(position);
        if (cel != lastCel) {
          lastCel = cel;
          lastPainting = cel >= 0
              ? readFrame(cel)
              : Future.value(
                  Sketch()..restoreFromDisk(
                    document.snapshotForDisk(
                      currentFrameOnly: true,
                      backgroundOnly: true,
                    ),
                  ),
                );
        }
        return lastPainting!;
      }
      copy.seekVideo(position);
      final n = copy.drawingFrameAtUs(position);
      if (n >= 0 && copy.selectedFrame != n) copy.selectFrame(n);
      return copy;
    }

    return _oriented((
      audio: audioSources(copy, project),
      playbackMode: copy.playbackMode,
      count: count,
      fps: fps,
      width: copy.width,
      height: copy.height,
      ticks: (_) => 1,
      frame: frame,
      sameRenderedFrame: (a, b) {
        final from = time(a), to = time(b);
        return copy.drawingFrameAtUs(from) == copy.drawingFrameAtUs(to) &&
            media.sameStillFrame(from, to);
      },
      renderVideo: (i, w, h) async {
        final painting = await frame(i);
        if (media.hasPaintLayerPlacement) {
          final snapshot = painting.snapshotForDisk(
            currentFrameOnly: true,
            backgroundOnly: copy.drawingFrameAtUs(time(i)) < 0,
          );
          return renderLayeredClipSnapshot(
            copy,
            project,
            time(i),
            snapshot,
            w,
            h,
            placementFrames: photoFrames,
          );
        }
        final video = await videoFrameRgba(
          copy,
          project,
          time(i),
          w,
          h,
          placementFrames: photoFrames,
        );
        return renderClipFrame(
          painting,
          w,
          h,
          video: video,
          backgroundOnly: copy.drawingFrameAtUs(time(i)) < 0,
        );
      },
    ), copy.galleryRotationQuarterTurns);
  }
  final order = [
    for (final i in copy.playbackFrames)
      (frame: i, ticks: copy.frameExposure(i)),
  ];
  if (copy.playbackMode == PlaybackMode.pingPong) {
    // Playback reverses on ticks, including the rest of each endpoint's hold.
    // Keep identical consecutive frames together for the encoders.
    final last=order.length-1;
    for (var k = last; k >= 0; k--) {
      final i=order[k].frame;
      var ticks = copy.frameExposure(i);
      if (k == last) ticks--;
      if (k == 0) ticks--;
      if (ticks <= 0) continue;
      if (order.last.frame == i) {
        order.last = (frame: i, ticks: order.last.ticks + ticks);
      } else {
        order.add((frame: i, ticks: ticks));
      }
    }
  }
  return _oriented((
    audio: audioSources(copy, project ?? document.videoDirectory),
    playbackMode: copy.playbackMode,
    count: order.length,
    renderVideo: null,
    sameRenderedFrame: null,
    fps: copy.fps,
    width: copy.width,
    height: copy.height,
    frame: (i) async {
      if (readFrame != null) return readFrame(order[i].frame);
      copy.selectFrame(order[i].frame);
      return copy;
    },
    ticks: (i) => order[i].ticks,
  ), copy.galleryRotationQuarterTurns);
}

/// Shared sampling plan. Each rendered frame is held until the next boundary.
class ReplayTiming {
  const ReplayTiming(this.steps, this.fps, this.total);
  factory ReplayTiming.toolbar(
    int steps, {
    required bool full,
    int? seconds,
    required double speed,
  }) {
    const base = ProgressRecording.framesPerSecond;
    if (full || (seconds == null && steps <= 15 * base && speed <= 4)) {
      return ReplayTiming(steps, (base * speed).round().clamp(1, 60), steps);
    }
    final target = seconds?.toDouble() ?? math.min(15.0, steps / base);
    return ReplayTiming(steps, 30, math.max(2, (target * 30 / speed).round()));
  }
  final int steps, fps, total;
  int get count => math.min(steps, total);
  int step(int i) => count <= 1 ? i : (i * (steps - 1) / (count - 1)).round();
  int indexOf(int step) => steps <= 1 ? 0 : (step * (count - 1) / (steps - 1)).round();
  int boundary(int i) => count == 0 ? 0 : (i * total / count).round();
  int micros(int i) => (boundary(i) * 1000000 / fps).round();

  // Last presentation boundary reached on the export timeline, including
  // uneven holds. Never walk a queue of missed preview frames.
  int indexAt(int elapsedUs) {
    var low = 0, high = count;
    while (low + 1 < high) {
      final mid = (low + high) ~/ 2;
      if (micros(mid) <= elapsedUs) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return low;
  }
}

ClipSource progressSource(
  ProgressRecording progress,
  int width,
  int height, {
  ProgressExportSpeed speed = ProgressExportSpeed.normal,
  int turns = 0,
  ReplayTiming? timing,
}) {
  final steps = progress.count;
  final plan =
      timing ??
      ReplayTiming(steps, speed.fps, speed.seconds == null ? steps : speed.seconds! * speed.fps);
  final count = plan.count;
  final step = plan.step;
  final boundary = plan.boundary;
  return _oriented((
    audio: const <AudioSourceClip>[],
    playbackMode: PlaybackMode.loop,
    count: count,
    renderVideo: (i, w, h) => renderProgressFrame(progress, step(i), w, h),
    sameRenderedFrame: null,
    fps: plan.fps,
    width: width,
    height: height,
    frame: (i) => progress.frame(step(i)),
    ticks: (i) => boundary(i + 1) - boundary(i),
  ), turns);
}

/// Keep the entire historical sheet visible inside the final replay frame.
Future<Uint8List> renderProgressFrame(
  ProgressRecording recording, int index, int width, int height, {
  bool preview = false,
}) async {
  final doc = await (preview ? recording.playbackFrame(index) : recording.frame(index));
  final sourceWidth = doc.width;
  final sourceHeight = doc.height;
  final scale = math.min(width / sourceWidth, height / sourceHeight);
  final w = (sourceWidth * scale).round().clamp(1, width);
  final h = (sourceHeight * scale).round().clamp(1, height);
  final pixels = await renderClipFrame(doc, w, h);
  if (w == width && h == height) return pixels;
  final output = Uint8List(width * height * 4);
  final paper = doc.effectiveBackground;
  final rgba = ((paper & 0xffffff) << 8) | (paper >>> 24);
  final color = ByteData(4)..setUint32(0, rgba);
  Uint32List.view(output.buffer).fillRange(0, width * height, color.getUint32(0, Endian.host));
  final x = (width - w) ~/ 2, y = (height - h) ~/ 2;
  for (var row = 0; row < h; row++) {
    final start = ((y + row) * width + x) * 4;
    output.setRange(start, start + w * 4, pixels, row * w * 4);
  }
  return output;
}

typedef _FrameInput = ({
  SketchDiskImage snapshot,
  int w,
  int h,
  Uint8List? video,
  bool includePaper,
  int turns,
});
Uint8List _render(_FrameInput input) {
  final doc = Sketch()..restoreFromDisk(input.snapshot);
  int paper(int x, int y) => input.includePaper ? doc.backgroundAt(x, y) : 0;
  final bytes = Uint8List(input.w * input.h * 4);
  final page = PageOrientation(input.w, input.h, input.turns);
  const tile = Sketch.tileSize;
  var lastRow = -1;
  var tiles = <Uint32List?>[];
  for (int y = 0; y < input.h; y++) {
    final sy = ((y + .5) * doc.height / input.h).floor();
    if (input.video == null && sy ~/ tile != lastRow) {
      lastRow = sy ~/ tile;
      tiles = List.generate(
        doc.columns,
        (x) => doc.compositeTile(
          lastRow * doc.columns + x,
          includeBackground: input.includePaper,
        ),
      );
    }
    for (int x = 0; x < input.w; x++) {
      final sx = ((x + .5) * doc.width / input.w).floor();
      final i = page.destination(x, y) * 4;
      final v = input.video;
      final int p;
      if (v == null) {
        p = tiles[sx ~/ tile]?[(sy % tile) * tile + sx % tile] ?? paper(sx, sy);
      } else {
        p = compositeMediaPixel(doc, sx, sy, v, (y * input.w + x) * 4, paper(sx, sy));
      }
      bytes[i] = p >> 16 & 255;
      bytes[i + 1] = p >> 8 & 255;
      bytes[i + 2] = p & 255;
      bytes[i + 3] = p >>> 24;
    }
  }
  return bytes;
}

Future<Uint8List> renderClipFrame(
  Sketch frame,
  int w,
  int h, {
  Uint8List? video,
  bool backgroundOnly = false,
  int turns = 0,
}) {
  final visible = frame.snapshotForDisk(
    currentFrameOnly: true,
    backgroundOnly: backgroundOnly,
  );
  return renderClipSnapshot(visible, w, h, video: video, turns: turns);
}

Future<Uint8List> renderClipSnapshot(
  SketchDiskImage snapshot,
  int w,
  int h, {
  Uint8List? video,
  bool includePaper = true,
  int turns = 0,
}) => compute(_render, (
  turns: turns,
  snapshot: snapshot,
  w: w,
  h: h,
  video: video,
  includePaper: includePaper,
));

/// Composite one occupied depth into the output before decoding the next.
Future<Uint8List> renderLayeredClipSnapshot(
  Sketch mediaDoc,
  Directory project,
  int timeUs,
  SketchDiskImage paint,
  int width,
  int height, {
  bool includePaper = true,
  int? sampleStep,
  VideoEdit? editOverride,
  int firstDepth = 0,
  int? lastDepth,
  Set<String>? clipsAtBoundary,
  int? boundaryDepth,
  ClipPlacementFrames? placementFrames,
}) async {
  final ids = [
    for (final layer in paint.layers) layer.metadata['id'] as String,
  ];
  final edit = editOverride ?? mediaDoc.videoEdit!;
  final groups = edit.mediaByPaintDepth(timeUs, ids);
  final end = lastDepth ?? ids.length;
  final depths = {
    firstDepth,
    ...groups.keys.where((d) => d >= firstDepth && d <= end),
  }.toList()..sort();
  if (boundaryDepth != null && clipsAtBoundary != null) {
    groups[boundaryDepth]?.retainAll(clipsAtBoundary);
  }
  Uint8List? previous;
  for (var i = 0; i < depths.length; i++) {
    final depth = depths[i];
    final media = await videoFrameRgba(
      mediaDoc,
      project,
      timeUs,
      width,
      height,
      editOverride: edit,
      includedClips: groups[depth] ?? const {},
      placementFrames: placementFrames,
    );
    previous = await compute(_renderDepth, (
      paint: paint,
      width: width,
      height: height,
      previous: previous,
      includePaper: includePaper,
      sampleStep: sampleStep,
      media: media,
      first: depth,
      end: i + 1 == depths.length ? end : depths[i + 1],
    ));
  }
  return previous!;
}

Uint8List _renderDepth(
  ({
    SketchDiskImage paint,
    int width,
    int height,
    Uint8List? previous,
    Uint8List? media,
    bool includePaper,
    int? sampleStep,
    int first,
    int end,
  })
  input,
) {
  final doc = Sketch()..restoreFromDisk(input.paint);
  final out = input.previous ?? Uint8List(input.width * input.height * 4);
  int paper(int x, int y) => input.includePaper ? doc.backgroundAt(x, y) : 0;
  final step = input.sampleStep;
  for (var y = 0; y < input.height; y++) {
    final sy = step != null
        ? y * step
        : ((y + .5) * doc.height / input.height).floor();
    for (var x = 0; x < input.width; x++) {
      final i = 4 * (y * input.width + x);
      final sx = step != null
          ? x * step
          : ((x + .5) * doc.width / input.width).floor();
      var base = input.previous == null ? paper(sx, sy) : rgbaPixel(out, i);
      final media = input.media;
      if (media != null) base = Sketch.blend(base, rgbaPixel(media, i), 1);
      final p = doc.compositePixel(
        sx,
        sy,
        baseColor: base,
        firstLayer: input.first,
        endLayer: input.end,
      );
      out[i] = p >> 16 & 255;
      out[i + 1] = p >> 8 & 255;
      out[i + 2] = p & 255;
      out[i + 3] = p >>> 24;
    }
  }
  return out;
}

typedef RasterFrame = ({int w, int h, Uint8List rgba});
Uint8List encodeFramePng(RasterFrame frame) =>
    img.encodePng(_frameImage(frame));

img.Image _frameImage(RasterFrame frame) => img.Image.fromBytes(
  width: frame.w,
  height: frame.h,
  bytes: frame.rgba.buffer,
  bytesOffset: frame.rgba.offsetInBytes,
  numChannels: 4,
);

/// Bound a one-shot gallery replay to 12 MiB of decoded pixels. Seek to
/// evenly spaced steps, including the first and last, even for long recordings.
Stream<RasterFrame> progressPreviewFrames(ClipSource source) async* {
  final count = math.min(48, source.count);
  if (count < 2) return;
  final (w, h) = _clipSize(source, 256, null);
  for (var i = 0; i < count; i++) {
    final step = i * (source.count - 1) ~/ (count - 1);
    yield (w: w, h: h, rgba: await _renderSourceFrame(source, step, w, h));
  }
}

// Keep at most 16 MiB of raw preview pixels, without writing temporary
// frames. For long clips combine intervals while preserving total duration.
Future<Uint8List> encodePreviewGif(
  ClipSource source, {
  required bool Function() cancelled,
}) async {
  final count = math.min(source.count, 240);
  final edge = math.min(384, math.sqrt(4 * 1024 * 1024 / count).floor());
  final (w, h) = _clipSize(source, edge, null);
  final frames = <RasterFrame>[];
  final ticks = <int>[];
  for (var i = 0; i < count; i++) {
    if (cancelled()) throw const FormatException('Preview closed.');
    final first = i * source.count ~/ count;
    final end = (i + 1) * source.count ~/ count;
    var duration = 0;
    for (var j = first; j < end; j++) {
      duration += source.ticks(j);
    }
    frames.add((
      w: w,
      h: h,
      rgba: await _renderSourceFrame(source, first, w, h),
    ));
    ticks.add(duration);
  }
  return compute(_combineGif, (
    directory: null,
    preview: frames,
    ticks: ticks,
    fps: source.fps,
    loop: true,
  ));
}

typedef _CombineInput = ({
  String? directory,
  List<RasterFrame>? preview,
  List<int> ticks,
  int fps,
  bool loop,
});
Future<Uint8List> _combineGif(_CombineInput input) async {
  final dir = input.directory;
  String path(int i) => '$dir/frame-${(i + 1).toString().padLeft(6, '0')}.png';
  final encoder = img.GifEncoder(
    repeat: 0,
    quantizerType: img.QuantizerType.octree,
  );
  int elapsed = 0, lastCs = 0;
  for (int i = 0; i < input.ticks.length; i++) {
    elapsed += input.ticks[i];
    final cs = (elapsed * 100 / input.fps).round();
    final preview = input.preview;
    final pixels = preview == null
        ? img.decodePng(await File(path(i)).readAsBytes())!
        : _frameImage(preview[i]);
    // GIF stores each delay in an unsigned 16-bit count of centiseconds.
    var remaining = math.max(1, cs - lastCs);
    while (remaining > 0) {
      final duration = math.min(remaining, 65535);
      encoder.addFrame(pixels, duration: duration);
      if ((encoder.output?.length ?? 0) > 128 * 1024 * 1024) {
        throw StateError('The GIF exceeds the 128 MiB export budget. Choose a smaller size.');
      }
      remaining -= duration;
    }
    lastCs = cs;
  }
  final bytes = encoder.finish()!;
  if (input.loop) return bytes;

  // GifEncoder emits this loop extension even when a GIF should play once.
  // Its header has no global palette. Move just the header so the image
  // payload can be returned as a view without copying a large animation.
  const header = 13;
  final loopExtension = [0x21, 0xff, 11, ...'NETSCAPE2.0'.codeUnits, 3, 1, 0, 0, 0];
  for (var i = 0; i < loopExtension.length; i++) {
    if (bytes[header + i] != loopExtension[i]) {
      throw StateError('Unexpected GIF loop extension.');
    }
  }
  bytes.setRange(loopExtension.length, loopExtension.length + header, bytes);
  return Uint8List.sublistView(bytes, loopExtension.length);
}

(int, int) _clipSize(ClipSource source, int longEdge, double? scaleFraction) {
  if (source.count < 1) throw StateError('There are no frames to export.');
  final scale = math.min(
    1.0,
    scaleFraction ??
        (longEdge == 0
            ? 1.0
            : longEdge / math.max(source.width, source.height)),
  );
  return (
    math.max(1, (source.width * scale).round()),
    math.max(1, (source.height * scale).round()),
  );
}

Future<Uint8List> _renderSourceFrame(
  ClipSource source,
  int index,
  int w,
  int h,
) async => source.renderVideo != null
    ? source.renderVideo!(index, w, h)
    : renderClipFrame(await source.frame(index), w, h);

Stream<Uint8List> _samples(
  ClipSource source,
  int w,
  int h,
  void Function(int, int)? progress,
) async* {
  Uint8List? previous;
  for (int i = 0; i < source.count; i++) {
    if (i == 0 || source.sameRenderedFrame?.call(i - 1, i) != true) {
      previous = null;
      previous = await _renderSourceFrame(source, i, w, h);
    }
    final rgba = previous!;
    for (int n = 0; n < source.ticks(i); n++) yield rgba;
    progress?.call(i + 1, source.count);
  }
}

Future<void> writeClipMp4(
  File file,
  ClipSource source, {
  int longEdge = 0,
  double? scaleFraction,
  void Function(int, int)? progress,
}) async {
  final (w, h) = _clipSize(source, longEdge, scaleFraction);
  await writeMp4(
    file,
    width: w,
    height: h,
    fps: source.fps,
    frames: _samples(source, w, h, progress),
  );
  if (source.audio.isNotEmpty) {
    int ticks = 0;
    for (int i = 0; i < source.count; i++) {
      ticks += source.ticks(i);
    }
    final ping = source.playbackMode == PlaybackMode.pingPong && ticks > 1;
    await addSoundToMovie(
      file,
      source.audio,
      (ping ? ticks ~/ 2 + 1 : ticks) * 1000000 ~/ source.fps,
      ping && ticks > 2,
      insetUs: (1000000 / source.fps).round(),
    );
  }
}

/// Writes each PNG directly into the destination ZIP, keeping only the current
/// encoded frame. Number each playback tick so a standard image sequence
/// importer reproduces holds even when it ignores the timing manifest.
Future<void> writeClipSequence(
  File file,
  ClipSource source, {
  int longEdge = 0,
  double? scaleFraction,
  void Function(int, int)? progress,
}) async {
  final (w, h) = _clipSize(source, longEdge, scaleFraction);
  final zip = ZipFileEncoder()..create(file.path, level: ZipFileEncoder.store);
  try {
    Uint8List? png;
    var written = 0;
    for (var i = 0; i < source.count; i++) {
      if (i == 0 || source.sameRenderedFrame?.call(i - 1, i) != true) {
        png = await compute(encodeFramePng, (
          w: w,
          h: h,
          rgba: await _renderSourceFrame(source, i, w, h),
        ));
      }
      for (var tick = 0; tick < source.ticks(i); tick++) {
        written++;
        final name = 'frame-${written.toString().padLeft(6, '0')}.png';
        zip.addArchiveFile(ArchiveFile.bytes(name, png!));
        if (written % 16 == 0) await Future<void>.delayed(Duration.zero);
      }
      progress?.call(i + 1, source.count);
    }
    zip.addArchiveFile(
      ArchiveFile.string(
        'timing.json',
        jsonEncode({
          'fps': source.fps,
          'playbackMode': switch (source.playbackMode) {
            PlaybackMode.once => 'ONCE',
            PlaybackMode.loop => 'LOOP',
            PlaybackMode.pingPong => 'PING_PONG',
          },
          'frameCount': written,
          'durationUs': written * 1000000 ~/ source.fps,
          'exposures': List.filled(written, 1),
        }),
      ),
    );
  } finally {
    await zip.close();
  }
}

Future<Uint8List> encodeClip(
  ClipSource source,
  ClipFormat format,
  int longEdge, {
  void Function(int, int)? progress,
  double? scaleFraction,
  bool? gifLoop,
}) async {
  final (w, h) = _clipSize(source, longEdge, scaleFraction);
  Future<Uint8List> render(int index) =>
      _renderSourceFrame(source, index, w, h);
  if (format == ClipFormat.mp4) {
    final scratch = await Directory.systemTemp.createTemp('tipstroke-export-');
    try {
      final movie = File('${scratch.path}/animation.mp4');
      await writeClipMp4(
        movie,
        source,
        longEdge: longEdge,
        scaleFraction: scaleFraction,
        progress: progress,
      );
      return await movie.readAsBytes();
    } finally {
      await scratch.delete(recursive: true);
    }
  }
  final dir = await Directory.systemTemp.createTemp('tipstroke-frames-');
  try {
    if (format == ClipFormat.sequence) {
      final file = File('${dir.path}/frames.zip');
      await writeClipSequence(
        file,
        source,
        longEdge: longEdge,
        scaleFraction: scaleFraction,
        progress: progress,
      );
      if (await file.length() > 256 * 1024 * 1024) {
        throw StateError(
          'The ZIP exceeds the 256 MiB in-memory export budget.',
        );
      }
      return await file.readAsBytes();
    }
    int temporaryBytes = 0;
    final ticks = <int>[];
    for (int i = 0; i < source.count; i++) {
      if (i > 0 && source.sameRenderedFrame?.call(i - 1, i) == true) {
        ticks[ticks.length - 1] += source.ticks(i);
        if (i % 64 == 0) await Future<void>.delayed(Duration.zero);
      } else {
        final bytes = await compute(encodeFramePng, (
          w: w,
          h: h,
          rgba: await render(i),
        ));
        temporaryBytes += bytes.length;
        if (temporaryBytes > 256 * 1024 * 1024) {
          throw StateError(
            'The sequence exceeds the 256 MiB export budget. Choose a smaller size.',
          );
        }
        ticks.add(source.ticks(i));
        await File(
          '${dir.path}/frame-${ticks.length.toString().padLeft(6, '0')}.png',
        ).writeAsBytes(bytes);
      }
      progress?.call(i + 1, source.count);
    }
    return await compute(_combineGif, (
      directory: dir.path,
      preview: null,
      loop: gifLoop ?? (source.playbackMode != PlaybackMode.once),
      ticks: ticks,
      fps: source.fps,
    ));
  } finally {
    await dir.delete(recursive: true);
  }
}

Future<void> showClipExport(
  BuildContext context,
  ClipSource source,
  String title, {
  ClipSource Function(ProgressExportSpeed)? progressAtSpeed,
  ProgressRecording? backgroundRecording,
  ProgressExportSpeed initialSpeed = ProgressExportSpeed.normal,
  Future<void> Function()? exportCurrentFrame,
  ClipSource Function(VideoExportTiming, ClipFormat)? videoSource,
}) async {
  final preview = _ClipPreviewController();
  final still = await showDialog<bool>(
    context: context,
    builder: (_) => _ClipDialog(
      preview: preview,
      source: source,
      title: title,
      progressAtSpeed: progressAtSpeed,
      backgroundRecording: backgroundRecording,
      initialSpeed: initialSpeed,
      allowStill: exportCurrentFrame != null,
      videoSource: videoSource,
    ),
    barrierDismissible: false,
  );
  final pending = preview.stop();
  if (videoSource != null) await pending;
  if (still == true && context.mounted) await exportCurrentFrame?.call();
  if (still == false && backgroundRecording != null && context.mounted) {
    Navigator.pop(context);
  }
}

class _ClipDialog extends StatefulWidget {
  final _ClipPreviewController preview;
  const _ClipDialog({
    required this.preview,
    required this.source,
    required this.title,
    required this.allowStill,
    required this.initialSpeed,
    this.progressAtSpeed,
    this.backgroundRecording,
    this.videoSource,
  });
  final ClipSource source;
  final String title;
  final bool allowStill;
  final ProgressExportSpeed initialSpeed;
  final ClipSource Function(ProgressExportSpeed)? progressAtSpeed;
  final ProgressRecording? backgroundRecording;
  final ClipSource Function(VideoExportTiming, ClipFormat)? videoSource;
  @override
  State<_ClipDialog> createState() => _ClipDialogState();
}

Map<double, String> clipSizes(int width, int height) {
  final longest = math.max(width, height);
  return {
    for (final n in [512, 1024, 2048])
      if (n < longest) n / longest: 'Up to $n px',
    for (final part in [.25, .5, 1.0])
      part:
          '${part == 1 ? "Document size" : "${(part * 100).round()}%"} · '
          '${math.max(1, (width * part).round())} × ${math.max(1, (height * part).round())}',
  };
}

void startProgressExport(
  BuildContext context,
  ProgressRecording recording,
  ClipSource source,
  ExportDestination destination,
  String name,
  ClipFormat selected,
  double fraction,
) {
  BackgroundExport.start(
    context,
    destination: destination,
    name: name,
    mime: selected.mime,
    private: VaultShield.of(context)?.active ?? false,
    release: recording.releaseExport,
    write: (file, progress) async {
      if (selected == ClipFormat.gif) {
        await file.writeAsBytes(
          await encodeClip(source, selected, 0, scaleFraction: fraction, progress: progress),
        );
      } else {
        final write = selected == ClipFormat.mp4 ? writeClipMp4 : writeClipSequence;
        await write(file, source, scaleFraction: fraction, progress: progress);
      }
    },
  );
  recording.holdForExport();
}

class _ClipDialogState extends State<_ClipDialog> {
  late var speed = widget.initialSpeed;
  var format = ClipFormat.gif;
  late String fileName = exportBaseName(widget.title);
  int get longest => math.max(widget.source.width, widget.source.height);
  late double scale = math.min(1.0, 512 / longest);
  Map<double,String> get sizes => clipSizes(widget.source.width,widget.source.height);
  bool busy = false;
  String? error;
  int complete = 0;
  late int total = widget.source.count;
  var timing = VideoExportTiming.smooth;
  ExportDestination? savingTo;
  late bool repeat = widget.source.playbackMode != PlaybackMode.once;
  late ClipSource clip = widget.source;
  late int ticks = _ticks();

  int _ticks() {
    if (widget.videoSource != null) return clip.count;
    var total = 0;
    for (var i = 0; i < clip.count; i++) {
      total += clip.ticks(i);
    }
    return total;
  }

  void updateClip() {
    clip = format == ClipFormat.gif && timing == VideoExportTiming.smooth
        ? widget.source
        : widget.videoSource?.call(timing, format) ?? widget.source;
    ticks = _ticks();
  }

  Future<void> save({bool share = false}) async {
    setState(() {
      busy = true;
      error = null;
      complete = 0;
      savingTo = null;
    });
    try {
      final destination = share
          ? ExportDestination.share
          : await chooseExportDestination(context, format.mime);
      if (destination == null || !mounted) return;
      final source = widget.progressAtSpeed?.call(speed) ?? clip;
      setState(() {
        savingTo = destination;
        total = source.count;
      });
      await widget.preview.stop();
      if (!mounted) return;
      final name = '${exportBaseName(fileName)}.${format.extension}';
      final recording = widget.backgroundRecording;
      if (recording != null) {
        startProgressExport(context, recording, source, destination, name, format, scale);
        Navigator.pop(context, false);
        return;
      }
      void progress(int i, int _) {
        if (mounted) setState(() => complete = i);
      }

      final bool saved;
      if (format == ClipFormat.mp4 || format == ClipFormat.sequence) {
        final scratch = await Directory.systemTemp.createTemp(
          'tipstroke-motion-',
        );
        try {
          final file = File('${scratch.path}/$name');
          final write = format == ClipFormat.mp4
              ? writeClipMp4
              : writeClipSequence;
          await write(file, source, scaleFraction: scale, progress: progress);
          if (!mounted) return;
          saved = await deliverExportFile(
            context,
            destination,
            file,
            name,
            format.mime,
          );
        } finally {
          await scratch.delete(recursive: true);
        }
      } else {
        final bytes = await encodeClip(
          source,
          format,
          0,
          gifLoop: widget.progressAtSpeed == null ? repeat : null,
          scaleFraction: scale,
          progress: progress,
        );
        if (!mounted) return;
        saved = await deliverExport(
          context,
          destination,
          name,
          bytes,
          format.mime,
        );
      }
      if (saved && mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = 'Export failed. $e');
    } finally {
      if (mounted)
        setState(() {
          widget.preview.stopped = false;
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final animation = widget.progressAtSpeed == null;
    final (w, h) = _clipSize(clip, 0, scale);
    final mp4 = format == ClipFormat.mp4;
    final gif = format == ClipFormat.gif;
    final wide = animation && MediaQuery.sizeOf(context).width >= 700;
    final settings = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (animation &&
            MediaQuery.textScalerOf(context).scale(14) <= 17 &&
            MediaQuery.sizeOf(context).width >= 390)
          SegmentedButton<ClipFormat>(
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: Theme.of(context).colorScheme.primary,
              selectedForegroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ClipFormat.gif, label: Text('GIF')),
              ButtonSegment(value: ClipFormat.mp4, label: Text('MP4')),
              ButtonSegment(value: ClipFormat.sequence, label: Text('PNG ZIP')),
            ],
            selected: {format},
            onSelectionChanged: busy
                ? null
                : (v) => setState(() {
                    format = v.single;
                    updateClip();
                  }),
          )
        else
          DropdownButton<ClipFormat>(
            isExpanded: true,
            value: format,
            items: [
              for (final f in ClipFormat.values)
                DropdownMenuItem(value: f, child: Text(f.label)),
            ],
            onChanged: busy
                ? null
                : (v) => setState(() {
                    format = v!;
                    updateClip();
                  }),
          ),

        if (animation) ...[
          const SizedBox(height: 12),
          Text(
            '${mp4 ? (w + 1) & ~1 : w} × ${mp4 ? (h + 1) & ~1 : h} px  ·  ${clip.fps} fps  ·  ${(ticks / clip.fps).toStringAsFixed(2)} s',
          ),
          if (gif)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Loop GIF'),
              value: repeat,
              onChanged: busy ? null : (v) => setState(() => repeat = v),
            ),
        ],
        if (gif || mp4 || animation)
          Container(
            decoration: BoxDecoration(
              color: AppAccents.exportNotice,
              borderRadius: BorderRadius.circular(9),
            ),
            padding: const EdgeInsets.all(10),
            child: Text(
              gif
                  ? 'GIF uses up to 256 colors per palette.'
                  : mp4
                  ? clip.audio.isEmpty
                        ? 'Silent MP4 · No audio is included.'
                        : 'MP4 includes unmuted audio within the animation.'
                  : 'ZIP includes numbered PNG files and timing data.',
            ),
          ),
        if (widget.progressAtSpeed != null)
          ProgressSpeedPicker(
            value: speed,
            steps: widget.source.count,
            onChanged: busy ? null : (v) => setState(() => speed = v),
          ),
        if (widget.videoSource != null)
          VideoTimingPicker(
            value: timing,
            onChanged: busy
                ? null
                : (v) => setState(() {
                    timing = v;
                    updateClip();
                  }),
          ),
        DropdownButton<double>(
          isExpanded: true,
          value: scale,
          items: [
            for (final e in sizes.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: busy ? null : (v) => setState(() => scale = v!),
        ),
        TextFormField(
          initialValue: fileName,
          enabled: !busy,
          decoration: InputDecoration(
            labelText: 'Filename',
            suffixText: '.${format.extension}',
          ),
          onChanged: (value) => fileName = value,
        ),
        if (widget.allowStill)
          TextButton.icon(
            onPressed: busy ? null : () => Navigator.pop(context, true),
            icon: const TipIcon(Icons.image_outlined),
            label: const Text('Export current frame as an image'),
          ),
        if (busy && savingTo != null) ...[
          Text(
            '${exportDestinationLabel(savingTo!)} · $complete of $total frames',
          ),
          LinearProgressIndicator(
            value: complete == total ? null : complete / total,
          ),
        ],
        if (error != null) Text(error!),
      ],
    );
    final preview = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!busy)
          _ClipPreview(
            key: ValueKey((format, scale, timing)),
            controller: widget.preview,
            source: clip,
            scale: scale,
            gif: gif,
            repeat: gif && repeat,
            duration: ticks,
          ),
        if (!busy)
          Text(
            'Scaled preview · Export includes the full animation.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh
            .withValues(alpha: .97),
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(maxWidth: wide ? 900 : 500),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        animation ? 'Export animation' : 'Export motion',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const Divider(height: 24),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: preview),
                            const SizedBox(width: 24),
                            Expanded(child: settings),
                          ],
                        )
                      else ...[
                        if (animation) preview,
                        settings,
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OverflowBar(
                spacing: 4,
                alignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : () => save(share: true),
                    icon: const TipIcon(Icons.ios_share),
                    label: const Text('Share'),
                  ),
                  FilledButton(
                    onPressed: busy ? null : save,
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
