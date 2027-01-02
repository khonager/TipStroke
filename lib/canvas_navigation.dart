import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

typedef CameraMove = void Function(
  Offset from,
  Offset to,
  double scale,
  double turn,
);

/// Convert device events to anchored incremental transforms. The editor owns
/// contact arbitration, camera limits, and whether its surface can rotate.
class CanvasNavigation {
  int? _pointer;
  double _scale = 1, _angle = 0;
  bool get active => _pointer != null;

  void begin(PointerPanZoomStartEvent e) {
    _pointer = e.pointer;
    _scale = 1;
    _angle = 0;
  }

  void update(PointerPanZoomUpdateEvent e, CameraMove move) {
    if (e.pointer != _pointer ||
        e.scale <= 0 ||
        !e.scale.isFinite ||
        !e.rotation.isFinite)
      return;
    // Pan is a displacement. Transform both absolute positions once so a
    // translated or rotated surface does not add its layout offset twice.
    final focus = e.position + e.pan;
    final from = PointerEvent.transformPosition(
      e.transform,
      focus - e.panDelta,
    );
    final to = PointerEvent.transformPosition(e.transform, focus);
    if (!from.isFinite || !to.isFinite) return;
    final factor = e.scale / _scale, turn = e.rotation - _angle;
    _scale = e.scale;
    _angle = e.rotation;
    move(from, to, factor, turn);
  }

  bool end(PointerPanZoomEndEvent e) {
    if (e.pointer != _pointer) return false;
    cancel();
    return true;
  }

  void cancel() => _pointer = null;

  void wheel(
    PointerSignalEvent signal,
    CameraMove move, {
    bool plainWheelZoom = false,
    VoidCallback? beforeMove,
    VoidCallback? afterZoom,
  }) {
    if (signal is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(signal, (_) {
      beforeMove?.call();
      final keys = HardwareKeyboard.instance;
      final scroll = signal.scrollDelta;
      final cursor = signal.localPosition;
      final delta = keys.isShiftPressed && scroll.dx == 0
          ? Offset(scroll.dy, 0)
          : scroll;
      final modified = keys.isControlPressed || keys.isMetaPressed;
      if (modified ||
          (plainWheelZoom && !keys.isShiftPressed && delta.dy != 0)) {
        if (delta.dy == 0) return;
        move(cursor, cursor, math.exp(-delta.dy / (modified ? 400 : 500)), 0);
        afterZoom?.call();
      } else {
        move(cursor, cursor - delta, 1, 0);
      }
    });
  }
}
