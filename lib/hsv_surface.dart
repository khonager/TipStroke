import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

Offset _squareToDisc(Offset s) => Offset(
  s.dx * math.sqrt(1 - s.dy * s.dy / 2),
  s.dy * math.sqrt(1 - s.dx * s.dx / 2),
);
Offset _discToSquare(Offset d) {
  final x = d.dx, y = d.dy;
  final a = 2 + x * x - y * y, b = 2 - x * x + y * y, k = 2 * math.sqrt2;
  double root(double n) => math.sqrt(math.max(0, n));
  return Offset(
    (root(a + k * x) - root(a - k * x)) * .5,
    (root(b + k * y) - root(b - k * y)) * .5,
  );
}

class HsvSurface extends StatefulWidget {
  const HsvSurface({
    super.key,
    required this.wheel,
    this.harmony,
    required this.color,
    required this.onChanged,
  });
  final List<double>? harmony;
  final bool wheel;
  final HSVColor color;
  final ValueChanged<HSVColor> onChanged;
  @override
  State<HsvSurface> createState() => _HsvSurfaceState();
}

class _HsvSurfaceState extends State<HsvSurface> {
  bool hue = false;
  int? active;
  void sample(Offset position, double diameter, bool start) {
    final radius = diameter * .5, vector = position - Offset(radius, radius);
    if (widget.harmony != null) {
      widget.onChanged(
        widget.color
            .withHue((vector.direction * 180 / math.pi + 360) % 360)
            .withSaturation((vector.distance / radius).clamp(0, 1)),
      );
      return;
    }
    if (start) hue = widget.wheel && vector.distance > radius * .755;
    if (hue) {
      widget.onChanged(
        widget.color.withHue((vector.direction * 180 / math.pi + 360) % 360),
      );
      return;
    }
    var normalized = vector / (widget.wheel ? radius * .7 : radius);
    if (widget.wheel) {
      if (normalized.distance > 1) normalized /= normalized.distance;
      normalized = _discToSquare(normalized);
    }
    widget.onChanged(
      widget.color
          .withSaturation(((normalized.dx + 1) * .5).clamp(0, 1))
          .withValue(((1 - normalized.dy) * .5).clamp(0, 1)),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final diameter = math.min(216.0, constraints.maxWidth);
      return Center(
        child: Semantics(
          label: widget.harmony != null
              ? "Harmony disc"
              : widget.wheel
              ? 'Hue and saturation wheel'
              : 'Saturation and brightness square',
          child: Listener(
            onPointerDown: (e) {
              if (active == null) {
                active = e.pointer;
                sample(e.localPosition, diameter, true);
              }
            },
            onPointerMove: (e) {
              if (active == e.pointer) sample(e.localPosition, diameter, false);
            },
            onPointerUp: (e) {
              if (active == e.pointer) active = null;
            },
            onPointerCancel: (e) {
              if (active == e.pointer) active = null;
            },
            // Claim the pointer before a surrounding sheet or list can
            // interpret a vertical color adjustment as a scroll.
            child: RawGestureDetector(
              gestures: {
                EagerGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      EagerGestureRecognizer
                    >(EagerGestureRecognizer.new, (_) {}),
              },
              child: CustomPaint(
                size: Size.square(diameter),
                painter: _SurfacePainter(
                  widget.color,
                  widget.wheel,
                  widget.harmony,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _SurfacePainter extends CustomPainter {
  _SurfacePainter(this.hsv, this.wheel, this.harmony);
  final HSVColor hsv;
  final List<double>? harmony;
  final bool wheel;
  void marker(Canvas c, Offset position, double size) {
    c.drawCircle(
      position,
      size,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.black54,
    );
    c.drawCircle(
      position,
      size,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2, center = Offset(radius, radius);
    final hue = hsv.withValue(1).withSaturation(1).toColor();
    final rect = Offset.zero & size;
    if (harmony case final shifts?) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = SweepGradient(
            colors: [
              for (int i = 0; i <= 6; i++)
                HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
            ],
          ).createShader(rect),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = const RadialGradient(
            colors: [Colors.white, Color(0x00ffffff)],
          ).createShader(rect),
      );
      for (final angle in [...shifts, 0.0]) {
        marker(
          canvas,
          center +
              Offset.fromDirection(
                (hsv.hue + angle) * math.pi / 180,
                hsv.saturation * radius,
              ),
          angle == 0 ? 9 : 6,
        );
      }
      return;
    }
    var sv = Offset(2 * hsv.saturation - 1, 1 - 2 * hsv.value);
    double inner = radius;
    if (wheel) {
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * .19
        ..shader = const SweepGradient(
          colors: [
            Color(0xffff0000),
            Color(0xffffff00),
            Color(0xff00ff00),
            Color(0xff00ffff),
            Color(0xff0000ff),
            Color(0xffff00ff),
            Color(0xffff0000),
          ],
        ).createShader(rect);
      canvas.drawCircle(center, radius * .905, ring);
      inner = radius * .7;
      // Map the rectangular SV gradient onto the same disc as the input handle.
      const cells = 32;
      final positions = <Offset>[], colors = <Color>[], indices = <int>[];
      for (int y = 0; y <= cells; y++) {
        for (int x = 0; x <= cells; x++) {
          final sx = x / cells, sy = y / cells;
          positions.add(
            center + _squareToDisc(Offset(sx * 2 - 1, sy * 2 - 1)) * inner,
          );
          colors.add(hsv.withSaturation(sx).withValue(1 - sy).toColor());
          if (x < cells && y < cells) {
            final i = y * (cells + 1) + x, next = i + cells + 1;
            indices.addAll([i, i + 1, next, i + 1, next + 1, next]);
          }
        }
      }
      final vertices = ui.Vertices(
        ui.VertexMode.triangles,
        positions,
        colors: colors,
        indices: indices,
      );
      canvas.drawVertices(vertices, BlendMode.srcOver, Paint());
      vertices.dispose();
      sv = _squareToDisc(sv);
      final angle = hsv.hue * math.pi / 180;
      marker(
        canvas,
        center + Offset(math.cos(angle), math.sin(angle)) * radius * .905,
        radius * .065,
      );
    } else {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(colors: [Colors.white, hue])
              .createShader(rect),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Colors.black],
          ).createShader(rect),
      );
    }
    marker(canvas, center + sv * inner, 7);
  }

  @override
  bool shouldRepaint(_SurfacePainter old) =>
      hsv != old.hsv || wheel != old.wheel || old.harmony != harmony;
}
