import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'origins survive edits, copies, undo and reopen without changing packages',
    () async {
      final dir = Directory.systemTemp.createTempSync('origin-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final p = await BrushPreferences.load(dir);
      final stock = p.brushesIn(null).firstWhere((b) => p.pixelTool(b) == null);
      final imported = p.importFile(encodeBrushFile([stock])).single;
      final mine = p.create('Imported', imported);
      expect(p.originOf(stock.id), TipOrigin.stock);
      expect(p.originOf(imported.id), TipOrigin.imported);
      expect(p.originOf(mine.id), TipOrigin.mine);
      final undo = p.removeTips({imported.id});
      expect(undo(), isTrue);
      imported.size = 17;
      final bytes = encodeBrushFile([imported]);
      p.originMarks = true;
      p.hiddenOrigins.addAll([TipOrigin.stock, TipOrigin.mine]);
      await p.save();
      final q = await BrushPreferences.load(dir);
      expect(q.originMarks, isTrue);
      expect(q.originVisible(stock.id), isFalse);
      expect(q.originVisible(mine.id), isFalse);
      expect(q.originVisible(imported.id), isTrue);
      expect(q.originOf(imported.id), TipOrigin.imported);
      expect(
        encodeBrushFile([q.brushes.firstWhere((b) => b.id == imported.id)]),
        bytes,
      );
      final previous = jsonDecode(p.file.readAsStringSync()) as Map;
      previous.remove('importedIds');
      p.file.writeAsStringSync(jsonEncode(previous));
      final legacy = await BrushPreferences.load(dir);
      expect(legacy.originOf(imported.id), TipOrigin.unknown);
      expect(legacy.originOf(mine.id), TipOrigin.mine);
      expect(legacy.originVisible(imported.id), isTrue);
    },
  );
  for (final size in [const Size(390, 844), const Size(1180, 800)]) {
    testWidgets(
      'origin popup filters the full library independently at $size',
      (t) async {
        final view = CanvasSnapshot(t);
        await view.open(Sketch(width: 256, height: 256));
        final dynamic editor = t.state(find.byType(DrawingPage));
        for (var i = 0; i < 240 && editor.brushPrefs == null; i++) {
          await view.cycle();
        }
        final p = editor.brushPrefs as BrushPreferences;
        final stock = p
            .brushesIn(null)
            .firstWhere((b) => p.pixelTool(b) == null);
        final other = p.importFile(encodeBrushFile([stock])).single;
        final mine = p.create('New tip', other);
        p.categories
          ..clear()
          ..['Short'] = {stock.id, other.id, mine.id};
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.tap(f);
          await t.pumpAndSettle();
        }

        final slot = find.byKey(const ValueKey('tip-button-category:Short'));
        await tap(slot);
        if (find.byType(TipGroupPicker).evaluate().isEmpty) await tap(slot);
        await tap(find.byTooltip('Open tip library'));
        final filter = find.byTooltip('Filter by origin');
        await tap(filter);
        await tap(find.text('Show origin marks'));
        expect(p.originMarks, isTrue);
        await tap(find.byKey(const ValueKey('origin-stock')));
        expect(
          find.byKey(ValueKey('expanded-Short-${stock.id}')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey('expanded-Short-${other.id}')),
          findsOneWidget,
        );
        await tap(find.byKey(const ValueKey('origin-imported')));
        await tap(find.byKey(const ValueKey('origin-mine')));
        await tap(filter);
        await tap(find.text('No tips match · Show all'));
        expect(p.hiddenOrigins, isEmpty);
        expect(p.categories['Short']!.toList(), [stock.id, other.id, mine.id]);
        await tap(find.byTooltip('Collapse library'));
        await view.cycle();
      },
    );
  }
}
