// flutter test tool/graphite_benchmark_test.dart -r expanded
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test('tilted graphite over alternating colors', () {
    // Final frame checksums from cf2521fa. Keep the two-sample cadence,
    // but run whole paths even when the on-device time limit would expire.
    const expected = {
      InkNib.tiltShading: {
        16: 3395808728,
        96: 3357969262,
        512: 1155499580,
        65536: 4187013120,
      },
      null: {
        16: 3059798763,
        96: 1189853566,
        512: 3609055403,
        65536: 4187013120,
      },
    };
    for (final nib in [InkNib.tiltShading, null]) {
      var warmingUp = true;
      for (final size in [16, ...expected[nib]!.keys]) {
        final doc = Sketch(width: 1024, height: 768)
          ..retainLastStroke = true
          ..tool = nib == null ? DrawingTool.pencil : DrawingTool.pen
          ..nib = nib ?? InkNib.pressure
          ..size = size.toDouble();
        final times = <int>[];
        for (var pass = 0; pass < 5; pass++) {
          doc.color = pass.isEven ? 0xff225a91 : 0xffb93647;
          final clock = Stopwatch();
          for (var i = 0; i < 24; i++) {
            final phase = 2 * math.pi * i / 23;
            final point = Offset(
              512 - 400 * math.cos(phase),
              384 + 190 * math.sin(phase * 2),
            );
            final pressure = .2 + .45 * math.cos(phase / 2).abs();
            clock.start();
            if (i == 0) {
              doc.start(point, pressure, 1.2, phase);
            } else {
              doc.extend(point, pressure, 1.2, phase);
            }
            if (i == 23) doc.finish();
            clock.stop();
            if (i.isOdd) {
              if (pass > 0) times.add(clock.elapsedMicroseconds);
              clock.reset();
            }
          }
        }
        times.sort();
        var hash = 0;
        for (var y = 0; y < doc.height; y++) {
          for (var x = 0; x < doc.width; x++) {
            hash = (hash * 31 + doc.read(x, y)) & 0xffffffff;
          }
        }
        expect(hash, expected[nib]![size]);
        if (warmingUp) {
          warmingUp = false;
          continue;
        }
        final name = nib?.name ?? 'sketch-pencil';
        print('$name $size median=${times[24]} p95=${times[45]} us hash=$hash');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
