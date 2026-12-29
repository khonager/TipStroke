import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_resample.dart';
import 'package:ink_lab/sketch.dart';

class _MeasuredPreview extends PreviewWork {
  final watch = Stopwatch();
  final slices = <int>[];

  @override
  Future<bool> pause() async {
    slices.add(watch.elapsedMicroseconds);
    final keepGoing = await super.pause();
    watch.reset();
    return keepGoing;
  }
}

void main() {
  test(
    'downsample a painted 2K canvas without monopolizing the input thread',
    () async {
      final doc = Sketch(width: 2048, height: 2048);
      final tile = Uint32List(Sketch.tilePixels);
      for (var i = 0; i < tile.length; i++) {
        tile[i] = 0xff000000 | i * 31;
      }
      doc.addImportedTiles(0, {
        for (var i = 0; i < doc.tileCount; i++) i: tile,
      });
      final snapshot = doc.snapshotForFramePreview(0);
      Uint8List? previous;
      for (var n = 0; n < 3; n++) {
        final work = _MeasuredPreview();
        work.watch.start();
        final pixels = await resamplePreview(
          snapshot,
          16,
          16,
          null,
          previewWork: work,
        );
        work.slices.add(work.watch.elapsedMicroseconds);
        work.slices.sort();
        expect(pixels, hasLength(16 * 16 * 4));
        if (previous != null) expect(pixels, previous);
        previous = pixels;
        print(
          '2K thumbnail, pass ${n + 1}, maximum synchronous slice ${work.slices.last} µs',
        );
      }
    },
  );
}
