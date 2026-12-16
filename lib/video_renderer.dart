import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:tipstroke_media/tipstroke_media.dart';
import 'sketch.dart';

Future<ui.Image> _assetFrame(
  File file,
  VideoAsset asset,
  int sourceUs,
  int edge,
) async {
  final buffer = asset.kind == 'video'
      ? await ui.ImmutableBuffer.fromUint8List(
          await MediaDecoder.frame(file.path, sourceUs ~/ 1000, edge),
        )
      : await ui.ImmutableBuffer.fromFilePath(file.path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final ratio = math.min(
        1.0,
        edge / math.max(descriptor.width, descriptor.height),
      );
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (ratio * descriptor.width).round()),
        targetHeight: math.max(1, (ratio * descriptor.height).round()),
      );
      try {
        int endUs = 0;
        for (int i = 0; i < codec.frameCount; i++) {
          final frame = await codec.getNextFrame();
          endUs += math.max(1000, frame.duration.inMicroseconds);
          if (asset.kind != 'gif' ||
              sourceUs < endUs ||
              i == codec.frameCount - 1)
            return frame.image;
          frame.image.dispose();
        }
        throw const FormatException('Media has no decodable frame.');
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<ui.Image> clipSourceFrame(
  Sketch doc,
  Directory project,
  VideoClip clip,
  VideoAsset asset,
  int localUs,
  int edge,
) {
  final file =
      doc.pendingVideoSources[asset.fileName] ??
      File('${project.path}/media/${asset.fileName}');
  final time = (clip.sourceInUs + localUs).clamp(0, asset.durationUs - 1);
  return _assetFrame(file, asset, time, edge);
}

/// Bounded source cache for a placement session or a scrubbable clip preview.
class ClipPlacementFrames {
  ClipPlacementFrames({
    this.onlyStills = false,
    this.maxEntries = 8,
    this.maxPixelsPerImage,
  }) : assert(maxEntries > 0);
  final bool onlyStills;
  final int maxEntries;
  final int? maxPixelsPerImage;
  final _images = <(VideoAsset, int, int), ui.Image>{};
  bool _closed = false;

  Future<ui.Image> load(
    Sketch doc,
    Directory project,
    VideoClip clip,
    VideoAsset asset,
    int localUs,
    int edge,
  ) async {
    if (onlyStills && asset.kind != 'image') {
      return clipSourceFrame(doc, project, clip, asset, localUs, edge);
    }
    final key = (
      asset,
      asset.kind == 'image' ? 0 : clip.sourceInUs + localUs,
      edge,
    );
    final hit = _images.remove(key);
    if (hit != null) {
      _images[key] = hit;
      return hit.clone();
    }
    final image = await clipSourceFrame(
      doc,
      project,
      clip,
      asset,
      localUs,
      edge,
    );
    final limit = maxPixelsPerImage;
    if (!_closed && (limit == null || image.width * image.height <= limit)) {
      _images.remove(key)?.dispose();
      if (_images.length >= maxEntries) _images.remove(_images.keys.first)?.dispose();
      _images[key] = image.clone();
    }
    return image;
  }

  void dispose() {
    _closed = true;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }
}

/// Placement and alpha for both the native texture and exact raster compositor.
({ui.Offset center, double scale, double radians, int alpha}) clipPlacement(
  ClipPose pose,
  double weight,
  ui.Size output,
  ui.Size frame,
) => (
  center: ui.Offset(
    output.width * (.5 + pose.x),
    output.height * (.5 + pose.y),
  ),
  scale:
      math.min(output.width / frame.width, output.height / frame.height) *
      pose.scale,
  radians: pose.rotation * math.pi / 180,
  alpha: (255 * pose.opacity * weight).floor().clamp(0, 255),
);

int rgbaPixel(Uint8List rgba, int offset) =>
    (rgba[offset + 3] << 24) |
    (rgba[offset] << 16) |
    (rgba[offset + 1] << 8) |
    rgba[offset + 2];

int compositeMediaPixel(
  Sketch doc,
  int x,
  int y,
  Uint8List rgba,
  int offset,
  int paper,
) {
  final pixel = rgbaPixel(rgba, offset);
  return doc.compositePixel(x, y, baseColor: Sketch.blend(paper, pixel, 1));
}

/// The same clip compositor supplies both the tablet canvas and video exports.
Future<ui.Image?> videoFrameImage(
  Sketch doc,
  Directory project,
  int timeUs,
  int width,
  int height, {
  VideoEdit? editOverride,
  Set<String>? includedClips,
  ClipPlacementFrames? placementFrames,
}) async {
  final edit = editOverride ?? doc.videoEdit;
  if (edit == null) return null;
  if (width < 1 || height < 1) throw ArgumentError('Invalid output dimensions');
  if (includedClips != null && includedClips.isEmpty) return null;
  final recorder = ui.PictureRecorder(), canvas = ui.Canvas(recorder);
  final active = edit.samples(timeUs);
  final images = <ui.Image>[];
  try {
    for (int i = 0; i < active.length; i++) {
      final sample = active[i], c = sample.clip, a = edit.assets[c.assetId]!;
      if (includedClips != null && !includedClips.contains(c.id)) continue;
      final pose = c.poseAt(sample.localUs);
      if (sample.opacity * pose.opacity * 255 < 1) continue;
      final frame = await (placementFrames?.load ?? clipSourceFrame)(
        doc,
        project,
        c,
        a,
        sample.localUs,
        math.max(width, height),
      );
      images.add(frame);
      final placement = clipPlacement(
        pose,
        sample.opacity,
        ui.Size(width.toDouble(), height.toDouble()),
        ui.Size(frame.width.toDouble(), frame.height.toDouble()),
      );
      final paint = ui.Paint()
        ..filterQuality = ui.FilterQuality.low
        ..color = ui.Color.fromARGB(placement.alpha, 255, 255, 255);
      if (i == 1 && !edit.overlayStarts.containsKey(c.id))
        paint.blendMode = ui.BlendMode.plus;
      canvas.save();
      canvas.translate(placement.center.dx, placement.center.dy);
      canvas.rotate(placement.radians);
      canvas.scale(placement.scale);
      canvas.drawImage(
        frame,
        ui.Offset(-frame.width / 2, -frame.height / 2),
        paint,
      );
      canvas.restore();
    }
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  } finally {
    if (recorder.isRecording) recorder.endRecording().dispose();
    for (final image in images) image.dispose();
  }
}

/// Keep the media-only image for empty paper and each occupied depth for
/// touched paint tiles. Budget all sampled planes together for long stacks.
Future<
  ({
    ui.Image image,
    int Function(int, int)? base,
    Map<String, int Function(int, int)> above,
  })
>
layeredMediaPreview(
  Sketch doc,
  Directory project,
  VideoEdit edit,
  int time,
  int width,
  int height, {
  ClipPlacementFrames? placementFrames,
}) async {
  final ids = [for (var i = 0; i < doc.layerCount; i++) doc.layerId(i)];
  final groups = edit.mediaByPaintDepth(time, ids);
  final ratio = math.min(
    1.0,
    math.sqrt(2 * 1024 * 1024 / (width * height * math.max(1, groups.length))),
  );
  final w = math.max(1, (width * ratio).round()),
      h = math.max(1, (height * ratio).round());
  final docWidth = doc.width, docHeight = doc.height;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final above = <String, int Function(int, int)>{};
  int Function(int, int)? base;
  final depths = groups.keys.toList()..sort();
  try {
    for (final depth in depths) {
      final image = await videoFrameImage(
        doc,
        project,
        time,
        w,
        h,
        editOverride: edit,
        includedClips: groups[depth],
        placementFrames: placementFrames,
      );
      if (image == null) continue;
      try {
        canvas.drawImage(image, ui.Offset.zero, ui.Paint());
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (data == null) throw StateError('Could not read media layer');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        int sample(int x, int y) => rgbaPixel(
          bytes,
          4 *
              ((y * h ~/ docHeight).clamp(0, h - 1) * w +
                  (x * w ~/ docWidth).clamp(0, w - 1)),
        );
        if (depth == 0) {
          base = sample;
        } else {
          above[ids[depth - 1]] = sample;
        }
      } finally {
        image.dispose();
      }
    }
    final picture = recorder.endRecording();
    try {
      return (image: await picture.toImage(w, h), base: base, above: above);
    } finally {
      picture.dispose();
    }
  } finally {
    if (recorder.isRecording) recorder.endRecording().dispose();
  }
}

Future<Uint8List?> videoFrameRgba(
  Sketch doc,
  Directory project,
  int timeUs,
  int width,
  int height, {
  VideoEdit? editOverride,
  Set<String>? includedClips,
  ClipPlacementFrames? placementFrames,
}) async {
  final image = await videoFrameImage(
    doc,
    project,
    timeUs,
    width,
    height,
    editOverride: editOverride,
    includedClips: includedClips,
    placementFrames: placementFrames,
  );
  if (image == null) return null;
  try {
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (bytes == null) throw StateError('Could not read video pixels');
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
  }
}
