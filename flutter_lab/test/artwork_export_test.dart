import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'still exports retain visible layer color, alpha and odd canvas bounds',
    () {
      final sketch = Sketch(width: 129, height: 33)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 8
        ..color = 0xff2040cc;
      sketch.start(const Offset(126, 9), 1, 0, 0);
      sketch.finish();
      for (final f in ArtworkFormat.values) {
        final encoded = encodeArtwork((
          document: sketch.snapshotForDisk(currentFrameOnly: true),
          format: f,
          divisor: 2,
          whitePaper: false,
        ));
        final result = img.decodeImage(encoded)!;
        expect((result.width, result.height), (65, 17));
        if (f != ArtworkFormat.jpeg) {
          expect(result.getPixel(0, 0).a, 0);
          expect(result.getPixel(63, 4).b, 204);
        } else {
          expect(result.getPixel(0, 0).r, greaterThan(245));
        }
      }
    },
  );
  test('a still exports the selected cel without the other frames', () {
    final doc = Sketch(width: 32, height: 32)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 6
      ..color = 0xffff0000;
    doc.start(const Offset(5, 5), 1, 0, 0);
    doc.finish();
    doc.addFrame();
    doc.color = 0xff0000ff;
    doc.start(const Offset(20, 20), 1, 0, 0);
    doc.finish();
    final image = doc.snapshotForDisk(currentFrameOnly: true);
    expect(image.timeline, isNull);
    expect(image.layers.every((layer) => layer.cels.isEmpty), isTrue);
    final bytes = encodeArtwork((
      document: image,
      format: ArtworkFormat.png,
      divisor: 1,
      whitePaper: false,
    ));
    final png = img.decodePng(bytes)!;
    expect(png.getPixel(5, 5).a, 0);
    expect(png.getPixel(20, 20).b, 255);
    expect(doc.selectedFrame, 1);
  });
}
