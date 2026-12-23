import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';

import 'support/studio.dart';

void main() {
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
    expect(find.text('Tip Engine'), findsNothing);
    await tapStudio(t, 'studio-advanced');
    await revealStudio(t, find.byKey(const ValueKey('placement-Stamps')));
    expect(find.text('Spacing'), findsNothing);
    await tapStudio(t, 'placement-Stamps');
    expect(brush.usesStamps, isTrue);
    expect(find.text('Spacing'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await edit, isFalse);
    expect(brush.usesStamps, isFalse);
  });

  testWidgets('one studio keeps effect drafts in a short window', (t) async {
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
    expect(find.text('Tip Engine'), findsNothing);
    await tapStudio(t, 'studio-advanced');
    await tapStudio(t, 'switch-pixel');
    expect(tip.style, TipStyle.pixel);
    await tapStudio(t, 'effects-Liquid glass');
    tip.finish!.rim = .23;
    await tapStudio(t, 'switch-pencil');
    expect(tip.pencil, isTrue);
    await tapStudio(t, 'effects-Liquid glass');
    expect(tip.finish!.rim, .23);
    await tapStudio(t, 'effects-None');
    // None restores the tip active just before the effect was selected.
    expect(tip.style, TipStyle.pencil);
    await tapStudio(t, 'switch-pencil');
    expect(tip.configurableInk, isTrue);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(await edit, isTrue);
  });
}
