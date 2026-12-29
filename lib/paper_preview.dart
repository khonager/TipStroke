import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'paper_surface.dart';

// Editor decoration only. Drawing behind the finished composite also works
// when a blend tile replaces the backdrop using BlendMode.src.
final _checks = () {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xffeeeeef), BlendMode.src);
  final paint = Paint()..color = const Color(0xffbdbdc2);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 8, 8), paint);
  canvas.drawRect(const Rect.fromLTWH(8, 8, 8, 8), paint);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(16, 16);
  picture.dispose();
  return image;
}();

void drawChecks(
  Canvas canvas,
  Rect bounds, {
  double scale = 1,
  BlendMode mode = BlendMode.srcOver,
}) {
  final matrix = Matrix4.diagonal3Values(scale, scale, 1);
  canvas.drawRect(
    bounds,
    Paint()
      ..isAntiAlias = false
      ..blendMode = mode
      ..shader = ui.ImageShader(
        _checks,
        TileMode.repeated,
        TileMode.repeated,
        matrix.storage,
        filterQuality: FilterQuality.none,
      ),
  );
}

// Only three small, tint-independent textures live for the process lifetime.
// A color matrix applies the same channel offsets as PaperSurface.pixel.
final _textures = <PaperSurface, ui.Image>{};

// Keep the linear filter footprint inside fully covered texels, even on
// renderers that lose a pixel around an offscreen image. The inner guard
// wraps the opposite edge of the grain for seamless interpolation.
const _guard = 3;
ui.Image _makeTexture(PaperSurface surface) {
  const side = PaperSurface.side;
  const size = side + 2 * _guard;
  final grain = surface.grain;
  final groups = <int, List<Offset>>{};
  for (var y = 0; y < size; y++) {
    final row = ((y - _guard) % side) * side;
    for (var x = 0; x < size; x++) {
      final offset = grain[row + (x - _guard) % side];
      (groups[offset] ??= []).add(Offset(x + .5, y + .5));
    }
  }
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xff808080), BlendMode.src);
  final paint = Paint()
    ..strokeWidth = 1
    ..isAntiAlias = false;
  groups.forEach((offset, points) {
    final g = 128 + offset;
    paint.color = Color.fromARGB(255, g, g, g);
    canvas.drawPoints(ui.PointMode.points, points, paint);
  });
  final picture = recorder.endRecording();
  final image = picture.toImageSync(size, size);
  picture.dispose();
  return image;
}

// Submit only visible repeats in one batch. Each quad extends one texel
// into its neighbor with the same wrapped data. This prevents a rotated
// shared edge rounding to different device pixels. Src keeps the original
// alpha throughout the overlap.
@visibleForTesting
void paintPaperRepeats(
  Canvas canvas,
  Rect bounds,
  ui.Image texture,
  Paint paint,
) {
  final visible = canvas.getLocalClipBounds().intersect(bounds);
  if (visible.isEmpty) return;
  const side = PaperSurface.side;
  final left = (visible.left / side).floor();
  final right = (visible.right / side).ceil();
  final top = (visible.top / side).floor();
  final bottom = (visible.bottom / side).ceil();
  final count = (right - left) * (bottom - top);
  final transforms = Float32List(4 * count);
  final sources = Float32List(4 * count);
  var i = 0;
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      transforms[i] = 1;
      transforms[i + 2] = (x * side).toDouble();
      transforms[i + 3] = (y * side).toDouble();
      sources[i] = sources[i + 1] = _guard.toDouble();
      sources[i + 2] = sources[i + 3] = (side + _guard + 1).toDouble();
      i += 4;
    }
  }
  canvas.save();
  canvas.clipRect(bounds, doAntiAlias: false);
  // Only translucent picker chips composite over checks. Isolate those
  // small previews so they also replace overlaps before blending once.
  final isolate = paint.blendMode != BlendMode.src;
  if (isolate) canvas.saveLayer(bounds, Paint()..blendMode = paint.blendMode);
  paint.blendMode = BlendMode.src;
  canvas.drawRawAtlas(texture, transforms, sources, null, null, null, paint);
  if (isolate) canvas.restore();
  canvas.restore();
}

void paintPaper(
  Canvas canvas,
  Rect bounds,
  PaperSurface surface,
  Color tint, {
  BlendMode mode = BlendMode.src,
}) {
  final paint = Paint()
    ..isAntiAlias = false
    ..blendMode = mode;
  if (surface == PaperSurface.solid || tint.a == 0) {
    paint.color = tint;
    canvas.drawRect(bounds, paint);
  } else {
    final texture = _textures.putIfAbsent(surface, () => _makeTexture(surface));
    paint.filterQuality = FilterQuality.low;
    paint.colorFilter = ColorFilter.matrix([
      1,
      0,
      0,
      0,
      tint.r * 255 - 128,
      0,
      1,
      0,
      0,
      tint.g * 255 - 128,
      0,
      0,
      1,
      0,
      tint.b * 255 - 128,
      0,
      0,
      0,
      tint.a,
      0,
    ]);
    paintPaperRepeats(canvas, bounds, texture, paint);
  }
}

class PaperPreview extends StatelessWidget {
  const PaperPreview(
    this.color, {
    super.key,
    this.circle = false,
    this.surface = PaperSurface.solid,
  });
  final Color color;
  final bool circle;
  final PaperSurface surface;
  @override
  Widget build(BuildContext context) {
    final sample = CustomPaint(
      painter: _Sample(color, surface),
      child: const SizedBox.expand(),
    );
    return circle ? ClipOval(child: sample) : sample;
  }
}

class _Sample extends CustomPainter {
  const _Sample(this.color, this.surface);
  final PaperSurface surface;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (color.a < 1)
      drawChecks(canvas, rect, scale: size.height < 36 ? 0.5 : 1);
    paintPaper(
      canvas,
      rect,
      surface,
      color,
      mode: color.a < 1 ? BlendMode.srcOver : BlendMode.src,
    );
  }

  @override
  bool shouldRepaint(_Sample old) =>
      color != old.color || surface != old.surface;
}
