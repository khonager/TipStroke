import 'dart:async';

import 'package:flutter/material.dart';

import 'display_rotation.dart';

/// Only prototype editors can pull back to a board. The board remains a
/// thumbnail-only route. A new editor waits for this route's disposal.
class PrototypeDrawingRoute extends PageRouteBuilder<void>
    implements DrawingSurfaceRoute {
  PrototypeDrawingRoute({
    required WidgetBuilder builder,
    required this.anchor,
    required this.landscape,
    required this.hasOtherLayout,
    this.startRotated = false,
  }) : super(
         opaque: false,
         transitionDuration: const Duration(milliseconds: 230),
         reverseTransitionDuration: const Duration(milliseconds: 190),
         pageBuilder: (context, animation, secondaryAnimation) =>
             StationaryViewport(child: UprightPanel(child: builder(context))),
       );
  final Alignment anchor;

  // The selected file keeps its own axes. A physical turn can request a
  // different existing file only after a successful editor checkpoint.
  final bool? landscape;
  final bool hasOtherLayout;
  final bool startRotated;
  Orientation? reopenFor;
  final _reveal = ValueNotifier<double>(0);
  Timer? _wheel;
  bool _closing = false;

  void update(double fitZoom) {
    if (_closing || !isCurrent) return;
    _wheel?.cancel();
    _reveal.value = ((.76 - fitZoom) / .34).clamp(0.0, 1.0);
  }

  bool get pulling => _reveal.value > 0;
  void cancel() {
    _wheel?.cancel();
    if (!_closing) _reveal.value = 0;
  }

  void wheel(Future<void> Function() leave) {
    _wheel?.cancel();
    if (pulling)
      _wheel = Timer(const Duration(milliseconds: 165), () => finish(leave));
  }

  Future<void> finish(Future<void> Function() leave) async {
    if (_closing || !pulling || !isCurrent) return;
    if (_reveal.value < 1) {
      cancel();
      return;
    }
    _closing = true;
    try {
      await leave();
    } finally {
      // Failed checkpoint, canceled gesture or active edit: stay in the editor.
      if (isCurrent) {
        _closing = false;
        cancel();
      }
    }
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([animation, _reveal]),
      child: child,
      builder: (context, editor) {
        final open = reduced
            ? 1.0
            : Curves.easeOutCubic.transform(animation.value);
        final opacity = open * (1 - .68 * _reveal.value);
        return IgnorePointer(
          ignoring: animation.status == AnimationStatus.reverse || _closing,
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: .70 + .30 * open,
              alignment: anchor,
              child: editor,
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _wheel?.cancel();
    _reveal.dispose();
    super.dispose();
  }
}
