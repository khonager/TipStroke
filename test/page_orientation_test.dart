import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/canvas_resize.dart';
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'support/canvas_snapshot.dart';

void mark(Sketch doc, Offset at) {
  doc
    ..tool = DrawingTool.pen
    ..size = 4
    ..color = 0xff123456
    ..start(at, 1, 0, 0)
    ..finish();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Fit keeps the reopened portrait page and removes temporary tilt',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(
        Sketch(width: 320, height: 180)..galleryRotationQuarterTurns = 3,
      );
      final paper = view.paper;
      final fitted = paper.base;
      paper.rotation = -1.4;
      paper.zoom = 2.0;
      paper.fit();
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      expect(paper.fittedTurns, 3);
      expect(paper.rotation, closeTo(4.712389, .00001));
      expect(paper.base, fitted);
      expect(paper.zoom, 1);
      expect(view.screen(320, 0).dy, lessThan(view.screen(0, 0).dy));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'all turns stream partial tile bands in displayed order at every export scale',
    () {
      final doc = Sketch(width: 267, height: 147);
      mark(doc, const Offset(252, 132));
      for (final step in [1, 2, 4]) {
        final w = (267 + step - 1) ~/ step, h = (147 + step - 1) ~/ step;
        final x = 252 ~/ step, y = 132 ~/ step;
        for (final (turns, px, py) in [
          (0, x, y),
          (1, h - 1 - y, x),
          (2, w - 1 - x, h - 1 - y),
          (3, y, w - 1 - x),
        ]) {
          doc.galleryRotationQuarterTurns = turns;
          final png = img.decodePng(
            encodeArtwork((
              document: doc.snapshotForDisk(),
              format: ArtworkFormat.png,
              divisor: step,
              whitePaper: false,
              quality: null,
            )),
          )!;
          expect((png.width, png.height), turns.isOdd ? (h, w) : (w, h));
          expect(png.getPixel(px, py).r, 0x12);
          expect(png.getPixel(0, 0).a, 0);
        }
      }
    },
  );

  test(
    'displayed left edge expands toward the original bottom after clockwise rotation',
    () async {
      final doc = Sketch(width: 32, height: 18)
        ..galleryRotationQuarterTurns = 1;
      mark(doc, const Offset(8, 8));
      expect(await doc.resizePage(const CanvasEdges(5, 3, 0, 0)), isTrue);
      expect((doc.pageWidth, doc.pageHeight), (23, 35));
      expect(doc.read(11, 8), 0xff123456);
      doc.undo();
      expect((doc.pageWidth, doc.pageHeight), (18, 32));
      expect(doc.read(8, 8), 0xff123456);
    },
  );

  test(
    'gallery exports apply final turn to earlier progress and each animation cel',
    () async {
      final dir = await Directory.systemTemp.createTemp('page-turn');
      addTearDown(() => dir.delete(recursive: true));
      final project = GalleryProject(dir, 'Page', DateTime(2026));
      final store = SketchStore(project.sketchFile);
      final doc = Sketch(width: 32, height: 18);
      mark(doc, const Offset(8, 8));
      final progress = ProgressRecording(
        Directory('${project.sketchFile.path}.progress'),
      );
      await progress.open(doc);
      doc.addFrame();
      mark(doc, const Offset(24, 8));
      progress.capture(doc);
      await progress.drained;
      await store.save(doc);
      final blobs = Directory('${project.sketchFile.path}.tiles');
      final before = await blobs.list().map((e) => e.path).toSet();
      doc.galleryRotationQuarterTurns = 1;
      await store.save(doc);
      expect(await blobs.list().map((e) => e.path).toSet(), before);
      for (final format in [
        BatchFormat.progressSequence,
        BatchFormat.sequence,
      ]) {
        final result = await encodeGallerySelection(
          [project],
          format,
          0,
          (_, _) {},
        );
        final frames = ZipDecoder()
            .decodeBytes(result.bytes)
            .files
            .where((f) => f.name.endsWith('.png'))
            .toList();
        expect(frames.length, 2);
        for (final (i, frame) in frames.indexed) {
          final image = img.decodePng(frame.content)!;
          expect((image.width, image.height), (18, 32));
          expect(image.getPixel(9, 8 + 16 * i).r, 0x12);
        }
      }
    },
  );
}
