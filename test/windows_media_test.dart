import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/soundtrack.dart';
import 'package:tipstroke_media/desktop_tools.dart';
import 'package:tipstroke_media/tipstroke_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final staged = Platform.environment['TIPSTROKE_TEST_MEDIA'];
  final bundled = Platform.isWindows && staged != null;
  final linux = Platform.isLinux && File('/usr/bin/ffmpeg').existsSync();

  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('TipStroke média 動画 ');
    debugDefaultTargetPlatformOverride = Platform.isWindows
        ? TargetPlatform.windows
        : TargetPlatform.linux;
    if (staged != null && Platform.isWindows) {
      // Inject the adjacent app location, not an encoder path. All calls
      // must use the same relative lookup as an extracted Core installation.
      final media = Directory(staged);
      expect(media.isAbsolute, isTrue);
      DesktopTool.debugExecutable = File.fromUri(
        media.parent.uri.resolve('TipStroke.exe'),
      );
    }
  });
  tearDown(() async {
    DesktopTool.debugExecutable = null;
    debugDefaultTargetPlatformOverride = null;
    await root.delete(recursive: true);
  });

  test(
    'missing Windows media reports a repair and preserves the destination',
    () async {
      DesktopTool.debugExecutable = File('${root.path}/TipStroke.exe');
      final existing = await File('${root.path}/movie.mp4')
          .writeAsString('original');
      for (final tool in DesktopTool.values) {
        await expectLater(
          tool.resolve(),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'missing component',
              contains('media/${tool.name}.exe'),
            ),
          ),
        );
      }
      await expectLater(
        writeClipMp4(
          existing,
          timelineSource(Sketch(width: 16, height: 16), format: ClipFormat.mp4),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'repair hint',
            contains('Reinstall'),
          ),
        ),
      );
      expect(await existing.readAsString(), 'original');
      expect(await root.list().length, 1);
    },
    skip: !Platform.isWindows,
  );

  test(
    'cancelling a running export leaves the prior file and permits a retry',
    () async {
      final file = await File('${root.path}/déjà là.mp4')
          .writeAsString('original');
      final source = timelineSource(
        Sketch(width: 64, height: 64)..addFrame(),
        format: ClipFormat.mp4,
      );
      final cancel = StateError('cancel export');
      await expectLater(
        writeClipMp4(
          file,
          source,
          progress: (done, _) {
            if (done == 1) throw cancel;
          },
        ),
        throwsA(same(cancel)),
      );
      expect(await file.readAsString(), 'original');
      expect(await root.list().length, 1);
      await writeClipMp4(file, source);
      expect(await file.length(), greaterThan(100));
      expect(await root.list().length, 1);
    },
    skip: !bundled && !linux,
  );

  test(
    'Desktop exports and decodes a full-size 48 fps layered replay',
    () async {
      if (bundled)
        for (final tool in DesktopTool.values) {
          for (final dir in (Platform.environment['PATH'] ?? '').split(';')) {
            if (dir.isEmpty) continue;
            expect(
              File('${dir.replaceAll('"', '')}/${tool.name}.exe').existsSync(),
              isFalse,
              reason:
                  'The Windows test must not have system media tools on PATH.',
            );
          }
          final binary = await tool.resolve();
          expect(
            await FileSystemEntity.identical(
              binary,
              '$staged/${tool.name}.exe',
            ),
            isTrue,
          );
          final version = await Process.run(binary, ['-version']);
          expect(version.exitCode, 0, reason: version.stderr.toString());
        }

      final doc = Sketch(width: 1200, height: 1800)
        ..tool = DrawingTool.pen
        ..size = 96;
      final recording = ProgressRecording(Directory('${root.path}/録画 data'));
      await recording.open(doc);
      // An initial blank frame, 46 red dabs, then a blue overpaint on a
      // second layer make one second at the toolbar's 4× drawing speed.
      for (var i = 0; i < 47; i++) {
        if (i == 46) expect(doc.addLayer(), isTrue);
        final point = i == 46
            ? const Offset(300, 300)
            : Offset(300.0 + (i % 6) * 120, 300.0 + (i ~/ 6) * 150);
        doc
          ..color = i == 46 ? 0xff0000ff : 0xffff0000
          ..start(point, 1, 0, 0, colorSeed: i + 1)
          ..finish();
        recording.capture(doc);
      }
      await recording.drained;
      expect(recording.stopped, isNull);
      expect(recording.count, 48);
      final source = progressSource(
        recording,
        doc.width,
        doc.height,
        timing: ReplayTiming.toolbar(recording.count, full: true, speed: 4),
      );
      final file = File("${root.path}/Joe's Film über Öl.mp4");
      final progress = <int>[];
      await writeClipMp4(file, source, progress: (i, _) => progress.add(i));
      expect(progress, List.generate(48, (i) => i + 1));
      expect(await file.length(), greaterThan(0));

      final probe = await Process.run(await DesktopTool.ffprobe.resolve(), [
        '-v',
        'error',
        '-select_streams',
        'v:0',
        '-count_frames',
        '-show_entries',
        'stream=codec_name,pix_fmt,nb_read_frames,avg_frame_rate:format=duration',
        '-of',
        'json',
        '-i',
        file.path,
      ]);
      expect(probe.exitCode, 0, reason: probe.stderr.toString());
      final info = jsonDecode(probe.stdout as String) as Map;
      final stream = (info['streams'] as List).single as Map;
      expect(stream['codec_name'], 'h264');
      expect(stream['pix_fmt'], 'yuv420p');
      expect(stream['nb_read_frames'], '48');
      expect(stream['avg_frame_rate'], '48/1');
      expect(
        double.parse(info['format']['duration'] as String),
        closeTo(1, .001),
      );
      final decoded = await MediaDecoder.videoInfo(file.path);
      expect(
        (decoded.width, decoded.height, decoded.frameRate),
        (1200, 1800, 48.0),
      );
      final last = img.decodePng(
        await MediaDecoder.frame(file.path, 975, 1800),
      )!;
      expect((last.width, last.height), (1200, 1800));
      expect(last.getPixel(300, 300).b, greaterThan(225));
      expect(last.getPixel(300, 300).r, lessThan(30));
      expect(last.getPixel(420, 300).r, greaterThan(225));
      expect(last.getPixel(420, 300).b, lessThan(30));
      expect(doc.layerCount, 2);
      expect(doc.read(300, 300), 0xff0000ff);
    },
    skip: !bundled && !linux,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('Desktop tools probe sound and extract waveform peaks', () async {
    final file = File("${root.path}/Joe's Stimme ü.wav");
    final tone = await Process.run(await DesktopTool.ffmpeg.resolve(), [
      '-nostdin',
      '-v',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=1',
      file.path,
    ]);
    expect(tone.exitCode, 0, reason: tone.stderr.toString());
    expect(await audioDuration(file), 1000000);
    expect(await waveform(file, 1000000), contains(greaterThan(0)));
  }, skip: !bundled && !linux);
}
