import 'dart:io';

import 'package:flutter/material.dart';
import 'package:ink_lab/gallery_page.dart';

import 'package:flutter/foundation.dart';

import 'package:flutter_test/flutter_test.dart';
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
      for (var i = 0; i < 250 && target.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(target, findsOneWidget);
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
    test(
      'Reopen ${sample.title} from the gallery',
      () async {
        if (sample == SampleDrawing.flight) {
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
        }
        final root = await Directory.systemTemp.createTemp('tipstroke-samples');
        addTearDown(() => root.delete(recursive: true));
        final store = GalleryStore(root);
        await store.initialize();
        await store.create(sample.title, initializeDrawing: sample.initialize);
        final project = (await store.list()).single;
        final doc = Sketch();
        await SketchStore(project.sketchFile).open(doc);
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
          case SampleDrawing.crane:
          case SampleDrawing.seed:
            final book = project.book!;
            expect(
              book.layout,
              sample == SampleDrawing.crane
                  ? PageLayout.left
                  : PageLayout.right,
            );
            expect(book.count, 2);
            expect(book.selected, 0);
            final second = Sketch();
            await SketchStore(book.artwork(await book.idAt(1))).open(second);
            expect(
              second.layerPixel(0, 256, 256),
              isNot(doc.layerPixel(0, 256, 256)),
            );
            expect(doc.layerPhoto(0), isNull);
          case SampleDrawing.lake:
            expect((doc.width, doc.height, doc.layerCount), (64, 64, 2));
            expect(doc.layerPixel(0, 41, 27), 0xfffff7bd);
          case SampleDrawing.cafe:
            expect(doc.layerPhoto(0), isNotNull);
          case SampleDrawing.tide:
          case SampleDrawing.flight:
            final asset = doc.videoEdit!.assets.values.single;
            expect(asset.kind, sample == SampleDrawing.tide ? 'gif' : 'video');
            expect(
              await File('${project.directory.path}/media/${asset.fileName}')
                  .exists(),
              isTrue,
            );
        }
      },
      skip:
          sample == SampleDrawing.flight &&
          (!Platform.isLinux ||
              Process.runSync('which', ['ffprobe']).exitCode != 0),
    );
  }
}
