import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import 'fine_slider.dart';
import 'tip_icon.dart';

import 'sketch.dart';

enum _Grip { start, move, end }

/// One immutable source edit per gesture. Only the preview follows the drag.
class ClipStrip extends StatefulWidget {
  const ClipStrip({
    super.key,
    required this.doc,
    required this.index,
    required this.enabled,
    required this.preview,
    required this.commit,
  });

  final Sketch doc;
  final int index;
  final bool enabled;
  final VoidCallback preview;
  final void Function(VideoEdit, int) commit;

  @override
  State<ClipStrip> createState() => _ClipStripState();
}

class _ClipStripState extends State<ClipStrip> {
  static const stripHeight = 48.0;
  VideoEdit? source;
  Timer? pause;
  _Grip? grip;
  bool precise = false;
  double delta = 0;
  late int origin, base;
  late double unitsPerPixel;
  int get i => widget.index;
  Sketch get doc => widget.doc;
  VideoEdit get edit => doc.videoEdit!;
  VideoClip get clip => edit.clips[i];
  VideoAsset get asset => edit.assets[clip.assetId]!;
  double get rate => grip == _Grip.move
      ? doc.fps.toDouble()
      : (asset.frameRate ?? doc.fps.toDouble()).clamp(1, 1000);
  int get step => (1000000 / rate).round();
  String time(int us) => '${(us / 1000000).toStringAsFixed(3)}s';

  @override
  void didUpdateWidget(ClipStrip old) {
    super.didUpdateWidget(old);
    if (source != null &&
        (!widget.enabled ||
            old.index != i ||
            !identical(source, doc.videoEdit) ||
            old.doc != doc)) {
      _clear(old.doc);
    }
  }

  void _clear(Sketch drawing) {
    pause?.cancel();
    if (source != null) drawing.clipDraft = null;
    source = null;
    grip = null;
    precise = false;
  }

  @override
  void dispose() {
    _clear(doc);
    super.dispose();
  }

  int _value(VideoEdit value) => switch (grip!) {
    _Grip.start => value.clips[i].sourceInUs,
    _Grip.end => value.clips[i].sourceInUs + value.clips[i].durationUs,
    _Grip.move => value.startUs(i),
  };

  int get _span => math.max(
    edit.durationUs,
    asset.kind == 'image'
        ? 0
        : edit.startUs(i) + clip.limit(asset) - clip.sourceInUs,
  );

  void _begin(_Grip side, double width) {
    if (source != null || doc.clipDraft != null) return;
    source = edit;
    grip = side;
    base = origin = _value(edit);
    delta = 0;
    unitsPerPixel = _span / width;
    _armFine();
  }

  void _armFine() {
    pause?.cancel();
    if (precise) return;
    pause = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || source == null) return;
      base = _value(doc.clipDraft?.edit ?? edit);
      delta = 0;
      setState(() => precise = true);
    });
  }

  void _update(_Grip side, double pixels) {
    if (source == null || side != grip) return;
    _armFine();
    delta += pixels;
    _draft(
      precise
          ? _snap(base, (delta / 10).round())
          : _snap((base + delta * unitsPerPixel).round(), 0),
    );
  }

  int _snap(int us, int steps) {
    if (grip != _Grip.move) {
      final boundary = asset.gifBoundary(us, steps);
      if (boundary != null) return boundary;
    }
    return ((us * rate / 1000000).round() + steps) * 1000000 ~/ rate;
  }

  void _draft(int value) {
    final old = source!;
    final from = clip.sourceInUs, to = from + clip.durationUs;
    final minimum = math.min(step, clip.durationUs);
    var next = old;
    try {
      if (grip == _Grip.move) {
        next = old.placeAt(i, value.clamp(0, maxVideoUs - clip.durationUs));
      } else {
        final a = grip == _Grip.start
            ? value
                  .clamp(
                    0,
                    math.min(to - 1, asset.gifBoundary(to, -1) ?? to - minimum),
                  )
                  .toInt()
            : from;
        final b = grip == _Grip.end
            ? value
                  .clamp(
                    math.max(
                      from + 1,
                      asset.gifBoundary(from, 1) ?? from + minimum,
                    ),
                    clip.limit(asset),
                  )
                  .toInt()
            : to;
        if (a != from || b != to) {
          next = old.replace(i, clip.trim(a, b));
          // Keep the remaining source frames aligned with the drawings.
          if (a != from)
            next = next.placeAt(i, math.max(0, old.startUs(i) + a - from));
        }
      }
    } on FormatException {
      return; // Hold the last valid position at the project duration limit.
    }
    final at =
        next.startUs(i) +
        (grip == _Grip.end ? next.clips[i].durationUs - 1 : 0);
    if (doc.clipDraft != null && _value(doc.clipDraft!.edit) == _value(next))
      return;
    setState(() => doc.clipDraft = (edit: next, us: at));
    widget.preview();
  }

  void _finish(_Grip side, bool save) {
    if (grip != side) return;
    final draft = doc.clipDraft;
    final changed = draft != null && _value(draft.edit) != origin;
    setState(() => _clear(doc));
    if (save && changed) {
      widget.commit(draft.edit, draft.us);
    } else {
      widget.preview();
    }
  }

  Widget _area(_Grip side, double width, Widget child) {
    final label = switch (side) {
      _Grip.start => 'Trim start',
      _Grip.move => 'Move clip',
      _Grip.end => 'Trim end',
    };
    void nudge(int direction) {
      if (source != null || doc.clipDraft != null) return;
      _begin(side, width);
      _draft(_snap(origin, direction));
      _finish(side, true);
    }

    return Semantics(
      label: label,
      enabled: widget.enabled,
      onIncrease: widget.enabled ? () => nudge(1) : null,
      onDecrease: widget.enabled ? () => nudge(-1) : null,
      child: Listener(
        onPointerCancel: (_) => _finish(side, false),
        child: GestureDetector(
          key: ValueKey('clip-${side.name}-${clip.id}'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: widget.enabled
              ? (_) => _begin(side, width)
              : null,
          onHorizontalDragUpdate: widget.enabled
              ? (d) {
                  final y = d.localPosition.dy;
                  final distance = math.max(-y, y - (stripHeight - 4));
                  _update(side, d.delta.dx * sliderSpeed(distance));
                }
              : null,
          onHorizontalDragEnd: widget.enabled
              ? (_) => _finish(side, true)
              : null,
          onHorizontalDragCancel: () => _finish(side, false),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final colors = Theme.of(context).colorScheme;
      final current = source == null ? edit : doc.clipDraft?.edit ?? edit;
      final start = current.startUs(i);
      final duration = current.clips[i].durationUs;
      final width = c.maxWidth;
      final span = math.max(current.durationUs, _span);
      final length = (width * duration / span)
          .clamp(math.min(142.0, width), width)
          .toDouble();
      final left = (width * start / span).clamp(0.0, width - length).toDouble();
      final trimming = asset.kind != 'image';
      final gripWidth = math.min(40.0, width * .27);
      Widget handle(_Grip side) => SizedBox(
        width: gripWidth,
        child: _area(
          side,
          width,
          ColoredBox(
            color: colors.primary,
            child: TipIcon(
              side == _Grip.start ? Icons.chevron_right : Icons.chevron_left,
              color: colors.onPrimary,
            ),
          ),
        ),
      );
      final text = grip == null
          ? clip.name
          : '${precise ? "± " : ""}${time(_value(current))}';
      return SizedBox(
        height: stripHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            Positioned(
              left: left,
              width: length,
              top: 2,
              bottom: 2,
              child: Material(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(8),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (trimming) handle(_Grip.start),
                    Expanded(
                      child: _area(
                        _Grip.move,
                        width,
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    text,
                                    style: TextStyle(
                                      color: colors.onPrimaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${time(start)} – ${time(start + duration)}',
                                    style: TextStyle(
                                      color: colors.onPrimaryContainer,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (trimming) handle(_Grip.end),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
