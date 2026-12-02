import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/photo_layer.dart';
import 'package:ink_lab/photo_mask_coverage.dart';
import 'package:ink_lab/photo_mask_projection.dart';
import 'package:ink_lab/warp_mesh.dart';

PhotoLayer photo(
  int w,
  int h, {
  double? x,
  double? y,
  double scale = 1,
  double angle = 0,
  double sx = 1,
  double sy = 1,
  List<double>? warp,
  List<double>? crop,
}) => PhotoLayer.fromMetadata({
  'width': w,
  'height': h,
  'x': x ?? w / 2,
  'y': y ?? h / 2,
  'scale': scale,
  'angle': angle,
  'stretchX': sx,
  'stretchY': sy,
  'filtered': false,
  'imageBytes': 1,
  'masks': [],
  if (warp != null) 'warp': warp,
  if (crop != null) 'crop': crop,
}, Uint8List(1));

void main() {
  test(
    'projecting a tap onto a sparse 8192 square image touches just one source tile',
    () {
      final coverage = PhotoMaskCoverage(8192, 8192)
        ..deposit(7000, 33, .6, accumulate: false);
      final mask = sourceMaskFromCanvas(photo(8192, 8192), coverage);
      expect(mask.keys.toList(), [(x: 27, y: 0)]);
      expect(mask.alphaAt(7000, 33), 153);
      expect(mask.alphaAt(6999, 33), 0);
      mask.dispose();
      coverage.dispose();
    },
  );
  test(
    'a reduced flipped original receives the full source area behind the eraser pixel',
    () {
      final coverage = PhotoMaskCoverage(64, 64)
        ..deposit(20, 15, 1, accumulate: false);
      final mask = sourceMaskFromCanvas(
        photo(32, 16, x: 20, y: 15, scale: .5, sx: -1),
        coverage,
      );
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 32; x++) {
          expect(
            mask.alphaAt(x, y),
            ((x == 14 || x == 15) && (y == 8 || y == 9)) ? 255 : 0,
          );
        }
      }
      mask.dispose();
      coverage.dispose();
    },
  );
  test(
    'a curved, rotated, cropped and mirrored photo erases only visible source pixels',
    () {
      final mesh = WarpMesh.identity()
          .moveControl(1, 1, 2, const Offset(.13, -.04))
          .distortCorner(1, 0, const Offset(-.08, .06));
      const w = 48, h = 32, radians = 27 * math.pi / 180;
      const quad = [.15, .1, .85, .1, .85, .8, .15, .8];
      final image = photo(
        w,
        h,
        x: 40,
        y: 39,
        angle: 27,
        sx: -1.35,
        sy: .65,
        crop: quad,
        warp: [
          for (final p in mesh.points) ...[p.dx, p.dy],
        ],
      );
      final coverage = PhotoMaskCoverage(80, 80);
      for (var y = 17; y < 61; y++) {
        for (var x = 14; x < 65; x++) {
          if (x % 7 < 3 && y % 9 < 5)
            coverage.deposit(x, y, (x.isEven ? .5 : 1), accumulate: false);
        }
      }
      final mask = sourceMaskFromCanvas(image, coverage);
      var nonzero = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final uv = mesh.map(Offset((x + .5) / w, (y + .5) / h));
          final a = (uv.dx - .5) * w * (-1.35), b = (uv.dy - .5) * h * .65;
          final docX = (40 + a * math.cos(radians) - b * math.sin(radians))
              .floor();
          final docY = (39 + a * math.sin(radians) + b * math.cos(radians))
              .floor();
          final expected =
              uv.dx >= .15 && uv.dx < .85 && uv.dy >= .1 && uv.dy < .8
              ? coverage.alphaAt(docX, docY)
              : 0;
          expect(mask.alphaAt(x, y), expected, reason: 'source ($x,$y)');
          if (expected > 0) nonzero++;
        }
      }
      expect(nonzero, greaterThan(25));
      mask.dispose();
      coverage.dispose();
    },
  );
}
