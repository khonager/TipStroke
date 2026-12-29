import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('soft dabs over alternating colors', () async {
    final factory = await BrushPreferences(File('none'), []).factoryShelf();
    // Continuous airbrush sweeps plus the original Soft Ink particle baseline.
    const expected = {
      'airbrush-v1': {96: 558429316, 512: 2874545650},
      'hard-airbrush-v1': {96: 3666389298, 512: 2335867134},
      'experimental-vellum-v1': {96: 2522185226, 512: 1176346096},
      'jetpack-soft-v1': {96: 1749819162, 512: 1662987295},
    };
    for (final id in expected.keys) {
      final brush = factory.brushes.singleWhere((b) => b.id == id);
      var warmup = true;
      const repeat96 = bool.fromEnvironment('REPEAT_96');
      for (final size in [
        96,
        if (repeat96) ...[96, 96, 96] else ...expected[id]!.keys,
      ]) {
        final doc = Sketch(width: 1024, height: 768)
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = size.toDouble();
        final times = <int>[];
        for (var pass = 0; pass < 4; pass++) {
          doc.color = pass.isEven ? 0xff225a91 : 0xffb93647;
          final clock = Stopwatch();
          for (var i = 0; i < 24; i++) {
            final phase = 2 * math.pi * i / 23;
            final p = Offset(
              512 - 400 * math.cos(phase),
              384 + 190 * math.sin(phase * 2),
            );
            clock.start();
            if (i == 0) {
              doc.start(p, 1, 0, phase);
            } else {
              doc.extend(p, 1, 0, phase);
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
        for (var y = 0; y < 768; y++) {
          for (var x = 0; x < 1024; x++) {
            hash = (hash * 31 + doc.read(x, y)) & 0xffffffff;
          }
        }
        expect(hash, expected[id]![size]);
        if (warmup) {
          warmup = false;
          continue;
        }
        print('$id $size median=${times[18]} p95=${times[34]} hash=$hash');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
