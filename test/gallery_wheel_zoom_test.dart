import 'dart:io';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_masonry.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';

import 'support/pending_io.dart';

void main() {
  testWidgets(
    'Ctrl+wheel sizes gallery cards around the cursor, clamps and reopens',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final support = Directory.systemTemp.createTempSync('gallery-wheel');
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final layout = GalleryLayout(store.root)..previewSize = .35;
      await t.runAsync(() async {
        await store.initialize();
        for (var i = 0; i < 42; i++) {
          layout.order.add((await store.create('Card $i')).id);
        }
        await layout.save();
      });

      final grid = find.byType(GridView);
      GalleryMasonryDelegate cards() =>
          t.widget<GridView>(grid).gridDelegate as GalleryMasonryDelegate;
      ScrollController scroll() => t.widget<GridView>(grid).controller!;
      Future<void> open() async {
        await t.pumpWidget(
          MaterialApp(
            home: GalleryPage(
              supportDirectory: support,
              editor: (_) => const SizedBox(),
            ),
          ),
        );
        for (var i = 0; i < 300 && grid.evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
        await t.pumpAndSettle();
        expect(grid, findsOneWidget);
      }

      await open();
      final center = t.getCenter(grid);
      Future<void> wheel(double dy) => t.sendEventToBinding(
        PointerScrollEvent(position: center, scrollDelta: Offset(0, dy)),
      );
      await wheel(245);
      await t.pumpAndSettle();
      expect(scroll().offset, closeTo(245, .01));
      expect(cards().previewSize, .35);
      final focus = center - t.getTopLeft(grid);
      final anchor = cards().anchorAt(focus, scroll().offset)!;
      final before = cards().tileBounds(anchor.index, scroll().offset);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        await wheel(-100);
        await t.pump();
        await t.pump(const Duration(milliseconds: 35));
        final midway = cards().previewSize;
        expect(midway, greaterThan(.35));
        await t.pumpAndSettle();
        expect(cards().previewSize, greaterThan(midway));
        final after = cards().tileBounds(anchor.index, scroll().offset);
        expect(after.width, greaterThan(before.width));
        expect(
          after.top + after.height * anchor.fraction.clamp(0.0, 1.0),
          closeTo(focus.dy, .5),
        );
        // Multiple notches can arrive in one input packet, before a frame.
        await wheel(-10000);
        await t.pumpAndSettle();
        expect(cards().previewSize, 1);
        final offset = scroll().offset;
        await wheel(-120);
        await t.pumpAndSettle();
        expect(scroll().offset, closeTo(offset, .1));
        await wheel(10000);
        await t.pumpAndSettle();
        expect(cards().previewSize, 0);
        await wheel(-100);
        await wheel(-100);
        await t.pumpAndSettle();
        expect(cards().previewSize, closeTo(2 / 14, .001));
      } finally {
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
      // Info editing is a live caption preview, not a geometry lock.
      await t.tap(find.byTooltip('Gallery options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Drawing info'));
      await t.pumpAndSettle();
      final chip = find.widgetWithText(FilterChip, 'File size');
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      await t.tap(chip);
      await t.pump();
      final beforeInfoWheel = cards().previewSize;
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        await t.sendEventToBinding(PointerScrollEvent(
          position: t.getCenter(grid),
          scrollDelta: const Offset(0, -140),
        ));
        await t.pumpAndSettle();
        expect(cards().previewSize, greaterThan(beforeInfoWheel));
        expect(find.text('Drawing info'), findsOneWidget);
      } finally {
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
      await t.tap(find.byTooltip('Cancel drawing info'));
      await t.pumpAndSettle();
      final target = cards().previewSize;
      final dynamic gallery = t.state(find.byType(GalleryPage));
      await finishIO(t, (gallery.layout as GalleryLayout).drained);
      await t.pumpWidget(const SizedBox());
      await open();
      expect(cards().previewSize, closeTo(target, .001));
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
