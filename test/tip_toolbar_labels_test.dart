import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_controls.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'support/canvas_snapshot.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _label(Finder parent, String name) =>
    find.descendant(of: parent, matching: find.text(name));

// Exercise the Windows-width mouse interaction, including the material
// tooltip overlay. The group header and Aa labels are ordinary Text widgets.
Future<void> _hover(WidgetTester t, Finder target, String message) async {
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  // Reuse the pointer already introduced by the preceding mouse click.
  await mouse.moveTo(Offset.zero);
  try {
    await mouse.moveTo(t.getCenter(target));
    await t.pump(const Duration(milliseconds: 900));
    await t.pump(const Duration(milliseconds: 250));
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && w.textSpan?.toPlainText() == message,
      ),
      findsOneWidget,
      reason: 'The mouse should reveal “$message”.',
    );
    expect(find.text('Tips · Glass'), findsNothing);
  } finally {
    await mouse.moveTo(Offset.zero);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await rootBundle.loadString('assets/brushes/android_presets.json');
    await rootBundle.load('assets/brushes/Experimental.tipbrushpack');
  });

  for (final desktop in [true, false]) {
    final size = desktop ? const Size(1366, 800) : const Size(360, 780);
    final kind = desktop ? PointerDeviceKind.mouse : PointerDeviceKind.touch;
    testWidgets(
      'Aa shares actual brush names across all three pickers at $size',
      (t) async {
        final view = CanvasSnapshot(t);
        await view.open(Sketch(width: 256, height: 256));
        try {
          final dynamic editor = t.state(find.byType(DrawingPage));
          for (var i = 0; i < 240 && editor.brushPrefs == null; i++) {
            await view.cycle();
          }
          final prefs = editor.brushPrefs as BrushPreferences;
          const group = 'Glass & Bubbles';
          const glass = 'experimental-glass-v1';
          const liquid = 'experimental-liquid-glass-v1';
          final liquidName = prefs.brushes
              .firstWhere((b) => b.id == liquid)
              .name;
          // Place the real Glass shortcut first on both layouts.
          prefs.categories
            ..clear()
            ..[group] = {glass, liquid}
            ..['Pens'] = {'pencil-v1'};
          prefs.categoryDefaults[group] = glass;
          prefs.hiddenDockCategories.clear();
          final pins = prefs.toolbarGroups.keys.toList();
          await t.binding.setSurfaceSize(size);
          await t.pumpAndSettle();

          final slot = _key('tip-button-category:$group');
          final compact = _key('group-tip-$glass');
          final expanded = _key('expanded-$group-$glass');
          final dock = _key('brush-shortcuts');
          final picker = find.byType(TipGroupPicker);
          Future<void> tap(Finder f) async {
            await t.tap(f, kind: kind);
            await t.pumpAndSettle();
          }

          Future<void> checkSaved(bool enabled) async {
            var saved = false;
            prefs.drained.then((_) => saved = true);
            for (var i = 0; !saved && i < 240; i++) {
              await view.cycle();
            }
            expect(saved, isTrue);
            expect(
              jsonDecode(prefs.file.readAsStringSync())['showTipNames'],
              enabled,
            );
          }

          await tap(slot);
          if (picker.evaluate().isNotEmpty) await tap(slot);
          expect(editor.doc.activeBrush.id, glass);
          final bounds = t.getRect(slot);
          expect(_label(slot, 'Glass'), findsNothing);
          if (desktop) await _hover(t, slot, group);

          await tap(slot);
          expect(_label(compact, 'Glass'), findsNothing);
          if (desktop) await _hover(t, compact, 'Glass');
          await tap(find.byTooltip('Open tip library'));
          expect(_label(expanded, 'Glass'), findsNothing);
          if (desktop) await _hover(t, expanded, 'Glass');
          await tap(find.byTooltip('Show tip names'));
          expect(_label(expanded, 'Glass'), findsOneWidget);
          final dockName = _label(slot, 'Glass');
          expect(dockName, findsOneWidget);
          expect(_label(slot, group), findsNothing);
          expect(t.getRect(slot), bounds);
          final text = t.getRect(dockName);
          expect(text.intersect(bounds), text);
          expect(t.widget<Text>(dockName).overflow, TextOverflow.ellipsis);
          expect(
            t.widget<ListView>(dock).scrollDirection,
            desktop ? Axis.vertical : Axis.horizontal,
          );
          await checkSaved(true);

          await tap(_key('expanded-$group-$liquid'));
          expect(_label(slot, liquidName), findsOneWidget);
          expect(_label(slot, 'Glass'), findsNothing);
          await tap(find.byTooltip('Collapse library'));
          expect(_label(_key('group-tip-$liquid'), liquidName), findsOneWidget);
          await tap(slot);
          expect(picker, findsNothing);
          expect(_label(slot, liquidName), findsOneWidget);
          expect(t.getRect(slot), bounds);
          if (desktop) await _hover(t, slot, group);

          await tap(slot);
          await tap(find.byTooltip('Open tip library'));
          await tap(find.byTooltip('Show tip names'));
          expect(_label(slot, liquidName), findsNothing);
          expect(_label(expanded, 'Glass'), findsNothing);
          await tap(find.byTooltip('Collapse library'));
          expect(_label(compact, 'Glass'), findsNothing);
          await tap(slot);
          expect(t.getRect(slot), bounds);
          expect(prefs.toolbarGroups.keys, orderedEquals(pins));
          expect(prefs.categoryDefaults[group], liquid);
          expect(editor.doc.undoCount, 0);
          expect(t.takeException(), isNull);
          await checkSaved(false);
        } finally {
          await view.close();
        }
      },
    );
  }

  testWidgets('a long toolbar name still leaves the live adjustment readable', (
    t,
  ) async {
    const name = 'Watercolor Wash with a very long title';
    final value = ValueNotifier<String?>(null);
    addTearDown(value.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
          child: Center(
            child: SizedBox(
              width: 34,
              height: 34,
              child: TipDockReadout(
                selected: true,
                name: name,
                value: value,
                child: const SizedBox(height: 24, width: 24),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text(name).hitTestable(), findsOneWidget);
    value.value = '120 px';
    await t.pump();
    expect(find.text('120 px').hitTestable(), findsOneWidget);
    expect(find.text(name).hitTestable(), findsNothing);
    value.value = null;
    await t.pump();
    expect(find.text(name).hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
