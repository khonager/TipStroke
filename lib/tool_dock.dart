import 'app_accents.dart' show AppAccents;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'tip_icon.dart';

import 'display_rotation.dart';
import 'editor_panel.dart';
import 'studio_icon.dart';
import 'sketch.dart';
import 'tip_controls.dart';

enum DrawingAction {
  hand,
  laser,
  layerPicker,
  strokeEraser,
  lassoFill,
  colorPush;

  String get label => TrayTool.values.byName(name).label;
}

enum TrayTool {
  fill('Bucket fill', TipIcon(Icons.format_color_fill_outlined)),
  colorize('Colorize mask', StudioIcon(StudioGlyph.mask)),
  smudge('Smudge', StudioIcon(StudioGlyph.smudge)),
  cloneStamp('Clone Stamp', TipIcon(Icons.approval_outlined)),
  blur('Blur', TipIcon(Icons.blur_circular)),
  strokeEraser('Stroke eraser', TipIcon(Icons.gesture)),
  pixelate('Pixelate', TipIcon(Icons.grid_view_rounded)),
  hand('Hand', TipIcon(Icons.pan_tool_outlined)),
  laser('Laser pointer', StudioIcon(StudioGlyph.laser)),
  layerPicker('Layer picker', TipIcon(Icons.layers_rounded)),
  lassoFill('Lasso fill', LassoFillGlyph()),
  colorPush('Color push', StudioIcon(StudioGlyph.push)),
  text('Text', TipIcon(Icons.text_fields)),
  transform('Transform', StudioIcon(StudioGlyph.transform)),
  aids('Tip aids', TipIcon(Icons.architecture)),
  replaceColor('Replace color', StudioIcon(StudioGlyph.replaceColor));

  const TrayTool(this.label, this.icon);
  final String label;
  final Widget icon;
  bool get adjustsTip =>
      this == smudge || this == blur || this == pixelate || this == colorPush || this == lassoFill;
}

const _toolLabels = {
  DrawingTool.pencil: 'Pencil',
  DrawingTool.pen: 'Tips',
  DrawingTool.eraser: 'Eraser',
  DrawingTool.smudge: 'Smudge',
  DrawingTool.cloneStamp: 'Clone Stamp',
  DrawingTool.blur: 'Blur',
  DrawingTool.pixelate: 'Pixelate',
  DrawingTool.select: 'Select',
};
const _coral = AppAccents.canvasAccent;
const _ink = Color(0xffebe9e6);

typedef TipDockAdjustment = ({
  VoidCallback onHold,
  ValueChanged<Offset> onMove,
  VoidCallback onFinish,
  ValueListenable<String?> value,
});

/// The editor's permanent tool targets. Only the Tools control indicates a
/// secondary drawing mode; the eraser always selects the actual eraser.
class ToolDock extends StatelessWidget {
  const ToolDock({
    super.key,
    required this.currentTool,
    required this.action,
    required this.onSelect,
    required this.onTools,
    this.brushName,
    this.eraserName,
    this.eraserAdjustment,
    this.toolsAdjustment,
    this.shortcut,
    this.filling = false,
    this.transforming = false,
    this.eraserAnchor,
    this.wrapEraser,
    this.toolsAnchor,
    this.compact = false,
    this.slotExtent = 48,
    this.vertical = false,
    this.showBrushButton = true,
  });

  final DrawingTool currentTool;
  final DrawingAction? action;
  final ValueChanged<DrawingTool> onSelect;
  final VoidCallback onTools;
  final String? brushName, eraserName;
  final TipDockAdjustment? eraserAdjustment, toolsAdjustment;
  final TrayTool? shortcut;
  final bool filling, transforming;
  final Key? eraserAnchor, toolsAnchor;
  final Widget Function(Widget)? wrapEraser;
  final bool compact, vertical, showBrushButton;
  final double slotExtent;
  @override
  Widget build(BuildContext context) {
    Widget toolButton(DrawingTool tool) {
      return _ToolButton(
        key: ValueKey('dock-${tool.name}'),
        label: _toolLabels[tool]!,
        selected:
            !transforming &&
            !filling &&
            action == null &&
            (currentTool == tool ||
                tool == DrawingTool.pen && currentTool == DrawingTool.pencil),
        onPressed: () => onSelect(tool),
        adjustment: tool == DrawingTool.eraser ? eraserAdjustment : null,
        compact: compact,
        glyph: ToolGlyph(tool),
        hint: tool == DrawingTool.pen && brushName != null
            ? 'Tips · $brushName'
            : tool == DrawingTool.eraser && eraserName != null
            ? 'Eraser · $eraserName'
            : null,
      );
    }

    final active = transforming
        ? TrayTool.transform
        : filling
        ? TrayTool.fill
        : action != null
        ? TrayTool.values.byName(action!.name)
        : currentTool.retouches
        ? TrayTool.values.byName(currentTool.name)
        : null;
    final visible = shortcut ?? active;
    final entries = [
      for (final tool in [
        if (showBrushButton) DrawingTool.pen,
        DrawingTool.eraser,
        DrawingTool.select,
      ])
        KeyedSubtree(
          key: tool == DrawingTool.eraser ? eraserAnchor : null,
          child: tool == DrawingTool.eraser && wrapEraser != null
              ? wrapEraser!(toolButton(tool))
              : toolButton(tool),
        ),
      KeyedSubtree(
        key: toolsAnchor,
        child: _ToolButton(
          key: const ValueKey('dock-tools'),
          label: 'Tools',
          compact: compact,
          hint: visible == null
              ? 'Drawing tools'
              : 'Drawing tools · ${visible.label}',
          selected: active != null && active == visible,
          adjustment: toolsAdjustment,
          holdHint: visible?.adjustsTip == true
              ? 'Hold to adjust the tip.'
              : 'Hold to repeat the tool.',
          onPressed: onTools,
          glyph: visible?.icon ?? const StudioIcon(StudioGlyph.tools),
        ),
      ),
    ];
    return LayoutBuilder(
      builder: (context, bounds) {
        final scale = MediaQuery.textScalerOf(context).scale(11) / 11;
        final slot = slotExtent * scale.clamp(1.0, 1.4);
        final length = vertical ? bounds.maxHeight : bounds.maxWidth;
        final available = length.isFinite ? length : slot * entries.length;
        final size = math.min(slot, available / entries.length);
        // Keep all labels visible and the tap targets usable in small windows
        // or with large text by wrapping at a tool boundary.
        final cross = vertical ? bounds.maxWidth : bounds.maxHeight;
        final across = cross >= slot * 2 && size < (scale > 1.25 ? 54 : 40)
            ? (available / slot).floor().clamp(1, entries.length)
            : entries.length;
        final cell = math.min(slot, available / across);
        // A horizontal row only needs the height of its icon and label.
        // Keep the wider cells for large type without making them square.
        final rowHeight = math.max(
          slotExtent,
          20 + 3 + MediaQuery.textScalerOf(context).scale(10.5) * 1.12 + 8,
        );
        final crossCell = math.min(
          vertical ? slot : rowHeight,
          cross / (entries.length / across).ceil(),
        );
        return Align(
          widthFactor: 1,
          heightFactor: 1,
          child: Wrap(
            direction: vertical ? Axis.vertical : Axis.horizontal,
            alignment: WrapAlignment.center,
            children: [
              for (final entry in entries)
                SizedBox(
                  width: vertical ? crossCell : cell,
                  height: vertical ? cell : crossCell,
                  child: entry,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    super.key,
    required this.glyph,
    required this.label,
    this.hint,
    this.holdHint,
    this.adjustment,
    required this.compact,
    required this.selected,
    required this.onPressed,
  });
  final Widget glyph;
  final String label;
  final String? hint, holdHint;
  final TipDockAdjustment? adjustment;
  final bool selected, compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final adjustment = this.adjustment;
    final face = _ToolFace(
      glyph: glyph,
      label: compact ? null : label,
      selected: selected,
    );
    final button = Material(
      color: selected ? AppAccents.accentSurface : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(9),
        child: ExcludeSemantics(
          child: UprightControl(
            child: adjustment == null
                ? face
                : TipDockReadout(
                    value: adjustment.value,
                    selected: selected,
                    child: face,
                  ),
          ),
        ),
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      value: hint,
      hint: adjustment == null
          ? null
          : holdHint ?? 'Hold for size and opacity.',
      child: Tooltip(
        message: hint ?? label,
        excludeFromSemantics: true,
        triggerMode: adjustment == null ? null : TooltipTriggerMode.manual,
        child: adjustment == null
            ? button
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: (_) => adjustment.onHold(),
                onLongPressMoveUpdate: (event) =>
                    adjustment.onMove(event.globalPosition),
                onLongPressEnd: (_) => adjustment.onFinish(),
                onLongPressCancel: adjustment.onFinish,
                child: button,
              ),
      ),
    );
  }
}

class _ToolFace extends StatelessWidget {
  const _ToolFace({
    required this.glyph,
    required this.label,
    required this.selected,
  });
  final Widget glyph;
  final String? label;
  final bool selected;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTheme(
            data: IconThemeData(size: 20, color: selected ? _coral : _ink),
            child: glyph,
          ),
          if (label case final text?) ...[
            const SizedBox(height: 3),
            Text(
              text,
              maxLines: 1,
              style: TextStyle(
                color: selected ? AppAccents.onAccentSurface : _ink,
                fontSize: 10.5,
                height: 1.12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class LassoFillGlyph extends StatelessWidget implements ReplaceableIcon {
  @override
  String get iconId => 'lassoFill';
  const LassoFillGlyph({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return iconArtwork(
      context,
      iconId,
      CustomPaint(
        size: Size.square(theme.size ?? 20),
        painter: _LassoPainter(theme.color ?? _ink),
      ),
    );
  }
}

class _LassoPainter extends CustomPainter {
  const _LassoPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24);
    final loop = Path()
      ..moveTo(6, 15)
      ..cubicTo(-3, 10, 7, 2, 15, 3)
      ..cubicTo(25, 4, 23, 16, 10, 16)
      ..close();
    canvas.drawPath(loop, Paint()..color = color.withValues(alpha: .44));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    canvas.drawPath(loop, line);
    canvas.drawCircle(const Offset(7, 16), 2.5, Paint()..color = color);
    canvas.drawPath(
      Path()
        ..moveTo(8, 17)
        ..quadraticBezierTo(10, 22, 4, 21),
      line,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LassoPainter old) => color != old.color;
}

class ToolGlyph extends StatelessWidget implements ReplaceableIcon {
  @override
  String get iconId => 'tool-${tool.name}';
  const ToolGlyph(this.tool);
  final DrawingTool tool;
  @override
  Widget build(BuildContext context) => switch (tool) {
    DrawingTool.pencil => const TipIcon(Icons.edit_outlined),
    DrawingTool.smudge => const StudioIcon(StudioGlyph.smudge),
    DrawingTool.cloneStamp => TrayTool.cloneStamp.icon,
    DrawingTool.blur => TrayTool.blur.icon,
    DrawingTool.pixelate => TrayTool.pixelate.icon,
    DrawingTool.select => const TipIcon(Icons.select_all),
    DrawingTool.eraser || DrawingTool.pen => iconArtwork(
      context,
      iconId,
      CustomPaint(
        size: const Size.square(20),
        painter: _NibGlyph(tool, IconTheme.of(context).color ?? _ink),
      ),
      size: 20,
    ),
  };
}

class _NibGlyph extends CustomPainter {
  const _NibGlyph(this.tool, this.color);
  final DrawingTool tool;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (tool == DrawingTool.eraser) {
      canvas.drawPath(
        Path()
          ..moveTo(2.5, 12)
          ..lineTo(11.9, 2.6)
          ..lineTo(18, 8.7)
          ..lineTo(9.8, 17)
          ..lineTo(7.5, 17)
          ..close(),
        stroke,
      );
      canvas.drawLine(const Offset(6.6, 8), const Offset(12.7, 14), stroke);
      canvas.drawLine(const Offset(10, 17), const Offset(18, 17), stroke);
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(2.3, 17.7)
          ..lineTo(5.2, 8.2)
          ..lineTo(11.3, 5.1)
          ..lineTo(14.9, 8.7)
          ..lineTo(11.8, 14.8)
          ..close(),
        stroke,
      );
      canvas.drawLine(const Offset(13, 3.4), const Offset(16.6, 7), stroke);
      canvas.drawLine(const Offset(3.2, 16.8), const Offset(8.7, 11.3), stroke);
      canvas.drawCircle(const Offset(9, 11), 1.1, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_NibGlyph old) => old.tool != tool || old.color != color;
}

Future<String?> showDrawingToolsTray(
  BuildContext context, {
  BuildContext? anchor,
  DrawingAction? action,
  bool transforming = false,
  bool smudging = false,
  DrawingTool? filter,
  bool filling = false,
}) => showEditorPanel<String>(
  context,
  anchor: anchor,
  size: const Size(400, 534),
  builder: (context) {
    Widget choice(
      String label,
      Widget icon,
      String result, {
      bool selected = false,
    }) => Material(
      color: selected ? AppAccents.accentSurface : const Color(0xff303035),
      borderRadius: BorderRadius.circular(10),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: IconTheme(
          data: IconThemeData(size: 21, color: selected ? _coral : _ink),
          child: icon,
        ),
        minLeadingWidth: 20,
        horizontalTitleGap: 9,
        selected: selected,
        selectedColor: _coral,
        textColor: _ink,
        title: Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
        ),
        onTap: () => Navigator.pop(context, result),
      ),
    );
    return SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Drawing tools',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(color: _ink),
                ),
              ),
              if (action != null || smudging || filter != null || filling || transforming)
                TextButton(
                  onPressed: () => Navigator.pop(context, 'draw'),
                  child: const Text('Draw'),
                ),
              IconButton(
                tooltip: 'Close drawing tools',
                icon: const TipIcon(Icons.close, color: _ink),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, bounds) {
              final cols =
                  bounds.maxWidth >= 280 &&
                      MediaQuery.textScalerOf(context).scale(13) < 19
                  ? 2
                  : 1;
              final width = (bounds.maxWidth - (cols - 1) * 8) / cols;
              return Wrap(
                spacing: 8,
                runSpacing: 5,
                children: [
                  for (final item in TrayTool.values)
                    SizedBox(
                      width: width,
                      child: choice(
                        item.label,
                        item.icon,
                        item.name,
                        selected: transforming
                            ? item == TrayTool.transform
                            : filling
                            ? item == TrayTool.fill
                            : filter != null
                            ? item.name == filter.name
                            : smudging
                            ? item == TrayTool.smudge
                            : action?.name == item.name,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  },
);
