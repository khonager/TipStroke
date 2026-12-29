import 'dart:io';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/motion_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('converted Flutter replay frames need no platform decoder', () async {
    final project = await Directory.systemTemp.createTemp('converted-replay');
    addTearDown(() => project.delete(recursive: true));
    final dest = await Directory('${project.path}/android-replay-cache-v1').create();
    await for (final entity in Directory('test/fixtures/apple-progress').list()) {
      await (entity as File).copy('${dest.path}/${entity.uri.pathSegments.last}');
    }
    final reader = ProgressRecording(Directory('${project.path}/sketch.bin.progress'));
    await reader.openForReplay();
    expect(reader.count, 3);
    expect((await reader.frame(2)).read(262, 7), 0xff2163c3);
  });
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
      expect(recording.count, 1);
      await recording.prepareOriginalPlayback();
      expect(recording.count, 4);
      await recording.closePlayback();
      await recording.prepareOriginalPlayback();
      expect((await recording.frame(2)).read(262, 7), 0xff2163c3);
      expect((await recording.frame(3)).read(262, 7), 0);
      final reopened = ProgressRecording(local);
      await reopened.openForReplay();
      expect(reopened.count, 4);
      expect((await reopened.frame(2)).read(262, 7), 0xff2163c3);
    },
  );
}
