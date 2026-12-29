import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/sketch.dart';

// Compare the canvas before and after a portable tip round trip. Optional
// artist files stay outside the checkout, including all generated previews.
List<int> sample(LibraryBrush brush, double pressure, {required bool tap}) {
  final sketch = Sketch(width: tap ? 140 : 360, height: 140)
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..size = 84
    ..color = 0xffff0000;
  sketch.start(const Offset(70, 70), pressure, 0, 0);
  if (!tap) {
    for (int x = 71; x <= 290; x++) {
      sketch.extend(Offset(x.toDouble(), 70), pressure, 0, 0);
    }
  }
  sketch.finish();
  return [
    for (int y = 0; y < 140; y++)
      for (int x = 0; x < (tap ? 140 : 360); x++) sketch.read(x, y),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('tap and fixed pressure strokes replay after portable exchange', () async {
    const input = String.fromEnvironment('BRUSH_COMPARISON');
    final file = File(
      input.isEmpty ? 'test/fixtures/procreate/Atomizer.brush' : input,
    );
    expect(file.lengthSync(), lessThanOrEqualTo(maxBrushFileBytes));
    final tips = (await convertProcreate(
      file.uri.pathSegments.last,
      file.readAsBytesSync(),
    )).pack.brushes;
    final output = input.isEmpty
        ? null
        : Directory.systemTemp.createTempSync('brush-review-');
    if (output != null) print('Private brush sheets: ${output.path}');
    for (int start = 0; start < tips.length; start += 10) {
      final rows = tips.skip(start).take(10).toList();
      final page = img.Image(width: 1230, height: rows.length * 170)
        ..clear(img.ColorRgb8(255, 255, 255));
      final dark =
          output == null
                ? null
                : img.Image(width: 1230, height: rows.length * 170)
            ?..clear(img.ColorRgb8(22, 22, 33));
      for (final (row, tip) in rows.indexed) {
        final copy = decodeBrushFile(encodeBrushFile([tip])).brushes.single;
        final top = 170 * row;
        img.drawString(
          page,
          '${start + row + 1}  ${tip.name}     Tap / 25% / 60% / 100%',
          font: img.arial14,
          x: 12,
          y: top + 5,
          color: img.ColorRgb8(40, 40, 40),
        );
        if (dark != null) {
          img.drawString(
            dark,
            '${start + row + 1}  ${tip.name}     Tap / 25% / 60% / 100%',
            font: img.arial14,
            x: 12,
            y: top + 5,
            color: img.ColorRgb8(240, 240, 240),
          );
        }
        int left = 0, painted = 0;
        for (final (index, p) in [1.0, .25, .6, 1.0].indexed) {
          final tap = index == 0, w = tap ? 140 : 360;
          final data = sample(tip, p, tap: tap);
          final replay = sample(copy, p, tap: tap);
          for (int i = 0; i < data.length; i++) {
            if (data[i] != replay[i])
              fail(
                'Replay mismatch at tip ${start + row + 1}, column $index, pixel $i',
              );
            final alpha = data[i] >>> 24;
            if (alpha > 0) painted++;
            void paint(img.Image target, int base) {
              final rgb = Sketch.blend(base, data[i], 1);
              target.setPixelRgb(
                left + i % w,
                top + 25 + i ~/ w,
                (rgb >> 16) & 255,
                (rgb >> 8) & 255,
                rgb & 255,
              );
            }

            paint(page, 0xffffffff);
            if (dark != null) paint(dark, 0xff161621);
          }
          left += w;
        }
        expect(painted, greaterThan(0), reason: 'Empty row ${start + row + 1}');
      }
      if (output != null && dark != null) {
        File('${output.path}/dark-${start ~/ 10 + 1}.png')
            .writeAsBytesSync(img.encodePng(dark));
        File('${output.path}/page-${start ~/ 10 + 1}.png')
            .writeAsBytesSync(img.encodePng(page));
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
