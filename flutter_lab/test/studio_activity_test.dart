import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/studio_activity.dart';

void main() {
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

  testWidgets('Most used shows drawing strokes separately from erases', (
    t,
  ) async {
    final root = Directory.systemTemp.createTempSync('usage');
    addTearDown(() => root.deleteSync(recursive: true));
    final prefs = (await t.runAsync(() async {
      final p = await BrushPreferences.load(root);
      for (final tip in [InkNib.direct, InkNib.direct, InkNib.chisel]) {
        p.activity.record([tipKey(tip, false)]);
      }
      p.activity.record([tipKey(DrawingTool.eraser, true)]);
      await p.drained;
      return p;
    }))!;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushShelf(
            active: null,
            library: prefs,
            builtIns: penNibLabels,
            position: TipChooserPosition('/most'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('2 strokes'), findsOneWidget);
    expect(find.text('1 stroke'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Direct round')).dy,
      lessThan(t.getTopLeft(find.text('Chisel')).dy),
    );
    await t.ensureVisible(find.text('Recent'));
    await t.pumpAndSettle();
    await t.tap(find.text('Recent'));
    await t.pumpAndSettle();
    expect(
      t.getTopLeft(find.text('Chisel')).dy,
      lessThan(t.getTopLeft(find.text('Direct round')).dy),
    );
    await t.tap(find.text('Library'));
    await t.pumpAndSettle();
    expect(find.text('Chisel'), findsOneWidget);
  });
}
