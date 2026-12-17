import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_configurations.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Glass finishes survive sharing, independent copies, reset and reopening',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(dir);
      final tip = prefs.brushes.firstWhere(
        (b) => b.id == 'experimental-glass-v1',
      );
      final original = tip.preferences();
      final marks = <int>{};
      for (final recipe in configurations(tip).values) {
        tip.restore({...original, ...recipe});
        final copy = decodeBrushFile(encodeBrushFile([tip])).brushes.single;
        expect(copy.finish!.fields, tip.finish!.fields);
        final doc = Sketch(width: 128, height: 128)
          ..tool = DrawingTool.pen
          ..libraryBrush = copy
          ..size = 64;
        doc.start(const Offset(64, 64), 1, 0, 0);
        expect(doc.finish(), isTrue);
        marks.add(Object.hashAll(doc.tiles.expand((t) => t)));
      }
      expect(marks, hasLength(5));
      tip.restore({...original, ...configurations(tip)['Water']!});
      final custom = prefs.create('My drop', tip);
      tip.reset();
      expect(tip.preferences(), original);
      expect(custom.finish!.tint, isNotNull);
      await prefs.save();
      final restored = await BrushPreferences.load(dir);
      expect(
        restored.brushes.firstWhere((b) => b.id == custom.id).finish!.fields,
        custom.finish!.fields,
      );
      expect(
        restored.brushes
            .firstWhere((b) => b.id == 'experimental-liquid-glass-v1')
            .finish,
        isNull,
      );
    },
  );
  testWidgets(
    'Pencil can borrow a graphite style and return without changing its sibling',
    (tester) async {
      final stock = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final prefs = BrushPreferences(File('unused'), stock);
      final pencil = stock.singleWhere((b) => b.id == 'pencil-v1');
      final graphite = stock.singleWhere((b) => b.id == 'jetpack-graphite-v1');
      final factory = graphite.preferences();
      graphite.size = 123;
      final original = pencil.preferences();
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final done = tuneLibraryBrush(
        tester.element(find.byType(Scaffold)),
        pencil,
        true,
        (_) {},
        () {},
        library: prefs,
      );
      await tester.pumpAndSettle();
      final variant = find.widgetWithText(ChoiceChip, graphite.name);
      await tester.ensureVisible(variant);
      await tester.pumpAndSettle();
      await tester.tap(variant);
      await tester.pumpAndSettle();
      expect(pencil.preferences(), factory);
      expect(graphite.size, 123);
      final base = find.widgetWithText(ChoiceChip, pencil.name);
      await tester.ensureVisible(base);
      await tester.pumpAndSettle();
      await tester.tap(base);
      await tester.pumpAndSettle();
      expect(pencil.preferences(), original);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await done, false);
    },
  );

  testWidgets('Pencil recipe animates size and saves independently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 830);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stock = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
    final prefs = BrushPreferences(File('unused'), stock);
    final pencil = stock.firstWhere((b) => b.id == 'pencil-v1');
    final original = pencil.preferences();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final done = tuneLibraryBrush(
      tester.element(find.byType(Scaffold)),
      pencil,
      true,
      (_) {},
      () {},
      library: prefs,
    );
    await tester.pumpAndSettle();
    final slider = find.byType(Slider).first;
    double value() => tester.widget<Slider>(slider).value;
    final start = value();
    await tester.tap(find.text('Sketch'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));
    final middle = value();
    await tester.pumpAndSettle();
    expect(middle, greaterThan(start));
    expect(middle, lessThan(value()));
    await tester.tap(find.text('Save as new tip'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Field notes');
    await tester.pump();
    await tester.tap(find.text('Save copy'));
    await tester.pumpAndSettle();
    expect(await done, isTrue);
    expect(pencil.preferences(), original);
    expect(prefs.brushes.last.name, 'Field notes');
    expect(prefs.brushes.last.size, 14);
  });
}
