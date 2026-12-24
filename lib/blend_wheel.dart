import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_accents.dart' show AppAccents;
import 'editor_chrome.dart';
import 'layer_blend.dart';

Future<LayerBlendMode?> chooseLayerBlend(
  BuildContext context,
  LayerBlendMode initial,
  ValueChanged<LayerBlendMode> preview, {
  required void Function(bool, LayerBlendMode) onAdjusting,
  required ValueChanged<Offset> onTapOutside,
}) => showGeneralDialog<LayerBlendMode>(
  context: context,
  barrierColor: Colors.transparent,
  barrierDismissible: false,
  transitionDuration: Duration.zero,
  pageBuilder: (_, _, _) =>
      _BlendWheel(initial, preview, onAdjusting, onTapOutside),
);

class _BlendWheel extends StatefulWidget {
  const _BlendWheel(
    this.initial,
    this.preview,
    this.onAdjusting,
    this.onTapOutside,
  );

  final LayerBlendMode initial;
  final ValueChanged<LayerBlendMode> preview;
  final void Function(bool, LayerBlendMode) onAdjusting;
  final ValueChanged<Offset> onTapOutside;

  @override
  State<_BlendWheel> createState() => _BlendWheelState();
}

class _BlendWheelState extends State<_BlendWheel> with WidgetsBindingObserver {
  static const modes = LayerBlendMode.values;
  late double position = widget.initial.index.toDouble();
  int get selected => position.round();
  bool dragging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) finish(null);
  }

  void finish(LayerBlendMode? result) {
    if (mounted && ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context, result);
    }
  }

  // Keep the fractional row under the finger. There's no scroll activity
  // that could coast past the last preview after the pointer goes up.
  void move(double next) {
    final old = selected;
    final value = next.clamp(0.0, modes.length - 1.0);
    if (value == position) return;
    setState(() => position = value);
    if (selected != old) widget.preview(modes[selected]);
  }

  void release() {
    dragging = false;
    move(selected.toDouble());
    widget.onAdjusting(false, modes[selected]);
  }

  void select(int index) {
    move(index.toDouble());
    release();
  }

  void previous() => select(selected - 1);
  void next() => select(selected + 1);
  void accept() => finish(modes[selected]);

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowUp): previous,
      const SingleActivator(LogicalKeyboardKey.arrowDown): next,
      const SingleActivator(LogicalKeyboardKey.enter): accept,
      const SingleActivator(LogicalKeyboardKey.escape): () => finish(null),
    },
    child: Focus(
      autofocus: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: true,
            label: 'Keep blend mode',
            onTap: accept,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapUp: (event) {
                if (dragging) return;
                widget.onTapOutside(event.globalPosition);
                accept();
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: LayoutBuilder(builder: wheel),
            ),
          ),
        ],
      ),
    ),
  );

  Widget wheel(BuildContext context, BoxConstraints bounds) {
    final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
    final extent = math.min(50.0 * scale.clamp(1.0, 1.5), bounds.maxHeight / 5);
    if (extent <= 0) return const SizedBox.shrink();
    final center = MediaQuery.disableAnimationsOf(context)
        ? selected.toDouble()
        : position;

    // Track rows one-to-one near the centre. Use the remaining space toward
    // either edge for longer sweeps, so even a phone can reach both ends.
    double travel(double y) {
      final rows = y / extent - 2.5;
      final reach = bounds.maxHeight / (2 * extent);
      final direct = math.min(2.5, reach / 2);
      final gain = math.max(
        1.0,
        (modes.length - 1 - direct) / (reach - direct),
      );
      return rows + rows.sign * math.max(0.0, rows.abs() - direct) * (gain - 1);
    }

    return Align(
      alignment: Alignment.centerRight,
      child: ClipRRect(
        borderRadius: ChromeIsland.normal,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
          child: ChromeIsland(
            child: SizedBox(
              key: const ValueKey('blend-wheel'),
              width: 176 + 104 * (scale.clamp(1.0, 2.0) - 1),
              height: extent * 5,
              child: Listener(
                onPointerCancel: (_) => finish(null),
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    move(position + event.scrollDelta.dy / extent);
                    widget.onAdjusting(false, modes[selected]);
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragStart: (_) {
                    dragging = true;
                    widget.onAdjusting(true, modes[selected]);
                  },
                  onVerticalDragUpdate: (event) {
                    final y = event.localPosition.dy;
                    move(position + travel(y - event.delta.dy) - travel(y));
                  },
                  onVerticalDragEnd: (_) => release(),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      for (var i = 0; i < modes.length; i++)
                        if ((i - selected).abs() <= 2)
                          row(i, i - center, extent),
                      IgnorePointer(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          height: extent,
                          decoration: BoxDecoration(
                            border: Border.all(color: canvasAccent, width: 2),
                            borderRadius: BorderRadius.circular(15),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget row(int index, double distance, double extent) {
    final mode = modes[index];
    final active = selected == index;
    final depth = distance.abs();
    final fade = math.min(1 - .11 * depth * depth, 1.12 * (2.5 - depth));
    // Compress the spacing and the faces toward the cylinder's edges.
    final offset = distance * (1 - .02 * depth * depth);
    return Positioned(
      key: ValueKey(mode),
      top: (2 + offset) * extent,
      height: extent,
      left: 0,
      right: 0,
      child: Semantics(
        selected: active,
        excludeSemantics: true,
        label: active ? 'Blend mode' : mode.label,
        onTap: () => select(index),
        button: true,
        onIncrease: active && index < modes.length - 1 ? next : null,
        onDecrease: active && index > 0 ? previous : null,
        value: active ? mode.label : null,
        increasedValue: active && index < modes.length - 1
            ? modes[index + 1].label
            : null,
        decreasedValue: active && index > 0 ? modes[index - 1].label : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => select(index),
          child: Opacity(
            opacity: fade,
            child: Transform.scale(
              scaleX: 1 - .15 * depth,
              scaleY: 1 - .095 * depth * depth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    CustomPaint(
                      key: ValueKey('blend-preview-${mode.name}'),
                      size: const Size(42, 28),
                      painter: _BlendSample(mode),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          mode.label,
                          style: TextStyle(
                            fontSize: 17,
                            color: Colors.white,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BlendSample extends CustomPainter {
  const _BlendSample(this.mode);
  final LayerBlendMode mode;

  @override
  void paint(Canvas canvas, Size size) {
    const back = canvasAccent, front = AppAccents.moveBlue;
    final radius = size.height / 2;
    final left = Offset(radius, radius);
    final right = Offset(size.width - radius, radius);
    final paint = Paint()..color = back;
    canvas.drawCircle(left, radius, paint);
    canvas.drawCircle(right, radius, paint..color = front);
    // Use the document's exact sRGB math just in the intersection. Never
    // blend either disc with the translucent island or the artwork below.
    final mixed = compositeLayerPixel(
      back.toARGB32(),
      front.toARGB32(),
      1,
      mode,
    );
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: left, radius: radius)),
    );
    canvas.drawCircle(right, radius, paint..color = Color(mixed));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BlendSample old) => old.mode != mode;
}
