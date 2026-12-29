import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:tipstroke_media/tipstroke_media.dart';

import 'sketch.dart';

const _videos = ['mp4', 'mov', 'm4v', 'webm', 'mkv', '3gp'];
bool isMotionFile(String extension) => extension == 'gif' || _videos.contains(extension);
const _images = ['png', 'jpg', 'jpeg', 'webp'];

Future<PlatformFile?> chooseClip({bool includePhotos = true}) =>
    FilePicker.pickFile(
      dialogTitle: 'Choose media',
      type: FileType.custom,
      allowedExtensions: [..._videos, 'gif', if (includePhotos) ..._images],
    );

String mediaId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
    '${math.Random.secure().nextInt(1 << 30).toRadixString(36)}';

class ImportedClip {
  const ImportedClip(
    this.source,
    this.asset,
    this.clip,
    this.width,
    this.height,
  );

  final File source;
  final VideoAsset asset;
  final VideoClip clip;
  final int width, height;

  static Future<ImportedClip> read(File file, String name) async {
    final dot = name.lastIndexOf('.');
    final suffix = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    final String kind;
    if (suffix == 'gif') {
      kind = 'gif';
    } else if (_images.contains(suffix)) {
      kind = 'image';
    } else if (_videos.contains(suffix)) {
      kind = 'video';
    } else {
      throw const FormatException('Choose a supported photo, GIF or video.');
    }

    final size = await file.length();
    if (size <= 0 ||
        (kind != 'video' && size > (kind == 'gif' ? 32 : 512) * 1024 * 1024)) {
      throw const FormatException('The media file is empty or too large.');
    }
    late final int duration, width, height;
    double? frameRate;
    List<int>? gifEnds;
    if (kind == 'video') {
      final info = await MediaDecoder.videoInfo(file.path);
      duration = info.durationMs * 1000;
      frameRate = info.frameRate;
      width = info.width;
      height = info.height;
    } else {
      final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          width = descriptor.width;
          height = descriptor.height;
          if (width * height > 16 * 1024 * 1024) {
            throw const FormatException(
              'Media images can use up to 16 megapixels.',
            );
          }
          if (kind == 'gif') {
            final codec = await descriptor.instantiateCodec(targetWidth: 1);
            try {
              if (codec.frameCount <= 10000) gifEnds = [];
              var elapsed = 0;
              for (int i = 0; i < codec.frameCount; i++) {
                final frame = await codec.getNextFrame();
                elapsed += math.max(1000, frame.duration.inMicroseconds);
                gifEnds?.add(elapsed);
                frame.image.dispose();
              }
              duration = elapsed;
              if (elapsed > 0) frameRate = codec.frameCount * 1000000 / elapsed;
            } finally {
              codec.dispose();
            }
          } else {
            duration = 3000000;
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    }
    final id = mediaId();
    final title = name.substring(0, math.min(120, name.length));
    return ImportedClip(
      file,
      VideoAsset(
        id,
        title,
        kind,
        '$id.$suffix',
        duration,
        nativeMetadata: {
          'width': width,
          'height': height,
          if (gifEnds != null) 'gifEndsUs': gifEnds,
          if (frameRate != null) 'frameRate': frameRate,
        },
      ),
      VideoClip(mediaId(), id, title, 0, duration),
      width,
      height,
    );
  }

  Sketch newDrawing() {
    final ratio = math.min(
      1.0,
      Sketch.maxDimension / math.max(width, height),
    );
    final sketch = Sketch(
      width: (width * ratio).round().clamp(16, Sketch.maxDimension),
      height: (height * ratio).round().clamp(16, Sketch.maxDimension),
    )..setVideoEdit(appendTo(null));
    sketch.addMediaDrawing();
    sketch.resetHistory();
    return sketch;
  }

  Future<File> copyInto(Directory project) async {
    final dir = await Directory(
      '${project.path}/media',
    ).create(recursive: true);
    final file = File('${dir.path}/${asset.fileName}');
    try {
      return await source.copy(file.path);
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  VideoEdit insertInto(Sketch doc, {bool overlay = false}) {
    final edit = appendTo(doc.videoEdit,
        overlayAt: overlay ? doc.videoPositionUs : null);
    if (doc.videoEdit != null || overlay || doc.selectedFrame == 0) return edit;
    final at = doc.frameSourceTimeUs(doc.selectedFrame) ??
        doc.tickAtFrame(doc.selectedFrame) * 1000000 ~/ doc.fps;
    return edit.placeAt(0, at);
  }

  VideoEdit appendTo(VideoEdit? current, {int? overlayAt}) => VideoEdit(
    {...?current?.assets, asset.id: asset},
    [
      ...?current?.clips.take(current.sequenceLength),
      if (overlayAt == null) clip,
      ...?current?.clips.skip(current.sequenceLength),
      if (overlayAt != null) clip,
    ],
    gapsUs: current?.gapsUs ?? const {},
    drawingEndUs: current?.drawingEndUs ?? 0,
    overlayStarts: {
      ...?current?.overlayStarts,
      if (overlayAt != null) clip.id: overlayAt,
    },
  );
}
