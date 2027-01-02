import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/tip_search.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Separate identical names by membership, origin and stable ID', () async {
    final root = Directory.systemTemp.createTempSync('search');
    addTearDown(() => root.deleteSync(recursive: true));
    final prefs = await BrushPreferences.load(root);
    final ink = prefs.brushes.firstWhere((b) => b.id == 'ink-v1').package();
    final tips = List.generate(
      1000,
      (i) => LibraryBrush.fromPackage({
        ...ink,
        'id': 'test-$i',
        'name': 'River',
        'importedSet': 'Original set',
      }),
    );
    prefs.categories['Summer'] = {for (final b in tips.take(500)) b.id};
    prefs.categories['Ocean'] = {'test-1', 'test-501'};
    final timer = Stopwatch()..start();
    final index = TipSearch(prefs, tips);
    final build = timer.elapsedMicroseconds;
    timer.reset();
    for (var i = 0; i < 100; i++) {
      expect(index.matches('riVEr  ocean summer original'), ['test-1']);
    }
    print(
      'Search 1000 labels: build $build us, 100 filters ${timer.elapsedMicroseconds} us',
    );
    expect(
      index.labels['test-1'],
      contains('Summer / Ocean · Pack: Original set'),
    );
    expect(index.labels['test-501'], endsWith('#test-501'));
    expect(index.matches('Ungrouped').length, 499);
    prefs.renameCategory('Summer', 'Winter');
    final refreshed = TipSearch(prefs, tips);
    expect(refreshed.matches('summer'), isEmpty);
    expect(refreshed.matches('winter ocean'), ['test-1']);
    expect(tips.first.source['importedSet'], 'Original set');
  });
}
