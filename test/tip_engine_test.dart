import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_engine_picker.dart';

void main() {
  test('the six engine choices expose each renderer exactly once', () {
    expect(TipEngine.values, hasLength(6));
    expect(
      TipEngine.values.expand((e) => e.modes),
      unorderedEquals(TipStyle.values),
    );
    expect(TipEngine.of(TipStyle.line), TipEngine.ink);
    expect(TipEngine.of(TipStyle.glass), TipEngine.effects);
  });

  test(
    'stock pixel tips save engine and mode edits with separate eraser settings',
    () async {
      final dir = Directory.systemTemp.createTempSync('pixel-engine');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(dir);
      LibraryBrush stock(BrushPreferences list, PixelTip mode) =>
          list.brushes.singleWhere((b) => b.id == mode.id);
      final pencil = stock(prefs, PixelTip.pencil);
      final line = stock(prefs, PixelTip.line);
      final copy = prefs.create('Custom', pencil);
      final eraser = prefs.eraserForPen(pencil)!;
      eraser.size = 3;
      pencil.restore({
        ...pencil.preferences(),
        'pixelMode': 'dither',
        'size': 13,
        'opacity': .45,
        'stabilization': .25,
      });
      prefs.sharePixelControls(pencil);
      expect((line.size, line.opacity), (13, .45));
      expect(copy.size, 1);
      expect(eraser.size, 3);
      expect(eraser.pixelMode, 'pencil');
      line.changeStyle(TipStyle.airbrush);
      line.size = 80;
      prefs.sharePixelControls(pencil);
      prefs.penId = line.id;
      await prefs.save();

      final saved = await BrushPreferences.load(dir);
      final restored = stock(saved, PixelTip.pencil);
      expect(saved.pixelTool(restored), PixelTip.dither);
      expect(
        (restored.size, restored.opacity, restored.stabilization),
        (13, .45, .25),
      );
      expect(saved.eraserForPen(restored)!.size, 3);
      expect(saved.editorPen!.style, TipStyle.airbrush);
      expect(saved.editorPen!.size, 80);
      expect(saved.pixelTool(saved.editorPen), isNull);
      saved.editorPen!.reset();
      expect(saved.pixelTool(saved.editorPen), PixelTip.line);
    },
  );

  testWidgets('Spacing appears only after choosing separate stamps', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final brush = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ).singleWhere((b) => b.id == 'airbrush-v1');
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    final edit = tuneLibraryBrush(
      t.element(find.byType(Scaffold)),
      brush,
      true,
      (_) {},
      () {},
    );
    await t.pumpAndSettle();
    final toggle = find.text('Separate stamps');
    await t.scrollUntilVisible(
      toggle,
      190,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('studio-settings')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pumpAndSettle();
    await t.ensureVisible(toggle);
    await t.pumpAndSettle();
    expect(find.text('Spacing'), findsNothing);
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(brush.usesStamps, isTrue);
    expect(find.text('Spacing'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await edit, isFalse);
    expect(brush.usesStamps, isFalse);
  });

  testWidgets(
    'engine choices stay reachable and keep modes in a short window',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(780, 390);
      addTearDown(t.view.reset);
      final stock = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final tip = stock.firstWhere((b) => b.id == 'ink-v1');
      await t.pumpWidget(const MaterialApp(home: Scaffold()));
      final edit = tuneLibraryBrush(
        t.element(find.byType(Scaffold)),
        tip,
        true,
        (_) {},
        () {},
        library: BrushPreferences(File('unused'), stock),
      );
      await t.pumpAndSettle();
      Future<void> tap(String id) async {
        final item = find.byKey(ValueKey(id));
        if (item.hitTestable().evaluate().isEmpty) {
          await t.ensureVisible(item);
          await t.pumpAndSettle();
        }
        await t.tap(item);
        await t.pumpAndSettle();
      }

      Future<void> choose(String name) async {
        await tap('tip-engine');
        await tap('tip-engine-$name');
        expect(
          find.byKey(const ValueKey('tip-engine')).hitTestable(),
          findsOneWidget,
        );
      }

      expect(find.text('Solid line'), findsOneWidget);
      await choose('pixel');
      expect(find.widgetWithText(ChoiceChip, 'Round'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Pixel pencil'), findsOneWidget);
      await choose('effects');
      await tap('tip-mode-glass');
      tip.finish!.rim = .23;
      await choose('airbrush');
      expect(tip.style, TipStyle.airbrush);
      await choose('effects');
      expect(tip.style, TipStyle.glass);
      expect(tip.finish!.rim, .23);
      await choose('ink');
      expect(tip.style, TipStyle.line);
      await tap('tip-mode-ink');
      expect(tip.configurableInk, isTrue);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(await edit, isTrue);
    },
  );
}
