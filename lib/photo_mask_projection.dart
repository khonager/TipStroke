import 'dart:math' as math;
import 'dart:ui';
import 'photo_layer.dart';
import 'selection_geometry.dart';

/// Project painted document coverage into the photo's original pixel grid.
/// Sampling source centers also covers large originals displayed at reduced size.
PhotoMaskCoverage sourceMaskFromCanvas(
  PhotoLayer photo,
  PhotoMaskCoverage documentMask,
) {
  final result = PhotoMaskCoverage(photo.width, photo.height);
  visitPhotoPixels(photo, documentMask.touchedBounds, (x, y, dx, dy) {
    final alpha = documentMask.alphaAt(dx, dy);
    if (alpha != 0) result.deposit(x, y, alpha / 255, accumulate: false);
  });
  return result;
}

/// Visit only source pixels mapped into the affected canvas rectangles.
void visitPhotoPixels(PhotoLayer photo, Iterable<Rect> boundsInCanvas,
    void Function(int, int, int, int) visit) {
  final width = photo.width, height = photo.height;
  final mesh = photo.warp == null
      ? null
      : WarpMesh.fromCoordinates(photo.warp!);
  final center = Offset(width / 2, height / 2);
  final affine = PixelTransform(
    center: center,
    offset: Offset(photo.x, photo.y) - center,
    scaleX: (photo.scale * photo.stretchX).abs(),
    scaleY: (photo.scale * photo.stretchY).abs(),
    flipX: photo.stretchX < 0,
    flipY: photo.stretchY < 0,
    degrees: photo.angle,
  );
  final crop = photo.crop;
  final clip = crop == null
      ? null
      : (Path()..addPolygon([
          for (var i = 0; i < crop.length; i += 2) Offset(crop[i], crop[i + 1]),
        ], true));
  const unit = Rect.fromLTWH(0, 0, 1, 1);
  Offset unpose(Offset point) {
    final p = affine.inverseAffine(point);
    return Offset(p.dx / width, p.dy / height);
  }

  for (final touched in boundsInCanvas) {
    final target =
        Rect.fromPoints(
          unpose(touched.topLeft),
          unpose(touched.bottomRight),
        ).expandToInclude(
          Rect.fromPoints(unpose(touched.topRight), unpose(touched.bottomLeft)),
        );
    final clipped = clip == null ? target : target.intersect(clip.getBounds());
    if (clipped.isEmpty) continue;
    final candidates =
        mesh?.sourceBoundsFor(clipped) ?? [clipped.intersect(unit)];
    for (final bounds in candidates) {
      final left = math.max(0, (bounds.left * width).floor()),
          top = math.max(0, (bounds.top * height).floor());
      final right = math.min(width, (bounds.right * width).ceil()),
          bottom = math.min(height, (bounds.bottom * height).ceil());
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          final uv = Offset((x + .5) / width, (y + .5) / height),
              mapped = mesh?.map(uv) ?? uv;
          if (clip != null && !clip.contains(mapped)) continue;
          final p = affine.forward(
            Offset(mapped.dx * width, mapped.dy * height),
          );
          if (!touched.contains(p)) continue;
          visit(x, y, p.dx.floor(), p.dy.floor());
        }
      }
    }
  }
}
