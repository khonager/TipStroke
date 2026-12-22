import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/app_accents.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/quick_tip_adjustments.dart';
import 'package:ink_lab/tip_studio_settings.dart';

import 'support/studio.dart';

void main() {
  testWidgets(
    'vertical drags, taps and a single slider edit have independent setting and pad history',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final b = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      ).firstWhere((b) => b.id == 'ink-v1');
      final initial = b.size;
      await t.pumpWidget(
        MaterialApp(theme: tipStrokeTheme(), home: const Scaffold()),
      );
      final editor = tuneLibraryBrush(
        t.element(find.byType(Scaffold)),
        b,
        true,
        (_) {},
        () {},
      );
      await t.pumpAndSettle();
      final size = find.byKey(const ValueKey('slider-size'));
      Finder button(String tooltip) => find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == tooltip,
      );
      final undo = button('Undo setting change');
      final scroll = t.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const PageStorageKey('studio-settings')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final pad = find.byType(StudioSurface);
      await t.dragFrom(t.getCenter(pad), const Offset(60, 25));
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(size) + const Offset(75, 0));
      await t.pumpAndSettle();
      expect(b.size, initial);
      for (final dx in [0.0, 33.0, -32.0]) {
        scroll.position.jumpTo(0);
        await t.pumpAndSettle();
        await t.drag(size, Offset(dx, -90));
        await t.pumpAndSettle();
        expect(scroll.position.pixels, greaterThan(30));
        expect(b.size, initial);
        expect(t.widget<IconButton>(undo).onPressed, isNull);
      }
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
      final g = await t.startGesture(t.getCenter(size));
      for (int i = 0; i < 8; i++) {
        await g.moveBy(const Offset(7, 0));
        await t.pump();
      }
      await g.up();
      await t.pumpAndSettle();
      final next = b.size;
      expect(next, greaterThan(initial));
      expect(find.text('Edited'), findsOneWidget);
      await t.tap(undo);
      await t.pumpAndSettle();
      expect(b.size, initial);
      expect(t.widget<IconButton>(undo).onPressed, isNull);
      expect(
        t.widget<IconButton>(button('Undo test stroke')).onPressed,
        isNotNull,
      );
      await t.tap(find.byTooltip('Redo setting change'));
      await t.pumpAndSettle();
      expect(b.size, next);
      await t.tap(find.byTooltip('Undo test stroke'));
      await t.pumpAndSettle();
      expect(b.size, next);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await editor, isFalse);
      expect(b.size, initial);
    },
  );

  testWidgets(
    'Advanced adds labeled controls, filters and lets a texture slider stay in Quick Adjust',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(910, 780);
      addTearDown(t.view.reset);
      final list = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final shelf = BrushPreferences(File('unused'), list);
      final b = list.firstWhere((b) => b.id == 'pencil-v1');
      await t.pumpWidget(
        MaterialApp(theme: tipStrokeTheme(), home: const Scaffold()),
      );
      final host = t.element(find.byType(Scaffold));
      final edit = tuneLibraryBrush(
        host,
        b,
        true,
        (_) {},
        () {},
        library: shelf,
      );
      await t.pumpAndSettle();
      expect(find.text('Advanced only'), findsNothing);
      final all = find.textContaining('All (');
      await revealStudio(t, all);
      await t.tap(all);
      await t.pumpAndSettle();
      final dots = list.firstWhere((b) => b.id == 'manga-dots-30-v1');
      final tile = find.text(dots.name.replaceFirst('Manga ', ''));
      await t.ensureVisible(tile);
      await t.pumpAndSettle();
      await t.tap(tile);
      await t.pumpAndSettle();
      expect(b.mask, dots.mask);
      expect(b.pencil, isTrue);
      await tapStudio(t, 'position-Stroke start');
      expect(b.texturePosition, TexturePosition.start);
      await tapStudio(t, 'studio-advanced');
      expect(
        t
            .widget<Switch>(find.byKey(const ValueKey('studio-advanced')))
            .activeTrackColor,
        AppAccents.moveBlue,
      );
      await revealStudio(t, find.text('Texture scale'));
      expect(find.text('Advanced').evaluate().length, greaterThan(1));
      expect(find.text('Extra'), findsNothing);
      await t.tap(find.text('Advanced only'));
      await t.pumpAndSettle();
      expect(find.text('Size'), findsNothing);
      final pin = find.byTooltip('Pin Texture scale to Quick Adjust');
      await revealStudio(t, pin);
      await t.tap(pin);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Edit controls'));
      await t.pumpAndSettle();
      final show = find.byKey(const ValueKey('show-scale'));
      await t.ensureVisible(show);
      await t.pumpAndSettle();
      await t.tap(show);
      await t.pump();
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      await tapStudio(t, 'studio-advanced');
      await revealStudio(t, find.text('Texture scale'));
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(await edit, isTrue);
      expect(shelf.studioControls, contains('scale'));
      final open = showQuickTipAdjustments(
        host,
        anchor: null,
        brush: b,
        color: 0xffeac968,
        changed: () {},
      );
      await t.pumpAndSettle();
      expect(find.text('Texture scale'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(await open, isFalse);
    },
  );
}
