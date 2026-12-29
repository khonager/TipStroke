import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/editor_chrome.dart';

import 'support/studio.dart';

LibraryBrush tip(String id) => LibraryBrush.parse(
  File('assets/brushes/android_presets.json').readAsStringSync(),
).firstWhere((b) => b.id == id);

void main() {
  testWidgets(
    'Pencil and Airbrush keep their footprint when toggling buildup and undoing',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(theme: tipStrokeTheme(), home: const Scaffold()),
      );
      for (final id in ['pencil-v1', 'airbrush-v1']) {
        final brush = tip(id);
        final original = brush.style;
        final editor = tuneLibraryBrush(
          t.element(find.byType(Scaffold)),
          brush,
          true,
          (_) {},
          () {},
        );
        await t.pumpAndSettle();
        expect(find.text('Build up across strokes'), findsOneWidget);
        await tapStudio(t, 'switch-acrossStrokes');
        expect(brush.evenPaint, isTrue);
        expect(brush.style, original);
        await t.tap(find.byTooltip('Undo setting change'));
        await t.pumpAndSettle();
        expect(brush.studio.buildUp, isTrue);
        await t.tap(find.byTooltip('Redo setting change'));
        await t.pumpAndSettle();
        expect(brush.evenPaint, isTrue);
        await t.tap(find.text('Done'));
        await t.pumpAndSettle();
        expect(await editor, isTrue);
        expect(brush.evenPaint, isTrue);
        expect(brush.style, original);
      }
    },
  );

  testWidgets(
    'effects stay under the finger while dependent controls appear, change and disappear',
    (t) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in [const Size(390, 844), const Size(1024, 768)]) {
        t.view.physicalSize = size;
        t.platformDispatcher.textScaleFactorTestValue = size.width > 800
            ? 1.5
            : 1;
        final brush = tip('pencil-v1');
        await t.pumpWidget(
          MaterialApp(theme: tipStrokeTheme(), home: const Scaffold()),
        );
        final editor = tuneLibraryBrush(
          t.element(find.byType(Scaffold)),
          brush,
          true,
          (_) {},
          () {},
        );
        await t.pumpAndSettle();
        await tapStudio(t, 'studio-advanced');
        Future<void> choose(String effect) async {
          final action = find.byKey(ValueKey('effects-$effect'));
          await Scrollable.ensureVisible(t.element(action), alignment: .35);
          await t.pumpAndSettle();
          final before = t.getCenter(action).dy;
          await t.tap(action);
          await t.pump();
          expect(
            t.getCenter(action).dy,
            closeTo(before, 1),
            reason: '$size $effect first frame',
          );
          await t.pumpAndSettle();
          expect(
            t.getCenter(action).dy,
            closeTo(before, 1),
            reason: '$size $effect settled',
          );
          expect(t.takeException(), isNull);
        }

        await choose('Fur');
        expect(brush.style, TipStyle.fur);
        expect(find.text('Effects · Fur'), findsOneWidget);
        expect(find.text('Added'), findsWidgets);
        expect(find.text('Point size'), findsNothing);
        await tapStudio(t, 'studio-changes');
        expect(find.textContaining('Hair length'), findsWidgets);
        expect(find.textContaining('Point size'), findsOneWidget);
        expect(find.text('Hidden'), findsOneWidget);
        await choose('Fire');
        expect(find.text('Changed'), findsWidgets);
        await tapStudio(t, 'studio-changes');
        expect(
          find.textContaining('Hair length → Flame height'),
          findsOneWidget,
        );
        await choose('None');
        expect(brush.style, TipStyle.pencil);
        expect(find.text('Point size'), findsOneWidget);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(await editor, isFalse);
      }
    },
  );
}
