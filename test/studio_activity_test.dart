import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';

import 'package:ink_lab/studio_activity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'totals persist separately per year and preserve last-use order',
    () async {
      final root = await Directory.systemTemp.createTemp('usage');
      addTearDown(() => root.delete(recursive: true));
      final stats = await StudioActivity.open(root);
      stats.record(['draw:a', 'tool:Brush'], at: DateTime(2024));
      stats.record(['draw:b', 'tool:Brush'], at: DateTime(2025));
      stats.record(['draw:a', 'tool:Brush'], at: DateTime(2025));
      await stats.drained;
      final saved = await StudioActivity.read(stats.file);
      expect(saved.totals(2024)['tool:Brush'], 1);
      expect(saved.totals(2025)['tool:Brush'], 2);
      expect(saved.totals().keys, ['draw:b', 'draw:a', 'tool:Brush']);
      expect(saved.totals()['draw:a'], 2);
    },
  );

  test(
    'Recent and Most used maintain independent drawing and erasing orders',
    () async {
      final root = Directory.systemTemp.createTempSync('usage');
      addTearDown(() => root.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(root);
      final a = prefs.brushes.first;
      final b = prefs.brushes[1];
      for (final tip in [a, a, b]) {
        prefs.activity.record([tipKey(tip, false)]);
      }
      prefs.activity.record([tipKey(b, true)]);
      await prefs.drained;
      final opened = await BrushPreferences.load(root);
      expect(opened.groupRows()['\u0000popular'], orderedEquals([a.id, b.id]));
      expect(opened.groupRows()['\u0000recent'], orderedEquals([b.id, a.id]));
      expect(opened.groupRows(erasing: true)['\u0000popular'], [b.id]);
    },
  );
}
