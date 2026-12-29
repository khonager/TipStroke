import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';

import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const section = BrushPreferences.experimentalSection;

  test(
    'experimental marks are distinct, portable and independent of user groups',
    () async {
      final path = Directory.systemTemp.createTempSync('tip-experiment');
      addTearDown(() => path.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(path);
      final tips = prefs.brushesIn(section);
      final bundled = decodeBrushFile(
        await File('assets/brushes/Experimental.tipbrushpack').readAsBytes(),
      );
      expect(tips.map((b) => b.id), bundled.brushes.map((b) => b.id));
      final names = tips.map((b) => b.name);
      expect(names, containsAll(['Fur', 'Fire']));
      for (final name in ['Blood', 'Sweat', 'Urine', 'Semen']) {
        expect(names, isNot(contains(name)));
      }
      expect(
        tips.map((b) => b.style).toSet(),
        TipStyle.values.toSet()..removeAll([TipStyle.bubble, TipStyle.pixel]),
      );
      expect(prefs.custom, isEmpty);
      final marks = <int>{};
      for (final brush in tips) {
        expect(
          prefs.categories['Jetpack Ink'] ?? {},
          isNot(contains(brush.id)),
        );
        final doc = Sketch(width: 192, height: 128)
          ..tool = DrawingTool.pen
          ..size = brush.size
          ..libraryBrush = brush;
        doc.start(const Offset(40, 64), .25, 0, .4);
        doc.extend(const Offset(150, 64), 1, .9, .4);
        doc.finish();
        final pixels = doc.tiles.expand((tile) => tile);
        expect(pixels.any((p) => p != 0), isTrue, reason: brush.name);
        marks.add(Object.hashAll(pixels));
      }
      expect(marks, hasLength(tips.length));
      final pack = decodeBrushFile(
        encodeBrushFile(tips, group: 'Experimental'),
      );
      expect(pack.brushes.map((b) => b.id), tips.map((b) => b.id));
      prefs.category('Experimental');
      prefs.categories['Experimental']!.add('ink-v1');
      tips.last.size = 93;
      expect(prefs.moveInShelf(section, tips.last.id, tips.first.id), isTrue);
      await prefs.save();
      final restored = await BrushPreferences.load(path);
      expect(restored.experimentalLabel, 'Experimental (built-in)');
      expect(restored.brushesIn(section).first.id, tips.last.id);
      expect(restored.brushesIn(section).first.size, 93);
      expect(restored.categories['Experimental'], {'ink-v1'});
      expect(
        (await restored.factoryShelf()).brushesIn(section).last.size,
        tips.last.source['size'],
      );
    },
  );

  test(
    'Experimental contains only experimental tips and starts unpinned',
    () async {
      final shelf = await BrushPreferences(File('unused'), []).factoryShelf();
      const group = '\u0000experimental';
      final ids = shelf.groupRows()[group]!;
      expect(shelf.toolbarGroups, isNot(contains(group)));
      final names = shelf.brushes
          .where((b) => ids.contains(b.id))
          .map((b) => b.name);
      expect(names, contains('Needle Flex'));
      expect(names, isNot(contains('Round')));
      expect(ids, unorderedEquals(shelf.brushesIn(section).map((b) => b.id)));
    },
  );
}
