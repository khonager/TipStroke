import 'dart:math' as math;
import 'package:flutter/gestures.dart' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'editor_chrome.dart';
import 'sketch.dart';

const _accent = Color(0xffed6a5a);
const _readout = Color(0xffffa193);
const _foreground = Color(0xfff0eeea);
const _edge = Color(0xff4a474e);

/// Size and opacity share one edge rail. A compact readout opens the same
/// stacked controls when the available height is limited.
class TipControls extends StatelessWidget {
  const TipControls({
    super.key,
    required this.doc,
    required this.vertical,
    this.colorPush = false,
    required this.onChanged,
    required this.onFinished,
  });
  final Sketch doc;
  final bool vertical, colorPush;
  final VoidCallback onChanged, onFinished;

  static Future<void> showSheet(
    BuildContext context, {
    required Sketch doc,
    bool colorPush = false,
    required VoidCallback onChanged,
    required VoidCallback onFinished,
  }) => showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    pageBuilder: (context, _, _) => SafeArea(
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: ChromeIsland(
            child: SizedBox(
              width: 56,
              height: math.min(380, MediaQuery.sizeOf(context).height * .9),
              child: StatefulBuilder(
                builder: (_, refresh) => _PrecisionControls(
                  doc: doc,
                  colorPush: colorPush,
                  onChanged: () {
                    onChanged();
                    refresh(() {});
                  },
                  onFinished: onFinished,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    Widget readout() => Semantics(
      button: true,
      label: 'Adjust size and ${colorPush ? 'strength' : 'opacity'}',
      child: Tooltip(
        message: 'Adjust tip',
        excludeFromSemantics: true,
        child: TextButton(
          onPressed: () => showSheet(
            context,
            doc: doc,
            colorPush: colorPush,
            onChanged: onChanged,
            onFinished: onFinished,
          ),
          style: TextButton.styleFrom(
            foregroundColor: _foreground,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(46, 36),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          child: const Icon(Icons.tune, size: 18),
        ),
      ),
    );
    if (!vertical) return readout();
    return LayoutBuilder(
      builder: (context, bounds) {
        final height = math.min(384.0, bounds.maxHeight);
        final width = math.min(56.0, bounds.maxWidth);
        return Align(
          alignment: Alignment.centerRight,
          heightFactor: 1,
          widthFactor: 1,
          child: ChromeIsland(
            child: height < 160 || width < 44
                ? readout()
                : SizedBox(
                    width: width,
                    height: height,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 7,
                      ),
                      child: _PrecisionControls(
                        doc: doc,
                        colorPush: colorPush,
                        onChanged: onChanged,
                        onFinished: onFinished,
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

String _screenUnit(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.iOS ? 'pt' : 'dp';
String _unit(BuildContext context, Sketch doc) =>
    doc.supportsScreenSize && doc.tips.useScreenSize
    ? _screenUnit(context)
    : 'px';

class _PrecisionControls extends StatelessWidget {
  const _PrecisionControls({
    required this.doc,
    required this.colorPush,
    required this.onChanged,
    required this.onFinished,
  });
  final Sketch doc;
  final bool colorPush;
  final VoidCallback onChanged, onFinished;

  @override
  Widget build(BuildContext context) {
    final smudge = doc.tool == DrawingTool.smudge;
    final minSize = smudge ? 2.0 : 1.0;
    final diagonal = Offset(
      doc.width.toDouble(),
      doc.height.toDouble(),
    ).distance;
    final maxSize = math.max(
      doc.size,
      doc.activePixelTip != null
          ? 32.0
          : smudge
          ? 192.0
          : (2 * diagonal).clamp(4096.0, 65536.0),
    );
    final sizeRange = math.log(maxSize / minSize);
    double sizeAt(double t) => (minSize * math.exp(t * sizeRange))
        .roundToDouble()
        .clamp(minSize, maxSize);
    final unit = _unit(context, doc);
    Future<void> chooseUnit(BuildContext context, Offset point) async {
      final box = Overlay.of(context).context.findRenderObject() as RenderBox;
      final local = box.globalToLocal(point);
      final screen = await showMenu<bool>(
        context: context,
        position: RelativeRect.fromRect(
          local & Size.zero,
          Offset.zero & box.size,
        ),
        items: [
          const PopupMenuItem(value: false, child: Text('Canvas pixels')),
          PopupMenuItem(
            value: true,
            child: Text('Screen size (${_screenUnit(context)})'),
          ),
        ],
      );
      if (screen != null && context.mounted) {
        doc.tips.useScreenSize = screen;
        onChanged();
        onFinished();
      }
    }

    final size = _PrecisionSlider(
      label: 'Size',
      value: '${doc.size.round()} $unit',
      position:
          math.log(doc.size.clamp(minSize, maxSize) / minSize) / sizeRange,
      format: (v) => '${sizeAt(v).round()} $unit',
      fineDelta: (position, units) =>
          math.log(
                (minSize * math.exp(position * sizeRange) + units).clamp(
                      minSize,
                      maxSize,
                    ) /
                    minSize,
              ) /
              sizeRange -
          position,
      change: (v) {
        doc.changeTipSize(sizeAt(v));
        onChanged();
      },
      onFinished: onFinished,
      chooseUnit: doc.supportsScreenSize ? chooseUnit : null,
    );
    final opacity = _PrecisionSlider(
      label: colorPush ? 'Strength' : 'Opacity',
      value: '${(doc.tipOpacity * 100).round()}%',
      position: ((doc.tipOpacity - .05) / .95).clamp(0, 1),
      format: (v) => '${(5 + 95 * v).round()} percent',
      fineDelta: (_, units) => units / 95,
      change: (v) {
        doc.tipOpacity = (5 + 95 * v).round() / 100;
        onChanged();
      },
      onFinished: onFinished,
    );
    return Column(
      children: [
        if (doc.supportsScreenSize)
          Builder(
            builder: (context) => TextButton(
              style: TextButton.styleFrom(
                foregroundColor: _foreground,
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () {
                final box = context.findRenderObject() as RenderBox;
                chooseUnit(
                  context,
                  box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                );
              },
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(unit, semanticsLabel: 'Brush size unit, $unit'),
                    const Icon(Icons.arrow_drop_down, size: 14),
                  ],
                ),
              ),
            ),
          ),
        Expanded(child: size),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          color: _edge,
        ),
        Expanded(child: opacity),
      ],
    );
  }
}

class _PrecisionSlider extends StatefulWidget {
  const _PrecisionSlider({
    required this.label,
    required this.value,
    required this.position,
    required this.format,
    required this.fineDelta,
    required this.change,
    required this.onFinished,
    this.chooseUnit,
  });
  final String label, value;
  final double position;
  final String Function(double) format;
  final double Function(double, double) fineDelta;
  final ValueChanged<double> change;
  final VoidCallback onFinished;
  final void Function(BuildContext, Offset)? chooseUnit;
  @override
  State<_PrecisionSlider> createState() => _PrecisionSliderState();
}

class _PrecisionSliderState extends State<_PrecisionSlider> {
  int? pointer;
  bool hovering = false, moved = false;
  double position = 0;
  Offset down = Offset.zero, previous = Offset.zero;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      const inset = 16.0;
      final travel = math.max(1.0, bounds.maxHeight - 2 * inset);
      final show = hovering || pointer != null;
      return MouseRegion(
        onEnter: (_) => setState(() => hovering = true),
        onExit: (_) => setState(() => hovering = false),
        child: GestureDetector(
          onLongPressStart: widget.chooseUnit == null
              ? null
              : (event) {
                  if (!moved) {
                    setState(() => pointer = null);
                    widget.chooseUnit!(context, event.globalPosition);
                  }
                },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            key: ValueKey('tip-${widget.label}'),
            onPointerDown: (event) {
              if (pointer != null ||
                  event.buttons != 1 && event.kind != PointerDeviceKind.stylus)
                return;
              setState(() {
                pointer = event.pointer;
                down = previous = event.localPosition;
                position = widget.position;
                moved = false;
              });
            },
            onPointerMove: (event) {
              if (event.pointer != pointer) return;
              final next = event.localPosition;
              final dy = previous.dy - next.dy;
              final distance = math.max(
                0.0,
                (next.dx - bounds.maxWidth / 2).abs() - bounds.maxWidth / 2,
              );
              final coarse = math
                  .pow((1 - distance / 120).clamp(0.0, 1.0), 3)
                  .toDouble();
              previous = next;
              moved |= (next - down).distance > 2;
              if (dy == 0) return;
              position =
                  (position +
                          coarse * dy / travel +
                          (1 - coarse) * widget.fineDelta(position, dy / 6))
                      .clamp(0.0, 1.0);
              widget.change(position);
            },
            onPointerUp: (event) {
              if (pointer != event.pointer) return;
              if (!moved) {
                widget.change((1 - (down.dy - inset) / travel).clamp(0.0, 1.0));
              }
              widget.onFinished();
              setState(() => pointer = null);
            },
            onPointerCancel: (event) {
              if (pointer != event.pointer) return;
              widget.onFinished();
              setState(() => pointer = null);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Semantics(
                        label: widget.label,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const _PrecisionThumb(),
                            activeTrackColor: _accent,
                            inactiveTrackColor: _edge,
                          ),
                          child: Slider(
                            padding: const EdgeInsets.symmetric(
                              horizontal: inset,
                            ),
                            value: widget.position.clamp(0, 1),
                            semanticFormatterCallback: widget.format,
                            onChanged: widget.change,
                            onChangeEnd: (_) => widget.onFinished(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (show)
                  Align(
                    alignment: Alignment.topCenter,
                    child: IgnorePointer(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${widget.label}\n${widget.value}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, color: _readout),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _PrecisionThumb extends SliderComponentShape {
  const _PrecisionThumb();
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(15);
  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas.drawCircle(center, 7.5, Paint()..color = _foreground);
    context.canvas.drawCircle(center, 2.5, Paint()..color = _accent);
  }
}
