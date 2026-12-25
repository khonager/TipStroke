import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';

import 'shape_rows_test.dart'
    show shapeFixture, surface, sampleStroke, matchPixels;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Stopwatch covers start, ordered pressure samples and finish. Undo and
  // pixel comparison are outside it. Raw times are in microseconds.
  const enabled = bool.fromEnvironment('TIPSTROKE_ROW_BENCH');
  test(
    'timed full-resolution dry strokes alternate Sliced and Row cache',
    () async {
      for (final edge in [61, 509]) {
        final tip = await shapeFixture(edge);
        final options = [
          surface(tip, InkMode.sliced),
          surface(tip, InkMode.throughput),
        ];
        for (final size in [16, 96, 512, 1024, 4096, 65536]) {
          final times = [<int>[], <int>[]];
          for (int i = 0; i < 9; i++) {
            for (int j = 0; j < 2; j++) {
              final k = (i + j) % 2;
              final s = options[k];
              final watch = Stopwatch()..start();
              sampleStroke(s, size);
              watch.stop();
              if (i >= 2) times[k].add(watch.elapsedMicroseconds);
            }
            if (i == 2 || i == 8) matchPixels(options[0], options[1]);
            for (final s in options) s.undo();
          }
          for (final a in times) a.sort();
          print(
            'SPEED $edge $size ${times[0][3]} ${times[1][3]} ${(100 * (1 - times[1][3] / times[0][3])).toStringAsFixed(1)}% $times',
          );
        }
      }
    },
    skip: !enabled,
    timeout: Timeout(Duration(minutes: 4)),
  );
}
