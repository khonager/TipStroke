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
  final bytes = asset.kind == 'video'
      ? await MediaDecoder.frame(file.path, sourceUs ~/ 1000, edge)
      : await file.readAsBytes();
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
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

/// The same clip compositor supplies both the tablet canvas and video exports.
Future<ui.Image?> videoFrameImage(
  Sketch doc,
  Directory project,
  int timeUs,
  int width,
  int height,
) async {
  final edit = doc.videoEdit;
  if (edit == null) return null;
  if (width < 1 || height < 1) throw ArgumentError('Invalid output dimensions');
  final recorder = ui.PictureRecorder(), canvas = ui.Canvas(recorder);
  final active = edit.samples(timeUs);
  final images = <ui.Image>[];
  try {
    for (int i = 0; i < active.length; i++) {
      final sample = active[i], c = sample.clip, a = edit.assets[c.assetId]!;
      final file =
          doc.pendingVideoSources[a.fileName] ??
          File('${project.path}/media/${a.fileName}');
      final us = (c.sourceInUs + sample.localUs).clamp(0, a.durationUs - 1);
      final frame = await _assetFrame(file, a, us, math.max(width, height));
      images.add(frame);
      final pose = c.poseAt(sample.localUs),
          fit =
              math.min(width / frame.width, height / frame.height) * pose.scale;
      final paint = ui.Paint()
        ..filterQuality = ui.FilterQuality.low
        ..color = ui.Color.fromARGB(
          (255 * pose.opacity * sample.opacity).floor().clamp(0, 255),
          255,
          255,
          255,
        );
      if (i == 1) paint.blendMode = ui.BlendMode.plus;
      canvas.save();
      canvas.translate(width * (.5 + pose.x), height * (.5 + pose.y));
      canvas.rotate(pose.rotation * math.pi / 180);
      canvas.scale(fit);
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

Future<Uint8List?> videoFrameRgba(
  Sketch doc,
  Directory project,
  int timeUs,
  int width,
  int height,
) async {
  final image = await videoFrameImage(doc, project, timeUs, width, height);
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
