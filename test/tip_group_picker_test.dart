import 'dart:io';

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
      prefs.showDockPins = false;
      await prefs.save();
      final restored = await BrushPreferences.load(dir);
      expect(restored.categories.keys, isNot(contains('Airbrushes')));
      expect(restored.categories.keys, isNot(contains('Digital')));
      expect(restored.categories['Soft'], isNot(contains('airbrush-v1')));
      expect(restored.categories['Manga 2'], restored.categories['Manga']);
      expect(restored.showDockPins, isFalse);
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
      final ink = find.byKey(const ValueKey('tip-button-ink-v1'));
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
      await tap(ink);
      expect(t.widget<TipGroupPicker>(picker).name, 'Ink');
      expect(t.getCenter(pages).dy - 22, closeTo(t.getCenter(ink).dy, 1));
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
      await hold.down(
        center,
        timeStamp: const Duration(seconds: 2),
      );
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
}
