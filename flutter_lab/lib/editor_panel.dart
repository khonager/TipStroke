import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils;

import 'display_rotation.dart';
import 'display_edges.dart';
import 'editor_chrome.dart';

Future<T?> showEditorPanel<T>(
  BuildContext context, {
  BuildContext? anchor,
  required Size size,
  required WidgetBuilder builder,
}) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierColor: Colors.transparent,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  transitionDuration: const Duration(milliseconds: 130),
  pageBuilder: (context, _, _) => EditorPanel(
    anchor: anchor,
    size: size,
    child: ChromeIsland(
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: EdgeInsets.zero,
          viewPadding: EdgeInsets.zero,
          viewInsets: EdgeInsets.zero,
        ),
        child: Builder(builder: builder),
      ),
    ),
  ),
);

/// Places a panel beside its button in the root overlay's current coordinates.
class EditorPanel extends StatefulWidget {
  const EditorPanel({
    super.key,
    this.anchor,
    required this.size,
    required this.child,
  });

  final BuildContext? anchor;
  final Size size;
  final Widget child;

  @override
  State<EditorPanel> createState() => _EditorPanelState();
}

class _EditorPanelState extends State<EditorPanel> {
  Rect? _anchor;
  bool _checkingAnchor = false;

  Rect? _readAnchor(RenderObject? overlay) {
    final context = widget.anchor;
    final target = context?.mounted == true
        ? context!.findRenderObject()
        : null;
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
      final next = _readAnchor(context.findRenderObject());
      if (next != _anchor) setState(() => _anchor = next);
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
        bounds.maxHeight - safe.bottom - math.max(gap, edges.bottomSpace(gap, curve: 15)),
      );
      if (viewport.isEmpty) return const SizedBox.shrink();
      _checkAnchorAfterLayout();
      final point = _anchor ?? _readAnchor(context.findRenderObject());
      return CustomSingleChildLayout(
        delegate: _PanelLayout(
          viewport,
          point != null && viewport.inflate(gap).overlaps(point) ? point : null,
          widget.size,
        ),
        child: widget.child,
      );
    },
  );
}

class _PanelLayout extends SingleChildLayoutDelegate {
  _PanelLayout(this.area, this.anchor, Size preferred)
    : width = math.min(preferred.width, area.width),
      height = math.min(preferred.height, area.height);

  final Rect area;
  final Rect? anchor;
  final double width, height;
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
      math.max(_below, _above) < height;
  bool get _opensVertically =>
      anchor != null &&
      !_opensSideways &&
      math.max(_below, _above) >= math.min(100, height);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: width).copyWith(
        maxHeight: _opensVertically
            ? math.min(height, math.max(_below, _above))
            : height,
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final target = anchor;
    if (target == null) return area.center - child.center(Offset.zero);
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
      width != old.width ||
      height != old.height;
}
