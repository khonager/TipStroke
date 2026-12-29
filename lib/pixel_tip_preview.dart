import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'brush_specimen.dart';
import 'sketch.dart';

class PixelTipPreview extends StatelessWidget {
  const PixelTipPreview(
    this.tip, {
    super.key,
    this.settings = (size: 1.0, opacity: 1.0),
    this.color = defaultSpecimenColor,
    this.height = 24,
    this.erasing = false,
  });
  final PixelTip tip;
  final ({double size, double opacity}) settings;
  final int color;
  final double height;
  final bool erasing;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label:
        '${tip.label} · ${settings.size.round()} px · ${(settings.opacity * 100).round()}%',
    child: SpecimenFrame(
      height: height,
      color: color,
      child: CustomPaint(
        painter: _PixelExample(
          erasing && tip == PixelTip.dither ? PixelTip.pencil : tip,
          // Compress the 1–32 px range so a large tip still shows its path.
          math.sqrt(settings.size.clamp(1, 32)).ceil(),
          Color(color).withValues(alpha: Color(color).a * settings.opacity),
        ),
      ),
    ),
  );
}

class _PixelExample extends CustomPainter {
  const _PixelExample(this.tip, this.diameter, this.color);
  final PixelTip tip;
  final int diameter;
  final Color color;
  static const width = 32, height = 14;

  // At most six masks per tip. Recolor the finished cells once so overlapping
  // stamps do not darken during opacity changes.
  static final _masks = <(PixelTip, int), Path>{};

  Path _sample() {
    final doc = Sketch(width: width, height: height)
      ..choosePixelTip(tip)
      ..changeTipSize(diameter.toDouble())
      ..color = 0xffffffff;
    // A small swath makes the checkerboard legible even at one pixel.
    final passes = tip == PixelTip.dither ? 3 : 1;
    for (int pass = 0; pass < passes; pass++) {
      final center = 6.5 + pass - (passes - 1) / 2;
      final left = 4 + (diameter - 1) ~/ 2;
      final right = 27 - diameter ~/ 2;
      if (tip == PixelTip.line) {
        doc.start(Offset(left.toDouble(), 9), 1, 0, 0);
        doc.extend(Offset(right.toDouble(), 4), 1, 0, 0);
      } else {
        doc.start(Offset(left.toDouble(), center), 1, 0, 0);
        for (int x = left + 1; x <= right; x++) {
          final y =
              center + 2 * math.sin((x - left) * math.pi * 2 / (right - left));
          doc.extend(Offset(x.toDouble(), y), 1, 0, 0);
        }
      }
      doc.finish();
    }
    final mask = Path();
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        if (doc.read(x, y) != 0) {
          mask.addRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1));
        }
      }
    }
    return mask;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width / width, size.height / height);
    if (unit <= 0) return;
    canvas.save();
    canvas.translate(
      (size.width - width * unit) / 2,
      (size.height - height * unit) / 2,
    );
    canvas.scale(unit);
    canvas.drawPath(
      _masks.putIfAbsent((tip, diameter), _sample),
      Paint()
        ..color = color
        ..isAntiAlias = false,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PixelExample old) =>
      tip != old.tip || diameter != old.diameter || color != old.color;
}
