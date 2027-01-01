import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeature;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Clockwise quarter-turns needed to align controls with the physical device.
final deviceTurns = !Platform.isAndroid && !Platform.isIOS
    ? const Stream<int>.empty()
    : const EventChannel('dev.tipstroke/display-rotation')
          .receiveBroadcastStream()
          .where((value) => value is int)
          .cast<int>()
          .distinct();

abstract interface class DrawingSurfaceRoute {}

class DrawingRoute extends MaterialPageRoute<void> implements DrawingSurfaceRoute {
  final VoidCallback? onReady;
  DrawingRoute({required WidgetBuilder builder, this.onReady})
    : super(builder: (context) => StationaryViewport(child: builder(context)));
}

/// Keeps the root overlay aligned with the editor, including menus and dialogs
/// pushed above it. The sensor is observed only while a drawing route is open.
class DrawingRouteObserver extends NavigatorObserver {
  final active = ValueNotifier(false);
  final _drawings = <Route<dynamic>>{};

  void _update({Route<dynamic>? opening, Route<dynamic>? closing}) {
    _drawings.remove(closing);
    if (opening != null && opening is DrawingSurfaceRoute) _drawings.add(opening);
    active.value = _drawings.isNotEmpty;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _update(opening: route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _update(closing: route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _update(closing: route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _update(opening: newRoute, closing: oldRoute);
}

class EditorDisplay extends StatelessWidget {
  const EditorDisplay({
    super.key,
    required this.active,
    required this.child,
    this.rotation,
  });

  final ValueListenable<bool> active;
  final Stream<int>? rotation;
  final Widget child;

  /// Insets and dimensions for controls inside an UprightPanel.
  static MediaQueryData uprightMedia(BuildContext context) =>
      _turnMedia(MediaQuery.of(context), turnsOf(context));

  static int turnsOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DisplayRotation>()?.turns ??
      0;

  // Read when the canvas menu opens, including from inside UprightPanel.
  static bool? rotationLocked(BuildContext context) =>
      context.findAncestorStateOfType<_EditorOrientationState>()?.locked;

  static void toggleRotationLock(BuildContext context) =>
      context.findAncestorStateOfType<_EditorOrientationState>()?.toggle();

  static void setAppRotation(BuildContext context, bool enabled) => context
      .findAncestorStateOfType<_EditorOrientationState>()
      ?.setAppRotation(enabled);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: active,
    builder: (context, editing, _) => _EditorOrientation(
      editing: editing,
      turns: rotation ?? deviceTurns,
      child: child,
    ),
  );
}

class _EditorOrientation extends StatefulWidget {
  const _EditorOrientation({
    required this.editing,
    required this.turns,
    required this.child,
  });

  final bool editing;
  final Stream<int> turns;
  final Widget child;

  @override
  State<_EditorOrientation> createState() => _EditorOrientationState();
}

class _EditorOrientationState extends State<_EditorOrientation> {
  StreamSubscription<int>? _subscription;
  bool _rotateInApp = false;
  int _deviceTurn = 0;
  int? lockedTurns;
  bool get locked => lockedTurns != null;

  // Listening freezes the host window on both platforms. Leave it entirely
  // under OS control unless the artist opts in or locks the current view.
  void _sync() {
    if (!widget.editing || (!_rotateInApp && !locked)) {
      _subscription?.cancel();
      _subscription = null;
      _deviceTurn = 0;
      return;
    }
    _subscription ??= widget.turns.listen((turn) {
      _deviceTurn = turn % 4;
      if (mounted && !locked && _rotateInApp) setState(() {});
    });
  }

  void setAppRotation(bool enabled) {
    if (!widget.editing || _rotateInApp == enabled) return;
    setState(() {
      _rotateInApp = enabled;
      lockedTurns = null;
      _sync();
    });
  }

  void toggle() {
    if (!widget.editing) return;
    setState(() {
      lockedTurns = locked ? null : _deviceTurn;
      _sync();
    });
  }

  @override
  void didUpdateWidget(_EditorOrientation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.editing) {
      lockedTurns = null;
      _rotateInApp = false;
    }
    if (widget.turns != oldWidget.turns) {
      _subscription?.cancel();
      _subscription = null;
    }
    _sync();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final turns = lockedTurns ?? (_rotateInApp ? _deviceTurn : 0);
    return _DisplayRotation(
      turns: turns,
      fixedMedia: media,
      child: RotatedBox(
        quarterTurns: turns,
        child: MediaQuery(
          data: turns == 0 ? media : _turnMedia(media, turns),
          child: widget.child,
        ),
      ),
    );
  }
}

class _DisplayRotation extends InheritedWidget {
  const _DisplayRotation({
    required this.turns,
    required this.fixedMedia,
    required super.child,
  });

  final int turns;
  final MediaQueryData fixedMedia;

  @override
  bool updateShouldNotify(_DisplayRotation oldWidget) =>
      turns != oldWidget.turns || fixedMedia != oldWidget.fixedMedia;
}

/// Returns this part of the editor to the host window's axes and dimensions.
class StationaryViewport extends StatelessWidget {
  const StationaryViewport({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rotation = context
        .dependOnInheritedWidgetOfExactType<_DisplayRotation>();
    return RotatedBox(
      quarterTurns: -(rotation?.turns ?? 0),
      child: MediaQuery(
        data: rotation?.fixedMedia ?? MediaQuery.of(context),
        child: child,
      ),
    );
  }
}

/// Rotate the entire panel, including layout, gestures and text, exactly once.
class UprightPanel extends StatelessWidget {
  const UprightPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final turns = EditorDisplay.turnsOf(context);
    final media = EditorDisplay.uprightMedia(context);
    return RotatedBox(
      quarterTurns: turns,
      child: _DisplayRotation(
        turns: 0,
        fixedMedia: media,
        child: MediaQuery(data: media, child: child),
      ),
    );
  }
}

/// Aligns the face of a button while its slot stays on the same part of the glass.
class UprightControl extends StatelessWidget {
  const UprightControl({
    super.key,
    required this.child,
    this.rotateLayout = false,
  });
  final bool rotateLayout;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final turns = EditorDisplay.turnsOf(context);
    return rotateLayout
        ? RotatedBox(quarterTurns: turns, child: child)
        : Transform.rotate(angle: turns * math.pi / 2, child: child);
  }
}

MediaQueryData _turnMedia(MediaQueryData media, int turns) {
  final Size(:width, :height) = media.size;
  EdgeInsets insets(EdgeInsets value) {
    final edges = [value.left, value.top, value.right, value.bottom];
    return EdgeInsets.fromLTRB(
      edges[turns],
      edges[(turns + 1) % 4],
      edges[(turns + 2) % 4],
      edges[(turns + 3) % 4],
    );
  }

  Rect bounds(Rect rect) => switch (turns) {
    1 => Rect.fromLTRB(
      rect.top,
      width - rect.right,
      rect.bottom,
      width - rect.left,
    ),
    2 => Rect.fromLTRB(
      width - rect.right,
      height - rect.bottom,
      width - rect.left,
      height - rect.top,
    ),
    3 => Rect.fromLTRB(
      height - rect.bottom,
      rect.left,
      height - rect.top,
      rect.right,
    ),
    _ => rect,
  };

  final corners = media.displayCornerRadii;
  final radii = corners == null
      ? null
      : [
          corners.topLeft,
          corners.topRight,
          corners.bottomRight,
          corners.bottomLeft,
        ];
  return media
      .applyDisplayCornerRadii(
        radii == null
            ? null
            : BorderRadius.only(
                topLeft: radii[turns],
                topRight: radii[(turns + 1) % 4],
                bottomRight: radii[(turns + 2) % 4],
                bottomLeft: radii[(turns + 3) % 4],
              ),
      )
      .copyWith(
        size: turns.isOdd ? media.size.flipped : media.size,
        padding: insets(media.padding),
        viewPadding: insets(media.viewPadding),
        viewInsets: insets(media.viewInsets),
        systemGestureInsets: insets(media.systemGestureInsets),
        displayFeatures: [
          for (final feature in media.displayFeatures)
            DisplayFeature(
              bounds: bounds(feature.bounds),
              type: feature.type,
              state: feature.state,
            ),
        ],
      );
}
