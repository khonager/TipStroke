import 'dart:io';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/motion_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Android progress uses the installed historical renderer for a gallery GIF and releases it',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final project = await Directory.systemTemp.createTemp(
        'android-replay-export',
      );
      addTearDown(() => project.delete(recursive: true));
      final retained = await Directory(
        '${project.path}/native-replay',
      ).create();
      final broken = await File('${retained.path}/process.tsr').writeAsBytes([0]);
      final index = File('${retained.path}/ios-progress/index.json');
      await index.parent.create();
      await index.writeAsString('invalid JSON');
      final source = await File(
        '${retained.path}/process-portable.tsr',
      ).writeAsBytes([1, 2]);
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final requested = <int>[];
      var closed = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.arguments['path'] == broken.path && call.method == 'legacyReplayInfo') {
          throw PlatformException(code: 'decode');
        }
        expect(call.arguments['path'], source.path);
        if (call.method == 'legacyReplayInfo')
          return {'width': 32, 'height': 24, 'count': 2, 'bytes': 2};
        if (call.method == 'closeLegacyReplay') {
          closed = true;
          return null;
        }
        expect(call.method, 'legacyReplayFrame');
        expect(call.arguments['edge'], 32);
        final index = call.arguments['index'] as int;
        requested.add(index);
        return img.encodePng(
          img.Image(width: 32, height: 24)
            ..clear(img.ColorRgb8(255 * index, 0, 255 * (1 - index))),
        );
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final result = await encodeGallerySelection(
        [GalleryProject(project, 'Legacy', DateTime(2026))],
        BatchFormat.progressGif,
        0,
        (_, _) {},
        speed: ProgressExportSpeed.half,
      );
      final gif = img.decodeGif(result.bytes)!;
      expect([gif.width, gif.height, gif.numFrames], [32, 24, 2]);
      expect(gif.frames.fold(0, (ms, frame) => ms + frame.frameDuration), 330);
      expect(gif.frames.first.getPixel(0, 0).b, greaterThan(200));
      expect(gif.frames.last.getPixel(0, 0).r, greaterThan(200));
      expect(requested, containsAllInOrder([0, 1]));
      expect(closed, true);
    },
  );
  test(
    'Android progress on iOS is prepared on first replay and kept separate from new edits',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final project = await Directory.systemTemp.createTemp('on-demand-replay');
      addTearDown(() => project.delete(recursive: true));
      final retained = await Directory(
        '${project.path}/native-replay',
      ).create();
      await File('${retained.path}/process.tsr').writeAsBytes([1, 2]);
      const channel = MethodChannel('dev.tipstroke/legacy-gallery');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'prepareAndroidReplay');
        expect(call.arguments, project.path);
        calls++;
        final cache = await Directory(
          '${project.path}/android-replay-cache-v1',
        ).create();
        await for (final entry in Directory(
          'test/fixtures/apple-progress',
        ).list()) {
          await (entry as File).copy(
            '${cache.path}/${entry.uri.pathSegments.last}',
          );
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final reader = ProgressRecording(
        Directory('${project.path}/sketch.bin.progress'),
      );
      await reader.open(Sketch(width: 300, height: 100));
      await reader.drained;
      expect(calls, 0);
      expect(reader.count, 1);
      await reader.prepareOriginalPlayback();
      await reader.prepareOriginalPlayback();
      expect(calls, 1);
      expect(reader.count, 4);
      expect((await reader.frame(2)).read(262, 7), 0xff2163c3);
    },
  );
  test(
    'Apple progress seeks both ways, exports before opening the editor, and precedes new Flutter steps',
    () async {
      final project = await Directory.systemTemp.createTemp('apple-replay');
      addTearDown(() => project.delete(recursive: true));
      final dest = await Directory(
        '${project.path}/native-replay/ios-progress',
      ).create(recursive: true);
      await for (final entity in Directory(
        'test/fixtures/apple-progress',
      ).list()) {
        await (entity as File).copy(
          '${dest.path}/${entity.uri.pathSegments.last}',
        );
      }
      final local = Directory('${project.path}/sketch.bin.progress');
      final reader = ProgressRecording(local);
      await reader.openForReplay();
      expect([reader.count, reader.width, reader.height], [3, 300, 100]);
      expect((await reader.frame(2)).read(262, 7), 0xff2163c3);
      expect((await reader.frame(0)).read(6, 7), 0xff2163c3);
      final erased = await reader.frame(1);
      expect(erased.read(6, 7), 0);
      expect(erased.effectiveBackground, 0xff112244);
      final result = await encodeGallerySelection(
        [GalleryProject(project, 'Original', DateTime(2026))],
        BatchFormat.progressGif,
        0,
        (_, _) {},
      );
      final gif = img.decodeGif(result.bytes)!;
      expect([gif.width, gif.height, gif.numFrames], [300, 100, 3]);
      expect(gif.frames.last.getPixel(262, 7).b, greaterThan(140));
      expect(gif.frames[1].getPixel(262, 7).b, lessThan(100));
      final sequence = await encodeGallerySelection(
        [GalleryProject(project, 'Original', DateTime(2026))],
        BatchFormat.progressSequence,
        0,
        (_, _) {},
        speed: ProgressExportSpeed.quadruple,
      );
      final archive = ZipDecoder().decodeBytes(sequence.bytes);
      final timing = jsonDecode(utf8.decode(archive.findFile('timing.json')!.content));
      expect([timing['fps'], timing['frameCount'], timing['durationUs']], [48, 3, 62500]);
      final last = img.decodePng(archive.findFile('frame-000003.png')!.content)!;
      expect(last.getPixel(262, 7).b, greaterThan(140));
      final doc = Sketch(width: 300, height: 100);
      final recording = ProgressRecording(local);
      await recording.open(doc);
      await recording.drained;
      expect(recording.count, 4);
      expect((await recording.frame(3)).read(262, 7), 0);
      final reopened = ProgressRecording(local);
      await reopened.openForReplay();
      expect(reopened.count, 4);
      expect((await reopened.frame(2)).read(262, 7), 0xff2163c3);
    },
  );
}
