import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/world_export_file.dart';

import 'world_export_test.dart' show strokes, pen;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const area = Rect.fromLTWH(-31, -54, 389, 301);

  test('Only matching local work can predict a PNG and incomplete phases have no ETA', () {
    final samples = WorldExportTimings();
    expect(samples.estimate(area, 7, 4, false), isNull);
    samples.record(area, 7, 1, false, 1000);
    final scaled = samples.estimate(area, 7, 4, false)!;
    expect(scaled.$1, greaterThan(1000));
    expect(scaled.$2, greaterThan(scaled.$1));
    expect(
      samples.estimate(area.shift(const Offset(2, 1)), 7, 4, false),
      isNull,
    );
    expect(samples.estimate(area, 8, 4, false), isNull);
    expect(samples.estimate(area, 7, 4, true), isNull);
    samples.record(area, 7, 4, true, 20000);
    expect(samples.estimate(area, 7, 4, true), (14000, 28000));
    expect(samples.estimate(area, 7, 2, true), isNull);
    final p = WorldExportProgress(1024, 512)..beginRemix(2);
    expect(p.remainingTileMs(nowMs: 9000), isNull);
    p.beginTiles();
    final elapsed = p.elapsedMs;
    expect(p.remainingTileMs(nowMs: elapsed + 900), isNull);
    p.completed = 4;
    expect(p.remainingTileMs(nowMs: elapsed + 400), closeTo(400, 5));
    p.completed = 7;
    expect(p.remainingTileMs(nowMs: elapsed + 700), closeTo(100, 5));
    p.phase = WorldExportPhase.saving;
    expect(p.remainingTileMs(nowMs: elapsed + 800), isNull);
    // The 4 MiB writer reduces a band to 64 rows at this width.
    expect(WorldExportProgress.tilesFor(16384, 129), 64 * 3);
    expect(WorldExportProgress.tilesFor(1048577, 2), 4097 * 2);
    expect(WorldExportProgress(1, 2000000).rgba.length, 192 * 4);
  });

  for (final (scale, mode, wash) in const [
    (1, WorldExportMode.keepPigment, false),
    (4, WorldExportMode.keepPigment, false),
    (1, WorldExportMode.keepPigment, true),
    (4, WorldExportMode.keepPigment, true),
    (4, WorldExportMode.recomputeWatercolor, true),
  ]) {
    test(
      'Actual PNG pixels and tile order · ${scale}x $mode wash=$wash',
      () async {
        final folder = await Directory.systemTemp.createTemp('progress-');
        addTearDown(() => folder.delete(recursive: true));
        final book = WorldBook();
        addTearDown(book.dispose);
        await book.pen(
          [pen(14, -28, 0), pen(200, 147, 1)],
          color: 0xaaf08126,
          width: 11,
        );
        if (wash) {
          for (final stroke in strokes) {
            await book.wash(stroke);
          }
        }
        final revision = book.revision;
        final base = await book.exportRegion(folder, area, scale, mode: mode);
        final w = 389 * scale, h = 301 * scale;
        final p = WorldExportProgress(w, h);
        int last = 0;
        final phases = <WorldExportPhase>{};
        final output = await book.exportRegion(
          folder,
          area,
          scale,
          mode: mode,
          progress: p,
          check: () {
            phases.add(p.phase);
            expect(p.completed, inInclusiveRange(last, last + 1));
            last = p.completed;
            if (last == 1) {
              expect(p.rgba.any((v) => v > 0), isTrue);
              expect(
                p.rgba.skip(p.rgba.length * 9 ~/ 10).every((v) => v == 0),
                isTrue,
              );
            }
          },
        );
        expect(book.revision, revision);
        expect(phases.contains(WorldExportPhase.verifying), isTrue);
        expect(p.completed, p.total);
        expect(p.remixed, p.commands);
        expect(p.commands > 0, mode == WorldExportMode.recomputeWatercolor);
        final bytes = await output.readAsBytes();
        expect(listEquals(bytes, await base.readAsBytes()), isTrue);
        final decoded = img.decodePng(bytes)!;
        expect((decoded.width, decoded.height), (w, h));
        expect(p.rgba.length, lessThanOrEqualTo(192 * 192 * 4));
        int errors = 0, nonempty = 0;
        for (var y = 0; y < p.previewHeight; y++) {
          for (var x = 0; x < p.previewWidth; x++) {
            final pixel = decoded.getPixel(
              ((x + .5) * w / p.previewWidth).floor(),
              ((y + .5) * h / p.previewHeight).floor(),
            );
            final i = (x + y * p.previewWidth) * 4;
            if (pixel.a > 0) nonempty++;
            if (p.rgba[i + 3] != pixel.a ||
                p.rgba[i] != (pixel.r * pixel.a / 255).round() ||
                p.rgba[i + 1] != (pixel.g * pixel.a / 255).round() ||
                p.rgba[i + 2] != (pixel.b * pixel.a / 255).round())
              errors++;
          }
        }
        expect(nonempty, greaterThan(0));
        expect(errors, 0);
      },
    );
  }
}
