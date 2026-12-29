import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'editor_chrome.dart';
import 'sketch.dart';
import 'tip_icon.dart';

class CloneStampPanel extends StatefulWidget {
  const CloneStampPanel({
    super.key,
    required this.doc,
    required this.done,
    required this.save,
  });
  final Sketch doc;
  final VoidCallback done, save;

  @override
  State<CloneStampPanel> createState() => _CloneStampPanelState();
}

class _CloneStampPanelState extends State<CloneStampPanel> {
  bool expanded = false;
  Sketch get doc => widget.doc;

  Widget _slider(bool size) {
    final label = size ? 'Size' : 'Opacity';
    final value = size ? doc.size : doc.tipOpacity;
    final display = size ? '${value.round()} px' : '${(value * 100).round()}%';
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text('$label   $display')),
          SizedBox(
            height: 32,
            child: Semantics(
              label: label,
              child: Slider(
                activeColor: canvasAccent,
                inactiveColor: Colors.white24,
                min: size ? 1 : .05,
                max: size ? math.sqrt(512) : 1,
                value: size
                    ? math.sqrt(value.clamp(1, 512))
                    : value.clamp(.05, 1),
                semanticFormatterCallback: (_) => display,
                onChanged: (v) => setState(() {
                  if (size) {
                    doc.changeTipSize((v * v).roundToDouble());
                  } else {
                    doc.tipOpacity = v;
                  }
                  doc.cloneStamp.refresh();
                }),
                onChangeEnd: (_) => widget.save(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stamp = doc.cloneStamp;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
          final wide = bounds.maxWidth >= 700 * scale;
          final mini = bounds.maxWidth < 375 * scale;
          final preview = ChromeIsland(
            key: const ValueKey('clone-preview'),
            child: SizedBox(
              width: 290,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _SourcePreview(doc),
                          child: SizedBox(
                            width: double.infinity,
                            height: (bounds.maxHeight * .22).clamp(54, 146),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        for (final visible in [false, true])
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                backgroundColor: stamp.allVisible == visible
                                    ? canvasAccent
                                    : Colors.white10,
                                foregroundColor: stamp.allVisible == visible
                                    ? Colors.black
                                    : Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                              onPressed: () =>
                                  setState(() => stamp.sampleVisible(visible)),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  visible ? 'All visible' : 'Current layer',
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
          final select = ValueListenableBuilder<bool>(
            valueListenable: stamp.choosing,
            builder: (_, picking, _) => TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: picking ? canvasAccent : Colors.white10,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: stamp.setPicking,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!mini) const TipIcon(Icons.gps_fixed, size: 18),
                  if (!mini) const SizedBox(width: 6),
                  const Text('Set source'),
                ],
              ),
            ),
          );
          final align = InkWell(
            onTap: () => setState(() => stamp.setAligned(!stamp.aligned)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  value: stamp.aligned,
                  activeTrackColor: canvasAccent,
                  onChanged: (v) => setState(() => stamp.setAligned(v)),
                ),
                const Text('Aligned'),
              ],
            ),
          );
          final sliders = [_slider(true), _slider(false)];
          final strip = ChromeIsland(
            key: const ValueKey('clone-toolbar'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (bounds.maxWidth > 900 * scale) ...[
                        const TipIcon(Icons.approval_outlined),
                        const SizedBox(width: 6),
                        const Text(
                          'Clone Stamp',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 14),
                      ],
                      if (wide)
                        select
                      else
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: select,
                          ),
                        ),
                      if (wide) ...sliders,
                      if (wide)
                        align
                      else
                        Expanded(
                          child: FittedBox(fit: BoxFit.scaleDown, child: align),
                        ),
                      IconButton(
                        tooltip: expanded
                            ? 'Hide source preview'
                            : 'Show source preview',
                        color: expanded ? canvasAccent : Colors.white,
                        icon: TipIcon(
                          expanded ? Icons.expand_more : Icons.zoom_in,
                        ),
                        onPressed: () => setState(() => expanded = !expanded),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: canvasAccent,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(44, 42),
                        ),
                        onPressed: widget.done,
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                  if (!wide) Row(children: sliders),
                ],
              ),
            ),
          );
          return Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1020),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (expanded)
                    Flexible(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: preview,
                        ),
                      ),
                    ),
                  strip,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SourcePreview extends CustomPainter {
  _SourcePreview(this.doc) : super(repaint: doc.cloneStamp);
  final Sketch doc;
  @override
  void paint(Canvas canvas, Size size) {
    final src = doc.cloneStamp.sourceAt(null);
    final paint = Paint()..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, paint..color = canvasDesk);
    if (src == null) {
      final text = TextPainter(
        text: const TextSpan(
          text: 'Tap the canvas to set a source',
          style: TextStyle(color: Colors.white, fontSize: 13),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      text.paint(
        canvas,
        size.center(Offset.zero) - Offset(text.width / 2, text.height / 2),
      );
      text.dispose();
      return;
    }
    final center = size.center(Offset.zero);
    final step = math.max(1, (doc.size / 36).ceil());
    final cell = math.max(
      3.0,
      size.height * step / math.max(11, doc.size * 1.35),
    );
    final cols = (center.dx / cell).ceil(), rows = (center.dy / cell).ceil();
    for (var y = -rows; y <= rows; y++) {
      for (var x = -cols; x <= cols; x++) {
        final pixel = doc.clonePixel(
          src.dx.floor() + x * step,
          src.dy.floor() + y * step,
        );
        final rect = Rect.fromCenter(
          center: center + Offset(x * cell, y * cell),
          width: cell,
          height: cell,
        );
        if (pixel >>> 24 != 255)
          canvas.drawRect(
            rect,
            paint..color = (x + y).isEven ? Colors.white24 : Colors.white12,
          );
        canvas.drawRect(rect, paint..color = Color(pixel));
      }
    }
    paint
      ..color = Colors.white70
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), paint);
    canvas.drawLine(
      Offset(center.dx, 0),
      Offset(center.dx, size.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_SourcePreview old) => true;
}

class CloneCursor extends CustomPainter {
  CloneCursor(this.doc, this.origin, this.angle, this.scale, this.hover)
    : super(repaint: Listenable.merge([doc.cloneStamp, hover]));
  final Sketch doc;
  final Offset origin;
  final double angle, scale;
  final ValueListenable<Offset?> hover;

  @override
  void paint(Canvas canvas, Size size) {
    final stamp = doc.cloneStamp;
    final src = stamp.sourceAt(hover.value);
    final dest = hover.value ?? stamp.target;
    if (src == null) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(angle);
    final from = src * scale;
    final radius = math.max(5.0, doc.size * scale / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    void ring(Offset at, Color color) {
      canvas.drawCircle(
        at,
        radius,
        p
          ..strokeWidth = 3.5
          ..color = Colors.black45,
      );
      canvas.drawCircle(
        at,
        radius,
        p
          ..strokeWidth = 1.7
          ..color = color,
      );
    }

    if (dest != null && !stamp.picking) {
      final to = dest * scale;
      final delta = to - from;
      final d = delta.distance;
      if (d > 2 * radius) {
        final dir = delta / d;
        for (var i = radius; i < d - radius; i += math.max(12, d / 256)) {
          canvas.drawLine(
            from + dir * i,
            from + dir * math.min(i + 6, d - radius),
            p..color = Colors.white70,
          );
        }
      }
      ring(to, canvasAccent);
    }
    ring(from, Colors.white);
    for (final arm in const [Offset(5, 0), Offset(0, 5)]) {
      canvas.drawLine(
        from - arm,
        from + arm,
        p
          ..color = Colors.black54
          ..strokeWidth = 3,
      );
      canvas.drawLine(
        from - arm,
        from + arm,
        p
          ..color = Colors.white
          ..strokeWidth = 1.2,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CloneCursor old) => true;
}
