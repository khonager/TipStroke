import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_source.dart';

void main() {
  test(
    'measure caller time when a textured library saves a brush adjustment',
    () async {
      final dir = Directory.systemTemp.createTempSync('tipstroke-brush-save');
      addTearDown(() => dir.deleteSync(recursive: true));
      final brushes = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final base = brushes.firstWhere((b) => b.dynamics != null);
      final data = Uint8List.fromList(List.generate(128 * 128, (i) => i % 256));
      final texture = (width: 128, height: 128, coverage: data);
      for (var i = 0; i < 24; i++) {
        final brush = prefs.create('Texture $i', base);
        setBrushSource(brush, texture, grain: false);
        setBrushSource(brush, texture, grain: true);
      }
      await prefs.save();
      final times = <int>[];
      for (var i = 0; i < 15; i++) {
        base.size = 10.0 + i;
        final timer = Stopwatch()..start();
        final pending = prefs.save();
        times.add(timer.elapsedMicroseconds);
        await pending;
      }
      times.sort();
      print(
        '24 textured brushes, caller time per save: median ${times[7]} µs, max ${times.last} µs',
      );
      expect(await prefs.file.length(), greaterThan(1024 * 1024));
    },
  );
}
