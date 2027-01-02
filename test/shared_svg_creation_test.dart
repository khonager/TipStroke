import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/vector_art.dart';
import 'package:ink_lab/vector_editor.dart';

import 'support/editor_document.dart';
import 'support/photo_picker.dart' show setupPicker, waitFor;
import 'support/prototype_cleanup.dart';

void main() {
  late Directory support;
  late GalleryStore store;
  final surface = find.byKey(const ValueKey('drawing-surface'));

  setUp(() {
    support = Directory.systemTemp.createTempSync('gallery-svg-');
    store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    setupPicker(support.path);
  });

  Future<void> waitForGallery(WidgetTester t) async {
    // Reloading the index needs real I/O turns while its progress bar animates.
    await waitFor(
      t,
      () =>
          find.text('New drawing').evaluate().isNotEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty &&
          find.byType(DrawingPage).evaluate().isEmpty,
    );
    await t.pumpAndSettle();
  }

  Future<void> returnToGallery(WidgetTester t, Finder back) async {
    // Exit through the save barrier, then wait for this project's cover.
    // Gallery I/O continues after the index progress bar disappears.
    await t.tap(back);
    await waitForGallery(t);
    final project = (await t.runAsync(() => store.list()))!.single;
    final cover = find.descendant(
      of: find.byKey(ValueKey('thumbnail-${project.id}')),
      matching: find.byType(RawImage),
    );
    await waitFor(
      t,
      () => t.widgetList<RawImage>(cover).any((image) => image.image != null),
    );
  }

  Future<void> launch(WidgetTester t) async {
    await t.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const InkLab());
    await waitForGallery(t);
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('Vector creates a layered drawing in the shared editor', (
    t,
  ) async {
    await launch(t);
    await t.tap(find.text('New drawing'));
    await waitFor(t, () => find.text('Pixel').evaluate().isNotEmpty);
    await t.pumpAndSettle();
    await tap(t, find.text('Pixel'));
    await tap(t, find.text('Vector').last);
    await tap(t, find.text('Square · 1:1'));
    await tap(t, find.text('Portrait · 9:16').last);
    await t.tap(find.text('Create'));
    await waitFor(t, () => surface.evaluate().isNotEmpty);
    await t.pumpAndSettle();

    expect(find.byType(VectorTools), findsNothing);
    final doc = editorDocument(t);
    expect(doc.width / doc.height, 9 / 16);
    expect(doc.vectorFrames, isNull);
    expect(doc.layerCount, 2);
    expect(doc.activeLayer, 1);
    expect(doc.canEditPaint(0), isTrue);
    expect(doc.layerCapabilities(1).canInkPaths, isTrue);
    expect(doc.vectorSource(1)!.frame().marks, isEmpty);
    expect(doc.undoCount, 0);
    await t.drag(surface, const Offset(64, 42));
    await waitFor(t, () => doc.undoCount == 1);
    expect(doc.vectorSource(1)!.frame().marks, hasLength(1));
    for (final mode in [
      ProjectMode.comic,
      ProjectMode.prototype,
      ProjectMode.animation,
      null,
    ]) {
      await tap(t, find.byTooltip('Canvas actions'));
      await tap(t, find.text('Canvas view'));
      await tap(
        t,
        find.text(switch (mode) {
          ProjectMode.comic => 'Comic',
          ProjectMode.prototype => 'Prototype',
          ProjectMode.animation => 'Animation',
          null => 'Drawing',
        }).last,
      );
      await waitFor(
        t,
        () => t.widget<DrawingPage>(find.byType(DrawingPage)).mode == mode,
      );
      await t.pumpAndSettle();
      if (mode == ProjectMode.prototype) {
        final board = find.byKey(const ValueKey('prototype-board'));
        await waitFor(t, () => board.hitTestable().evaluate().isNotEmpty);
        final preview = find.descendant(
          of: board,
          matching: find.byType(RawImage),
        );
        await waitFor(
          t,
          () => t
              .widgetList<RawImage>(preview)
              .any((image) => image.image != null),
        );
        await tap(t, find.byKey(const ValueKey('open-screen')));
        await waitFor(
          t,
          () => find
              .byTooltip('Canvas actions')
              .hitTestable()
              .evaluate()
              .isNotEmpty,
        );
      }
      expect(editorDocument(t), same(doc));
      expect(doc.vectorSource(1)!.frame().marks, hasLength(1));
    }
    await tap(t, find.byTooltip('Undo'));
    expect(doc.vectorSource(1)!.frame().marks, isEmpty);
    await tap(t, find.byTooltip('Layers'));
    expect(find.byTooltip('SVG layer'), findsOneWidget);
    await tap(t, find.text(layerNumber(1)));
    await tap(t, find.byTooltip('Close layers'));
    expect(doc.activeLayer, 0);
    expect(doc.undoCount, 0);
    await returnToGallery(t, find.byTooltip('Back'));
    await disposePrototypeFixture(t, support);
  });

  testWidgets('gallery opens legacy SVG poses without replacing their source', (
    t,
  ) async {
    final poses = [
      for (final x in [12, 50])
        VectorFrame.parse(
          '<svg viewBox="0 0 96 64"><rect x="$x" y="8" '
          'width="16" height="24" fill="#447799"/></svg>',
        ).svg(),
    ];
    final project = (await t.runAsync(() async {
      await store.initialize();
      return store.create(
        'Legacy poses',
        initializeDrawing: (file) async {
          final cover = await vectorCover(
            poses,
            VectorFrame.parse(poses.first),
          );
          await SketchStore(file).save(cover);
          // Stage the real cover with the fixture. A missing thumbnail would
          // queue unrelated asynchronous repairs during open and again on exit.
          await saveGalleryThumbnail(cover, file);
        },
      );
    }))!;
    final original = project.sketchFile.readAsBytesSync();
    await launch(t);
    await t.tap(find.text('Legacy poses'));
    await waitFor(t, () => surface.evaluate().isNotEmpty);
    await t.pumpAndSettle();
    final tools = t.state<VectorToolsState>(find.byType(VectorTools));
    expect(tools.failure, isNull);
    expect(tools.frames.map((f) => f.svg()), poses);
    expect(find.text('1 / 2'), findsOneWidget);
    await returnToGallery(t, find.byType(BackButton));
    expect(find.text('Legacy poses'), findsOneWidget);
    expect(project.sketchFile.readAsBytesSync(), orderedEquals(original));
    await disposePrototypeFixture(t, support);
  });
}
