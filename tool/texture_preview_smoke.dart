import 'dart:async';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/video_playback.dart';

/// Exercise a real texture-backed player against the video produced on-device.
Future<String> checkTexturePlayback(File movie, int durationMs) async {
  final id = 'video', durationUs = durationMs * 1000;
  final fileName = movie.uri.pathSegments.last;
  final doc = Sketch(width: 66, height: 66)
    ..videoDirectory = movie.parent
    ..pendingVideoSources[fileName] = movie
    ..setVideoEdit(
      VideoEdit(
        {id: VideoAsset(id, 'Probe', 'video', fileName, durationUs)},
        [VideoClip('clip', id, 'Probe', 0, durationUs)],
      ),
    );
  final playback = ClipPlayback(), start = Stopwatch()..start();
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ListenableBuilder(
        listenable: playback,
        builder: (_, _) => ColoredBox(
          color: const Color(0xff000000),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (playback.active case final player?)
                ClipTexture(player: player, pose: const ClipPose(opacity: .5)),
              const Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: ColoredBox(color: Color(0xff00ff00)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  try {
    playback.sync(doc, playing: true);
    while (playback.active == null &&
        start.elapsed < const Duration(seconds: 15)) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    final player = playback.active;
    if (player == null)
      throw StateError('The on-device video texture could not start');
    final startup = start.elapsedMilliseconds, clock = Stopwatch()..start();
    final initial = await player.position;
    if (initial == null) throw StateError('No native playback position');
    // No seeks or still-frame requests can advance this interval.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final position = await player.position;
    final advanced = position == null ? 0 : (position - initial).inMilliseconds;
    if (!identical(player, playback.active) ||
        !player.value.isPlaying ||
        advanced < 300) {
      throw StateError(
        'The texture failed to advance during playback ($advanced ms)',
      );
    }
    final elapsed = clock.elapsedMilliseconds;
    await player.pause();
    await player.seekTo(
      const Duration(milliseconds: 1400),
    ); // The blue half of the source.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final ready = File('${movie.parent.path}/texture-preview-ready');
    await ready.writeAsString('ready', flush: true);
    final screenshot = File('${movie.parent.path}/texture-preview.png');
    final wait = Stopwatch()..start();
    // A cold iOS simulator can take over two minutes to capture the paused
    // display. Playback timing above is measured before this host-side wait.
    final screenshotTimeout = Duration(seconds: Platform.isIOS ? 240 : 90);
    while (!await screenshot.exists() &&
        wait.elapsed < screenshotTimeout) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    if (!await screenshot.exists()) {
      throw TimeoutException('The host did not deliver the texture screenshot', wait.elapsed);
    }
    final image = img.decodePng(await screenshot.readAsBytes());
    if (image == null) throw StateError('Unreadable native texture screenshot');
    // Sample the central band so OS status/navigation bars and device aspect
    // ratios do not affect the blue video or the overlaid green drawing mark.
    var blue = 0, green = 0;
    for (
      int y = image.height * 42 ~/ 100;
      y < image.height * 58 ~/ 100;
      y += 3
    ) {
      for (
        int x = image.width * 32 ~/ 100;
        x < image.width * 68 ~/ 100;
        x += 3
      ) {
        final px = image.getPixel(x, y);
        if (px.b > 65 && px.b < 170 && px.b > px.r + 40 && px.b > px.g + 40)
          blue++;
        if (px.g > 200 && px.r < 30 && px.b < 30) green++;
      }
    }
    if (blue < 100 || green < 5)
      throw StateError(
        'Expected half-opacity blue video and green overlay: $blue/$green samples',
      );
    playback.sync(doc, playing: false);
    if (playback.active != null)
      throw StateError('Scrubbing retained the native player');
    return 'native texture opened in $startup ms and advanced $advanced ms in $elapsed ms, native screenshot verified $blue blue and $green overlay samples';
  } finally {
    runApp(const SizedBox.shrink());
    await WidgetsBinding.instance.endOfFrame;
    playback.dispose();
  }
}
