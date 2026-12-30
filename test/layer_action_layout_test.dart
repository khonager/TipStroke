import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';
import 'support/editor_document.dart';

void main() {
  final palette = find.byKey(const ValueKey('layers-palette'));
  final actions = find.byKey(const ValueKey('layer-actions'));
  final types = find.byKey(const ValueKey('layer-types'));

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> viewport(
    WidgetTester t,
    Size size,
    FakeViewPadding padding,
    double scale,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.view.padding = t.view.viewPadding = padding;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    await t.binding.setSurfaceSize(size);
    await t.pumpAndSettle();
  }

  for (final (platform, phone, safe, scale) in [
    (
      TargetPlatform.iOS,
      const Size(430, 932),
      const FakeViewPadding(top: 59, bottom: 34),
      1.0,
    ),
    (
      TargetPlatform.android,
      const Size(360, 780),
      const FakeViewPadding(top: 32, bottom: 24),
      1.6,
    ),
  ]) {
    testWidgets(
      'Nested row actions fill the safe phone area at $phone and survive rotation',
      (t) async {
        final view = CanvasSnapshot(t);
        final seed = Sketch(width: 128, height: 128);
        for (var i = 1; i < 5; i++) {
          seed.addLayer();
        }
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          t.view.reset();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });
        await view.open(seed, theme: tipStrokeTheme());
        await viewport(t, phone, safe, scale);
        final doc = editorDocument(t);
        final before = (
          doc.layerCount,
          doc.activeLayer,
          doc.undoCount,
          doc.artworkRevision,
        );
        await tap(t, find.byTooltip('Layers'));
        // With five layers the original dialog shrank to just 152 points
        // on the 430 × 932 window, leaving one row of actions visible.
        final dots = find.byTooltip('Options for Layer 5');
        expect(t.getSize(dots).shortestSide, greaterThanOrEqualTo(48));
        await tap(t, dots);
        final rect = t.getRect(actions);
        expect(rect.height, greaterThan(phone.height * .60));
        expect(rect.top, greaterThanOrEqualTo(safe.top));
        expect(rect.bottom, lessThanOrEqualTo(phone.height - safe.bottom));
        expect(rect.center.dx, closeTo(phone.width / 2, 1));
        final settings = find.widgetWithText(TextButton, 'Layer settings');
        expect(t.getSize(settings).height, greaterThanOrEqualTo(48));
        expect(settings.hitTestable(), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(actions, findsNothing);
        expect(palette, findsOneWidget);
        await tap(t, dots);
        await viewport(
          t,
          phone.flipped,
          const FakeViewPadding(left: 52, right: 52, bottom: 21),
          scale,
        );
        final rotated = t.getRect(actions);
        expect(rotated.height, greaterThan(phone.width * .6));
        expect(rotated.left, greaterThanOrEqualTo(52));
        expect(rotated.right, lessThanOrEqualTo(phone.height - 52));
        expect(rotated.bottom, lessThanOrEqualTo(phone.width - 21));
        final close = find.byTooltip('Close layer actions');
        final header = t.getRect(close);
        final delete = find.widgetWithText(TextButton, 'Delete layer');
        await t.ensureVisible(delete);
        await t.pumpAndSettle();
        expect(delete.hitTestable(), findsOneWidget);
        expect(t.getRect(close), header);
        await t.tap(close);
        await t.pumpAndSettle();
        expect(actions, findsNothing);
        expect(palette, findsOneWidget);
        expect((
          doc.layerCount,
          doc.activeLayer,
          doc.undoCount,
          doc.artworkRevision,
        ), before);
        await view.close();
      },
    );
  }

  testWidgets(
    'Photo, SVG and multi-selection actions stay on the correct rows',
    (t) async {
      final seed = await t.runAsync(() async {
        final doc = await photoDrawingBytes(
          img.encodePng(img.Image(width: 96, height: 96)),
          'Ocean',
        );
        await doc.importSvg(
          '<svg viewBox="0 0 96 96"><rect x="8" y="4" width="22" height="48" fill="#ff0000"/></svg>',
          name: 'Flag',
        );
        doc.addLayer();
        return doc;
      });
      final view = CanvasSnapshot(t);
      await view.open(seed!, theme: tipStrokeTheme());
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await viewport(
        t,
        const Size(390, 844),
        const FakeViewPadding(top: 47, bottom: 34),
        1.35,
      );
      final doc = editorDocument(t);
      final before = (doc.layerCount, doc.undoCount, doc.artworkRevision);
      await tap(t, find.byTooltip('Layers'));
      for (final (name, command) in [
        ('Ocean', 'Convert to paint'),
        ('Flag', 'Edit paths'),
      ]) {
        await tap(t, find.byTooltip('Options for $name'));
        expect(t.getSize(actions).height, greaterThan(520));
        expect(find.text(command), findsOneWidget);
        await tap(t, find.byTooltip('Close layer actions'));
      }
      await tap(t, find.byTooltip('Add Flag to selection'));
      expect(doc.selectedLayerCount, 2);
      await tap(t, find.byTooltip('Options for Flag'));
      expect(find.text('Duplicate selected layers'), findsOneWidget);
      expect(find.text('Delete 2 selected layers'), findsWidgets);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(doc.selectedLayerCount, 2);
      expect((doc.layerCount, doc.undoCount, doc.artworkRevision), before);
      await view.close();
    },
  );

  testWidgets(
    'Desktop uses adjacent panel and an accessible split Add button',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 128, height: 128), theme: tipStrokeTheme());
      await t.binding.setSurfaceSize(const Size(1480, 936));
      await t.pumpAndSettle();
      final doc = editorDocument(t);
      await tap(t, find.byTooltip('Layers'));
      final primary = t.getRect(
        find.byKey(const ValueKey('layer-add-control')),
      );
      final image = t.getRect(find.byTooltip('Import image'));
      expect(primary.width / image.width, closeTo(4, .1));
      expect(image.shortestSide, greaterThanOrEqualTo(48));
      final chooser = find.byTooltip('Layer types');
      await t.tap(
        find.text('Add layer'),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await t.pumpAndSettle();
      expect(types, findsOneWidget);
      expect(find.text('Paint layer'), findsOneWidget);
      expect(find.text('Add SVG layer'), findsOneWidget);
      expect(find.text('Import image'), findsOneWidget);
      expect(find.text('Import SVG'), findsOneWidget);
      expect(find.textContaining('Video'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(types, findsNothing);
      expect(doc.layerCount, 1);
      final arrow = find.descendant(
        of: chooser,
        matching: find.byIcon(Icons.expand_more),
      );
      Focus.of(t.element(arrow)).requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(types, findsOneWidget);
      await tap(t, find.text('Paint layer'));
      expect(doc.layerCount, 2);
      expect(doc.vectorSource(1), isNull);
      expect(chooser, findsOneWidget);
      await tap(t, find.byTooltip('Options for Layer 2'));
      expect(
        t.getRect(actions).overlaps(t.getRect(palette).deflate(12)),
        isFalse,
      );
      await tap(t, find.byTooltip('Close layer actions'));
      await view.close();
    },
  );
}
