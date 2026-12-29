import 'dart:math' as math;

import 'package:flutter/material.dart';

double sliderCoarseWeight(double distance) =>
    math.pow((1 - distance / 120).clamp(0.0, 1.0), 3).toDouble();

double sliderSpeed(double distance) => .1 + .9 * sliderCoarseWeight(distance);

/// Let Material handle taps, scrolling arbitration, accessibility and normal
/// drags. Once pulled away, accumulate relative movement until release so
/// returning to the rail never jumps to the finger's absolute position.
class FineSlider extends StatefulWidget {
  const FineSlider({
    super.key,
    this.sliderKey,
    this.dragOnly = false,
    required double value,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.activeColor,
    this.inactiveColor,
    this.semanticFormatterCallback,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
  }) : value = value,
       values = null,
       rangeChanged = null,
       rangeEnd = null;

  const FineSlider.range({
    super.key,
    required RangeValues values,
    this.min = 0,
    this.max = 1,
    this.divisions,
    required ValueChanged<RangeValues>? onChanged,
    ValueChanged<RangeValues>? onChangeEnd,
  }) : dragOnly = false,
       values = values,
       rangeChanged = onChanged,
       rangeEnd = onChangeEnd,
       sliderKey = null,
       value = null,
       label = null,
       activeColor = null,
       inactiveColor = null,
       semanticFormatterCallback = null,
       onChanged = null,
       onChangeStart = null,
       onChangeEnd = null;

  final bool dragOnly;
  final Key? sliderKey;
  final double min, max;
  final double? value;
  final RangeValues? values;
  final int? divisions;
  final String? label;
  final Color? activeColor, inactiveColor;
  final SemanticFormatterCallback? semanticFormatterCallback;
  final ValueChanged<double>? onChanged, onChangeStart, onChangeEnd;
  final ValueChanged<RangeValues>? rangeChanged, rangeEnd;

  @override
  State<FineSlider> createState() => _FineSliderState();
}

class _FineSliderState extends State<FineSlider> {
  int? pointer;
  bool started = false, relative = false;
  bool? lower;
  late double position, last;
  RangeValues? range;

  double get sign => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void down(PointerDownEvent event) {
    if (pointer != null) return;
    pointer = event.pointer;
    started = relative = false;
    range = widget.values;
    final r = range;
    if (r != null) {
      final width = context.size!.width;
      final fraction =
          .5 +
          sign *
              (event.localPosition.dx - width / 2) /
              math.max(1, width - kMinInteractiveDimension);
      lower = r.start == r.end
          ? null
          : widget.min + fraction * (widget.max - widget.min) <
                (r.start + r.end) / 2;
    }
    position = last = widget.value ?? (lower == true ? r!.start : r!.end);
  }

  void move(PointerMoveEvent event) {
    if (event.pointer != pointer || !started) return;
    final size = context.size!;
    final y = event.localPosition.dy;
    final distance =
        (y - size.height / 2).abs() -
        math.min(kMinInteractiveDimension, size.height) / 2;
    if (distance > 0) relative = true;
    final dx = sign * event.localDelta.dx;
    if (!relative || dx == 0) return;

    final r = range;
    lower ??= dx < 0;
    final span = widget.max - widget.min;
    if (span <= 0) return;
    final speed = sliderSpeed(distance);
    final delta =
        dx * speed * span / math.max(1, size.width - kMinInteractiveDimension);
    position = (position + delta).clamp(
      r != null && !lower! ? r.start : widget.min,
      r != null && lower! ? r.end : widget.max,
    );
    // Retain fractional movement between discrete steps.
    final divisions = widget.divisions;
    final next = divisions == null
        ? position
        : widget.min +
              ((position - widget.min) / span * divisions).round() /
                  divisions *
                  span;
    if (last == next) return;
    last = next;
    if (r == null) {
      widget.onChanged?.call(next);
    } else {
      range = lower! ? RangeValues(next, r.end) : RangeValues(r.start, next);
      widget.rangeChanged?.call(range!);
    }
  }

  void release(PointerEvent e) {
    // Material sends the end callback after the raw up event.
    if (pointer == e.pointer) pointer = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: down,
    onPointerMove: move,
    onPointerUp: release,
    onPointerCancel: release,
    child: widget.values == null
        ? Slider(
            key: widget.sliderKey,
            allowedInteraction: widget.dragOnly
                ? SliderInteraction.slideOnly
                : null,
            value: widget.value!,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            label: widget.label,
            activeColor: widget.activeColor,
            inactiveColor: widget.inactiveColor,
            semanticFormatterCallback: widget.semanticFormatterCallback,
            onChangeStart: (v) {
              started = true;
              widget.onChangeStart?.call(v);
            },
            onChanged: widget.onChanged == null
                ? null
                : (v) {
                    if (relative) return;
                    position = last = v;
                    widget.onChanged!(v);
                  },
            onChangeEnd: (v) {
              final value = relative ? last : v;
              started = relative = false;
              widget.onChangeEnd?.call(value);
            },
          )
        : RangeSlider(
            values: widget.values!,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChangeStart: (_) => started = true,
            onChanged: widget.rangeChanged == null
                ? null
                : (v) {
                    if (relative) return;
                    final before = range ?? widget.values!;
                    if (v != before) lower = v.start != before.start;
                    range = v;
                    position = last = lower == true ? v.start : v.end;
                    widget.rangeChanged!(v);
                  },
            onChangeEnd: (v) {
              final value = relative ? range! : v;
              started = relative = false;
              widget.rangeEnd?.call(value);
            },
          ),
  );
}
