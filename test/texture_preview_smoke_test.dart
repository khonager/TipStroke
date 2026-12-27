import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../tool/texture_preview_smoke.dart';

img.Image frame(int r, int b, {bool overlay = true}) {
  final image = img.Image(width: 320, height: 640);
  img.fill(image, color: img.ColorRgb8(r, 0, b));
  if (overlay) {
    img.fillRect(
      image,
      x1: 152,
      y1: 312,
      x2: 167,
      y2: 327,
      color: img.ColorRgb8(0, 255, 0),
    );
  }
  return image;
}

void main() {
  test('only Android pre-seek red may await another native capture', () async {
    var count = 0;
    final (blue, green) = await verifyTextureFrame((n) async {
      count++;
      return n == 1 ? frame(115, 5) : frame(5, 115);
    }, android: true);
    expect(count, 2);
    expect(blue, greaterThanOrEqualTo(100));
    expect(green, greaterThanOrEqualTo(5));
  });
  test(
    'stuck red, wrong opacity, blank, and absent overlay always fail',
    () async {
      for (final (sample, android, calls) in [
        (frame(115, 5), true, 4),
        (frame(115, 5), false, 1),
        (frame(5, 230), true, 1),
        (frame(0, 0), true, 1),
        (frame(5, 115, overlay: false), true, 1),
      ]) {
        var count = 0;
        await expectLater(
          verifyTextureFrame((_) async {
            count++;
            return sample;
          }, android: android),
          throwsStateError,
        );
        expect(count, calls);
      }
    },
  );
}
