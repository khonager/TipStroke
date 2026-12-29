import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'tip_icon.dart';

enum StudioGlyph {
  tools,
  laser,
  reference,
  duplicate,
  transform,
  mask,
  smudge,
  push,
  onion,
  blend,
  replaceColor,
}

/// TipStroke symbols share a 24-unit grid. Use the surrounding button's
/// foreground so selection, disabled states and the legend stay in sync.
class StudioIcon extends StatelessWidget implements ReplaceableIcon {
  @override
  String get iconId => glyph.name;
  const StudioIcon(this.glyph, {super.key, this.size});
  final StudioGlyph glyph;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final color = theme.color ?? Theme.of(context).colorScheme.onSurface;
    return iconArtwork(
      context,
      iconId,
      CustomPaint(
        size: Size.square(size ?? theme.size ?? 24),
        painter: _StudioPainter(
          glyph,
          color.withValues(alpha: color.a * (theme.opacity ?? 1)),
        ),
      ),
      size: size,
    );
  }
}

class _StudioPainter extends CustomPainter {
  const _StudioPainter(this.glyph, this.color);
  final StudioGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final ink = Paint()..color = color;
    final tint = Paint()..color = color.withValues(alpha: color.a * .36);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void stroke(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), line);
    void box(double l, double t, double r, double b, double radius) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(l, t, r, b),
            Radius.circular(radius),
          ),
          line,
        );

    switch (glyph) {
      case StudioGlyph.replaceColor:
        canvas.drawCircle(const Offset(6, 8), 4, line);
        canvas.drawCircle(const Offset(18, 16), 4.5, ink);
        stroke(13, 6, 20, 6);
        stroke(17, 3, 20, 6);
        stroke(17, 9, 20, 6);
        stroke(11, 18, 4, 18);
        stroke(7, 15, 4, 18);
        stroke(7, 21, 4, 18);
      case StudioGlyph.tools:
        box(2, 7, 22, 20.5, 2.5);
        canvas.drawPath(
          Path()
            ..moveTo(8, 7)
            ..lineTo(8, 4.7)
            ..quadraticBezierTo(8, 3, 10, 3)
            ..lineTo(14, 3)
            ..quadraticBezierTo(16, 3, 16, 4.7)
            ..lineTo(16, 7),
          line,
        );
        stroke(2, 12.5, 9, 12.5);
        stroke(15, 12.5, 22, 12.5);
        canvas.drawRRect(
          RRect.fromLTRBR(10.3, 10.5, 13.7, 15.5, const Radius.circular(.8)),
          ink,
        );
      case StudioGlyph.laser:
        // A bright point at the end of a tapered beam.
        canvas.drawPath(
          Path()
            ..moveTo(1.7, 21.5)
            ..quadraticBezierTo(5, 12, 14, 9)
            ..quadraticBezierTo(7, 14, 5, 21.5)
            ..close(),
          ink,
        );
        canvas.drawCircle(const Offset(17, 7), 5.4, tint);
        canvas.drawCircle(const Offset(17, 7), 2.6, ink);
      case StudioGlyph.reference:
        // Registration marks frame the stroke used as the paint boundary.
        for (var i = 0; i < 4; i++) {
          canvas.drawPath(
            Path()
              ..moveTo(2.5, 7)
              ..lineTo(2.5, 2.5)
              ..lineTo(7, 2.5),
            line,
          );
          canvas.translate(24, 0);
          canvas.rotate(math.pi / 2);
        }
        canvas.drawPath(
          Path()
            ..moveTo(5.5, 14)
            ..cubicTo(13, 1, 8, 23, 18.5, 9.5),
          line..strokeWidth = 2.7,
        );
      case StudioGlyph.duplicate:
        canvas.drawPath(
          Path()
            ..moveTo(3, 16)
            ..lineTo(3, 5)
            ..quadraticBezierTo(3, 3, 5, 3)
            ..lineTo(16, 3),
          line,
        );
        box(7, 7, 21, 21, 2.4);
        stroke(10.7, 14, 17.3, 14);
        stroke(14, 10.7, 14, 17.3);
      case StudioGlyph.transform:
        box(4, 5, 20, 19, 0);
        for (final x in [4.0, 20.0]) {
          for (final y in [5.0, 19.0]) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset(x, y), width: 5, height: 5),
                const Radius.circular(.8),
              ),
              ink,
            );
          }
        }
        stroke(9, 15, 15, 9);
        stroke(11, 9, 15, 9);
        stroke(15, 9, 15, 13);
      case StudioGlyph.mask:
        final drop = Path()
          ..moveTo(12, 2)
          ..cubicTo(10, 5, 4, 10, 4, 14)
          ..cubicTo(4, 24, 20, 24, 20, 14)
          ..cubicTo(20, 10, 14, 5, 12, 2)
          ..close();
        canvas.drawPath(drop, line);
        canvas.clipPath(drop);
        canvas.drawRect(const Rect.fromLTRB(2, 2, 12, 23), ink);
        for (var i = 0; i < 5; i++) {
          canvas.drawRect(
            Rect.fromLTWH(i.isEven ? 12 : 16, 3 + i * 4, 4, 4),
            tint,
          );
        }
      case StudioGlyph.smudge:
        // A fingertip dragging a streak of pigment.
        canvas.drawPath(
          Path()
            ..moveTo(21.5, 7.5)
            ..lineTo(14, 15)
            ..cubicTo(10.5, 18.5, 5.5, 13.5, 9, 10)
            ..lineTo(16.5, 2.5)
            ..close(),
          line,
        );
        stroke(11, 8, 16, 13);
        canvas.drawPath(
          Path()
            ..moveTo(2, 16.5)
            ..quadraticBezierTo(10, 18, 19.5, 17.5)
            ..quadraticBezierTo(22, 19, 19.5, 21)
            ..quadraticBezierTo(8, 21, 2, 16.5),
          ink,
        );
      case StudioGlyph.push:
        canvas.drawPath(
          Path()
            ..moveTo(2, 4)
            ..cubicTo(15, 4, 15, 20, 2, 20)
            ..quadraticBezierTo(8, 12, 2, 4),
          ink,
        );
        stroke(13, 12, 22, 12);
        stroke(17.5, 7.5, 22, 12);
        stroke(17.5, 16.5, 22, 12);
      case StudioGlyph.onion:
        // Previous, current and next poses.
        canvas.drawCircle(const Offset(12, 12), 6, line);
        for (var i = 0; i < 2; i++) {
          canvas.drawPath(
            Path()
              ..moveTo(6, 5)
              ..cubicTo(.4, 7, .4, 17, 6, 19),
            line..color = color.withValues(alpha: color.a * .65),
          );
          canvas.translate(24, 0);
          canvas.scale(-1, 1);
        }
      case StudioGlyph.blend:
        final left = Path()..addOval(const Rect.fromLTRB(1.8, 5.5, 14.8, 18.5));
        final right = Path()
          ..addOval(const Rect.fromLTRB(9.2, 5.5, 22.2, 18.5));
        canvas.drawPath(left, line);
        canvas.drawPath(right, line);
        canvas.clipPath(left);
        canvas.drawPath(right, ink);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StudioPainter old) =>
      glyph != old.glyph || color != old.color;
}
