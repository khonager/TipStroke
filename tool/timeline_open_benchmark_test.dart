import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  test('open a saved timeline with 512 distinct sparse paint tiles', () async {
    final dir = await Directory.systemTemp.createTemp('ts-cel-timing');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/document');
    final doc = Sketch(width: 1024, height: 1024);
    for (int frame = 0; frame < 8; frame++) {
      if (frame > 0) doc.addFrame();
      doc.addImportedTiles(0, {
        for (int tile = 0; tile < 64; tile++)
          tile: Uint32List(Sketch.tilePixels)
            ..[0] = 0xff000000 + frame * 64 + tile,
      });
    }
    await SketchStore(file).save(doc);
    final times = <int>[];
    for (int run = 0; run < 8; run++) {
      final reopened = Sketch();
      final timer = Stopwatch()..start();
      expect(await SketchStore(file).open(reopened), isTrue);
      if (run > 0) times.add(timer.elapsedMilliseconds);
      expect(reopened.frameCount, 8);
      for (int f = 0; f < 8; f++) {
        reopened.selectFrame(f);
        for (int tile = 0; tile < 64; tile++) {
          expect(
            reopened.read((tile % 8) * 128, (tile ~/ 8) * 128),
            0xff000000 + f * 64 + tile,
          );
        }
      }
    }
    final firstFrameMs = <int>[], allFramesMs = <int>[];
    for (var run = 0; run < 8; run++) {
      final timer = Stopwatch()..start();
      await SketchStore(file).withAnimationFrames((selected, read) async {
        for (var f = 0; f < selected.frameCount; f++) {
          final frame = await read!(f);
          if (run > 0 && f == 0) firstFrameMs.add(timer.elapsedMilliseconds);
          expect(frame.allocatedTileCount, 64);
          for (var i = 0; i < 64; i++) {
            expect(
              frame.read(i % 8 * 128, i ~/ 8 * 128),
              0xff000000 + f * 64 + i,
            );
          }
        }
      });
      if (run > 0) allFramesMs.add(timer.elapsedMilliseconds);
    }
    print('PAGED FIRST FRAME MS: ${firstFrameMs..sort()}');
    print('PAGED ALL FRAMES INCLUDING PIXEL CHECKS MS: ${allFramesMs..sort()}');
    print('TIMELINE OPEN MS: ${times..sort()}');
  });
}
