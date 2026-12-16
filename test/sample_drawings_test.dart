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
  testWidgets('Pick a sample on a narrow phone', (t) async {
    await t.binding.setSurfaceSize(const Size(340, 620));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final root = Directory.systemTemp.createTempSync('sample-gallery');
    addTearDown(() => root.deleteSync(recursive: true));
    await t.pumpWidget(
      MaterialApp(
        home: GalleryPage(
          supportDirectory: root,
          editor: (project) => Scaffold(body: Text('Editing ${project.name}')),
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
    await t.tap(find.byTooltip('Import'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Sample drawings'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text(SampleDrawing.wisp.title));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await waitFor(find.text('Editing ${SampleDrawing.wisp.title}'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  });
  for (final sample in SampleDrawing.values) {
    test('Reopen ${sample.title} from the gallery', () async {
      final root = await Directory.systemTemp.createTemp('tipstroke-samples');
      addTearDown(() => root.delete(recursive: true));
      final store = GalleryStore(root);
      await store.initialize();
      await store.create(sample.title, initializeDrawing: sample.initialize);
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
