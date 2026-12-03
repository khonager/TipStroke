// flutter test tool/opacity_preview_benchmark_test.dart -r expanded
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tile_overview.dart';

void main() {
  test('120 single-layer opacity slider updates at 8K', () {
    final doc = Sketch(width: 8192, height: 8192);
    final tile = Uint32List(Sketch.tilePixels)
      ..fillRange(0, Sketch.tilePixels, 0xff442255);
    doc.addImportedTiles(0, {for (int i = 0; i < doc.tileCount; i++) i: tile});
    final times = <int>[];
    for (int pass = 0; pass < 15; pass++) {
      final clock = Stopwatch()..start();
      for (int i = 0; i < 120; i++) {
        doc.previewLayerAppearance(0, i / 120, LayerBlendMode.normal);
      }
      clock.stop();
      if (pass > 3) times.add(clock.elapsedMicroseconds);
      expect(
        doc.compositeTile(0, showAppearancePreview: true)!.first >>> 24,
        253,
      );
      doc.clearLayerAppearancePreview();
    }
    times.sort();
    print('120 updates median microseconds: ${times[times.length ~/ 2]}');
  });

  test('visible opacity preparation on a zoomed dense 8K canvas', () {
    final doc = Sketch(width: 8192, height: 8192);
    final ink = Uint32List(Sketch.tilePixels)..[0] = 0xff224466;
    final tiles = {for (var i = 0; i < doc.tileCount; i++) i: ink};
    doc.addImportedTiles(0, tiles);
    doc.addLayer();
    doc.addImportedTiles(1, tiles);
    const viewport = Rect.fromLTWH(1792, 1792, 256, 256);
    final samples = <int>[];
    for (var pass = 0; pass < 12; pass++) {
      final clock = Stopwatch()..start();
      var count = 0;
      for (var i = 0; i < 1000; i++) {
        count += doc.opacityWarmTiles(1, viewport).length;
      }
      final elapsed = clock.elapsedMicroseconds;
      expect(count, 4000);
      if (pass >= 2) samples.add(elapsed);
    }
    samples.sort();
    print(
      '8K visible tile lookup: ${samples[samples.length ~/ 2]} µs per 1000',
    );
  });

  test('cost of rebuilding 16 visible tiles during an opacity preview', () {
    const cache = String.fromEnvironment(
      'TIPSTROKE_OPACITY_CACHE',
      defaultValue: 'sweep',
    );
    expect(['sweep', 'cold', 'prepare'], contains(cache));
    const runLength = int.fromEnvironment(
      'TIPSTROKE_OPACITY_RUN_LENGTH',
      defaultValue: 1,
    );
    expect(runLength, greaterThan(0));
    for (final layers in [1, 4]) {
      final doc = Sketch(width: 4096, height: 4096);
      final indices = [
        for (var y = 14; y < 18; y++)
          for (var x = 14; x < 18; x++) y * doc.columns + x,
      ];
      for (var layer = 0; layer < layers; layer++) {
        if (layer > 0) expect(doc.addLayer(), isTrue);
        final alpha = layer == 0 ? 0xff000000 : 0x7f000000;
        final tiles = <int, Uint32List>{};
        for (final index in indices) {
          final pixels = Uint32List(Sketch.tilePixels);
          for (var i = 0; i < pixels.length; i++) {
            final pattern =
                (i ~/ runLength) * 0x7f4a7c15 +
                index * 0x342ab29f +
                0x71bc * layer;
            pixels[i] = alpha | (pattern & 0xffffff);
          }
          tiles[index] = pixels;
        }
        doc.addImportedTiles(layer, tiles);
      }

      for (final step in [1, 4]) {
        final times = <int>[];
        int? previousAlpha;
        for (var i = 0; i < 17; i++) {
          if (cache != 'sweep') {
            doc.clearLayerAppearancePreview();
            doc.releaseOpacityPreviewCache();
          }
          if (cache == 'prepare' && layers > 1) {
            for (final index in indices) {
              expect(doc.warmOpacityTile(layers - 1, index), isTrue);
            }
          }
          final clock = Stopwatch()..start();
          doc.previewLayerAppearance(
            layers - 1,
            i.isEven ? .2 : .8,
            LayerBlendMode.normal,
          );
          var alphaSum = 0;
          for (final index in indices) {
            final tile = doc.compositeTile(index, showAppearancePreview: true)!;
            alphaSum += tileBgra(tile, Sketch.tileSize, step)[3];
          }
          if (i > 4) times.add(clock.elapsedMicroseconds);
          if (layers == 1) expect(alphaSum, isNot(previousAlpha));
          previousAlpha = alphaSum;
        }
        times.sort();
        print(
          '$layers layers, overview step $step, $cache: ${times[times.length ~/ 2]} µs',
        );
      }
    }
  });

  test('two-layer opacity over clear and painted pixels', () {
    for (final solid in [false, true]) {
      final doc = Sketch(width: 512, height: 512);
      for (var layer = 0; layer < 2; layer++) {
        if (layer > 0) doc.addLayer();
        final tiles = <int, Uint32List>{};
        for (var index = 0; index < doc.tileCount; index++) {
          final tile = Uint32List(Sketch.tilePixels);
          for (var i = 0; i < tile.length; i++) {
            if (layer == 0 && !solid && i % 8 != 0) continue;
            tile[i] =
                (i % 192 + 63) << 24 |
                ((i * 33157 + index * 7919 + layer * 31) & 0xffffff);
          }
          tiles[index] = tile;
        }
        doc.addImportedTiles(layer, tiles);
      }
      final samples = <int>[];
      var checksum = 0;
      for (var i = 0; i < 50; i++) {
        final sw = Stopwatch()..start();
        doc.previewLayerAppearance(1, (i + 1) / 51, LayerBlendMode.normal);
        for (var key = 0; key < doc.tileCount; key++) {
          checksum ^= doc.compositeTile(
            key,
            showAppearancePreview: true,
          )![i + 11];
        }
        if (i > 9) samples.add(sw.elapsedMicroseconds);
      }
      samples.sort();
      expect(checksum, solid ? 1067358 : 1067451);
      print('dense=$solid median=${samples[20]} microseconds');
    }
  });
}
