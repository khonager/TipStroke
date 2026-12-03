import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'pixel_tip_preview.dart';
import 'sketch.dart';
import 'held_tool_picker.dart';

enum DrawingAction {
  lassoFill('Lasso fill', Icons.gesture),
  colorPush('Color push', Icons.swipe_outlined);

  const DrawingAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _toolLabels = {
  DrawingTool.pencil: 'Pencil',
  DrawingTool.pen: 'Pen',
  DrawingTool.eraser: 'Eraser',
  DrawingTool.smudge: 'Smudge',
  DrawingTool.select: 'Select',
};
const _coral = Color(0xffed6a5a);
const _ink = Color(0xffebe9e6);
const _panel = Color(0xff242327);

/// The editor's permanent tool targets. Only the Tools control indicates a
/// secondary drawing mode; the eraser always selects the actual eraser.
class ToolDock extends StatelessWidget {
  const ToolDock({
    super.key,
    required this.currentTool,
    required this.action,
    required this.onSelect,
    required this.onTools,
    this.onHeldTool,
    this.vertical = false,
    this.showPixelShortcut,
    this.onSelectPixelTip,
  });

  final DrawingTool currentTool;
  final DrawingAction? action;
  final ValueChanged<DrawingTool> onSelect;
  final VoidCallback onTools;
  final ValueChanged<String>? onHeldTool;
  final bool vertical;
  final ValueListenable<bool>? showPixelShortcut;
  final ValueChanged<PixelTip>? onSelectPixelTip;

  @override
  Widget build(BuildContext context) {
    Widget dock(bool pixels) {
      Widget toolButton(DrawingTool tool) {
        final held = tool == DrawingTool.eraser ? onHeldTool : null;
        final button = _ToolButton(
          key: ValueKey('dock-${tool.name}'),
          label: _toolLabels[tool]!,
          selected: action == null && currentTool == tool,
          onPressed: () => onSelect(tool),
          glyph: _ToolGlyph(tool),
          manualTooltip: held != null,
        );
        return held == null
            ? button
            : HeldToolPicker(
                vertical: vertical,
                onChoose: held,
                onStationaryHold: onTools,
                child: button,
              );
      }

      final entries = [
        for (final tool in DrawingTool.values) toolButton(tool),
        _ToolButton(
          key: const ValueKey('dock-tools'),
          label: 'Tools',
          hint: action == null
              ? 'Drawing tools'
              : 'Drawing tools · ${action!.label}',
          selected: action != null,
          onPressed: onTools,
          onLongPress: onTools,
          glyph: Icon(
            action?.icon ?? Icons.dashboard_customize_outlined,
            size: 20,
          ),
        ),
        if (pixels && onSelectPixelTip != null)
          PopupMenuButton<PixelTip>(
            tooltip: 'Pixel tips',
            onSelected: onSelectPixelTip,
            itemBuilder: (_) => [
              for (final tip in PixelTip.values)
                PopupMenuItem(
                  value: tip,
                  child: Row(
                    children: [
                      PixelTipPreview(tip),
                      const SizedBox(width: 8),
                      Text(tip.label),
                    ],
                  ),
                ),
            ],
            child: const _ToolFace(
              label: 'Pixels',
              glyph: Icon(Icons.grid_on, size: 20),
              selected: false,
            ),
          ),
      ];
      return LayoutBuilder(
        builder: (context, bounds) {
          const extent = 48.0;
          final scale = MediaQuery.textScalerOf(context).scale(11) / 11;
          final slot = extent * scale.clamp(1.0, 1.4);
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
            extent,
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

    final shortcut = showPixelShortcut;
    return shortcut == null
        ? dock(false)
        : ValueListenableBuilder<bool>(
            valueListenable: shortcut,
            builder: (_, visible, _) => dock(visible),
          );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    super.key,
    required this.glyph,
    required this.label,
    this.hint,
    required this.selected,
    required this.onPressed,
    this.onLongPress,
    this.manualTooltip = false,
  });
  final Widget glyph;
  final String label;
  final String? hint;
  final bool selected;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool manualTooltip;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    label: hint ?? label,
    child: Tooltip(
      message: hint ?? label,
      triggerMode: manualTooltip ? TooltipTriggerMode.manual : null,
      excludeFromSemantics: true,
      child: Material(
        color: selected ? const Color(0xff4b3535) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: onPressed,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(9),
          child: ExcludeSemantics(
            child: _ToolFace(glyph: glyph, label: label, selected: selected),
          ),
        ),
      ),
    ),
  );
}

class _ToolFace extends StatelessWidget {
  const _ToolFace({
    required this.glyph,
    required this.label,
    required this.selected,
  });
  final Widget glyph;
  final String label;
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
          if (selected || label == 'Tools') ...[
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                color: selected ? const Color(0xffffb3a5) : _ink,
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

class _ToolGlyph extends StatelessWidget {
  const _ToolGlyph(this.tool);
  final DrawingTool tool;
  @override
  Widget build(BuildContext context) => switch (tool) {
    DrawingTool.pencil => const Icon(Icons.edit_outlined),
    DrawingTool.smudge => const Icon(Icons.blur_on_rounded),
    DrawingTool.select => const Icon(Icons.select_all),
    DrawingTool.eraser || DrawingTool.pen => CustomPaint(
      size: const Size.square(20),
      painter: _NibGlyph(tool, IconTheme.of(context).color ?? _ink),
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
  DrawingAction? action,
  PixelTip? pixel,
  bool showPixelTips = true,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: _panel,
  constraints: const BoxConstraints(maxWidth: 440),
  builder: (context) {
    Widget choice(
      String label,
      Widget icon,
      String result, {
      bool selected = false,
    }) => Material(
      color: selected ? const Color(0xff4b3535) : const Color(0xff303035),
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
              IconButton(
                tooltip: 'Close drawing tools',
                icon: const Icon(Icons.close, color: _ink),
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
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: width,
                    child: choice(
                      'Bucket fill',
                      const Icon(Icons.format_color_fill_outlined),
                      'fill',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: choice(
                      'Colorize mask',
                      const Icon(Icons.palette_outlined),
                      'colorize',
                    ),
                  ),
                  for (final tool in heldTools.where(
                    (t) => t.id == 'filter' || t.id == 'adjust',
                  ))
                    SizedBox(
                      width: width,
                      child: choice(tool.label, Icon(tool.icon), tool.id),
                    ),
                  for (final item in DrawingAction.values)
                    SizedBox(
                      width: width,
                      child: choice(
                        item.label,
                        Icon(item.icon),
                        item.name,
                        selected: action == item,
                      ),
                    ),
                  if (showPixelTips) for (final tip in PixelTip.values)
                    SizedBox(
                      width: width,
                      child: choice(
                        tip.label,
                        PixelTipPreview(tip),
                        tip.label,
                        selected: pixel == tip,
                      ),
                    ),
                  SizedBox(
                    width: width,
                    child: choice(
                      'Brush aids',
                      const Icon(Icons.architecture),
                      'aids',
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
