import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test('open a recording with 2000 frames and 2000 tile files', () async {
    final directory = Directory.systemTemp.createTempSync('recording-open');
    addTearDown(() => directory.deleteSync(recursive: true));
    final tiles = Directory('${directory.path}/current.tiles')..createSync();
    for (var i = 0; i < 2000; i++) {
      File(
        '${directory.path}/frame-${i.toString().padLeft(6, "0")}.json',
      ).writeAsStringSync('{"width":128,"height":128}');
      File('${tiles.path}/$i.z').writeAsBytesSync([42]);
    }
    final times = <int>[];
    for (var i = 0; i < 6; i++) {
      final recorder = ProgressRecording(directory);
      final clock = Stopwatch()..start();
      await recorder.open(Sketch(width: 128, height: 128));
      if (i > 0) times.add(clock.elapsedMicroseconds);
      expect(recorder.count, 2000);
      expect(recorder.bytes, 54000);
    }
    times.sort();
    print('Recording open median: ${times[2]} us');
  });
}
