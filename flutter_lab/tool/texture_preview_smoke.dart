import 'dart:async';
import 'dart:io';
import 'package:flutter/widgets.dart';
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
        builder: (_, _) => SizedBox.expand(
          child: playback.active == null
              ? const SizedBox.shrink()
              : ClipTexture(player: playback.active!, pose: const ClipPose()),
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
    // Keep the document ticker running independently of the platform player.
    while (clock.elapsed < const Duration(milliseconds: 800)) {
      doc.seekVideo(clock.elapsedMicroseconds);
      playback.sync(doc, playing: true);
      await Future<void>.delayed(const Duration(milliseconds: 17));
    }
    final position = await player.position;
    final advanced = position == null ? 0 : (position - initial).inMilliseconds;
    if (!identical(player, playback.active) ||
        !player.value.isPlaying ||
        advanced < 300) {
      throw StateError(
        'The texture failed to advance during playback ($advanced ms)',
      );
    }
    playback.sync(doc, playing: false);
    if (playback.active != null)
      throw StateError('Scrubbing retained the native player');
    return 'native texture opened in $startup ms and advanced $advanced ms in ${clock.elapsedMilliseconds} ms';
  } finally {
    runApp(const SizedBox.shrink());
    await WidgetsBinding.instance.endOfFrame;
    playback.dispose();
  }
}
