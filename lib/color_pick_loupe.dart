import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_accents.dart' show AppAccents;

/// The eyedropper magnifies the rendered paper. The layer picker uses the
/// same lens position but shows exact document pixels, even when zoomed out.
class ColorPickLoupe extends StatelessWidget {
  const ColorPickLoupe({
    super.key,
    required this.area,
    required this.at,
    required this.color,
  }) : _grid = null;

  ColorPickLoupe.layer({
    super.key,
    required this.area,
    required this.at,
    required Offset point,
    required double rotation,
    required int? Function(int, int) sample,
  }) : color = AppAccents.canvasAccent,
       _grid = _LayerGrid(point.dx.floor(), point.dy.floor(), rotation, sample);

  final Size area;
  final Offset at;
  final Color color;
  final _LayerGrid? _grid;

  @override
  Widget build(BuildContext context) {
    const margin = 10.0, gap = 30.0;
    final diameter = math.min(104.0, area.shortestSide - margin * 2);
    if (diameter <= 0) return const SizedBox.shrink();
    final radius = diameter / 2;
    final above = at.dy - radius - gap;
    final center = Offset(
      at.dx.clamp(radius + margin, area.width - radius - margin).toDouble(),
      (above - radius >= margin ? above : at.dy + radius + gap)
          .clamp(radius + margin, area.height - radius - margin)
          .toDouble(),
    );
    final cross = color.computeLuminance() > .55 ? Colors.black : Colors.white;
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: center.dx - radius,
            top: center.dy - radius,
            child: _grid != null
                ? RepaintBoundary(
                    key: const ValueKey('layer-picker-loupe'),
                    child: CustomPaint(
                      size: Size.square(diameter),
                      painter: _grid,
                    ),
                  )
                : RawMagnifier(
                    size: Size.square(diameter),
                    focalPointOffset: at - center,
                    magnificationScale: 5,
                    decoration: const MagnifierDecoration(
                      shape: CircleBorder(),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: color, width: 8),
                          ),
                          child: Center(
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 1.5,
                                  child: ColoredBox(color: cross),
                                ),
                                SizedBox(
                                  width: 1.5,
                                  height: 16,
                                  child: ColoredBox(color: cross),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          if (_grid == null)
            Positioned(
              left: at.dx - 9,
              top: at.dy - 9,
              child: DecoratedBox(
                key: const ValueKey('finger-color-preview'),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: const SizedBox.square(dimension: 18),
              ),
            ),
        ],
      ),
    );
  }
}

/// Sample at most 81 pixels per painted frame. A move within the same
/// document cell only repositions the lens. Keep the centre unobstructed.
class _LayerGrid extends CustomPainter {
  const _LayerGrid(this.x, this.y, this.angle, this.sample);
  final int x, y;
  final double angle;
  final int? Function(int, int) sample;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    if (radius <= 5) return;
    final inner = radius - 4;
    final cell = inner * 2 / 9;
    final paint = Paint()..isAntiAlias = false;
    canvas.save();
    canvas.translate(radius, radius);
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: inner)),
    );
    canvas.rotate(angle);
    canvas.drawColor(const Color(0xff25252a), BlendMode.srcOver);
    for (var j = -4; j <= 4; j++) {
      for (var i = -4; i <= 4; i++) {
        final pixel = sample(x + i, y + j);
        if (pixel == null) continue;
        final rect = Rect.fromLTWH(
          (i - .5) * cell,
          (j - .5) * cell,
          cell,
          cell,
        );
        if (pixel >>> 24 < 255) {
          paint.color = (x + i + y + j).isEven
              ? const Color(0xffececec)
              : const Color(0xffbcbcbc);
          canvas.drawRect(rect, paint);
        }
        canvas.drawRect(rect, paint..color = Color(pixel));
      }
    }
    paint
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true
      ..strokeWidth = 0
      ..color = const Color(0x4d000000);
    for (var i = -4; i < 4; i++) {
      final at = (i + .5) * cell;
      canvas.drawLine(Offset(at, -inner), Offset(at, inner), paint);
      canvas.drawLine(Offset(-inner, at), Offset(inner, at), paint);
    }
    final target = Rect.fromCenter(
      center: Offset.zero,
      width: cell,
      height: cell,
    );
    paint
      ..color = Colors.black
      ..strokeWidth = 3;
    canvas.drawRect(target, paint);
    paint
      ..color = Colors.white
      ..strokeWidth = 1.5;
    canvas.drawRect(target, paint);
    canvas.restore();
    paint.strokeWidth = 2;
    canvas.drawCircle(Offset.zero, radius - 1, paint);
    canvas.drawCircle(
      Offset.zero,
      radius - 3,
      paint..color = AppAccents.canvasAccent,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LayerGrid old) =>
      x != old.x || y != old.y || angle != old.angle || sample != old.sample;
}
