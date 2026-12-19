import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/progress_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(
    () async => dir = await Directory.systemTemp.createTemp('progress-size-'),
  );
  tearDown(() => dir.delete(recursive: true));

  test(
    'solid tiles share storage across positions, edits and reopening',
    () async {
      final doc = Sketch(width: 1024, height: 1024);
      var history = ProgressRecording(dir);
      await history.open(doc);
      final colors = [
        for (var i = 0; i < 10; i++) i.isEven ? 0xff225588 : 0xfff0cc99,
      ];
      for (var i = 0; i < colors.length; i++) {
        doc.color = colors[i];
        expect(await doc.fillAt(1, 1, gap: 0), isTrue);
        history.capture(doc);
        await history.drained;
        if (i == 4) {
          history = ProgressRecording(dir);
          await history.open(doc);
        }
      }
      final reopened = ProgressRecording(dir);
      await reopened.openForReplay();
      expect(reopened.bytes, history.bytes);
      expect(reopened.count, 11);
      for (var i = 0; i < colors.length; i++) {
        final step = await reopened.frame(i + 1);
        expect(step.read(0, 0), colors[i]);
        expect(step.read(1023, 1023), colors[i]);
      }
      final files = dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.z'));
      print('11 steps: ${reopened.bytes} bytes, ${files.length} pixel files');
      expect(files.length, 2);
    },
  );

  test(
    'individual brush edits retain exact pixels and size after reopen',
    () async {
      final doc = Sketch(width: 1024, height: 1024)
        ..tool = DrawingTool.pen
        ..size = 26;
      final r = ProgressRecording(dir);
      await r.open(doc);
      final pixels = <int>[];
      for (var i = 0; i < 64; i++) {
        final x = 64 + (i % 8) * 128, y = 64 + (i ~/ 8) * 128;
        doc
          ..color = 0xff432300 + i
          ..start(Offset(x.toDouble(), y.toDouble()), 1, 0, 0)
          ..finish();
        pixels.add(doc.read(x, y));
        r.capture(doc);
      }
      await r.drained;
      final replay = ProgressRecording(dir);
      await replay.openForReplay();
      expect(replay.bytes, r.bytes);
      expect(replay.count, 65);
      print('65 brush steps: ${r.bytes} bytes');
      for (var i = 0; i < 64; i++) {
        final frame = await replay.frame(i + 1);
        expect(frame.read(64 + (i % 8) * 128, 64 + (i ~/ 8) * 128), pixels[i]);
        if (i < 63)
          expect(
            frame.read(64 + ((i + 1) % 8) * 128, 64 + ((i + 1) ~/ 8) * 128),
            0,
          );
      }
    },
  );

  test(
    '100 MB warns without sampling, dismissal lasts until the size doubles',
    () async {
      final doc = Sketch(width: 32, height: 32);
      final first = ProgressRecording(dir);
      await first.open(doc);
      await first.drained;
      final file = File('${dir.path}/current.tiles/test.photo');
      Future<void> size(int n) async {
        final handle = await file.open(mode: FileMode.write);
        await handle.truncate(n - first.bytes);
        await handle.close();
      }

      Future<ProgressRecording> open() async {
        final r = ProgressRecording(dir);
        await r.open(doc);
        return r;
      }

      await size(99999999);
      expect((await open()).warning.value, isFalse);
      await size(100000000);
      final history = await open();
      expect(history.warning.value, isTrue);
      expect(history.unlimited, isTrue);
      await history.dismissWarning();
      expect((await open()).warning.value, isFalse);
      await size(199999999);
      final resumed = await open();
      expect(resumed.warning.value, isFalse);
      for (var i = 0; i < 5; i++) {
        resumed.capture(doc);
      }
      await resumed.drained;
      expect(resumed.count, 6);
      expect(resumed.warning.value, isTrue);
      expect(resumed.sampled, isFalse);
    },
  );

  test('drawing settings override defaults and pause without deleting existing steps', () async {
    final folder = Directory('${dir.path}/art/sketch.bin.progress');
    final doc = Sketch(width: 32, height: 32);
    await const ProgressSettings(
      limitMB: ProgressSettings.off,
      warnMB: 250,
    ).save(dir);
    final r = ProgressRecording(folder, settingsRoot: dir);
    await r.open(doc);
    r.capture(doc);
    await r.drained;
    expect(r.count, 0);
    expect(r.warnMB, 250);
    await r.configure(const ProgressSettings(limitMB: 50));
    r.bytes = 49999999;
    r.capture(doc);
    r.capture(doc);
    await r.drained;
    expect(r.atLimit, isTrue);
    expect(r.warning.value, isTrue);
    expect(r.count, 1);
    expect((await r.frame(0)).width, 32);
    await r.configure(const ProgressSettings(limitMB: 0, warnMB: 100));
    r.capture(doc);
    await r.drained;
    final check = ProgressRecording(folder, settingsRoot: dir);
    await check.open(doc);
    expect(check.count, 2);
    expect(check.warnMB, 100);
    expect(check.paused, isFalse);
    await check.configure(const ProgressSettings());
    expect(check.disabled, isTrue);
    expect(check.count, 2);
    expect((await check.frame(1)).height, 32);
  });
}
