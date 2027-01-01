import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Scale is logical pixels per artwork unit, independent of device density.
typedef SizeView = ({
  Object tip, double width, double scale, double minimum, double maximum,
  Offset anchor, Offset world, Rect bounds, double angle,
});

class DiameterAssist {
  DiameterAssist(this.start);
  final SizeView start;
  bool _small = false, _large = false;

  double target(double width) {
    final size = width * start.scale;
    final b = start.bounds;
    // A circular preview hides the last edge only at the farthest corner.
    final cover = 2 * [
      b.topLeft, b.topRight, b.bottomLeft, b.bottomRight,
    ].map((p) => (p - start.anchor).distance).reduce(math.max);
    _small = size < (_small ? 12 : 9);
    _large = size >= cover * (_large ? .94 : 1);
    final scale = _small ? 12 / width : _large ? cover * .94 / width : start.scale;
    return scale.clamp(math.min(start.minimum, start.scale),
        math.max(start.maximum, start.scale));
  }
}

/// Only raw slider drags own a camera session. Preset changes, taps, hover,
/// shortcuts and delayed brush updates never initiate one.
class SizeCamera extends StatefulWidget {
  const SizeCamera({super.key, required this.read, required this.apply, required this.child});
  final SizeView? Function() read;
  final ValueChanged<double> apply;
  final Widget child;

  @override
  State<SizeCamera> createState() => _SizeCameraState();
}

class _SizeCameraState extends State<SizeCamera> {
  DiameterAssist? _assist;
  int? _pointer, _frame;
  double _expected = 0, _width = 0, _from = 0, _target = 0;
  Duration? _begin, _last;

  void _stop() {
    if (_frame case final id?) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _frame = _pointer = null; _assist = null; _begin = _last = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _schedule() {
    _frame ??= SchedulerBinding.instance.scheduleFrameCallback(_tick);
  }

  void _tick(Duration now) {
    _frame = null;
    final v = widget.read(), a = _assist;
    if (v == null || a == null || v.tip != a.start.tip ||
        v.bounds != a.start.bounds || (v.anchor - a.start.anchor).distance > .01 ||
        (v.angle - a.start.angle).abs() > 1e-8 || (v.scale / _expected - 1).abs() > 1e-6 ||
        (v.world - a.start.world).distance * v.scale > .01) {
      _stop();
      return;
    }
    if (v.width != _width) {
      _width = v.width;
      final next = a.target(v.width);
      if (next != _target) {
        _from = v.scale;
        _target = next;
        _begin = _last != null && now - _last! < const Duration(milliseconds: 40)
            ? _last : now;
      }
    }
    _last = now;
    if (_begin == null || (v.scale / _target - 1).abs() < 1e-8) return;
    final t = MediaQuery.disableAnimationsOf(context)
        ? 1.0 : ((now - _begin!).inMicroseconds / 180000).clamp(0.0, 1.0);
    // Interpolate multiplicatively so very wide zoom ranges stay smooth.
    final eased = 1 - (1 - t) * (1 - t) * (1 - t);
    _expected = t == 1 ? _target : _from * math.pow(_target / _from, eased).toDouble();
    if (_expected != v.scale) widget.apply(_expected);
    if (t < 1) _schedule();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      if (_pointer != null || e.buttons != 1) return;
      final v = widget.read();
      if (v == null || v.bounds.isEmpty || v.scale <= 0) return;
      _pointer = e.pointer;
      _assist = DiameterAssist(v);
      _width = v.width;
      _expected = _target = v.scale;
    },
    onPointerMove: (e) {
      if (e.pointer == _pointer) _schedule();
    },
    onPointerUp: (e) { if (e.pointer == _pointer) _stop(); },
    onPointerCancel: (e) { if (e.pointer == _pointer) _stop(); },
    child: widget.child,
  );
}
