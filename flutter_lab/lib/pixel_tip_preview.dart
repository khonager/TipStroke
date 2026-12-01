import 'package:flutter/material.dart';
import 'sketch.dart';

class PixelTipPreview extends StatelessWidget {
  const PixelTipPreview(this.tip, {super.key});
  final PixelTip tip;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(24, 24),
    painter: _PixelExample(
      tip,
      IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface,
    ),
  );
}

class _PixelExample extends CustomPainter {
  const _PixelExample(this.tip, this.color);
  final PixelTip tip;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = color
      ..isAntiAlias = false;
    final unit = size.width / 8;
    for (int y = 0; y < 8; y++) {
      for (int x = 0; x < 8; x++) {
        final mark = switch (tip) {
          PixelTip.line => x >= 1 && x <= 6 && y == 7 - x,
          PixelTip.dither => x > 0 && x < 7 && y > 0 && y < 7 && (x + y).isEven,
          PixelTip.pencil =>
            x >= 1 && x < 7 && y == [0, 6, 5, 4, 4, 3, 2, 0][x],
        };
        if (mark)
          canvas.drawRect(Rect.fromLTWH(x * unit, y * unit, unit, unit), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_PixelExample old) => tip != old.tip || color != old.color;
}
