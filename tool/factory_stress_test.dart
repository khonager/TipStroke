// flutter test tool/factory_stress_test.dart -r expanded
// Set TIPSTROKE_CSV to write a machine-readable report.
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_performance.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/studio_activity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('full factory brush stress sweep', () async {
    final factory = await BrushPreferences(File('unused'), []).factoryShelf();
    final path = Platform.environment['TIPSTROKE_CSV'];
    final output = path == null ? null : File(path).openWrite();
    if (output != null) addTearDown(output.close);
    output?.writeln(
      'Brush,ID,Diameter_px,Curve_p95_ms,Sweep_p95_ms,Peak_ms,Curve_frames,Sweep_frames,Side_p95_ms,Side_frames',
    );
    String time(double ms) => ms.isNaN
        ? 'no mark'
        : ms.isInfinite
        ? 'timeout'
        : ms.toStringAsFixed(3);
    for (final probe in [
      BrushProbe.builtIn('Sketch pencil', null),
      for (final entry in penNibLabels.entries)
        BrushProbe.builtIn(entry.value, entry.key),
      for (final tip in factory.brushes)
        BrushProbe.library(tip, pixel: factory.pixelTool(tip)),
    ]) {
      for (final diameter in probe.sizes) {
        final row = await compute(measureBrush, (
          probe: probe,
          diameter: diameter,
        ));
        final name = probe.name.replaceAll('"', '""');
        final values = [
          '"$name"',
          probe.id,
          diameter,
          time(row.curve),
          time(row.sweep),
          row.peak > 0 && row.worst >= 0 ? time(row.peak) : '',
          row.curveFrames,
          row.sweepFrames,
          row.side == null ? '' : time(row.side!),
          row.side == null ? '' : row.sideFrames,
        ].join(',');
        print(values);
        output?.writeln(values);
      }
      await output?.flush();
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}
