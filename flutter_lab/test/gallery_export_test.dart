import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/painting.dart' show MemoryImage;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_inspection.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  test(
    'inspection loops only visible multi-frame timelines at reduced size',
    () async {
      final root = await Directory.systemTemp.createTemp('inspect-animation');
      addTearDown(() => root.delete(recursive: true));
      final gallery = GalleryStore(root);
      await gallery.initialize();
      final doc = Sketch(width: 768, height: 384)..setFps(10);
      final cache = InspectionCache();
      final single = await gallery.create(
        'Still',
        initializeDrawing: (file) => SketchStore(file).save(doc),
      );
      await File(
        '${single.sketchFile.path}.timeline-visible',
      ).writeAsString('true');
      final still = await cache.load(single) as MemoryImage;
      expect(img.decodePng(still.bytes)!.width, 768);

      doc
        ..setExposure(3)
        ..addFrame()
        ..setExposure(1)
        ..tool = DrawingTool.pen
        ..size = 32
        ..color = 0xff000000
        ..start(const Offset(100, 100), 1, 0, 0)
        ..finish();
      final project = await gallery.create(
        'Animated',
        initializeDrawing: (file) => SketchStore(file).save(doc),
      );
      final animated = await cache.load(project) as MemoryImage;
      final gif = img.decodeGif(animated.bytes)!;
      expect((gif.width, gif.height), (384, 192));
      expect(gif.frames.map((f) => f.frameDuration), [300, 100]);
      expect(gif.frames.first.getPixel(50, 50).r, greaterThan(200));
      expect(gif.frames.last.getPixel(50, 50).r, lessThan(50));
      final preference = File('${project.sketchFile.path}.timeline-visible');
      await preference.writeAsString('false');
      final hidden = await cache.load(project) as MemoryImage;
      expect(img.decodePng(hidden.bytes)!.width, 768);
      await preference.writeAsString('true');
      expect(
        img
            .decodeGif((await cache.load(project) as MemoryImage).bytes)!
            .numFrames,
        2,
      );
    },
  );
  test(
    'paged gallery GIF keeps the selected cel, background, holds and ping-pong order',
    () async {
      final root = await Directory.systemTemp.createTemp('gallery-cels');
      addTearDown(() => root.delete(recursive: true));
      final gallery = GalleryStore(root);
      await gallery.initialize();
      final doc = Sketch(width: 16, height: 16)
        ..tool = DrawingTool.pen
        ..size = 4
        ..setFps(10);
      const colors = [0xffcc0000, 0xff00cc00, 0xff0000cc];
      for (var i = 0; i < colors.length; i++) {
        if (i > 0) doc.addFrame();
        doc
          ..color = colors[i]
          ..start(const Offset(4, 4), 1, 0, 0)
          ..finish();
      }
      doc.setExposure(2); // Last drawing holds across the turnaround.
      doc.selectFrame(0);
      doc.setExposure(3);
      doc.selectFrame(1);
      doc.setExposure(2);
      doc.setPlaybackMode(PlaybackMode.pingPong);
      doc.addLayer();
      doc.setTimelineBackground(1, true);
      doc
        ..color = 0xff111111
        ..start(const Offset(12, 12), 1, 0, 0)
        ..finish();
      final project = await gallery.create(
        'Cels',
        initializeDrawing: (f) => SketchStore(f).save(doc),
      );
      final result = await encodeGallerySelection(
        [project],
        BatchFormat.gif,
        0,
        (_, _) {},
      );
      final frames = img.decodeGif(result.bytes)!.frames;
      expect(frames.map((f) => f.frameDuration), [300, 200, 300, 200, 200]);
      for (final (i, channel) in [0, 1, 2, 1, 0].indexed) {
        final ink = frames[i].getPixel(4, 4);
        expect([ink.r, ink.g, ink.b][channel], greaterThan(180));
        expect(frames[i].getPixel(12, 12).r, lessThan(40));
      }
    },
  );
  test(
    'gallery exports a progress GIF directly from its recorded steps',
    () async {
      final root = await Directory.systemTemp.createTemp('gallery-recording');
      addTearDown(() => root.delete(recursive: true));
      final gallery = GalleryStore(root);
      await gallery.initialize();
      final doc = Sketch(width: 16, height: 16);
      final project = await gallery.create(
        'Progress',
        initializeDrawing: (file) => SketchStore(file).save(doc),
      );
      final archive = ProgressRecording(
        Directory('${project.sketchFile.path}.progress'),
      );
      await archive.open(doc);
      doc
        ..tool = DrawingTool.pen
        ..color = 0xff0000ff
        ..size = 4
        ..start(const Offset(8, 8), 1, 0, 0)
        ..finish();
      archive.capture(doc);
      await archive.drained;
      // Timeline cels are independent of the already recorded images.
      final writer = File('${archive.directory.path}/current');
      await writer.writeAsString('damaged capture state');
      await project.sketchFile.writeAsString('unavailable working drawing');
      final result = await encodeGallerySelection(
        [project],
        BatchFormat.progressGif,
        0,
        (_, _) {},
      );
      final gif = img.decodeGif(result.bytes)!;
      expect([gif.width, gif.height, gif.numFrames], [16, 16, 2]);
      expect(gif.frames.first.getPixel(8, 8).r, greaterThan(200));
      expect(gif.frames.last.getPixel(8, 8).r, lessThan(50));
      expect(await writer.readAsString(), 'damaged capture state');
      expect(
        await project.sketchFile.readAsString(),
        'unavailable working drawing',
      );
    },
  );
  test(
    'editable export keeps stack name, member order and saved pixels',
    () async {
      final root = await Directory.systemTemp.createTemp('gallery-album');
      addTearDown(() => root.delete(recursive: true));
      final store = GalleryStore(root);
      await store.initialize();
      final docs = <GalleryProject>[];
      for (final (name, color) in [
        ('Standalone', 0xff102080),
        ('First', 0xff803010),
        ('Second', 0xff408010),
      ]) {
        final doc = Sketch(width: 32, height: 24)
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..size = 8
          ..color = color
          ..start(const Offset(12, 12), 1, 0, 0)
          ..finish();
        docs.add(
          await store.create(
            name,
            initializeDrawing: (file) => SketchStore(file).save(doc),
          ),
        );
      }
      final package = await encodeGallerySelection(
        docs,
        BatchFormat.editable,
        0,
        (_, _) {},
        stacks: [
          (name: 'Album', members: [2, 1]),
        ],
      );
      final file = await File(
        '${root.path}/Album.tipstroke',
      ).writeAsBytes(package.bytes);
      final restored = <(String, String?, int)>[];
      await visitNativePackage(file, (_, name, sketch, stack) async {
        restored.add((name, stack, sketch.layerPixel(0, 12, 12)));
      });
      expect(restored, [
        ('Standalone', null, 0xff102080),
        ('Second', 'Album', 0xff408010),
        ('First', 'Album', 0xff803010),
      ]);
    },
  );

  test(
    'gallery export serializes selected drawings and keeps equal names distinct',
    () async {
      final root = await Directory.systemTemp.createTemp('gallery-batch');
      addTearDown(() => root.delete(recursive: true));
      final store = GalleryStore(root);
      await store.initialize();
      final docs = <GalleryProject>[];
      for (final color in [0xffea0011, 0xff0011ea]) {
        final doc = Sketch(width: 16, height: 8)
          ..tool = DrawingTool.pen
          ..size = 6
          ..color = color;
        doc.start(const Offset(4, 4), 1, 0, 0);
        doc.finish();
        docs.add(
          await store.create(
            'One / two',
            initializeDrawing: (f) => SketchStore(f).save(doc),
          ),
        );
      }
      final seen = <int>[];
      final packed = await encodeGallerySelection(
        docs,
        BatchFormat.png,
        0,
        (i, _) => seen.add(i),
      );
      expect(seen, [0, 1]);
      expect(packed.mime, 'application/zip');
      final archive = ZipDecoder().decodeBytes(packed.bytes);
      expect(archive.files.map((f) => f.name), [
        '001-One _ two.png',
        '002-One _ two.png',
      ]);
      expect(img.decodePng(archive.files.last.content)!.getPixel(4, 4).b, 234);
      await expectLater(
        encodeGallerySelection(docs, BatchFormat.gif, 0, (_, __) {}),
        throwsStateError,
      );
    },
  );
}
