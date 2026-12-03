import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import '../tool/media_codec_smoke.dart' show checkLongTimeline;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'paged episode keeps paint in front of and behind the moving actor across cel gaps',
    () async {
      final dir = await Directory.systemTemp.createTemp('layered-episode');
      addTearDown(() => dir.delete(recursive: true));
      final movie = await File('${dir.path}/episode.mp4').writeAsBytes([0]);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('dev.tipstroke/media');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'videoInfo')
          return {
            'durationMs': 1200000,
            'width': 32,
            'height': 32,
            'frameRate': 24.0,
          };
        final ms = call.arguments['ms'] as int;
        final color = ms < 400000
            ? img.ColorRgb8(255, 0, 0)
            : ms < 800000
            ? img.ColorRgb8(0, 255, 0)
            : img.ColorRgb8(0, 0, 255);
        return img.encodePng(img.Image(width: 32, height: 32)..clear(color));
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await checkLongTimeline(dir, movie);
    },
  );
}
