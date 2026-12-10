import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/stylus_hover.dart';

void main() {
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
