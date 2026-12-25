import 'package:flutter/services.dart' show rootBundle;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await rootBundle.loadString('assets/brushes/android_presets.json');
  });
  for (final size in [const Size(390, 844), const Size(1180, 800)]) {
    testWidgets('Aa persists and labels compact previews at $size', (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dynamic editor = t.state(find.byType(DrawingPage));
      for (var i = 0; i < 240 && editor.brushPrefs == null; i++) {
        await view.cycle();
      }
      final prefs = editor.brushPrefs as BrushPreferences;
      final members = prefs.brushesIn(null).take(2).toList();
      prefs.categories
        ..clear()
        ..['Short'] = members.map((b) => b.id).toSet();
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      final slot = find.byKey(const ValueKey('tip-button-category:Short'));
      final cell = find.byKey(ValueKey('group-tip-${members.last.id}'));
      final label = find.descendant(
        of: cell,
        matching: find.text(members.last.name),
      );
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(slot);
      if (find.byType(TipGroupPicker).evaluate().isEmpty) await tap(slot);
      final bounds = t.getRect(cell);
      expect(label, findsNothing);
      for (final enabled in [true, false]) {
        await tap(find.byTooltip('Open tip library'));
        await tap(find.byTooltip('Show tip names'));
        if (enabled)
          await tap(find.byKey(ValueKey('expanded-Short-${members.last.id}')));
        await tap(find.byTooltip('Collapse library'));
        expect(t.getRect(cell), bounds);
        expect(label, enabled ? findsOneWidget : findsNothing);
        await tap(slot);
        await tap(slot);
        expect(label, enabled ? findsOneWidget : findsNothing);
        expect(
          t
              .widget<ListView>(find.byKey(const ValueKey('brush-shortcuts')))
              .controller!
              .offset,
          0,
        );
        var done = false;
        prefs.drained.then((_) => done = true);
        for (var n = 0; !done && n < 240; n++) {
          await view.cycle();
        }
        expect(done, isTrue);
        expect(
          jsonDecode(prefs.file.readAsStringSync())['showTipNames'],
          enabled,
        );
      }
      await view.close();
    });
    testWidgets('expanded selection reveals its lazy dock slot at $size', (
      t,
    ) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dynamic editor = t.state(find.byType(DrawingPage));
      for (var i = 0; i < 340 && editor.brushPrefs == null; i++) {
        await view.cycle();
      }
      final prefs = editor.brushPrefs as BrushPreferences;
      final members = prefs.brushesIn(null).take(42).toList();
      prefs.categories.clear();
      for (var i = 0; i < 36; i++) {
        prefs.categories['Study $i'] = {members[i].id};
      }
      final group = prefs.installCollection((
        brushes: members.take(2).toList(),
        group: 'Imported',
      ));
      final tips = prefs.categories[group]!.toList();
      prefs.categories['Unpinned'] = {members[38].id};
      prefs.hiddenDockCategories.add('Unpinned');
      final order = prefs.toolbarGroups.keys.toList();
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      final picker = find.byType(TipGroupPicker);
      final strip = find.byKey(const ValueKey('brush-shortcuts'));
      final slot = find.byKey(ValueKey('tip-button-category:$group'));
      final first = find.byKey(const ValueKey('tip-button-category:Study 0'));
      Finder tile(String name, String id) =>
          find.byKey(ValueKey('expanded-$name-$id'));
      ScrollController dock() => t.widget<ListView>(strip).controller!;
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      void visible(Finder f, String id) {
        final rect = t.getRect(f);
        final viewport = t.getRect(strip);
        expect(viewport.intersect(rect), rect);
        expect(
          t.getCenter(find.bySemanticsIdentifier('editor-current-tip')),
          rect.center,
        );
        expect(editor.doc.activeBrush.id, id);
        expect(editor.doc.undoCount, 0);
      }

      expect(
        t.widget<ListView>(strip).scrollDirection,
        size.width > size.height ? Axis.vertical : Axis.horizontal,
      );
      await tap(first);
      if (picker.evaluate().isEmpty) await tap(first);
      await tap(find.byTooltip('Open tip library'));
      final state = t.state(picker);
      final rows = t
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .scrollController!;
      rows.jumpTo(
        36 *
                t
                    .widget<ReorderableListView>(
                      find.byType(ReorderableListView),
                    )
                    .itemExtent! +
            rows.offset,
      );
      await t.pumpAndSettle();
      final chosen = tile(group, tips.last);
      await t.ensureVisible(chosen);
      await t.pumpAndSettle();
      final rowOffset = rows.offset;
      expect(slot, findsNothing);
      final before = dock().offset;
      await t.tap(chosen);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      final midway = dock().offset;
      await t.pumpAndSettle();
      expect(midway, greaterThan(before));
      expect(midway, lessThan(dock().offset));
      visible(slot, tips.last);
      expect(rows.offset, rowOffset);
      expect(t.state(picker), same(state));
      expect(prefs.categoryDefaults[group], tips.last);
      final end = dock().offset;
      await tap(tile(group, tips.first));
      expect(dock().offset, end);
      visible(slot, tips.first);

      final hidden = tile('Unpinned', members[38].id);
      await Scrollable.ensureVisible(t.element(hidden), alignment: .75);
      await t.pumpAndSettle();
      await t.tap(hidden);
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      await tap(chosen);
      visible(slot, tips.last);
      await tap(hidden);
      visible(
        find.byKey(ValueKey('tip-button-${members[38].id}')),
        members[38].id,
      );
      expect(prefs.toolbarGroups.keys, orderedEquals(order));
      await tap(chosen);
      await t.binding.setSurfaceSize(size.flipped);
      await t.pumpAndSettle();
      visible(slot, tips.last);
      await tap(find.byTooltip('Collapse library'));
      expect(find.byTooltip('Open tip library'), findsOneWidget);
      await tap(slot);
      expect(picker, findsNothing);
      final direction =
          t.widget<ListView>(strip).scrollDirection == Axis.horizontal
          ? const Offset(1, 0)
          : const Offset(0, 1);
      final drag = await t.startGesture(t.getCenter(slot));
      await drag.moveBy(direction * 30);
      await t.pump(const Duration(milliseconds: 30));
      await drag.moveBy(direction * 180);
      await t.pump(const Duration(milliseconds: 100));
      await drag.up();
      await t.pumpAndSettle();
      final manual = dock().offset;
      expect(manual, lessThan(dock().position.maxScrollExtent - 100));
      await t.binding.setSurfaceSize(Size(size.height - 10, size.width));
      await t.pumpAndSettle();
      expect(dock().offset, closeTo(manual, 1));
      expect(picker, findsNothing);
      expect(editor.doc.undoCount, 0);
      await view.close();
    });
  }
}
