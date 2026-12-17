import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_lab_render.dart';
import 'package:ink_lab/brush_performance.dart';
import 'package:ink_lab/brush_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Jetpack Soft alternatives retain the factory pressure ramp', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = await BrushPreferences.load(dir);
    final tip = BrushProbe.library(
      prefs.brushes.firstWhere((b) => b.id == 'jetpack-soft-v1'),
    );
    for (final size in [16.0, 96.0, 512.0, 65536.0]) {
      List<int>? original;
      for (final mode in LabMode.values) {
        final pad = LabPad(tip, mode, size, 0xff152647);
        await pad.prepare();
        final curve = labCurve();
        for (int i = 0; i < curve.length; i += 2) {
          await pad.paint(curve.getRange(i, i + 2));
        }
        final image = await pad.snapshot();
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        pad.dispose();
        expect(bytes.any((v) => v > 0), isTrue);
        original ??= bytes;
        var worst = 0, count = 0;
        for (var i = 0; i < bytes.length; i++) {
          final d = (original[i] - bytes[i]).abs();
          if (d > worst) worst = d;
          if (d > 0) count++;
        }
        print('$mode $size max $worst channels $count');
        expect(worst, lessThanOrEqualTo(mode == LabMode.shader ? 2 : 0));
      }
    }
  });
}
