import 'app_accents.dart' show AppAccents;

import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerDeviceKind;

import 'package:flutter/material.dart';

import 'fine_slider.dart';

import 'tip_icon.dart';
import 'tip_adjustments.dart';
import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'sketch.dart';

const _accent = AppAccents.canvasAccent;
const _foreground = Color(0xfff0eeea);
const _edge = Color(0xff4a474e);

class TipDockReadout extends StatelessWidget {
  const TipDockReadout({
    super.key,
    required this.value,
    required this.selected,
    this.name,
    required this.child,
  });

  final ValueListenable<String?> value;
  final bool selected;
  final String? name;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: value,
    builder: (_, value, sample) {
      final readout = selected ? value : null;
      return IndexedStack(
        index: readout == null ? 0 : 1,
        sizing: StackFit.expand,
        children: [
          // Keep the specimen mounted and the slot extent fixed when Aa
          // changes. Only the specimen rotates within an upright control.
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: Center(child: sample)),
              if (name case final text?)
                Text(
                  text,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.2),
                  style: const TextStyle(
                    color: _foreground,
                    fontSize: 11,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          if (readout != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                readout,
                maxLines: 1,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      );
    },
    child: child,
  );
}

/// Routes a continuous press-and-slide from the dock to the mounted sliders.
class TipPanelDrag {
  TipPanelDrag({
    this.sizeRail,
    this.onAdjust,
    this.beforeResize,
    this.onPenHover,
    this.adjustAfterInk,
  });
  final void Function(bool size, VoidCallback change)? adjustAfterInk;
  void _adjust(bool size, VoidCallback change) {
    final defer = adjustAfterInk;
    if (defer == null) {
      change();
    } else {
      defer(size, change);
    }
  }

  final VoidCallback? onPenHover;
  final ValueChanged<BuildContext>? onAdjust;
  final Widget Function(Widget)? sizeRail;
  final VoidCallback? beforeResize;

  void stepSize(bool larger) {
    final slider = sizeKey.currentContext?.widget as _PrecisionSlider?;
    if (slider == null) return;
    final step = slider.fineDelta(slider.position, larger ? 1 : -1);
    final jump = math.max(step.abs(), .012);
    slider.change((slider.position + (larger ? jump : -jump)).clamp(0, 1));
  }

  final sizeKey = GlobalKey(), opacityKey = GlobalKey();
  VoidCallback? _finish;

  void move(Offset global) {
    for (final key in [sizeKey, opacityKey]) {
      final context = key.currentContext;
      final box = context?.findRenderObject();
      if (context == null || box is! RenderBox) continue;
      final point = box.globalToLocal(global);
      if (!(Offset.zero & box.size).contains(point)) continue;
      final slider = context.widget as _PrecisionSlider;
      final length = slider.axis == Axis.horizontal
          ? box.size.width
          : box.size.height;
      slider.change(
        slider.snap(
          _trackPosition(slider.axis, point, box.size),
          _trackTravel(length),
        ),
      );
      _finish = slider.onFinished;
      return;
    }
  }

  void finish() {
    _finish?.call();
    reset();
  }

  void reset() => _finish = null;
}

const _trackInset = 16.0;

double _trackTravel(double length) => math.max(1.0, length - 2 * _trackInset);

double _trackPosition(Axis axis, Offset point, Size size) {
  final horizontal = axis == Axis.horizontal;
  final distance = horizontal ? point.dx : size.height - point.dy;
  final length = horizontal ? size.width : size.height;
  return ((distance - _trackInset) / _trackTravel(length)).clamp(0, 1);
}

/// Size and opacity share one edge rail. A compact readout opens the same
/// stacked controls when the available height is limited.
class TipControls extends StatelessWidget {
  const TipControls({
    super.key,
    required this.doc,
    required this.vertical,
    this.colorPush = false,
    this.pathFill = false,
    this.drag,
    required this.onPreview,
    required this.onChanged,
    required this.onFinished,
  });
  final Sketch doc;
  final bool vertical, colorPush, pathFill;
  final TipPanelDrag? drag;
  final ValueChanged<String?> onPreview;
  final VoidCallback onChanged, onFinished;

  static Future<void> showSheet(
    BuildContext context, {
    required Sketch doc,
    BuildContext? anchor,
    bool colorPush = false,
    required ValueChanged<String?> onPreview,
    required VoidCallback onChanged,
    required VoidCallback onFinished,
  }) => showEditorPanel<void>(
    context,
    anchor: anchor,
    size: const Size(56, 380),
    builder: (_) => StatefulBuilder(
      builder: (_, refresh) => _PrecisionControls(
        doc: doc,
        colorPush: colorPush,
        onPreview: onPreview,
        onChanged: () {
          onChanged();
          refresh(() {});
        },
        onFinished: onFinished,
      ),
    ),
  ).whenComplete(() => onPreview(null));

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
            anchor: context,
            colorPush: colorPush,
            onPreview: onPreview,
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
          child: const UprightControl(child: TipIcon(Icons.tune, size: 18)),
        ),
      ),
    );
    if (drag != null) {
      return _PrecisionControls(
        doc: doc,
        colorPush: colorPush,
        pathFill: pathFill,
        dockAxis: vertical ? Axis.vertical : Axis.horizontal,
        drag: drag,
        onPreview: onPreview,
        onChanged: onChanged,
        onFinished: onFinished,
      );
    }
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
                        onPreview: onPreview,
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
    this.dockAxis,
    this.pathFill = false,
    this.drag,
    required this.colorPush,
    required this.onPreview,
    required this.onChanged,
    required this.onFinished,
  });
  final Sketch doc;
  final bool colorPush, pathFill;
  final Axis? dockAxis;
  final TipPanelDrag? drag;
  final ValueChanged<String?> onPreview;
  final VoidCallback onChanged, onFinished;

  @override
  Widget build(BuildContext context) {
    final retouch = doc.tool.retouches;
    final minSize = retouch ? 2.0 : 1.0;
    final diagonal = Offset(
      doc.width.toDouble(),
      doc.height.toDouble(),
    ).distance;
    final maxSize = math.max(
      doc.size,
      !doc.onPathLayer && doc.activePixelTip != null
          ? 32.0
          : doc.tool == DrawingTool.smudge
          ? 192.0
          : (2 * diagonal).clamp(4096.0, 65536.0),
    );
    return precisionTipRails(
      tips: doc.tips,
      adjustmentId: doc.adjustmentId,
      unit: _unit(context, doc),
      minSize: minSize,
      maxSize: maxSize,
      readSize: () => doc.size,
      writeSize: doc.changeTipSize,
      readOpacity: () => doc.tipOpacity,
      writeOpacity: (v) => doc.tipOpacity = v,
      minimumOpacity: doc.tool.filtersPixels ? 0 : 5,
      sizeOnly: doc.onPathLayer && doc.tool == DrawingTool.eraser,
      drag: drag,
      dockAxis: dockAxis,
      colorPush: colorPush,
      pathFill: pathFill,
      onPreview: onPreview,
      onChanged: onChanged,
      onFinished: onFinished,
    );
  }
}

/// Bind the same pointer gestures, readout, fine adjustment and snap marks to
/// different storage models without creating a shadow raster document.
Widget precisionTipRails({
  required TipAdjustments tips,
  required String adjustmentId,
  required String unit,
  required double minSize,
  required double maxSize,
  required double Function() readSize,
  required ValueChanged<double> writeSize,
  required double Function() readOpacity,
  required ValueChanged<double> writeOpacity,
  int minimumOpacity = 5,
  bool sizeOnly = false,
  bool colorPush = false,
  bool pathFill = false,
  TipPanelDrag? drag,
  Axis? dockAxis,
  Widget Function(Widget)? wrapOpacity,
  Key adjustKey = const ValueKey('tip-adjust'),
  required ValueChanged<String?> onPreview,
  required VoidCallback onChanged,
  required VoidCallback onFinished,
}) {
  final sizeRange = math.log(maxSize / minSize);
  double sizeAt(double t) {
    final value = minSize * math.exp(t * sizeRange);
    return (minSize < 1 && value < 1
            ? (value * 100).round() / 100
            : value.roundToDouble())
        .clamp(minSize, maxSize);
  }

  String formatSize(double value) =>
      value < 1 ? value.toStringAsFixed(2) : value.round().toString();

  String sizeValue() => '${formatSize(readSize())} $unit';
  String opacityValue() => '${(readOpacity() * 100).round()}%';
  final sizeKey = 'size:$unit:${adjustmentId}';
  final opacityKey = 'opacity:${adjustmentId}';
  void toggle(String key, double value) {
    tips.toggle(key, value);
    onChanged();
    onFinished();
  }

  final rail = _PrecisionSlider(
    marks: [
      for (final v in tips.marks(sizeKey))
        if (v >= minSize && v <= maxSize) math.log(v / minSize) / sizeRange,
    ],
    toggle: () =>
        toggle(sizeKey, minSize < 1 ? readSize() : readSize().roundToDouble()),
    key: drag?.sizeKey,
    axis: dockAxis ?? Axis.vertical,
    label: 'Size',
    preview: () => onPreview(sizeValue()),
    endPreview: () => onPreview(null),
    onPenHover: drag?.onPenHover,
    position:
        math.log(readSize().clamp(minSize, maxSize) / minSize) / sizeRange,
    format: (v) => '${formatSize(sizeAt(v))} $unit',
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
      void change() {
        drag?.beforeResize?.call();
        writeSize(sizeAt(v));
        onPreview(sizeValue());
        onChanged();
      }

      if (drag == null) {
        change();
      } else {
        drag._adjust(true, change);
      }
    },
    onFinished: onFinished,
  );
  final size = drag?.sizeRail?.call(rail) ?? rail;
  // SVG erasing removes complete objects, with a real hit diameter and
  // no opacity channel. Leave the entire rail available for precision.
  if (sizeOnly) return size;
  final minimum = minimumOpacity;
  final range = 100 - minimum;
  final opacitySlider = _PrecisionSlider(
    marks: [
      for (final v in tips.marks(opacityKey)) (100 * v - minimum) / range,
    ],
    toggle: () => toggle(opacityKey, (readOpacity() * 100).round() / 100),
    key: drag?.opacityKey,
    axis: dockAxis ?? Axis.vertical,
    label: colorPush ? 'Strength' : 'Opacity',
    preview: () => onPreview(opacityValue()),
    endPreview: () => onPreview(null),
    onPenHover: drag?.onPenHover,
    position: ((100 * readOpacity() - minimum) / range).clamp(0, 1),
    format: (v) => '${(minimum + range * v).round()} percent',
    fineDelta: (_, units) => units / range,
    change: (v) {
      void change() {
        writeOpacity((minimum + range * v).round() / 100);
        onPreview(opacityValue());
        onChanged();
      }

      if (drag == null) {
        change();
      } else {
        drag._adjust(false, change);
      }
    },
    onFinished: onFinished,
  );
  final opacity = wrapOpacity?.call(opacitySlider) ?? opacitySlider;
  // A closed SVG lasso is a solid fill with no outline.
  if (pathFill) return opacity;
  final adjust = drag?.onAdjust;
  final separator = adjust == null
      ? null
      : SizedBox.square(
          dimension: 44,
          child: Builder(
            builder: (anchor) => IconButton(
              key: adjustKey,
              tooltip: 'Adjust tip',
              color: _foreground,
              onPressed: () => adjust(anchor),
              icon: const UprightControl(child: TipIcon(Icons.tune, size: 20)),
            ),
          ),
        );
  if (dockAxis == Axis.horizontal) {
    return Row(
      children: [
        Expanded(child: size),
        if (separator != null) separator,
        Expanded(child: opacity),
      ],
    );
  }
  return Column(
    children: [
      Expanded(child: size),
      separator ??
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: _edge,
          ),
      Expanded(child: opacity),
    ],
  );
}

class _PrecisionSlider extends StatefulWidget {
  const _PrecisionSlider({
    super.key,
    required this.axis,
    required this.marks,
    required this.toggle,
    required this.label,
    required this.preview,
    required this.endPreview,
    this.onPenHover,
    required this.position,
    required this.format,
    required this.fineDelta,
    required this.change,
    required this.onFinished,
  });
  final Axis axis;
  final List<double> marks;
  final VoidCallback toggle;

  double snap(double value, double travel) {
    var nearest = value;
    var limit = math.min(.05, 6 / travel);
    for (final mark in marks) {
      final distance = (mark - value).abs();
      if (distance <= limit) {
        nearest = mark;
        limit = distance;
      }
    }
    return nearest;
  }

  final String label;
  final VoidCallback preview, endPreview;
  final VoidCallback? onPenHover;
  final double position;
  final String Function(double) format;
  final double Function(double, double) fineDelta;
  final ValueChanged<double> change;
  final VoidCallback onFinished;
  @override
  State<_PrecisionSlider> createState() => _PrecisionSliderState();
}

class _PrecisionSliderState extends State<_PrecisionSlider> {
  int? pointer;
  bool moved = false;
  double position = 0;
  Offset down = Offset.zero, previous = Offset.zero;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final horizontal = widget.axis == Axis.horizontal;
      final length = horizontal ? bounds.maxWidth : bounds.maxHeight;
      final breadth = horizontal ? bounds.maxHeight : bounds.maxWidth;
      final travel = _trackTravel(length);
      final size = bounds.biggest;
      return MouseRegion(
        onHover: (event) {
          if (pointer != null) return;
          widget.preview();
          if (event.kind == PointerDeviceKind.stylus ||
              event.kind == PointerDeviceKind.invertedStylus) {
            widget.onPenHover?.call();
          }
        },
        onExit: (_) {
          if (pointer == null) widget.endPreview();
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          key: ValueKey('tip-${widget.label}'),
          onPointerDown: (event) {
            if (pointer != null ||
                event.buttons != 1 && event.kind != PointerDeviceKind.stylus)
              return;
            widget.preview();
            pointer = event.pointer;
            down = previous = event.localPosition;
            position = widget.position;
            moved = false;
          },
          onPointerMove: (event) {
            if (event.pointer != pointer) return;
            final next = event.localPosition;
            final delta = horizontal
                ? next.dx - previous.dx
                : previous.dy - next.dy;
            final cross = horizontal ? next.dy : next.dx;
            final distance = math.max(
              0.0,
              (cross - breadth / 2).abs() - breadth / 2,
            );
            final coarse = sliderCoarseWeight(distance);
            previous = next;
            moved |= (next - down).distance > 2;
            if (delta == 0) return;
            position =
                (position +
                        coarse * delta / travel +
                        (1 - coarse) * widget.fineDelta(position, delta / 6))
                    .clamp(0.0, 1.0);
            // Keep the unsnapped position so small moves can escape a mark.
            widget.change(
              distance > 12 ? position : widget.snap(position, travel),
            );
          },
          onPointerUp: (event) {
            if (pointer != event.pointer) return;
            if (!moved) {
              final along = horizontal ? down.dx : size.height - down.dy;
              final across = horizontal ? down.dy : down.dx;
              if ((along - _trackInset - position * travel).abs() <= 10 &&
                  (across - breadth / 2).abs() <= 12) {
                pointer = null;
                widget.toggle();
                return;
              }
              widget.change(
                widget.snap(_trackPosition(widget.axis, down, size), travel),
              );
            }
            widget.onFinished();
            pointer = null;
          },
          onPointerCancel: (event) {
            if (pointer != event.pointer) return;
            widget.onFinished();
            pointer = null;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              RotatedBox(
                quarterTurns: horizontal ? 0 : 3,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      thumbShape: const _PrecisionThumb(),
                      activeTrackColor: _accent,
                      inactiveTrackColor: _edge,
                      showValueIndicator: ShowValueIndicator.never,
                    ),
                    child: Slider(
                      label: widget.label,
                      padding: const EdgeInsets.symmetric(
                        horizontal: _trackInset,
                      ),
                      value: widget.position.clamp(0, 1),
                      semanticFormatterCallback: widget.format,
                      onChanged: widget.change,
                      onChangeEnd: (_) => widget.onFinished(),
                    ),
                  ),
                ),
              ),
              for (final mark in widget.marks)
                Positioned(
                  left: horizontal
                      ? _trackInset + travel * mark - 1.5
                      : breadth / 2 - 15,
                  bottom: horizontal
                      ? breadth / 2 + 9
                      : _trackInset + travel * mark - 1.5,
                  child: Container(
                    width: horizontal ? 3 : 6,
                    height: horizontal ? 6 : 3,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      color: (mark - widget.position).abs() < .0001
                          ? _accent
                          : _foreground,
                    ),
                  ),
                ),
              // Route pointer input through the precision gesture above and
              // keep the Material slider's accessibility actions available.
              const Listener(behavior: HitTestBehavior.opaque),
            ],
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
