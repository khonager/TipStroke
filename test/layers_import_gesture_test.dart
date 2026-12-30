import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/main.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/editor_document.dart';
import 'support/canvas_snapshot.dart';

import 'package:ink_lab/canvas_preview.dart';

import 'support/photo_picker.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1180, 820)]) {
    testWidgets('Layers imports just the selected half on $size', (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 128, height: 128));
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      final doc = editorDocument(t);
      final page = t.widget<DrawingPage>(find.byType(DrawingPage));
      setupPicker(page.brushDirectory!.path).result = FixturePhoto(twoColors());
      await t.tap(find.byTooltip('Layers'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Import image'));
      await cropLeftHalf(t);
      await t.tap(find.text('Import'));
      await waitFor(t, () => doc.layerCount == 2);
      final layer = doc.layerPhoto(0)!;
      expect((layer.width, layer.height), (64, 64));
      expect(doc.layerPixel(0, 64, 64), 0xffff0000);
      expect(doc.layerPixel(0, 31, 64), 0);
      await view.close();
    });
  }

  testWidgets(
    'image references tuck independently without editing the drawing',
    (t) async {
      final view = CanvasSnapshot(t);
      final original = FilePickerPlatform.instance;
      final picker = FixturePicker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = original);
      await view.open(Sketch(width: 128, height: 128));
      await t.pumpAndSettle();
      final doc = editorDocument(t);
      final before = (doc.layerCount, doc.undoCount, doc.artworkRevision);
      final windows = find.byKey(const ValueKey('canvas-preview-window'));
      Future<void> add(img.Color color, int count) async {
        picker.result = FixturePhoto(
          img.encodePng(
            img.Image(width: 1280, height: 640, numChannels: 4)..clear(color),
          ),
        );
        await t.tap(find.byTooltip('Canvas actions'));
        await t.pumpAndSettle();
        final item = find.text('Add image reference');
        await t.ensureVisible(item);
        await t.tap(item);
        await waitFor(t, () => windows.evaluate().length == count);
        await t.pumpAndSettle();
      }

      await add(img.ColorRgba8(35, 86, 170, 255), 1);
      expect(t.getSize(windows), const Size(180, 90));
      expect(
        t.widget<PreviewWindow>(find.byType(PreviewWindow)).ink,
        const Color(0xff2356aa),
      );
      await t.drag(windows, const Offset(-300, 0));
      await t.pumpAndSettle();
      await add(img.ColorRgba8(200, 30, 40, 255), 2);
      await t.drag(windows.last, const Offset(-300, -28));
      await t.pumpAndSettle();
      expect(
        t.getRect(windows.first).overlaps(t.getRect(windows.last)),
        isFalse,
      );
      final pixel = await view.pixels();
      int tabColor(Finder window) {
        final center = t.getCenter(window);
        return pixel(center.dx.toInt() - 12, center.dy.toInt());
      }

      expect(tabColor(windows.first), 0x2356aaff);
      expect(tabColor(windows.last), 0xc81e28ff);
      await t.tap(windows.last);
      await t.pumpAndSettle();
      final center = t.getCenter(windows.last);
      final drag = await t.startGesture(center);
      await drag.moveBy(const Offset(90, 90));
      await t.pump();
      await drag.moveTo(
        t.getCenter(find.byKey(const ValueKey('canvas-preview-trash'))),
      );
      await t.pumpAndSettle();
      await drag.up();
      await t.pumpAndSettle();
      expect(windows, findsOneWidget);
      await t.tap(windows);
      await t.pumpAndSettle();
      expect(t.getSize(windows), const Size(180, 90));
      await t.drag(windows, const Offset(-300, 0));
      await t.pumpAndSettle();
      final referenceTab = t.getRect(windows);
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      final item = find.text('Canvas preview');
      await t.ensureVisible(item);
      await t.tap(item);
      await t.pumpAndSettle();
      expect(windows, findsNWidgets(2));
      await t.drag(windows.first, const Offset(800, 0));
      await t.pumpAndSettle();
      final previewTab = t.getRect(windows.first);
      expect(previewTab.right, 630);
      expect(referenceTab.left, 0);
      final camera = (view.paper.zoom, view.paper.origin, view.paper.rotation);
      final pull = await t.startGesture(referenceTab.center);
      await pull.moveBy(const Offset(240, 0));
      await t.pumpAndSettle();
      expect(t.getSize(windows.last).width, greaterThan(180));
      expect(t.getRect(windows.first), previewTab);
      await pull.moveTo(referenceTab.center + const Offset(8, 0));
      await t.pumpAndSettle();
      await pull.up();
      await t.pumpAndSettle();
      expect(t.getRect(windows.last), referenceTab);
      expect(t.getRect(windows.first), previewTab);
      expect((view.paper.zoom, view.paper.origin, view.paper.rotation), camera);
      expect((doc.layerCount, doc.undoCount, doc.artworkRevision), before);
      await view.close();
    },
  );

  testWidgets(
    'a picked photo can immediately be painted over from the canvas and reopened',
    (t) async {
      final directory = Directory.systemTemp.createTempSync('layer-import');
      addTearDown(() => directory.deleteSync(recursive: true));
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = FixturePaths(directory.path);
      addTearDown(() => PathProviderPlatform.instance = previousPaths);
      final file = File('${directory.path}/sketch.bin');
      final store = SketchStore(file);
      await t.runAsync(() => store.save(Sketch(width: 128, height: 128)));
      final originalPicker = FilePickerPlatform.instance;
      final picker = FixturePicker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = originalPicker);

      await t.pumpWidget(
        MaterialApp(
          initialRoute: '/drawing',
          routes: {
            '/': (_) => const SizedBox(),
            '/drawing': (_) =>
                DrawingPage(sketchFile: file, brushDirectory: directory),
          },
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      await waitFor(t, () => surface.evaluate().isNotEmpty);
      await t.pumpAndSettle();
      final doc = editorDocument(t);
      final paint = doc.layerId(doc.activeLayer);
      final undoCount = doc.undoCount;
      await t.tap(find.byTooltip('Layers'));
      await t.pumpAndSettle();
      final importAction = find.byTooltip('Import image');
      await t.tap(importAction);
      await waitFor(t, () => picker.visits == 1);
      await t.pumpAndSettle();
      expect(
        (doc.layerCount, doc.undoCount, doc.layerId(doc.activeLayer)),
        (1, undoCount, paint),
      );
      const ocean = 0xff2356aa;
      final bytes = img.encodePng(
        img.Image(width: 48, height: 48, numChannels: 4)
          ..clear(img.ColorRgba8(35, 86, 170, 255)),
      );
      picker.result = FixturePhoto(bytes);
      await t.tap(importAction);
      await waitFor(t, () => find.text('Quick crop').evaluate().isNotEmpty);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Import'));
      await waitFor(t, () => doc.layerCount == 2);
      expect(picker.visits, 2);
      expect(find.text('Ocean.png'), findsOneWidget);
      expect(doc.layerId(doc.activeLayer), paint);
      expect(doc.compositePixel(64, 64), ocean);

      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();
      final pen = await t.startGesture(
        t.getCenter(surface),
        kind: PointerDeviceKind.stylus,
      );
      await t.pump();
      expect(doc.wetStroke, isTrue);
      await pen.moveBy(const Offset(6, 0));
      await pen.up();
      await t.pump();
      final ink = doc.layerPixel(doc.activeLayer, 64, 64);
      expect(ink >>> 24, 255);
      expect(ink, isNot(ocean));
      expect(doc.compositePixel(64, 64), ink);
      expect(doc.layerPixel(0, 64, 64), ocean);

      await t.tap(find.byType(BackButton));
      await waitFor(t, () => surface.evaluate().isEmpty);
      final reopened = Sketch();
      expect(await t.runAsync(() => store.open(reopened)), isTrue);
      expect(reopened.layerId(reopened.activeLayer), paint);
      expect(reopened.layerPhoto(0)!.original, orderedEquals(bytes));
      expect(reopened.compositePixel(64, 64), ink);
      expect(reopened.layerPixel(0, 64, 64), ocean);
      await t.pumpWidget(const SizedBox());
    },
  );
}
