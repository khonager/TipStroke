import 'dart:math' as math;
import 'package:flutter/widgets.dart';

class StylusHoverPainter extends CustomPainter {
  StylusHoverPainter(
    this.point,
    this.origin,
    this.rotation,
    this.scale,
    this.paper,
    this.diameter,
    this.devicePixelRatio,
  ) : super(repaint: point);

  final ValueNotifier<Offset?> point;
  final Offset origin;
  final Size paper;
  final double rotation, scale, diameter, devicePixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final position = point.value;
    if (position == null) return;
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(rotation);
    canvas.clipRect(Offset.zero & (paper * scale));
    final center = position * scale;
    final radius = math.max(2.0, diameter * scale / 2);
    final pixel = 1 / devicePixelRatio;
    final paint = Paint();

    // Fill an annulus in display coordinates. Its edge width stays legible
    // independently of the size of the document-space circle and canvas zoom.
    void ring(double width, Color color) {
      final outer = radius + width / 2,
          inner = math.max(0.0, radius - width / 2);
      RRect circle(double r) => RRect.fromRectAndRadius(
        Rect.fromCircle(center: center, radius: r),
        Radius.circular(r),
      );
      canvas.drawDRRect(circle(outer), circle(inner), paint..color = color);
    }

    // A subpixel sliver of dark rim on either side of the light center
    // shimmers as a large circumference moves across the pixel grid.
    // Give each band physical pixel coverage on high-density displays.
    final extra = ((radius * devicePixelRatio - 256) / 256).clamp(0.0, 1.0);
    ring((3 + 4 * extra) * pixel, const Color(0xf5151515));
    ring((1.25 + .75 * extra) * pixel, const Color(0xfffafafa));
    // A wide tip can surround the whole visible sheet. Keep its center
    // identifiable even when the real circumference lies outside the viewport.
    if (radius >= 48) {
      canvas.drawCircle(
        center,
        3 * pixel,
        paint..color = const Color(0xff151515),
      );
      canvas.drawCircle(
        center,
        1.5 * pixel,
        paint..color = const Color(0xfffafafa),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(StylusHoverPainter old) =>
      point != old.point ||
      origin != old.origin ||
      rotation != old.rotation ||
      scale != old.scale ||
      paper != old.paper ||
      diameter != old.diameter ||
      devicePixelRatio != old.devicePixelRatio;
}
