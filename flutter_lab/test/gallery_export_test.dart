import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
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
