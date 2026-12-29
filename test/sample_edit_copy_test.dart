import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sample_drawings.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/vector_art.dart';
import 'package:ink_lab/vector_editor.dart';

import 'support/canvas_snapshot.dart';
import 'support/editor_document.dart';
import 'support/photo_picker.dart' show setupPicker, waitFor;
import 'support/prototype_cleanup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late GalleryStore gallery;
  late SampleLibrary samples;

  setUp(() {
    support = Directory.systemTemp.createTempSync('sample-edit-');
    gallery = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    samples = SampleLibrary(gallery);
  });
  tearDown(() {
    if (support.existsSync()) support.deleteSync(recursive: true);
  });

  testWidgets(
    'Sample viewing stays private, first real stroke becomes one editable drawing',
    (t) async {
      setupPicker(support.path);
      await t.binding.setSurfaceSize(const Size(980, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      const sample = SampleDrawing.lake;
      // Simulate a working copy edited by an older app.
      final original = (await t.runAsync(() async {
        await gallery.initialize();
        final p = await samples.open(sample);
        final source = SketchStore(p.sketchFile), doc = Sketch();
        await source.open(doc);
        doc.selectLayer(doc.layerCount - 1);
        expect(doc.addLayer(), isTrue);
        doc.renameLayer(doc.activeLayer, 'Earlier artwork');
        await source.save(doc);
        return p;
      }))!;
      final before = original.sketchFile.readAsBytesSync();
      final view = CanvasSnapshot(t);
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> open(String title) async {
        await t.tap(find.text(title));
        await waitFor(t, () => view.canvas.evaluate().isNotEmpty);
        await t.pumpAndSettle();
        await waitFor(t, () {
          final dynamic state = t.state(find.byType(DrawingPage));
          return state.brushPrefs != null;
        });
      }

      Future<void> leave(String title) async {
        await t.tap(find.byType(BackButton));
        await waitFor(
          t,
          () =>
              find.byType(DrawingPage).evaluate().isEmpty &&
              find.text(title).evaluate().isNotEmpty &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty,
        );
        await t.pumpAndSettle();
      }

      await t.pumpWidget(const InkLab());
      await waitFor(t, () => find.text('Samples').evaluate().isNotEmpty);
      await t.pumpAndSettle();
      await tap(find.text('Samples'));
      await open(sample.title);
      final first = editorDocument(t);
      expect(first.layerName(first.activeLayer), 'Earlier artwork');
      final c = t.getCenter(view.canvas);
      final a = await t.startGesture(c - const Offset(25, 0));
      final b = await t.startGesture(c + const Offset(25, 0));
      await b.moveBy(const Offset(32, 10));
      await b.up();
      await a.up();
      await t.pumpAndSettle();
      await tap(find.byTooltip('Layers'));
      await tap(find.text(layerNumber(1)));
      await tap(find.byTooltip('Close layers'));
      expect(first.activeLayer, 0);
      expect(first.undoCount, 0);
      expect(await t.runAsync(() => gallery.list()), isEmpty);
      await leave(sample.title);
      expect(await t.runAsync(() => gallery.list()), isEmpty);
      expect(Directory('${gallery.root.path}/projects').listSync(), isEmpty);

      await open(sample.title);
      final doc = editorDocument(t);
      final layer = doc.activeLayer;
      expect(doc.layerName(layer), 'Earlier artwork');
      final ink = await t.startGesture(
        view.screen(17.5, 22.5),
        kind: PointerDeviceKind.stylus,
      );
      await ink.moveTo(view.screen(37.5, 22.5));
      await ink.up();
      await waitFor(t, () => doc.undoCount == 1);
      await view.settleInk();
      final changed = [
        for (int y = 20; y < 25; y++)
          for (int x = 16; x < 40; x++)
            if (doc.layerPixel(layer, x, y) >>> 24 > 0) (x, y),
      ];
      expect(changed, isNotEmpty);
      final (x, y) = changed.first;
      final pixel = doc.layerPixel(layer, x, y);
      final file = t.widget<DrawingPage>(find.byType(DrawingPage)).sketchFile!;
      await waitFor(t, () => File('${file.parent.path}/name.txt').existsSync());
      final copy = (await t.runAsync(() => gallery.list()))!.single;
      expect(copy.id, isNot(original.id));
      expect(copy.name, '${sample.title} copy');
      expect(
        FileSystemEntity.identicalSync(copy.sketchFile.path, file.path),
        isTrue,
      );
      await tap(find.byTooltip('Undo'));
      expect(doc.layerPixel(layer, x, y), 0);
      await tap(find.byTooltip('Redo'));
      expect(doc.layerPixel(layer, x, y), pixel);
      await leave(copy.name);
      expect((await t.runAsync(() => gallery.list()))!.single.id, copy.id);
      expect(original.sketchFile.readAsBytesSync(), orderedEquals(before));
      await open(copy.name);
      expect(editorDocument(t).layerPixel(layer, x, y), pixel);
      await leave(copy.name);
      await disposePrototypeFixture(t, support);
    },
  );

  test('Selection and cel switches stay private. Layer rename publishes once and survives an interrupted name publication', () async {
    await gallery.initialize();
    late String marker;
    final result = await samples.edit(SampleDrawing.wisp, (p) async {
      marker = await File('${p.directory.path}/.sample-view-v1').readAsString();
      final store = SampleEdit.storeFor(p.sketchFile, p.book);
      final doc = Sketch();
      expect(await store.open(doc), isTrue);
      doc.selectLayer((doc.activeLayer + 1) % doc.layerCount);
      doc.selectFrame(1);
      await store.save(doc);
      expect(await gallery.list(), isEmpty);
      expect(doc.renameLayer(0, 'Flying'), isTrue);
      await store.save(doc);
      expect((await gallery.list()).single.id, p.id);
      expect(doc.renameLayer(0, 'Flying again'), isTrue);
      await store.save(doc);
    });
    final folder = result!.directory;
    // Re-create the on-disk state between the sketch and name renames.
    await File('${folder.path}/.sample-view-v1').writeAsString(marker);
    await File('${folder.path}/name.txt').delete();
    final reopened = GalleryStore(gallery.root);
    final copy = (await reopened.list()).single;
    expect(copy.id, result.id);
    final doc = Sketch();
    await SketchStore(copy.sketchFile).open(doc);
    expect(doc.layerName(0), 'Flying again');
    expect(doc.frameCount, 12);
    expect((await reopened.list()).single.id, copy.id);
    expect(await Directory('${gallery.root.path}/samples').exists(), isFalse);
  });

  test('Page turns do not duplicate a book, adding a page does', () async {
    await gallery.initialize();
    final copy = await samples.edit(SampleDrawing.moon, (p) async {
      final book = p.book!;
      await book.select(1);
      await SampleEdit.afterPageChange(book);
      expect(await gallery.list(), isEmpty);
      await book.edit('add');
      await SampleEdit.afterPageChange(book);
      expect((await gallery.list()).single.book!.count, 3);
    });
    expect(copy!.book!.count, 3);
    expect((await samples.open(SampleDrawing.moon)).book!.count, 2);
  });

  test('A legacy SVG saves its editable source on the first vector edit', () async {
    await gallery.initialize();
    final result = await samples.edit(SampleDrawing.beacon, (p) async {
      final store = SampleEdit.storeFor(p.sketchFile, null);
      final doc = Sketch();
      await store.open(doc);
      expect(doc.vectorFrames, hasLength(1));
      const svg =
          '<svg viewBox="0 0 64 64"><rect x="8" y="7" width="8" height="21" fill="#552211"/></svg>';
      final frame = VectorFrame.parse(svg);
      await store.save(await vectorCover([frame.svg()], frame));
      expect((await gallery.list()).single.id, p.id);
    });
    final reopened = Sketch();
    await SketchStore(result!.sketchFile).open(reopened);
    expect(
      VectorFrame.parse(reopened.vectorFrames!.single).marks,
      hasLength(1),
    );
  });
}
