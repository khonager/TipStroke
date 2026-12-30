import 'dart:ui' show SemanticsRole;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils;

import 'display_rotation.dart';
import 'display_edges.dart';
import 'editor_chrome.dart';

/// Only panels launched from a drawing have a camera behind them.
class CanvasPanelScope extends InheritedWidget {
  const CanvasPanelScope({
    super.key,
    required this.navigation,
    required this.panelSpace,
    required super.child,
  });
  final GlobalKey panelSpace;
  final Widget Function(BuildContext context, {VoidCallback? onTap}) navigation;
  @override
  bool updateShouldNotify(CanvasPanelScope oldWidget) => false;
}

Future<T?> showEditorSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useSafeArea = false,
}) {
  final scope = context.getInheritedWidgetOfExactType<CanvasPanelScope>();
  if (scope == null) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: useSafeArea,
    );
  }
  final nav = Navigator.of(context);
  return nav.push(
    _CanvasSheet<T>(
      navigation: scope.navigation,
      builder: builder,
      capturedThemes: InheritedTheme.capture(from: context, to: nav.context),
      useSafeArea: useSafeArea,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

class _CanvasSheet<T> extends ModalBottomSheetRoute<T> {
  _CanvasSheet({
    required this.navigation,
    required super.builder,
    required super.capturedThemes,
    required super.useSafeArea,
    required super.barrierLabel,
  }) : super(isScrollControlled: true, showDragHandle: true);
  final WidgetBuilder navigation;

  @override
  Widget buildModalBarrier() => Stack(
    fit: StackFit.expand,
    children: [
      super.buildModalBarrier(),
      Builder(builder: navigation),
    ],
  );
}

Future<T?> showEditorPanel<T>(
  BuildContext context, {
  BuildContext? anchor,
  required Size size,
  bool ownChrome = false,
  bool fitWidth = false,
  bool preferFullHeight = false,
  T? Function()? outsideResult,
  required WidgetBuilder builder,
}) {
  final scope = (anchor ?? context)
      .getInheritedWidgetOfExactType<CanvasPanelScope>();
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: const Duration(milliseconds: 130),
    pageBuilder: (context, _, _) {
      final content = MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: EdgeInsets.zero,
          viewPadding: EdgeInsets.zero,
          viewInsets: EdgeInsets.zero,
        ),
        child: Builder(builder: builder),
      );
      final panel = EditorPanel(
        anchor: anchor,
        size: size,
        fitWidth: fitWidth,
        preferFullHeight: preferFullHeight,
        child: ownChrome ? content : ChromeIsland(child: content),
      );
      if (scope == null && outsideResult == null) return panel;
      // A color panel may accept an outside tap while system Back cancels.
      // The canvas still owns drag and pinch recognition behind the panel.
      void accept() {
        if (ModalRoute.isCurrentOf(context) == true) {
          Navigator.of(context).pop(outsideResult?.call());
        }
      }

      return Stack(
        fit: StackFit.expand,
        children: [
          if (scope != null)
            scope.navigation(
              context,
              onTap: outsideResult == null ? null : accept,
            )
          else
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: accept,
            ),
          panel,
        ],
      );
    },
  );
}

/// Regular PopupMenuButton uses a modal barrier that consumes every drag.
class CanvasMenuButton<T> extends StatelessWidget {
  const CanvasMenuButton({
    super.key,
    required this.tooltip,
    required this.itemBuilder,
    required this.onSelected,
    this.icon,
    this.child,
  });
  final String tooltip;
  final Widget? icon, child;
  final PopupMenuItemBuilder<T> itemBuilder;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    Future<void> open() async {
      final entries = itemBuilder(context);
      final value = await showEditorPanel<T>(
        context,
        anchor: context,
        size: const Size(232, 640),
        builder: (_) => Semantics(
          role: SemanticsRole.menu,
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: tooltip,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: entries,
            ),
          ),
        ),
      );
      if (value != null && context.mounted) onSelected(value);
    }

    return child == null
        ? IconButton(tooltip: tooltip, icon: icon!, onPressed: open)
        : Tooltip(
            message: tooltip,
            child: InkWell(onTap: open, child: child),
          );
  }
}

/// Places a panel beside its button in the root overlay's current coordinates.
class EditorPanel extends StatefulWidget {
  const EditorPanel({
    super.key,
    this.anchor,
    required this.size,
    this.fitWidth = false,
    this.preferFullHeight = false,
    this.reserveBottomRight,
    required this.child,
  });

  final BuildContext? anchor;
  final Size size;
  final bool fitWidth;

  /// Nested action lists need a usable scroll window. Keep an anchor when
  /// the full available height fits beside it, otherwise center in safe space.
  final bool preferFullHeight;
  final Size? reserveBottomRight;
  final Widget child;

  @override
  State<EditorPanel> createState() => _EditorPanelState();
}

class _EditorPanelState extends State<EditorPanel> {
  ({Rect? button, Rect? space})? _placement;
  bool _checkingAnchor = false;

  ({Rect? button, Rect? space}) _readPlacement(RenderObject? overlay) {
    final button = widget.anchor;
    if (button == null || !button.mounted) return (button: null, space: null);
    final scope = button.getInheritedWidgetOfExactType<CanvasPanelScope>();
    return (
      button: _bounds(button, overlay),
      space: _bounds(scope?.panelSpace.currentContext, overlay),
    );
  }

  Rect? _bounds(BuildContext? context, RenderObject? overlay) {
    final target = context?.findRenderObject();
    if (target is! RenderBox ||
        !target.attached ||
        !target.hasSize ||
        overlay == null) {
      return null;
    }
    return MatrixUtils.transformRect(
      target.getTransformTo(overlay),
      Offset.zero & target.size,
    );
  }

  void _checkAnchorAfterLayout() {
    if (_checkingAnchor || widget.anchor == null) return;
    _checkingAnchor = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkingAnchor = false;
      if (!mounted) return;
      // The overlay can lay out before the drawing route has applied its turn.
      final next = _readPlacement(context.findRenderObject());
      if (next != _placement) setState(() => _placement = next);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      // Half turns can change the anchor coordinates even at the same size.
      EditorDisplay.turnsOf(context);
      final media = MediaQuery.of(context);
      final safe = EdgeInsets.fromLTRB(
        math.max(media.padding.left, media.viewInsets.left),
        math.max(media.padding.top, media.viewInsets.top),
        math.max(media.padding.right, media.viewInsets.right),
        math.max(media.padding.bottom, media.viewInsets.bottom),
      );
      const gap = 8.0;
      final edges = DisplayEdges.from(media.copyWith(padding: safe));
      final viewport = Rect.fromLTRB(
        safe.left + gap,
        safe.top + math.max(gap, edges.topSpace(gap, curve: 15)),
        bounds.maxWidth - safe.right - gap,
        bounds.maxHeight -
            safe.bottom -
            math.max(gap, edges.bottomSpace(gap, curve: 15)),
      );
      if (viewport.isEmpty) return const SizedBox.shrink();
      _checkAnchorAfterLayout();
      final placement = _placement ?? _readPlacement(context.findRenderObject());
      final point = placement.button;
      // The canvas overlay already excludes the header, dock, open sliders
      // and timeline. Keep each axis clear independently on small windows.
      var area = viewport;
      if (placement.space case final space?) {
        final free = viewport.intersect(space.deflate(6));
        final fitsWidth = free.width >= math.min(widget.size.width, 320);
        final fitsHeight = free.height >= math.min(widget.size.height, 240);
        area = Rect.fromLTRB(
          fitsWidth ? free.left : viewport.left,
          fitsHeight ? free.top : viewport.top,
          fitsWidth ? free.right : viewport.right,
          fitsHeight ? free.bottom : viewport.bottom,
        );
      }
      // Leave room beside a companion control on wide screens, above
      // it on narrow ones. Neither changes the canvas or its safe area.
      if (widget.reserveBottomRight case final dock?) {
        final room = area.width - dock.width - gap;
        if (room >= math.min(widget.size.width, 276)) {
          area = Rect.fromLTWH(area.left, area.top, room, area.height);
        } else {
          final height = math.max(0.0, area.height - dock.height - gap);
          area = Rect.fromLTWH(area.left, area.top, area.width, height);
        }
      }
      return CustomSingleChildLayout(
        delegate: _PanelLayout(
          area,
          point != null && viewport.inflate(gap).overlaps(point) ? point : null,
          widget.size,
          widget.fitWidth,
          widget.preferFullHeight,
        ),
        child: widget.child,
      );
    },
  );
}

class _PanelLayout extends SingleChildLayoutDelegate {
  _PanelLayout(
    this.area,
    this.anchor,
    Size preferred,
    this.fitWidth,
    this.preferFullHeight,
  )
    : width = math.min(preferred.width, area.width),
      height = math.min(preferred.height, area.height);

  final Rect area;
  final Rect? anchor;
  final double width, height;
  final bool fitWidth, preferFullHeight;
  static const _gap = 6.0;

  double get _below => area.bottom - anchor!.bottom - _gap;
  double get _above => anchor!.top - area.top - _gap;
  double get _right => area.right - anchor!.right - _gap;
  double get _left => anchor!.left - area.left - _gap;
  bool get _opensDown => _below >= height || _below >= _above;
  bool get _opensRight => _right >= _left;
  bool get _opensSideways =>
      anchor != null &&
      math.max(_right, _left) >= width &&
      (anchor!.right <= area.left || anchor!.left >= area.right ||
          math.max(_below, _above) < height);
  bool get _opensVertically =>
      anchor != null &&
      !_opensSideways &&
      math.max(_below, _above) >=
          (preferFullHeight ? height : math.min(100, height));

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(minWidth:fitWidth ? 0 : width,maxWidth:width).copyWith(
        maxHeight: _opensVertically
            ? math.min(height, math.max(_below, _above))
            : height,
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final target = anchor;
    if (target == null ||
        (preferFullHeight && !_opensSideways && !_opensVertically)) {
      return area.center - child.center(Offset.zero);
    }
    final x = _opensSideways
        ? _opensRight
              ? target.right + _gap
              : target.left - _gap - child.width
        : target.center.dx - child.width / 2;
    final y = _opensVertically
        ? _opensDown
              ? target.bottom + _gap
              : target.top - _gap - child.height
        : target.center.dy - child.height / 2;
    return Offset(
      x.clamp(area.left, math.max(area.left, area.right - child.width)),
      y.clamp(area.top, math.max(area.top, area.bottom - child.height)),
    );
  }

  @override
  bool shouldRelayout(_PanelLayout old) =>
      area != old.area ||
      anchor != old.anchor ||
      fitWidth != old.fitWidth ||
      preferFullHeight != old.preferFullHeight ||
      width != old.width ||
      height != old.height;
}
