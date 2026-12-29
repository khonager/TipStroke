import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/sample_drawings.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/vector_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Open, keep and delete samples on a narrow phone', (t) async {
    await t.binding.setSurfaceSize(const Size(340, 620));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final root = Directory.systemTemp.createTempSync('sample-gallery');
    addTearDown(() => root.deleteSync(recursive: true));
    await t.pumpWidget(
      MaterialApp(
        home: GalleryPage(
          supportDirectory: root,
          editor: (project) =>
              Scaffold(appBar: AppBar(), body: Text('Editing ${project.name}')),
        ),
      ),
    );
    Future<void> waitFor(Finder target) async {
      for (var i = 0; i < 2400 && target.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(
        target,
        findsOneWidget,
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' '),
      );
    }

    await waitFor(
      find.byWidgetPredicate(
        (w) =>
            w is PopupMenuButton<String> && w.tooltip == 'Import' && w.enabled,
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Samples'), findsOneWidget);
    await t.tap(find.text('Samples'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Import'), findsNothing);
    await t.tap(find.text(SampleDrawing.wisp.title));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await waitFor(find.text('Editing ${SampleDrawing.wisp.title}'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pageBack();
    final ready = find.byWidgetPredicate(
      (w) =>
          w is IconButton &&
          w.tooltip == 'Delete Samples' &&
          w.onPressed != null,
    );
    await waitFor(ready);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Options for ${SampleDrawing.wisp.title}'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save a copy'));
    await waitFor(find.textContaining('Saved “'));
    await waitFor(ready);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete Samples'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await waitFor(find.text('${SampleDrawing.wisp.title} copy'));
    expect(find.text('Samples'), findsNothing);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Gallery options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Restore Samples'));
    await waitFor(find.text('Samples'));
    expect(find.text('${SampleDrawing.wisp.title} copy'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test('Samples are lazy, versioned and separate from saved edits', () async {
    final root = await Directory.systemTemp.createTemp('sample-lifecycle');
    addTearDown(() => root.delete(recursive: true));
    final store = GalleryStore(root);
    await store.initialize();
    final samples = SampleLibrary(store);
    await samples.load();
    final cache = Directory('${root.path}/samples');
    expect(samples.visible, isTrue);
    expect(await cache.exists(), isFalse);
    const sample = SampleDrawing.lake;
    final working = await samples.open(sample);
    final file = SketchStore(working.sketchFile);
    final drawing = Sketch();
    await file.open(drawing);
    drawing.renameLayer(0, 'My sunset');
    await file.save(drawing);
    expect(await store.list(), isEmpty);
    await samples.load();
    expect(samples.opened.keys, [sample.id]);
    const pending = 'thumbnail.png.123.tmp';
    await File('${working.directory.path}/$pending').writeAsString('partial');
    final saved = await samples.saveCopy(sample);
    expect(await File('${saved.directory.path}/$pending').exists(), isFalse);
    expect(saved.id, isNot(working.id));
    final retired = await working.directory.rename(
      '${cache.path}/sample-lake-v0',
    );
    await samples.load();
    expect(await retired.exists(), isTrue);
    Future<void> checkRetired() async {
      final preserved = Sketch();
      expect(await SketchStore(File('${retired.path}/sketch.bin')).open(preserved), isTrue);
      expect(preserved.layerName(0), 'My sunset');
    }
    await checkRetired();
    final fresh = await samples.open(sample);
    final updated = Sketch();
    await SketchStore(fresh.sketchFile).open(updated);
    expect(updated.layerName(0), 'Sunset');
    await samples.remove();
    await checkRetired();
    expect(await File('${root.path}/samples.removed').exists(), isFalse);
    final next = SampleLibrary(store);
    await next.load();
    expect(next.visible, isFalse);
    expect((await store.list()).single.id, saved.id);
    final kept = Sketch();
    await SketchStore(saved.sketchFile).open(kept);
    expect(kept.layerName(0), 'My sunset');
    await next.restore();
    expect(next.visible, isTrue);
    await checkRetired();
  });
  for (final sample in SampleDrawing.values) {
    test('Reopen ${sample.title} from the gallery', () async {
      final root = await Directory.systemTemp.createTemp('tipstroke-samples');
      addTearDown(() => root.delete(recursive: true));
      final store = GalleryStore(root);
      await store.initialize();
      final library = SampleLibrary(store);
      await library.load();
      if (sample == SampleDrawing.moon || sample == SampleDrawing.orbit) {
        await library.open(sample);
      }
      await library.saveCopy(sample);
      await library.remove();
      final project = (await store.list()).single;
      final doc = Sketch();
      await SketchStore(project.sketchFile).open(doc);
      void checkLayers(Sketch drawing) {
        expect(drawing.layerCount, greaterThanOrEqualTo(3));
        final layers = List.generate(drawing.layerCount, (i) => i);
        expect(
          layers.any(
            (i) =>
                drawing.layerBlendMode(i) != LayerBlendMode.normal &&
                drawing.layerOpacity(i) < 1,
          ),
          isTrue,
        );
        for (final layer
            in drawing.snapshotForDisk(currentFrameOnly: true).layers) {
          expect(layer.tiles, isNotEmpty);
        }
        expect(layers.map(drawing.layerName), isNot(contains('Layer 1')));
      }

      if (sample != SampleDrawing.beacon) checkLayers(doc);
      switch (sample) {
        case SampleDrawing.wisp:
          expect(doc.frameCount, 12);
          expect(doc.isTimelineBackground(0), isTrue);
          final first = doc.layerPixel(1, 32, 13);
          doc.selectFrame(3);
          expect(doc.layerPixel(1, 32, 13), isNot(first));
        case SampleDrawing.beacon:
          expect(
            VectorFrame.parse(doc.vectorFrames!.single).marks.length,
            greaterThan(10),
          );
        case SampleDrawing.moon:
        case SampleDrawing.garden:
          final book = project.book!;
          expect(
            book.layout,
            sample == SampleDrawing.moon ? PageLayout.left : PageLayout.right,
          );
          expect(book.count, 2);
          expect(book.selected, 0);
          final second = Sketch();
          await SketchStore(book.artwork(await book.idAt(1))).open(second);
          checkLayers(second);
          expect(
            second.compositePixel(256, 150),
            isNot(doc.compositePixel(256, 150)),
          );
          expect(doc.layerPhoto(0), isNull);
        case SampleDrawing.lake:
          expect((doc.width, doc.height, doc.layerCount), (64, 64, 4));
          expect(doc.layerPixel(0, 41, 27), 0xfffff7bd);
        case SampleDrawing.chart:
          expect(doc.layerPhoto(0), isNotNull);
        case SampleDrawing.tide:
        case SampleDrawing.orbit:
          if (sample == SampleDrawing.orbit) {
            expect(doc.frameCount, 14);
            for (int i = 0; i < 14; i++) {
              expect(doc.frameSourceTimeUs(i), i * 500000);
              doc.seekVideo(i * 500000);
              expect(
                doc.snapshotForDisk(currentFrameOnly: true).layers.last.tiles,
                isNotEmpty,
              );
            }

            expect(doc.videoEdit!.durationUs, 7000000);
            expect(doc.isTimelineBackground(0), isTrue);
          }
          final asset = doc.videoEdit!.assets.values.single;
          expect(asset.kind, sample == SampleDrawing.tide ? 'gif' : 'video');
          final imported = File(
            '${project.directory.path}/media/${asset.fileName}',
          );
          final source = File(
            'tool/samples/${sample == SampleDrawing.tide ? 'tide.gif' : 'orbit.mp4'}',
          );
          expect(
            await imported.readAsBytes(),
            orderedEquals(await source.readAsBytes()),
          );
      }
    });
  }
}
