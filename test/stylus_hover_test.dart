import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/stylus_hover.dart';

void main() {
  testWidgets('2000 px moving rim retains dark and light pixels between screen pixels', (t) async {
    const ratio = 2.5;
    final point = ValueNotifier<Offset?>(null);
    addTearDown(point.dispose);
    final painter = StylusHoverPainter(point, const Offset(-480, -230), 0,
        .25, const Size(3000, 3000), 2000, ratio);
    for (final dx in [0.0, .4, .8, 1.2]) {
      point.value = Offset(1000 + dx, 1000);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(ratio);
      canvas.drawColor(const Color(0xff808080), ui.BlendMode.src);
      painter.paint(canvas, const Size(40, 40));
      final picture = recorder.endRecording();
      final values = await t.runAsync(() async {
        final image = await picture.toImage(100, 100);
        try {
          final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          return [for (int x = 43; x < 58; x++) pixels.getUint8((50 * 100 + x) * 4)];
        } finally {
          image.dispose();
          picture.dispose();
        }
      });
      expect(values!.any((v) => v < 60), isTrue);
      expect(values.any((v) => v > 220), isTrue);
    }
  });

  testWidgets(
    'wide hover draws its real rim across 500 px and stays visible when clipped',
    (tester) async {
      const extent = 160;
      const center = Offset(320, 320), scale = .25;
      final point = ValueNotifier<Offset?>(center);
      addTearDown(point.dispose);
      for (final diameter in [480.0, 500.0, 512.0, 515.0, 516.0, 517.0, 560.0, 1032.0]) {
        final painter = StylusHoverPainter(
          point,
          Offset.zero,
          0,
          scale,
          const Size(640, 640),
          diameter,
          1,
        );
        final recorder = ui.PictureRecorder();
        painter.paint(Canvas(recorder), const Size.square(160));
        final picture = recorder.endRecording();
        final bytes = await tester.runAsync(() async {
          final image = await picture.toImage(extent, extent);
          try {
            return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          } finally {
            image.dispose();
            picture.dispose();
          }
        });
        int alpha(int x) => bytes!.getUint8((80 * extent + x) * 4 + 3);
        expect(
          alpha(80),
          greaterThan(200),
          reason: 'center at diameter $diameter',
        );
        expect(alpha(90), 0);
        final edge = (80 + diameter * scale / 2).floor();
        if (edge < extent) {
          expect(
            alpha(edge),
            greaterThan(80),
            reason: 'rim at diameter $diameter',
          );
          expect([alpha(edge - 1), alpha(edge), alpha(edge + 1)].reduce((a, b) => a > b ? a : b),
              greaterThan(225), reason: 'rim opacity at diameter $diameter');
          expect(alpha(edge - 3), 0);
        }
      }
    },
  );
}
