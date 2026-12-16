import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// All measurements are in logical pixels in the current window's axes.
/// Read before SafeArea consumes the window insets.
class DisplayEdges {
  const DisplayEdges(this.radii, this.safe);
  final BorderRadius radii;
  final EdgeInsets safe;

  factory DisplayEdges.from(MediaQueryData media) {
    final safe = media.padding;
    var radii = media.displayCornerRadii;
    if (radii == null &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        media.size.shortestSide < 600 &&
        media.viewPadding.bottom > 0) {
      // UIKit reports safe distances, not the physical curve. Only estimate
      // on home-indicator phones. The safe area always takes precedence.
      final insets = media.viewPadding;
      final depth = math.max(insets.top, math.max(insets.left, insets.right));
      radii = BorderRadius.circular(depth.clamp(34.0, 60.0));
    }
    return DisplayEdges(radii ?? BorderRadius.zero, safe);
  }

  /// Required distance on the second axis given the margin on the first.
  /// The inner arc's centre must fit in the screen arc reduced by its own
  /// radius and a 3 dp clearance. A square corner has [curve] zero.
  static double clearance(
    double screen,
    double margin, {
    double curve = 0,
    double gap = 3,
  }) {
    if (screen <= margin + curve || screen <= curve + gap) return 0;
    final reach = screen - gap - curve;
    final delta = screen - margin - curve;
    return screen -
        curve -
        math.sqrt(math.max(0, reach * reach - delta * delta));
  }

  /// Match the inset curve at each end independently. Limit the curve so it
  /// can't cut through the first icon. Only a larger arc needs a small shift.
  ({double left, double right, double extra}) fit({
    required bool top,
    required double side,
    required double vertical,
    double limit = 25,
  }) {
    final l = (top ? radii.topLeft : radii.bottomLeft).x;
    final r = (top ? radii.topRight : radii.bottomRight).x;
    final x1 = safe.left + side, x2 = safe.right + side;
    final y = (top ? safe.top : safe.bottom) + vertical;
    final needed = math.max(
      clearance(l, x1, curve: limit),
      clearance(r, x2, curve: limit),
    );
    final extra = math.max(0.0, needed - y);
    double radius(double screen, double x) =>
        (screen - math.max(x, y + extra)).clamp(15.0, limit);
    return (left: radius(l, x1), right: radius(r, x2), extra: extra);
  }

  double topSpace(double side, {double curve = 0}) => math.max(
    0.0,
    math.max(
          clearance(radii.topLeft.x, safe.left + side, curve: curve),
          clearance(radii.topRight.x, safe.right + side, curve: curve),
        ) -
        safe.top,
  );

  double bottomSpace(double side, {double curve = 0}) => math.max(
    0.0,
    math.max(
          clearance(radii.bottomLeft.x, safe.left + side, curve: curve),
          clearance(radii.bottomRight.x, safe.right + side, curve: curve),
        ) -
        safe.bottom,
  );
}
