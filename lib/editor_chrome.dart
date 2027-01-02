import 'app_accents.dart';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType, FontFeature, SemanticsRole;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'undo_button.dart';
import 'display_rotation.dart';
import 'display_edges.dart';
import 'ink_progress.dart';

export 'app_accents.dart' show canvasAccent;

const canvasDesk = Color(0xff17181b);
const canvasControlSurface = Color(0xb83a3c42);
const _edge = Color(0xff45474d);
const _text = Color(0xfff0eeea);

/// For choices mixed with plain actions, keep the standard popup text inset.
class TrailingCheckedMenuItem<T> extends CheckedPopupMenuItem<T> {
  const TrailingCheckedMenuItem({
    super.key,
    required super.value,
    required super.checked,
    required super.child,
    super.enabled,
  });

  @override
  PopupMenuItemState<T, CheckedPopupMenuItem<T>> createState() =>
      _TrailingCheckedMenuItemState<T>();
}

class _TrailingCheckedMenuItemState<T>
    extends PopupMenuItemState<T, CheckedPopupMenuItem<T>> {
  @override
  Widget buildChild() => Row(
    children: [
      Expanded(child: widget.child!),
      if (widget.checked) const TipIcon(Icons.check, size: 20),
    ],
  );

  @override
  Widget buildSemantics({required Widget child}) => Semantics(
    role: SemanticsRole.menuItemCheckbox,
    enabled: widget.enabled,
    checked: widget.checked,
    button: true,
    child: child,
  );
}

ThemeData tipStrokeTheme() {
  // Use the dock's charcoal, with more opacity for text over white artwork.
  final notice = canvasControlSurface.withAlpha(236);
  const outline = RoundedRectangleBorder(
    borderRadius: ChromeIsland.normal,
    side: BorderSide(color: _edge),
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: canvasAccent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: canvasAccent,
        onPrimary: AppAccents.onAccent,
        primaryContainer: AppAccents.accentSurface,
        onPrimaryContainer: AppAccents.onAccentSurface,
        secondary: const Color(0xffcdced1),
        onSecondary: const Color(0xff202125),
        secondaryContainer: const Color(0xff37383e),
        onSecondaryContainer: _text,
        surfaceDim: canvasDesk,
        surface: canvasDesk,
        surfaceBright: const Color(0xff404146),
        surfaceContainerLowest: const Color(0xff131417),
        surfaceContainerLow: const Color(0xff1d1e22),
        surfaceContainer: const Color(0xff202125),
        surfaceContainerHigh: const Color(0xff292a2f),
        surfaceContainerHighest: const Color(0xff34353a),
        onSurface: _text,
        onSurfaceVariant: const Color(0xffc7c7cc),
        outline: const Color(0xff919298),
        outlineVariant: _edge,
        surfaceTint: Colors.transparent,
      );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamilyFallback: const ["LayerNumerals"],
    scaffoldBackgroundColor: canvasDesk,
    popupMenuTheme: PopupMenuThemeData(
      color: notice,
      shape: outline,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: notice,
      shape: outline,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: canvasControlSurface,
      modalBackgroundColor: canvasControlSurface,
    ),
    useMaterial3: true,
  );
  return base.copyWith(
    snackBarTheme: SnackBarThemeData(
      backgroundColor: notice,
      contentTextStyle: base.textTheme.bodyMedium?.copyWith(color: _text),
      actionTextColor: AppAccents.onAccentSurface,
      closeIconColor: _text,
      shape: outline,
      behavior: SnackBarBehavior.floating,
      // Keep margin hits available to the dock. The framework constrains
      // each notice to its current Scaffold even on rotation or split view.
      insetPadding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      elevation: 0,
    ),
  );
}

/// Floating snack bars already clear the system inset in Scaffold. Only
/// reserve the measured bottom dock, never a side rail or a hidden toolbar.
class CanvasNoticeHost extends StatefulWidget {
  const CanvasNoticeHost({super.key, required this.dock, required this.child});
  final GlobalKey dock;
  final Widget child;

  @override
  State<CanvasNoticeHost> createState() => _CanvasNoticeHostState();
}

class _CanvasNoticeHostState extends State<CanvasNoticeHost> {
  double _height = 0;
  bool _scheduled = false;

  void _measure() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final dock = widget.dock.currentContext?.findRenderObject();
      final next = dock is RenderBox && dock.hasSize ? dock.size.height : 0.0;
      if (next != _height) setState(() => _height = next);
    });
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    final theme = SnackBarTheme.of(context);
    final margin = theme.insetPadding ?? const EdgeInsets.fromLTRB(12, 4, 12, 10);
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (event) {
        _measure();
        return false;
      },
      child: SnackBarTheme(
        data: theme.copyWith(
          insetPadding: margin.copyWith(bottom: margin.bottom + _height),
        ),
        child: widget.child,
      ),
    );
  }
}

class ChromeIsland extends StatelessWidget {
  static const normal = BorderRadius.all(Radius.circular(15));
  const ChromeIsland({super.key, required this.child, this.corners = normal, this.transparent = false});
  final bool transparent;
  final BorderRadius corners;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: transparent ? Colors.transparent : canvasControlSurface,
    animationDuration: transparent ? Duration.zero : kThemeChangeDuration,
    elevation: 3,
    shadowColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: corners,
      side: transparent ? BorderSide.none : const BorderSide(color: _edge),
    ),
    clipBehavior: Clip.antiAlias,
    child: IconTheme.merge(
      data: const IconThemeData(size: 20, color: _text),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _text, fontSize: 13),
        child: child,
      ),
    ),
  );
}

class CanvasHeader extends StatelessWidget {
  const CanvasHeader({
    super.key,
    required this.title,
    required this.exit,
    required this.exportMenu,
    required this.undo,
    required this.redo,
    this.branches,
    this.startUndoHold,
    required this.more,
    required this.layerName,
    this.openLayers,
    this.layerControl,
    this.layerAccessory,
    this.besideCamera = false,
    this.edges,
    this.colors,
    this.spanHandle = false,
    this.narrowHandle = false,
    required this.zoomPercent,
    this.inkProgress,
  }) : assert(openLayers != null || layerControl != null);
  final bool besideCamera, spanHandle, narrowHandle;
  final DisplayEdges? edges;

  // Measure from the physical center, even with an asymmetric side inset.
  // Normal compact groups use 169 dp. Moving Export to the menu and the
  // color swatch beside Layers brings the larger group down to 130 dp
  // (120 dp with 36 dp buttons in the smallest windows).
  static double _room(MediaQueryData media, {bool rail = false}) =>
      media.size.width / 2 - math.max(
        media.padding.left + (rail ? 124 : 0), media.padding.right,
      );

  static bool needsNarrowGroups(MediaQueryData media) => _room(media) < 169 + 40;

  static bool canSpanHandle(MediaQueryData media, {required bool rail}) =>
      media.padding.top <= 32 && media.displayFeatures.isEmpty &&
      _room(media, rail: rail) >= (rail ? 169 : 120) + 40;

  static double topInset(MediaQueryData media) {
    if (canSpanCamera(media)) return 0;
    var top = media.padding.top;
    for (final feature in media.displayFeatures) {
      final rect = feature.bounds;
      if (feature.type == DisplayFeatureType.cutout && rect.top < 48 &&
          rect.bottom <= media.size.height / 3 &&
          rect.left > 0 && rect.right < media.size.width) {
        top = math.max(top, rect.bottom);
      }
    }
    return top;
  }

  // With compact controls the left group needs 80 + 4 + 78 logical pixels,
  // and the right group needs 38 + 4 + 120.
  static bool canSpanCamera(MediaQueryData media) {
    final width = media.size.width;
    if (width < 360 ||
        media.padding.horizontal != 0)
      return false;
    final cameras = media.displayFeatures.where(
      (f) => f.type == DisplayFeatureType.cutout && f.bounds.top < 48,
    );
    if (cameras.length != 1) return false;
    final hole = cameras.single.bounds;
    const clearance = 162 + 4 + 3;
    final rail = media.size.shortestSide >= 600 && width >= 900 &&
        width > media.size.height;
    return hole.top <= 0 && !hole.isEmpty &&
        hole.left >= clearance + (rail ? 124 : 0) &&
        width - hole.right >= clearance &&
        hole.bottom <= 46 &&
        media.padding.top <= hole.bottom + 1;
  }

  final String title, layerName;
  final VoidCallback? exit, undo, redo, branches;
  final VoidCallback Function()? startUndoHold;
  final Widget Function(bool withLabel) exportMenu;
  final Widget more;
  final Widget? colors;
  final ValueListenable<int> zoomPercent;
  final ValueListenable<InkProgressState?>? inkProgress;
  final ValueChanged<BuildContext>? openLayers;
  final Widget? layerControl, layerAccessory;

  Widget _withProgress(Widget Function(InkProgressState?) build) {
    final progress = inkProgress;
    return progress == null
        ? build(null)
        : ValueListenableBuilder<InkProgressState?>(
            valueListenable: progress,
            builder: (_, status, _) => build(status),
          );
  }

  Widget _layerLabel(bool compact, InkProgressState? status) {
    final label = Flex(
      direction: compact ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      spacing: compact ? 1 : 6,
      children: [
        TipIcon(Icons.layers_outlined, size: compact ? 16 : 19),
        if (!compact || status == null)
          Text(layerName, style: TextStyle(
            fontSize: compact ? 10 : 14,
            fontWeight: FontWeight.w600,
            height: 1.15,
          )),
      ],
    );
    if (status == null) return label;
    final percent = status.completed * 100 ~/ status.total;
    // Stay inside the existing Layers target. Only the smallest, icon-width
    // variant borrows the layer number's line while ink is pending.
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 1,
      children: [
        label,
        Text(
          status.total == 1
              ? (compact ? 'Ink…' : 'Processing…')
              : status.completed == 0
              ? (compact ? '${status.total} left' : '${status.total} pending')
              : (compact ? '$percent%' : 'Processing $percent%'),
          key: const ValueKey('ink-progress'),
          maxLines: 1,
          style: const TextStyle(
            fontSize: 11,
            height: 1.1,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final viewport = MediaQuery.sizeOf(context);
      final compact = viewport.width > viewport.height && viewport.height < 500;
      final turns = EditorDisplay.turnsOf(context);
      final safe = edges?.safe ?? EdgeInsets.zero;
      final small = narrowHandle && width - (safe.left - safe.right).abs() < 340;
      final side = small ? 36.0 : besideCamera || width < 440 ? 40.0 : 46.0;
      final iconLayers = compact || turns.isOdd || narrowHandle || layerAccessory != null && width < 520;
      final labelExport = (!besideCamera || spanHandle) && width >= 550 &&
          !compact && turns.isEven;
      final scaler = MediaQuery.textScalerOf(context);
      final layerHeight = math.max(
        side,
        (scaler.scale(12) + scaler.scale(10)) * 1.15 + 7,
      );
      final buttonStyle = IconButton.styleFrom(
        minimumSize: Size.square(side),
        maximumSize: Size.square(side),
        iconSize: 20,
        padding: EdgeInsets.zero,
        foregroundColor: _text,
        disabledForegroundColor: const Color(0xff747479),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
      final sideGap = besideCamera ? 4.0 : width < 360 ? 5.0 : 10.0;
      final topGap = besideCamera ? 4.0 : 7.0;
      final fit = (edges ?? DisplayEdges.from(MediaQuery.of(context))).fit(
        top: true, side: sideGap, vertical: topGap,
      );
      return Padding(
        padding: EdgeInsets.fromLTRB(sideGap, topGap + fit.extra, sideGap, 3),
        child: IconButtonTheme(
          data: IconButtonThemeData(style: buttonStyle),
          child: Row(
            children: [
              ChromeIsland(
                corners: ChromeIsland.normal.copyWith(topLeft: Radius.circular(fit.left)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (exit != null)
                    UprightControl(child: BackButton(onPressed: exit)),
                  if (width >= 360 && !narrowHandle)
                    AnimatedContainer(
                      key: ValueKey(width),
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      width: labelExport ? 78 : side,
                      child: exportMenu(labelExport),
                    ),
                ]),
              ),
              if (!besideCamera && width >= 760 && turns.isEven) ...[
                const SizedBox(width: 14),
                Expanded(
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: spanHandle ? viewport.width / 2 - 320 : width,
                        ),
                        child: UprightControl(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              shadows: [Shadow(blurRadius: 3, color: Colors.black)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ] else if (!besideCamera)
                const Spacer(),
              const SizedBox(width: 4),
              ChromeIsland(
                child: layerControl ?? Builder(
                  builder: (buttonContext) {
                    void open() => openLayers!(buttonContext);

                    return _withProgress((status) => Tooltip(
                      message: 'Layers',
                      excludeFromSemantics: true,
                      child: Semantics(
                        button: true,
                        identifier: 'editor-layers',
                        onTap: open,
                        label: 'Layers, active layer $layerName',
                        value: status == null
                            ? null
                            : status.total == 1
                            ? 'Processing ink'
                            : 'Processing ink, ${status.completed} of ${status.total} strokes complete',
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: open,
                          child: AnimatedContainer(
                            key: ValueKey(width),
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut,
                            height: layerHeight,
                            width: iconLayers
                                ? side
                                : besideCamera
                                ? 78
                                : width >= 760
                                ? 144
                                : width >= 425
                                ? 106
                                : width >= 390
                                ? 92
                                : 78,
                            child: Center(
                              child: UprightControl(
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: _layerLabel(iconLayers, status),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ));
                  },
                ),
              ),
              if (layerAccessory != null) ChromeIsland(child: layerAccessory!),
              if (besideCamera && !narrowHandle)
                const Spacer()
              else if (!narrowHandle || colors != null)
                SizedBox(width: small ? 2 : narrowHandle || width < 360 ? 4 : 7),
              if (colors != null) ...[
                ChromeIsland(
                  child: besideCamera || width < 700
                      ? SizedBox(width: 38, child: colors)
                      : ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: spanHandle
                              ? (viewport.width / 2 - 390).clamp(100.0, 230.0)
                              : width >= 760
                              ? (width - 570).clamp(136.0, 230.0) : 230),
                          child: colors,
                        ),
                ),
                if (!narrowHandle) const SizedBox(width: 4),
              ],
              if (narrowHandle) const Spacer(),
              ChromeIsland(
                corners: ChromeIsland.normal.copyWith(topRight: Radius.circular(fit.right)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    UndoButton(
                      startHold: startUndoHold,
                      onPressed: undo,
                      icon: const UprightControl(child: TipIcon(Icons.undo)),
                    ),
                    IconButton(
                      tooltip: 'Redo',
                      onPressed: redo ?? branches,
                      onLongPress: branches,
                      icon: UprightControl(
                        child: Badge(
                          isLabelVisible: branches != null,
                          child: const TipIcon(Icons.redo),
                        ),
                      ),
                    ),
                    if (!besideCamera && width >= 760 && !compact)
                      SizedBox(
                        width: 48,
                        child: Center(
                          child: UprightControl(
                            child: ValueListenableBuilder<int>(
                              valueListenable: zoomPercent,
                              builder: (context, percent, _) => FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '$percent%',
                                  semanticsLabel: 'Canvas zoom $percent percent',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    more,
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The adjustments share the dock's surface and follow its long edge.
class CanvasDock extends StatelessWidget {
  const CanvasDock({
    super.key,
    required this.child,
    this.adjustments,
    this.status,
    this.vertical = false,
    this.corners = ChromeIsland.normal,
  });

  static const adjustmentWidth = 44.0;
  final Widget child;
  final Widget? adjustments, status;
  final bool vertical;
  final BorderRadius corners;

  @override
  Widget build(BuildContext context) => ChromeIsland(
    corners: corners,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (status != null) status!,
        if (!vertical) ...[
          if (adjustments != null) SizedBox(height: 44, child: adjustments),
          child,
        ] else
          Flexible(
            child: Stack(
              children: [
                Padding(
                  padding: EdgeInsets.only(
                    right: adjustments != null ? adjustmentWidth : 0,
                  ),
                  child: child,
                ),
                if (adjustments != null)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: adjustmentWidth,
                    child: adjustments!,
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// The main tools keep the same order and bottom anchor at every size.
class CanvasFooter extends StatelessWidget {
  final DisplayEdges? edges;
  const CanvasFooter({
    this.edges,
    super.key,
    required this.tools,
    this.brush,
    this.adjustments,
    this.adjustmentStatus,
    this.selection,
    this.deselect,
  });
  final Widget tools;
  final Widget? brush, adjustments, adjustmentStatus, selection, deselect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final fit = (edges ?? DisplayEdges.from(MediaQuery.of(context))).fit(
        top: false, side: 6, vertical: 6, limit: 30,
      );
      return Padding(
        padding: EdgeInsets.fromLTRB(6, 2, 6, 6 + fit.extra),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selection != null || deselect != null) ...[
              Align(
                alignment: Alignment.centerRight,
                child: ChromeIsland(child: selection ?? deselect!),
              ),
              const SizedBox(height: 8),
            ],
            CanvasDock(
              corners: ChromeIsland.normal.copyWith(
                bottomLeft: Radius.circular(fit.left),
                bottomRight: Radius.circular(fit.right),
              ),
              adjustments: adjustments,
              status: adjustmentStatus,
              child: Row(
                children: [
                  if (brush != null)
                    Expanded(
                      // The first brush outline sits 2 dp above the dock edge
                      // and already has 5 dp of leading space.
                      child: Padding(
                        padding: EdgeInsets.only(left: math.max(0,
                          DisplayEdges.clearance(fit.left, 2, curve: 12, gap: 1) - 5,
                        )),
                        child: SizedBox(height: 48, child: brush),
                      ),
                    ),
                  tools,
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Landscape tablet tools share the full height beside the header.
class TabletToolRail extends StatelessWidget {
  const TabletToolRail({
    super.key,
    required this.brush,
    required this.tools,
    this.adjustments,
    this.adjustmentStatus,
  });

  final Widget brush, tools;
  final Widget? adjustments, adjustmentStatus;

  @override
  Widget build(BuildContext context) {
    const rail = 72.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 7, 0, 7),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: rail + (adjustments == null ? 0 : CanvasDock.adjustmentWidth),
        ),
        child: CanvasDock(
          vertical: true,
          adjustments: adjustments,
          status: adjustmentStatus == null
              ? null
              : UprightControl(
                  rotateLayout: true,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: rail + CanvasDock.adjustmentWidth,
                    ),
                    child: adjustmentStatus!,
                  ),
                ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: rail),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: brush),
                tools,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TabletCanvasWorkspace extends StatelessWidget {
  const TabletCanvasWorkspace({
    super.key,
    required this.canvas,
    required this.showTools,
    this.selection,
    this.deselect,
  });

  final Widget canvas;
  final Widget? selection, deselect;
  final bool showTools;

  @override
  Widget build(BuildContext context) {
    return Row(
      textDirection: TextDirection.ltr,
      children: [
        Expanded(child: canvas),
        if (showTools && (selection != null || deselect != null))
          Align(
            alignment: Alignment.bottomRight,
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: ChromeIsland(
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (selection != null) selection!,
                      if (deselect != null) deselect!,
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The gutters on a short landscape phone hold the tools without covering the
/// fitted paper. A second column keeps the tool targets usable with a timeline.
class LandscapeCanvasWorkspace extends StatelessWidget {
  final DisplayEdges? edges;
  const LandscapeCanvasWorkspace({
    this.edges,
    super.key,
    required this.canvas,
    required this.tools,
    required this.colors,
    this.brush,
    this.tip,
    this.adjustments,
    this.adjustmentStatus,
    this.selection,
    this.deselect,
    this.hideRails = false,
    this.showTools = true,
  });
  final bool hideRails, showTools;
  final Widget canvas, tools, colors;
  final Widget? brush, tip, adjustments, adjustmentStatus, selection, deselect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // A centered rail stops at 350 dp. Account for the extra space
      // below it on taller screens before changing its lower corner.
      final bottom = 5 + math.max(0.0, box.maxHeight - 358) / 2;
      final rail = (edges ?? DisplayEdges.from(MediaQuery.of(context))).fit(
        top: false, side: 6, vertical: bottom,
      );
      final gutter = ((box.maxWidth - box.maxHeight) / 2).clamp(106.0, 170.0);
      final dockWidth =
          box.maxHeight < 280 || MediaQuery.textScalerOf(context).scale(12) > 16
          ? 100.0
          : 56.0;
      final adjustedWidth =
          dockWidth + (adjustments == null ? 0 : CanvasDock.adjustmentWidth);
      return Row(
        textDirection: TextDirection.ltr,
        children: [
          Visibility(
            visible: showTools,
            maintainState: true,
            maintainAnimation: true,
            maintainSize: true,
            child: Offstage(
              offstage: hideRails,
              child: SizedBox(
                width: math.max(gutter, adjustedWidth + 6),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(6, 3, 0, 5 + rail.extra),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: adjustedWidth,
                        maxHeight: 350,
                      ),
                      child: CanvasDock(
                        vertical: true,
                        corners: ChromeIsland.normal.copyWith(
                          bottomLeft: Radius.circular(rail.left),
                        ),
                        adjustments: adjustments,
                        status: adjustmentStatus,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: dockWidth),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (brush != null)
                                  Expanded(flex: 2, child: brush!),
                                Flexible(flex: 3, child: tools),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: canvas),
          Visibility(
            visible: showTools,
            maintainState: true,
            maintainAnimation: true,
            maintainSize: true,
            child: Offstage(
              offstage: hideRails,
              child: SizedBox(
                width: gutter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(2, 4, 6, 5 + rail.extra),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      textDirection: TextDirection.ltr,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: SingleChildScrollView(
                            child: ChromeIsland(
                              corners: ChromeIsland.normal.copyWith(
                                bottomRight: Radius.circular(rail.right),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  colors,
                                  if (deselect != null) deselect!,
                                  if (selection != null) selection!,
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (tip != null) SizedBox(width: 56, child: tip),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
