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
    final length = delta.distance;
    if (length < 1) return;
    final step = delta / length;
    final start = size.center(Offset.zero) - delta / 2;
    final paint = Paint()
      ..color = const Color(0xffff764d)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    for (double d = 0; d < length; d += 10) {
      canvas.drawLine(
        start + step * d,
        start + step * (d + 5).clamp(0.0, length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(GapBridgePainter oldDelegate) =>
      oldDelegate.delta != delta;
}
