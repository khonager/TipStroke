import 'package:flutter/services.dart';

class MediaDecoder {
  static const _channel = MethodChannel('dev.tipstroke/media');
  static Future<int> durationMs(String path) async =>
      (await _channel.invokeMethod<int>('duration', {'path': path}))!;
  static Future<Uint8List> frame(String path, int ms, int maxEdge) async =>
      (await _channel.invokeMethod<Uint8List>('frame', {'path':path,'ms':ms,'maxEdge':maxEdge}))!;
}
