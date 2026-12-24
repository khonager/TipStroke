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

class PaperPreview extends StatelessWidget {
  const PaperPreview(this.color, {super.key, this.circle = false});
  final Color color;
  final bool circle;
  @override
  Widget build(BuildContext context) {
    final sample = CustomPaint(
      painter: _Sample(color),
      child: const SizedBox.expand(),
    );
    return circle ? ClipOval(child: sample) : sample;
  }
}

class _Sample extends CustomPainter {
  const _Sample(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (color.a < 1)
      drawChecks(canvas, rect, scale: size.height < 36 ? 0.5 : 1);
    canvas.drawRect(rect, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Sample old) => color != old.color;
}
