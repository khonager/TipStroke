import 'package:flutter/services.dart';

class MediaDecoder {
  static const _channel = MethodChannel('dev.tipstroke/media');
  static Future<int> durationMs(String path) async =>
      (await _channel.invokeMethod<int>('duration', {'path': path}))!;
  static Future<({int durationMs, int width, int height, double? frameRate})>
  videoInfo(String path) async {
    final info = await _channel.invokeMapMethod<String, num>('videoInfo', {
      'path': path,
    });
    final duration = info?['durationMs'];
    final width = info?['width'];
    final height = info?['height'];
    if (duration == null ||
        duration <= 0 ||
        width == null ||
        width <= 0 ||
        height == null ||
        height <= 0) {
      throw const FormatException(
        'The video dimensions or duration are invalid.',
      );
    }
    final fps = info?['frameRate']?.toDouble();
    return (
      durationMs: duration.toInt(),
      width: width.toInt(),
      height: height.toInt(),
      frameRate: fps != null && fps.isFinite && fps > 0 ? fps : null,
    );
  }

  static Future<Uint8List> frame(String path, int ms, int maxEdge) async =>
      (await _channel.invokeMethod<Uint8List>('frame', {
        'path': path,
        'ms': ms,
        'maxEdge': maxEdge,
      }))!;
}
