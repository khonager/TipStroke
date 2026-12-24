import 'paper_surface.dart';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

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

ui.Image _makeTexture(PaperSurface surface) {
  const side = PaperSurface.side;
  final groups = <int, List<Offset>>{};
  final grain = surface.grain;
  for (int i = 0; i < grain.length; i++) {
    (groups[grain[i]] ??= []).add(Offset(i % side + .5, i ~/ side + .5));
  }
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()
    ..strokeWidth = 1
    ..isAntiAlias = false;
  groups.forEach((offset, points) {
    final g = 128 + offset;
    paint.color = Color.fromARGB(255, g, g, g);
    canvas.drawPoints(ui.PointMode.points, points, paint);
  });
  final picture = recorder.endRecording();
  final image = picture.toImageSync(side, side);
  picture.dispose();
  return image;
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
  } else {
    final texture = _textures.putIfAbsent(surface, () => _makeTexture(surface));
    paint.shader = ui.ImageShader(
      texture,
      TileMode.repeated,
      TileMode.repeated,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.low,
    );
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
  }
  canvas.drawRect(bounds, paint);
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
    paintPaper(canvas, rect, surface, color, mode: BlendMode.srcOver);
  }

  @override
  bool shouldRepaint(_Sample old) =>
      color != old.color || surface != old.surface;
}
