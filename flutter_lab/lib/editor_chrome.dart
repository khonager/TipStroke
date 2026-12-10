import 'dart:math' as math;
import 'display_rotation.dart';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

// Colors from the native TipStroke canvas chrome.
const canvasAccent = Color(0xffed6a5a);
const canvasDesk = Color(0xff17181b);
const canvasControlSurface = Color(0xb83a3c42);
const _edge = Color(0xff45474d);
const _text = Color(0xfff0eeea);
const _secondary = Color(0xffb8b8bc);

ThemeData tipStrokeTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: canvasAccent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: canvasAccent,
        onPrimary: const Color(0xff241513),
        primaryContainer: const Color(0xff4b3535),
        onPrimaryContainer: const Color(0xffffb3a5),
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
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: canvasDesk,
    popupMenuTheme: const PopupMenuThemeData(color: canvasControlSurface, shadowColor: Colors.transparent),
    dialogTheme: const DialogThemeData(backgroundColor: canvasControlSurface, shadowColor: Colors.transparent),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: canvasControlSurface, modalBackgroundColor: canvasControlSurface),
    useMaterial3: true,
  );
}

class ChromeIsland extends StatelessWidget {
  const ChromeIsland({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: canvasControlSurface,
    elevation: 3,
    shadowColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: const BorderSide(color: _edge),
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
    required this.more,
    required this.layerName,
    required this.openLayers,
    this.colors,
    required this.touchMode,
    required this.zoomPercent,
  });
  final String title, layerName;
  final VoidCallback? exit, undo, redo;
  final Widget Function(bool withLabel) exportMenu;
  final Widget more;
  final Widget touchMode;
  final Widget? colors;
  final ValueListenable<int> zoomPercent;
  final ValueChanged<Rect> openLayers;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final side = width < 390 ? 40.0 : 46.0;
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
      return Padding(
        padding: EdgeInsets.fromLTRB(
          width < 360 ? 5 : 10,
          7,
          width < 360 ? 5 : 10,
          3,
        ),
        child: IconButtonTheme(
          data: IconButtonThemeData(style: buttonStyle),
          child: Row(
            children: [
              ChromeIsland(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (exit != null) BackButton(onPressed: exit),
                    SizedBox(
                      width: width < 410 ? side : 78,
                      child: exportMenu(width >= 410),
                    ),
                  ],
                ),
              ),
              if (width >= 550) ...[
                const SizedBox(width: 14),
                Expanded(
                  child: IgnorePointer(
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
              ] else
                const Spacer(),
              const SizedBox(width: 4),
              ChromeIsland(
                child: Builder(
                  builder: (buttonContext) {
                    void open() {
                      final box =
                          buttonContext.findRenderObject()! as RenderBox;
                      openLayers(box.localToGlobal(Offset.zero) & box.size);
                    }

                    return Tooltip(
                      message: 'Layers',
                      excludeFromSemantics: true,
                      child: Semantics(
                        button: true,
                        identifier: 'editor-layers',
                        onTap: open,
                        label: 'Layers, active layer $layerName',
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: open,
                          child: SizedBox(
                            height: layerHeight,
                            width: width >= 600
                                ? 144
                                : width >= 425
                                ? 106
                                : width >= 390
                                ? 92
                                : 78,
                            child: Row(
                              children: [
                                SizedBox(width: width < 360 ? 5 : 10),
                                const Icon(Icons.layers_outlined, size: 19),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Layers',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 12,
                                          height: 1.15,
                                        ),
                                      ),
                                      Text(
                                        layerName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          height: 1.15,
                                          color: _secondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SizedBox(width: width < 360 ? 4 : 7),
              if (colors != null) ...[
                ChromeIsland(child: SizedBox(width: 170, child: colors)),
                const SizedBox(width: 4),
              ],
              if (width >= 360) ...[
                ChromeIsland(child: touchMode),
                const SizedBox(width: 4),
              ],
              ChromeIsland(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Undo',
                      onPressed: undo,
                      icon: const Icon(Icons.undo),
                    ),
                    IconButton(
                      tooltip: 'Redo',
                      onPressed: redo,
                      icon: const Icon(Icons.redo),
                    ),
                    if (width >= 600)
                      ValueListenableBuilder<int>(
                        valueListenable: zoomPercent,
                        builder: (context, percent, _) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            '$percent%',
                            semanticsLabel: 'Canvas zoom $percent percent',
                            style: const TextStyle(fontSize: 11),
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

/// The main tools keep the same order and bottom anchor at every size.
/// Large windows have room for the tip options alongside the dock.
class CanvasFooter extends StatelessWidget {
  const CanvasFooter({
    super.key,
    required this.tools,
    required this.colors,
    this.brush,
    this.tip,
    this.selection,
    this.deselect,
    this.touchMode,
  });
  final Widget tools, colors;
  final Widget? brush, tip, selection, deselect;
  final Widget? touchMode;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final besideDock =
          MediaQuery.sizeOf(context).shortestSide >= 600 && width >= 560;
      final available = width - 16;
      final optionWidth = besideDock
          ? math.min(available - 230, 510.0)
          : math.min(available, 490.0);
      final options = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: optionWidth),
        child: ChromeIsland(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (touchMode != null) touchMode!,
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: optionWidth < 350 ? 83 : 108,
                  ),
                  child: colors,
                ),
                if (tip != null) ...[
                  const _Divider(),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: optionWidth < 350 ? 96 : 115,
                    ),
                    child: tip!,
                  ),
                ],
                if (deselect != null) deselect!,
              ],
            ),
          ),
        ),
      );
      final dock = SizedBox(
        width: math.min(available, 206),
        child: ChromeIsland(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [if (brush != null) brush!, tools],
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 3, 8, 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selection != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ChromeIsland(
                  child:
                      !besideDock &&
                          MediaQuery.textScalerOf(context).scale(12) > 16
                      ? ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * .18,
                          ),
                          child: SingleChildScrollView(child: selection!),
                        )
                      : selection!,
                ),
              ),
            if (besideDock)
              Row(children: [dock, const SizedBox(width: 8), options])
            else if (available >= 396)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [dock, const SizedBox(width: 4), Flexible(child: options)],
              )
            else ...[
              options,
              const SizedBox(height: 4),
              dock,
            ],
          ],
        ),
      );
    },
  );
}

class _Divider extends StatelessWidget {
  const _Divider();
  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 24,
    margin: const EdgeInsets.symmetric(horizontal: 3),
    color: _edge,
  );
}

/// The gutters on a short landscape phone hold the tools without covering the
/// fitted paper. A second column keeps the tool targets usable with a timeline.
class LandscapeCanvasWorkspace extends StatelessWidget {
  const LandscapeCanvasWorkspace({
    super.key,
    required this.canvas,
    required this.tools,
    required this.colors,
    this.brush,
    this.tip,
    this.selection,
    this.deselect,
    this.rotation,
    this.hideRails = false,
    this.showTools = true,
  });
  final Stream<bool>? rotation;
  final bool hideRails, showTools;
  final Widget canvas, tools, colors;
  final Widget? brush, tip, selection, deselect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final gutter = ((box.maxWidth - box.maxHeight) / 2).clamp(106.0, 170.0);
      final dockWidth =
          box.maxHeight < 280 || MediaQuery.textScalerOf(context).scale(12) > 16
          ? 100.0
          : 56.0;
      return StreamBuilder<bool>(
        stream: rotation ?? reverseLandscape,
        initialData: false,
        builder: (context, snapshot) {
          final reverse = snapshot.data == true;
          return Row(
            textDirection: reverse ? TextDirection.rtl : TextDirection.ltr,
            children: [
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
                      padding: EdgeInsets.fromLTRB(
                        reverse ? 0 : 6,
                        3,
                        reverse ? 6 : 0,
                        5,
                      ),
                      child: Align(
                        alignment: reverse
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: dockWidth,
                            maxHeight: 350,
                          ),
                          child: ChromeIsland(
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (brush != null) brush!,
                                  Flexible(child: tools),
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
                      padding: EdgeInsets.fromLTRB(
                        reverse ? 6 : 2,
                        4,
                        reverse ? 2 : 6,
                        5,
                      ),
                      child: Align(
                        alignment: reverse
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        child: Row(
                          textDirection: reverse ? TextDirection.rtl : TextDirection.ltr,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: SingleChildScrollView(
                                child: ChromeIsland(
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
    },
  );
}
