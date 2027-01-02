import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';

import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/starter_tip_groups.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'starter groups cover every factory tip once and stay editable',
    () async {
      final dir = Directory.systemTemp.createTempSync('starter-groups');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(dir);
      expect(prefs.categories.keys, orderedEquals(starterTipGroups.keys));
      expect(
        prefs.categories.values.expand((ids) => ids),
        unorderedEquals(prefs.brushes.map((b) => b.id)),
      );
      prefs.categories.remove('Digital');
      prefs.renameCategory('Airbrushes', 'Soft');
      prefs.categories['Soft']!.remove('airbrush-v1');
      prefs.addStarterGroup('Manga');
      prefs.hiddenDockCategories.add('Soft');
      await prefs.save();
      final restored = await BrushPreferences.load(dir);
      expect(restored.categories.keys, isNot(contains('Airbrushes')));
      expect(restored.categories.keys, isNot(contains('Digital')));
      expect(restored.categories['Soft'], isNot(contains('airbrush-v1')));
      expect(restored.categories['Manga 2'], restored.categories['Manga']);
      expect(restored.dockCategories, isNot(contains('Soft')));
    },
  );

  test(
    'choosing a default survives renaming and reloading without reordering',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-groups');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(dir);
      final members = prefs.brushesIn(null).take(8).map((b) => b.id).toList();
      prefs.categories['Study'] = members.toSet();
      prefs.categoryDefaults['Study'] = members.last;
      prefs.renameCategory('Study', 'Sketch');
      await prefs.save();
      final restored = await BrushPreferences.load(dir);
      final visible = {for (final b in restored.brushesIn(null)) b.id: b};
      expect(restored.categoryPreview('Sketch', visible)?.id, members.last);
      expect(restored.categories['Sketch'], orderedEquals(members));
      visible.remove(members.last);
      expect(restored.categoryPreview('Sketch', visible)?.id, members.first);
    },
  );

  testWidgets('manage groups and favorites directly in the expanded library', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256));
    final dynamic editor = t.state(find.byType(DrawingPage));
    for (var i = 0; i < 120 && editor.brushPrefs == null; i++) {
      await view.cycle();
    }
    final prefs = editor.brushPrefs as BrushPreferences;
    prefs.categories.removeWhere((name, _) => name != 'Pens & Pencils');
    prefs.favorites.clear();
    await t.binding.setSurfaceSize(const Size(1280, 1000));
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    prefs.categoryDefaults['Pens & Pencils'] = 'ink-v1';
    await t.binding.setSurfaceSize(const Size(1240, 980));
    await t.pumpAndSettle();
    final ink = find.byKey(
      const ValueKey('tip-button-category:Pens & Pencils'),
    );
    final picker = find.byType(TipGroupPicker);
    final menu = find.byTooltip('Manage library');
    await tap(ink);
    if (picker.evaluate().isEmpty) await tap(ink);
    await tap(find.byTooltip('Open tip library'));
    final state = t.state(picker);
    await tap(menu);
    expect(find.text('Import tip or pack'), findsOneWidget);
    expect(find.text('Export Pens & Pencils pack'), findsOneWidget);
    await tap(find.text('Manage tips'));
    expect(find.text('Other library tools'), findsNothing);
    await tap(find.byTooltip('Create category'));
    await t.enterText(find.byType(TextFormField), 'Sketching');
    await tap(find.text('Save'));
    for (
      var i = 0;
      i < 100 &&
          t
                  .widget<IconButton>(
                    find.byWidgetPredicate(
                      (w) => w is IconButton && w.tooltip == 'Done',
                    ),
                  )
                  .onPressed ==
              null;
      i++
    ) {
      await view.cycle();
    }
    await tap(find.byTooltip('Done'));
    expect(prefs.categories.containsKey('Sketching'), isTrue);
    await tap(menu);
    await tap(find.text('Manage tips'));
    await tap(find.byTooltip('Groups for active tip'));
    final check = find.byKey(const ValueKey('include-in-Sketching'));
    await t.scrollUntilVisible(
      check,
      150,
      scrollable: find.descendant(
        of: find.byType(ReorderableListView),
        matching: find.byType(Scrollable),
      ).first,
    );
    await t.pumpAndSettle();
    await tap(check);
    await tap(find.text('Done'));
    expect(prefs.categories['Sketching'], contains('ink-v1'));
    expect(
      find.byKey(const ValueKey('tip-button-category:Sketching')),
      findsOneWidget,
    );
    await tap(find.byTooltip('Done'));
    final favorite = prefs.favorites.contains('ink-v1');
    await tap(menu);
    await tap(
      find.text(favorite ? 'Remove from favorites' : 'Add to favorites'),
    );
    expect(prefs.favorites.contains('ink-v1'), !favorite);
    await tap(find.byTooltip('Search tips'));
    await t.enterText(find.byType(TextField), 'pens & pencils Ink');
    await t.pump();
    expect(find.textContaining('Pens & Pencils · Default'), findsWidgets);
    await t.enterText(find.byType(TextField), '');
    await t.pump();
    await tap(find.byTooltip('Filter tips'));
    await tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Favorites'));
    final grid = find.byType(GridView);
    expect(
      find.descendant(of: grid, matching: find.text('Ink')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: grid, matching: find.text('Pencil')),
      findsNothing,
    );
    await t.enterText(find.byType(TextField), 'no results expected');
    await t.pumpAndSettle();
    expect(find.text('No matching tips'), findsOneWidget);
    await tap(find.byTooltip('Close search'));
    await tap(menu);
    await tap(find.text('Duplicate and edit'));
    expect(find.text('Tip Studio'), findsOneWidget);
    await tap(find.widgetWithText(FilledButton, 'Done'));
    final copy = prefs.categoryDefaults['Pens & Pencils'];
    expect(prefs.custom, contains(copy));
    expect(prefs.categories['Pens & Pencils'], contains(copy));
    expect(editor.doc.activeBrush.id, copy);
    expect(t.state(picker), same(state));
    // Search must dispatch the exact group member even for identical names.
    final source = prefs.brushes.firstWhere((tip) => tip.id == copy);
    final a = prefs.installCollection((group: 'North', brushes: [source]));
    final b = prefs.installCollection((group: 'South', brushes: [source]));
    final target = prefs.categories[b]!.single;
    expect(target, isNot(prefs.categories[a]!.single));
    await t.binding.setSurfaceSize(const Size(1180, 940));
    await t.pumpAndSettle();
    await tap(find.byTooltip('Search tips'));
    await t.enterText(find.byKey(const ValueKey('tip-library-query')), 'South');
    await t.pumpAndSettle();
    await tap(find.byKey(ValueKey('expanded-$b-$target')));
    expect(editor.doc.activeBrush.id, target);
    expect(find.text('Other library tools'), findsNothing);
    await view.close();
  });

  testWidgets(
    'toolbar pin edits are reversible and unpinned groups remain usable',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dynamic editor = t.state(find.byType(DrawingPage));
      for (var i = 0; i < 120 && editor.brushPrefs == null; i++) {
        await view.cycle();
      }
      final prefs = editor.brushPrefs as BrushPreferences;
      final oldGroups = prefs.categories.keys.toList();
      await t.binding.setSurfaceSize(const Size(1280, 1000));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final ink = find.byKey(
        const ValueKey('tip-button-category:Pens & Pencils'),
      );
      final picker = find.byType(TipGroupPicker);
      final pins = find.byTooltip('Toolbar pins');
      final expand = find.byTooltip('Open tip library');
      await tap(ink);
      if (picker.evaluate().isEmpty) await tap(ink);
      await tap(expand);
      await tap(pins);
      expect(find.byType(Dialog),findsNothing);
      expect(find.byKey(const ValueKey('expanded-Pens & Pencils-ink-v1')),findsOneWidget);
      await tap(find.text('Unpin all'));
      await tap(find.byTooltip('Cancel'));
      expect(prefs.pinnedAutomatic, isEmpty);
      expect(prefs.hiddenDockCategories, isEmpty);
      await tap(pins);
      await tap(find.text('Unpin all'));
      await tap(find.text('Apply'));
      expect(prefs.toolbarGroups, isEmpty);
      expect(prefs.dockCategories, isEmpty);
      expect(prefs.categories.keys, orderedEquals(oldGroups));
      expect(picker, findsOneWidget);
      expect(find.byTooltip('Collapse library'),findsOneWidget);
      await tap(find.byKey(const ValueKey('expanded-Pens & Pencils-ink-v1')));
      expect(picker, findsOneWidget);
      expect(prefs.categoryDefaults['Pens & Pencils'], 'ink-v1');
      await tap(pins);
      await tap(find.byKey(const ValueKey('toolbar-pin-Pens & Pencils')));
      const automatic = '\u0000experimental';
      final experimental = find.byKey(const ValueKey('toolbar-pin-$automatic'));
      await t.scrollUntilVisible(
        experimental,
        180,
        scrollable: find.descendant(
          of: find.byType(ReorderableListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await t.pumpAndSettle();
      await tap(experimental);
      await tap(find.text('Apply'));
      expect(prefs.dockCategories, ['Pens & Pencils']);
      expect(prefs.pinnedAutomatic, {automatic});
      expect(prefs.toolbarGroups.keys, ['Pens & Pencils', automatic]);
      expect(
        find.byKey(const ValueKey('tip-button-category:Pens & Pencils')),
        findsOneWidget,
      );
      await view.close();
    },
  );

  testWidgets(
    'group follows the slot, remembers pages and only dismisses on a finger tap or toggle',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dynamic editor = t.state(find.byType(DrawingPage));
      for (var i = 0; i < 100 && editor.brushPrefs == null; i++) {
        await view.cycle();
      }
      final prefs = editor.brushPrefs as BrushPreferences;
      final members = prefs.brushesIn(null).take(8).toList();
      prefs.categories['Study'] = members.map((b) => b.id).toSet();
      await t.binding.setSurfaceSize(const Size(1280, 1000));
      await t.pumpAndSettle();
      final group = find.byKey(const ValueKey('tip-button-category:Study'));
      final ink = find.byKey(
        const ValueKey('tip-button-category:Pens & Pencils'),
      );
      final picker = find.byType(TipGroupPicker);
      final pages = find.descendant(
        of: picker,
        matching: find.byType(PageView),
      );
      Finder cell(int i) => find.byKey(ValueKey('group-tip-${members[i].id}'));
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.ensureVisible(group);
      await t.pumpAndSettle();
      await tap(group);
      expect(editor.doc.activeBrush.id, members.first.id);
      expect(picker, findsNothing);
      await tap(group);
      expect(find.text('Study'), findsOneWidget);
      expect(t.getCenter(pages).dy - 22, closeTo(t.getCenter(group).dy, 1));
      expect(cell(0).hitTestable(), findsOneWidget);
      expect(cell(5).hitTestable(), findsOneWidget);
      expect(cell(6).hitTestable(), findsNothing);
      final size = t.getSize(pages);
      await t.drag(pages, const Offset(-210, 0));
      await t.pumpAndSettle();
      expect(t.getSize(pages), size);
      await tap(cell(7));
      expect(editor.doc.activeBrush.id, members[7].id);
      expect(prefs.categoryDefaults['Study'], members[7].id);
      expect(t.widget<TipGroupPicker>(picker).active, members[7].id);
      expect(
        t.getCenter(group),
        t.getCenter(find.bySemanticsIdentifier('editor-current-tip')),
      );
      final pickerState = t.state(picker);
      final panelFinder = find.byKey(t.widget<TipGroupPicker>(picker).panel);
      final originalPanel = t.getCenter(panelFinder);
      await t.tap(ink);
      await t.pump();
      expect(t.state(picker), same(pickerState));
      expect(panelFinder, findsOneWidget);
      await t.pump();
      await t.pump(const Duration(milliseconds: 35));
      final movingPanel = t.getCenter(panelFinder);
      // Graphite belongs to both groups. Only the incoming copy can respond.
      final oldTip = find.descendant(
        of: find.byKey(const ValueKey('Study')),
        matching: cell(7),
      );
      expect(oldTip, findsOneWidget);
      expect(oldTip.hitTestable(), findsNothing);
      expect(cell(7).hitTestable(), findsOneWidget);
      await t.pumpAndSettle();
      final finalPanel = t.getCenter(panelFinder);
      expect(
        movingPanel.dy,
        inInclusiveRange(
          math.min(originalPanel.dy, finalPanel.dy),
          math.max(originalPanel.dy, finalPanel.dy),
        ),
      );
      expect(movingPanel, isNot(originalPanel));
      expect(movingPanel, isNot(finalPanel));
      expect(t.widget<TipGroupPicker>(picker).name, 'Pens & Pencils');
      // Near the header the panel leaves room for the expanded title bar.
      // Its pointer still originates at the tapped slot.
      final current = t.widget<TipGroupPicker>(picker);
      expect(t.getCenter(find.byKey(current.anchor)), t.getCenter(ink));
      final panel = t.getRect(find.byKey(current.panel));
      expect(t.getCenter(ink).dy, inInclusiveRange(panel.top, panel.bottom));
      // Reverse twice before either transition finishes.
      for (final slot in [group, ink, group]) {
        await t.tap(slot);
        await t.pump();
        await t.pump();
        await t.pump(const Duration(milliseconds: 45));
        expect(t.state(picker), same(pickerState));
        expect(panelFinder, findsOneWidget);
      }
      await t.pumpAndSettle();
      expect(pages, findsOneWidget);
      expect(cell(7).hitTestable(), findsOneWidget);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.tap(ink);
      await t.pump();
      await t.pump();
      await t.pump();
      expect(t.getCenter(panelFinder), finalPanel);
      expect(pages, findsOneWidget);
      await tap(group);
      expect(cell(7).hitTestable(), findsOneWidget);
      await tap(group);
      expect(picker, findsNothing);
      await tap(group);
      expect(cell(7).hitTestable(), findsOneWidget);
      final center = t.getCenter(view.canvas);
      await t.tapAt(center, kind: PointerDeviceKind.stylus);
      await t.pump();
      expect(picker, findsOneWidget);
      final hold = await t.createGesture();
      await hold.down(center, timeStamp: const Duration(seconds: 2));
      await hold.up(timeStamp: const Duration(milliseconds: 2370));
      await t.pump();
      expect(picker, findsOneWidget);
      final finger = await t.startGesture(center);
      await finger.moveBy(const Offset(40, 0));
      await finger.moveTo(center);
      await finger.up();
      await t.pump();
      expect(picker, findsOneWidget);
      final a = await t.startGesture(center);
      final b = await t.startGesture(center + const Offset(50, 0));
      await b.up();
      await a.up();
      await t.pump();
      expect(picker, findsOneWidget);
      final beforeDismissal = editor.doc.undoToken;
      await t.tapAt(center + const Offset(70, 0));
      await t.pump();
      expect(picker, findsNothing);
      expect(editor.doc.undoToken, same(beforeDismissal));
      await view.close();
    },
  );
  test('moves preserve hidden order and defaults after reopening', () async {
    final dir = Directory.systemTemp.createTempSync('tip-moves');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = await BrushPreferences.load(dir);
    final ids = prefs.brushesIn(null).take(4).map((b) => b.id).toList();
    prefs.categories['A'] = ids.toSet();
    prefs.categories['B'] = {ids.first};
    prefs.categoryDefaults['A'] = ids.first;
    prefs.moveGroupTip('A', 'A', ids.last, before: ids[1]);
    prefs.moveGroupTip('A', 'B', ids.first);
    prefs.moveGroupTip('A', 'B', ids[2], before: ids.first);
    prefs.renameCategory('B', 'Ink set');
    await prefs.save();
    final saved = await BrushPreferences.load(dir);
    expect(saved.categories['A'], orderedEquals([ids.last, ids[1]]));
    expect(saved.categories['Ink set'], orderedEquals([ids[2], ids.first]));
    expect(saved.categoryDefaults['A'], isNull);
  });

  testWidgets(
    'expanded groups stay in place when selecting, moving and renaming tips',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dynamic editor = t.state(find.byType(DrawingPage));
      for (var i = 0; i < 120 && editor.brushPrefs == null; i++) {
        await view.cycle();
      }
      final prefs = editor.brushPrefs as BrushPreferences;
      final members = prefs.brushesIn(null).take(9).toList();
      prefs.categories
        ..clear()
        ..['Study'] = members.take(6).map((b) => b.id).toSet()
        ..['Other'] = members.skip(6).map((b) => b.id).toSet();
      await t.binding.setSurfaceSize(const Size(1280, 1000));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final group = find.byKey(const ValueKey('tip-button-category:Study'));
      await tap(group);
      if (find.byType(TipGroupPicker).evaluate().isEmpty) await tap(group);
      final old = t.getCenter(
        find.byKey(ValueKey('group-tip-${members[0].id}')),
      );
      await tap(find.byTooltip('Open tip library'));
      Finder tile(String name, int i) =>
          find.byKey(ValueKey('expanded-$name-${members[i].id}'));
      expect((t.getCenter(tile('Study', 0)) - old).distance, lessThan(1));
      final picker = find.byType(TipGroupPicker);
      final state = t.state(picker);
      final otherSlot = find.byKey(const ValueKey('tip-button-category:Other'));
      final start = t.getCenter(tile('Other', 6)).dy;
      await t.tap(otherSlot);
      await t.pump();
      expect(t.state(picker), same(state));
      expect(find.byTooltip('Collapse library'), findsOneWidget);
      await t.pump();
      await t.pump(); // Start the ticker after the new slot has been measured.
      await t.pump(const Duration(milliseconds: 60));
      final midway = t.getCenter(tile('Other', 6)).dy;
      await t.pumpAndSettle();
      expect(midway, lessThan(start));
      expect(t.getCenter(tile('Other', 6)).dy, lessThan(midway));
      await tap(group);
      expect(t.state(picker), same(state));
      await tap(find.byTooltip('Show tip names'));
      await tap(tile('Other', 6));
      expect((t.getCenter(tile('Study', 0)) - old).distance, lessThan(1));
      await tap(tile('Other', 6));
      expect(find.text('Tip Studio'), findsOneWidget);
      await tap(find.text('Cancel').first);
      await tap(find.text('Other').first);
      await t.enterText(find.byType(TextFormField), 'Tools');
      await tap(find.text('Save'));
      expect(prefs.categories.keys, orderedEquals(['Study', 'Tools']));
      Future<void> drag(Finder from, Finder to) async {
        final dest = t.getCenter(to);
        final pointer = await t.startGesture(t.getCenter(from));
        await t.pump(const Duration(milliseconds: 450));
        await pointer.moveTo(dest);
        await t.pump();
        await pointer.up();
        await t.pumpAndSettle();
      }

      await drag(tile('Study', 0), tile('Study', 1));
      expect(prefs.categories['Study']!.first, members[1].id);
      await drag(tile('Study', 2), tile('Study', 0));
      expect(prefs.categories['Study']!.elementAt(1), members[2].id);
      await drag(tile('Study', 2), tile('Study', 1));
      expect(prefs.categories['Study']!.first, members[2].id);
      await drag(tile('Tools', 6), tile('Study', 2));
      expect(prefs.categories['Study']!.first, members[6].id);
      expect(prefs.categoryDefaults['Study'], members[6].id);
      expect(prefs.categories['Tools'], isNot(contains(members[6].id)));
      await tap(find.byTooltip('Collapse library'));
      expect(
        find.byKey(ValueKey('group-tip-${members[6].id}')),
        findsOneWidget,
      );
      await t.drag(find.byType(PageView), const Offset(-230, 0));
      await t.pumpAndSettle();
      await tap(find.byTooltip('Open tip library'));
      final prev = find.byTooltip('Previous tips').first,
          next = find.byTooltip('More tips').first;
      final left = t.getCenter(prev), right = t.getCenter(next);
      await tap(prev);
      expect(t.getCenter(prev), left);
      expect(t.getCenter(next), right);
      await tap(next);
      expect(t.getCenter(prev), left);
      expect(t.getCenter(next), right);
      await view.close();
    },
  );
}
