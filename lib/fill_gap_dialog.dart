import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'sketch.dart';

Future<bool?> reviewFillGap(
  BuildContext context,
  PreparedFill fill,
  Rect opening,
) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (context) => AlertDialog(
    title: const Text('Fill through this gap?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _GapMap(fill, opening),
          const SizedBox(height: 10),
          const Text(
            'Blue shows the area reached so far. The ring marks the opening.',
          ),
          const SizedBox(height: 6),
          Text(
            'X ${opening.center.dx.floor()}   Y ${opening.center.dy.floor()}',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel fill'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Fill through'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Keep closed'),
      ),
    ],
  ),
);

class _GapMap extends StatefulWidget {
  const _GapMap(this.fill, this.opening);
  final PreparedFill fill;
  final Rect opening;

  @override
  State<_GapMap> createState() => _GapMapState();
}

class _GapMapState extends State<_GapMap> {
  bool overview = false;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1.65,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _GapPreview(widget.fill, widget.opening, overview),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: IconButton.filledTonal(
              tooltip: overview ? 'Magnify gap' : 'Locate on layer',
              icon: Icon(overview ? Icons.zoom_in : Icons.zoom_out),
              onPressed: () => setState(() => overview = !overview),
            ),
          ),
        ],
      ),
    ),
  );
}

class _GapPreview extends CustomPainter {
  const _GapPreview(this.fill, this.opening, this.overview);
  final bool overview;
  final PreparedFill fill;
  final Rect opening;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = overview
        ? math.min(
            (size.width - 22) / fill.width,
            (size.height - 22) / fill.height,
          )
        : size.height / math.max(28, opening.longestSide + 12);
    final center = size.center(Offset.zero);
    final paint = Paint()..isAntiAlias = false;
    canvas.drawColor(const Color(0xff303135), BlendMode.src);
    final focus = overview
        ? Offset(fill.width / 2, fill.height / 2)
        : opening.center;
    final origin = center - focus * scale;
    final marker = origin + opening.center * scale;
    final bounds = (Offset.zero & size).shift(-origin);
    // Downsample very long channels to keep the magnifier bounded.
    final step = math.max(1, (1 / scale).floor());
    for (
      var y = math.max(0, (bounds.top / scale).floor());
      y < math.min(fill.height, bounds.bottom / scale);
      y += step
    ) {
      for (
        var x = math.max(0, (bounds.left / scale).floor());
        x < math.min(fill.width, bounds.right / scale);
        x += step
      ) {
        final pixel = Color(fill.doc.read(x, y));
        final base = Color.alphaBlend(
          pixel,
          (x ~/ 3 + y ~/ 3).isEven ? Colors.white : const Color(0xffdadde3),
        );
        paint.color = fill.reached(x, y)
            ? Color.alphaBlend(const Color(0x992d9aff), base)
            : base;
        canvas.drawRect(
          Rect.fromLTWH(
            origin.dx + x * scale,
            origin.dy + y * scale,
            step * scale,
            step * scale,
          ),
          paint,
        );
      }
    }
    final radius = math.max(10.0, opening.longestSide * scale * .55 + 4);
    paint
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    canvas.drawCircle(
      marker,
      radius,
      paint
        ..strokeWidth = 4
        ..color = Colors.black87,
    );
    canvas.drawCircle(
      marker,
      radius,
      paint
        ..strokeWidth = 2
        ..color = const Color(0xffffb051),
    );
  }

  @override
  bool shouldRepaint(_GapPreview old) =>
      old.fill != fill || old.opening != opening || old.overview != overview;
}
