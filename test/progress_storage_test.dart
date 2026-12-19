import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';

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
}
