import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_quick_video_encoder/flutter_quick_video_encoder.dart';

/// Serializes access to the platform H.264 encoder, which has one session per process.
bool _encoding = false;
Future<Uint8List> encodeMp4({
  required int width,
  required int height,
  required int fps,
  required Stream<Uint8List> frames,
}) async {
  final scratch = await Directory.systemTemp.createTemp('tipstroke-mp4-');
  try {
    final file = File('${scratch.path}/drawing.mp4');
    await writeMp4(
      file,
      width: width,
      height: height,
      fps: fps,
      frames: frames,
    );
    return await file.readAsBytes();
  } finally {
    await scratch.delete(recursive: true);
  }
}

/// Output belongs to the caller, which also cleans up any partial file.
Future<void> writeMp4(
  File file, {
  required int width,
  required int height,
  required int fps,
  required Stream<Uint8List> frames,
}) async {
  if (_encoding) throw StateError('Another video export is running.');
  if (width < 1 || height < 1 || fps < 1 || fps > 60)
    throw ArgumentError('Invalid video dimensions or frame rate');
  _encoding = true;
  bool opened = false;
  try {
    final w = (width + 1) & ~1, h = (height + 1) & ~1;
    await FlutterQuickVideoEncoder.setLogLevel(LogLevel.error);
    await FlutterQuickVideoEncoder.setup(
      width: w,
      height: h,
      fps: fps,
      videoBitrate: (w * h * fps * .15).round().clamp(1000000, 60000000),
      profileLevel: ProfileLevel.any,
      audioChannels: 0,
      audioBitrate: 0,
      sampleRate: 0,
      filepath: file.path,
    );
    opened = true;
    int count = 0;
    await for (final bytes in frames) {
      if (bytes.length != width * height * 4)
        throw const FormatException('Incomplete video frame');
      Uint8List frame = bytes;
      if (w != width || h != height) {
        frame = Uint8List(w * h * 4);
        for (int y = 0; y < h; y++) {
          final src = (y < height ? y : height - 1) * width * 4;
          final dst = y * w * 4;
          frame.setRange(dst, dst + width * 4, bytes, src);
          if (w > width)
            frame.setRange(
              dst + width * 4,
              dst + w * 4,
              bytes,
              src + (width - 1) * 4,
            );
        }
      }
      await FlutterQuickVideoEncoder.appendVideoFrame(frame);
      count++;
    }
    if (count == 0) throw StateError('The animation contains no frames.');
    opened = false;
    await FlutterQuickVideoEncoder.finish();
  } finally {
    try {
      if (opened) await FlutterQuickVideoEncoder.finish();
    } finally {
      _encoding = false;
    }
  }
}
