import 'app_accents.dart' show AppAccents;
import 'package:flutter/material.dart';

import 'editor_chrome.dart';
import 'tip_icon.dart';

Future<bool?> reviewFillGap(
  BuildContext context,
  WidgetBuilder navigation,
  VoidCallback recenter,
) => showGeneralDialog<bool>(
  context: context,
  barrierColor: Colors.transparent,
  transitionDuration: Duration.zero,
  pageBuilder: (context, _, _) => Stack(
    fit: StackFit.expand,
    children: [
      navigation(context),
      SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: ChromeIsland(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Recenter gap',
                            onPressed: recenter,
                            icon: const TipIcon(Icons.center_focus_strong),
                          ),
                          const Expanded(
                            child: Text(
                              'Fill through this gap?',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cancel fill',
                            onPressed: () => Navigator.pop(context),
                            icon: const TipIcon(Icons.close),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text(
                                'Fill through',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text(
                                'Keep closed',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  ),
);

/// Stay legible when the artist zooms in to inspect the proposed cut.
class GapBridgePainter extends CustomPainter {
  const GapBridgePainter(this.delta);
  final Offset delta;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 4;
    final ring = Paint()..style = PaintingStyle.stroke;
    const accent = AppAccents.fillGap;
    for (final (color, width) in const [
      (Color(0xbb16161c), 7.0),
      (Colors.white, 5.0),
      (accent, 3.0),
    ]) {
      canvas.drawCircle(
        center,
        radius,
        ring
          ..color = color
          ..strokeWidth = width,
      );
    }
    if (delta.distance == 0) return;
    final direction = delta / delta.distance;
    // Keep at least two dashes readable for single-pixel openings. Clip
    // extreme zooms to the ring instead of painting across the controls.
    final length = delta.distance.clamp(26.0, 2 * radius - 12);
    final start = center - direction * (length / 2);
    final count = (length / 16).round().clamp(2, 100);
    final step = length / (count - .4);
    final paint = Paint()..strokeCap = StrokeCap.round;
    canvas.drawLine(
      start,
      start + direction * length,
      paint
        ..color = const Color(0xff17171e)
        ..strokeWidth = 8,
    );
    canvas.drawLine(
      start,
      start + direction * length,
      paint
        ..color = Colors.white
        ..strokeWidth = 6,
    );
    for (var i = 0; i < count; i++) {
      canvas.drawLine(
        start + direction * (step * i),
        start + direction * (step * (i + .6)),
        paint
          ..color = accent
          ..strokeWidth = 4,
      );
    }
  }

  @override
  bool shouldRepaint(GapBridgePainter oldDelegate) =>
      oldDelegate.delta != delta;
}
