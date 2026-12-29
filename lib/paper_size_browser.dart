import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'canvas_presets.dart';

/// The native resolution browser shows each sheet at the same physical scale.
class PaperSizeBrowser extends StatefulWidget {
  const PaperSizeBrowser({
    super.key,
    required this.presets,
    required this.selectedName,
    required this.customSize,
    required this.onSelected,
  });

  final List<DrawingPreset> presets;
  final String? selectedName;
  final CanvasSize? customSize;
  final ValueChanged<DrawingPreset>? onSelected;

  @override
  State<PaperSizeBrowser> createState() => _PaperSizeBrowserState();
}

class _PaperSizeBrowserState extends State<PaperSizeBrowser> {
  int get selected =>
      widget.presets.indexWhere((p) => p.name == widget.selectedName);
  late final wheel = FixedExtentScrollController(
    initialItem: math.max(0, selected),
  );
  int? movingTo;

  @override
  void didUpdateWidget(PaperSizeBrowser old) {
    super.didUpdateWidget(old);
    if (selected < 0 ||
        movingTo == selected ||
        !wheel.hasClients ||
        wheel.selectedItem == selected)
      return;
    if (old.selectedName != widget.selectedName ||
        old.presets.length != widget.presets.length) {
      final destination = selected;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && destination == selected) {
          scrollTo(destination);
        }
      });
    }
  }

  Future<void> scrollTo(int index) async {
    if (!wheel.hasClients || wheel.selectedItem == index) return;
    movingTo = index;
    if (MediaQuery.disableAnimationsOf(context)) {
      wheel.jumpToItem(index);
    } else {
      await wheel.animateToItem(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
    if (movingTo == index) movingTo = null;
  }

  @override
  void dispose() {
    wheel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final choices = widget.presets;
    final custom = widget.customSize;
    final preview = selected >= 0
        ? choices[selected]
        : custom == null
        ? null
        : (name: 'Custom', width: custom.width, height: custom.height);
    final papers = selected >= 0 || preview == null
        ? choices
        : [...choices, preview];
    final index = selected >= 0 ? selected : papers.length - 1;
    final height = MediaQuery.sizeOf(context).height < 500 ? 156.0 : 210.0;
    // The preset name can wrap onto two lines above its pixel dimensions.
    // Font metrics and accessibility scaling vary between the mobile hosts.
    final scaler = MediaQuery.textScalerOf(context);
    final nameStyle = theme.textTheme.labelLarge!;
    final sizeStyle = theme.textTheme.bodySmall!;
    double lineHeight(TextStyle style) =>
        scaler.scale(style.fontSize!) * (style.height ?? 1.25);
    final rowHeight = (2 * lineHeight(nameStyle) + lineHeight(sizeStyle) + 10)
        .ceilToDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Choose your paper', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SizedBox(
          height: height,
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: preview == null
                      ? const Center(
                          child: Text(
                            'Enter a valid size',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(5, 6, 5, 0),
                                child: Semantics(
                                  image: true,
                                  label:
                                      '${preview.name} paper, ${preview.width} by ${preview.height} pixels',
                                  child: TweenAnimationBuilder<double>(
                                    duration: Duration(
                                      milliseconds:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? 0
                                          : 190,
                                    ),
                                    tween: Tween<double>(
                                      begin: index.toDouble(),
                                      end: index.toDouble(),
                                    ),
                                    curve: Curves.easeOutCubic,
                                    builder: (_, focus, _) => CustomPaint(
                                      key: const ValueKey('paper-stack'),
                                      size: Size.infinite,
                                      painter: _PaperStackPainter(
                                        papers,
                                        index,
                                        focus,
                                        theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${preview.width} × ${preview.height} px',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelMedium,
                                  ),
                                  Text(
                                    selected >= 0
                                        ? CanvasPresets.category(preview)
                                        : 'Custom',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelSmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 6,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (selected >= 0)
                      Container(
                        height: rowHeight - 2,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: .13,
                          ),
                          border: Border.all(
                            color: theme.colorScheme.primary.withValues(
                              alpha: .50,
                            ),
                          ),
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                    NotificationListener<ScrollStartNotification>(
                      onNotification: (event) {
                        if (event.dragDetails != null) movingTo = null;
                        return false;
                      },
                      child: ListWheelScrollView.useDelegate(
                        key: const ValueKey('paper-size-wheel'),
                        controller: wheel,
                        physics: widget.onSelected == null
                            ? const NeverScrollableScrollPhysics()
                            : const FixedExtentScrollPhysics(),
                        itemExtent: rowHeight,
                        diameterRatio: 12,
                        perspective: .001,
                        onSelectedItemChanged: (i) {
                          if (movingTo == null && i != selected)
                            widget.onSelected?.call(choices[i]);
                        },
                        childDelegate: ListWheelChildBuilderDelegate(
                          childCount: choices.length,
                          builder: (context, i) {
                            final p = choices[i], active = i == selected;
                            return Semantics(
                              selected: active,
                              button: true,
                              child: InkWell(
                                onTap: widget.onSelected == null
                                    ? null
                                    : () {
                                        widget.onSelected!(p);
                                        scrollTo(i);
                                      },
                                borderRadius: BorderRadius.circular(11),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          p.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                                fontWeight: active
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                              ),
                                        ),
                                      ),
                                      Text(
                                        '${p.width} × ${p.height}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PaperStackPainter extends CustomPainter {
  _PaperStackPainter(this.papers, this.selected, this.focus, this.accent);
  final int selected;
  final List<DrawingPreset> papers;
  final double focus;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(
      size.width * .78 / papers.map((p) => p.width).reduce(math.max),
      size.height * .68 / papers.map((p) => p.height).reduce(math.max),
    );
    final order = List.generate(papers.length, (i) => i)
      ..sort((a, b) => (b - selected).abs().compareTo((a - selected).abs()));
    for (final i in order) {
      final p = papers[i], distance = i - focus;
      final active = i == selected;
      final w = p.width * scale, h = p.height * scale;
      final rect = Rect.fromCenter(center: Offset.zero, width: w, height: h);
      final edge = math.min(math.min(w, h) / 8, active ? 2.0 : 1.0);
      canvas.save();
      canvas.translate(
        size.width / 2,
        size.height / 2 + (5 * distance).clamp(-28.0, 28.0),
      );
      canvas.rotate((2 * distance).clamp(-12.0, 12.0) * math.pi / 180);
      final path = Path()..addRect(rect);
      canvas.drawShadow(
        path,
        Colors.black54,
        math.min(active ? 8.0 : 2.0, math.min(w, h) / 8),
        false,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = active ? const Color(0xfffffdf7) : const Color(0xffd9d5cb),
      );
      canvas.drawRect(
        rect.deflate(edge / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = edge
          ..color = active ? accent : const Color(0xffa7a49c),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PaperStackPainter old) =>
      old.selected != selected ||
      old.focus != focus ||
      old.accent != accent ||
      !identical(papers, old.papers);
}
