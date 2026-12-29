import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/soundtrack.dart';

Sketch twoFrames(int fps, int durationUs) => Sketch(width: 32, height: 32)
  ..setFps(fps)
  ..addFrame()
  ..setSounds([
    TimedClip(
      VideoAsset('tone', 'Tone', 'audio', 'tone.wav', durationUs),
      VideoClip('c', 'tone', 'Tone', 0, durationUs),
      0,
    ),
  ]);

void main() {
  test('only audio editing auditions the full take beyond the last frame', () {
    final doc = twoFrames(12, 500000);
    expect(previewCycle(doc)?.periodUs, 166667);
    expect(previewCycle(doc, auditionTail: true), isNull);
    doc.setExposure(5);
    expect(previewCycle(doc)?.periodUs, 500000);
    doc.setFps(24);
    expect(previewCycle(doc)?.periodUs, 250000);
    doc.setPlaybackMode(PlaybackMode.once);
    expect(previewCycle(doc), isNull);
  });

  for (final (fps, duration, ping) in [
    (12, 40000, false),
    (12, 500000, false),
    (60, 10000, false),
    (12, 40000, true),
  ]) {
    test(
      'two frames at $fps fps, ${duration}us sound, ping pong $ping repeat exactly',
      () async {
        final dir = Directory.systemTemp.createTempSync('two-frames-');
        addTearDown(() => dir.deleteSync(recursive: true));
        final media = Directory('${dir.path}/media')..createSync();
        final tone = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=437:sample_rate=44100:duration=${duration / 1000000}',
          '${media.path}/tone.wav',
        ]);
        expect(tone.exitCode, 0, reason: tone.stderr.toString());
        final doc = twoFrames(fps, duration)..videoDirectory = dir;
        if (ping) doc.setPlaybackMode(PlaybackMode.pingPong);
        final wav = File('${dir.path}/mix.wav');
        expect(
          await renderSound(audioSources(doc), wav, cycle: previewCycle(doc)),
          isTrue,
        );
        final decode = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-i',
          wav.path,
          '-ac',
          '1',
          '-ar',
          '44100',
          '-f',
          's16le',
          'pipe:1',
        ], stdoutEncoding: null);
        expect(decode.exitCode, 0, reason: decode.stderr.toString());
        final bytes = decode.stdout as List<int>;
        final size = 2 * 44100 ~/ fps * 2;
        expect(bytes.length, size * fps * 2);
        final first = bytes.sublist(0, size);
        expect(first.take(400).any((b) => b != 0), isTrue);
        final end = duration * 44100 ~/ 1000000 * 2;
        if (end < size) {
          expect(first.skip(end).every((b) => b == 0), isTrue);
        } else {
          expect(first.skip(size - 400).any((b) => b != 0), isTrue);
        }
        for (var start = size; start < bytes.length; start += size) {
          expect(
            bytes.sublist(start, start + size),
            first,
            reason: 'loop ${start ~/ size}',
          );
        }
      },
      skip: !Platform.isLinux || !File('/usr/bin/ffmpeg').existsSync(),
    );
  }
}
