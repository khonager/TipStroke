import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_accents.dart' show AppAccents;
import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'layer_blend.dart';

/// The row owns the drag even when the dock appears elsewhere. Pushing a
/// dialog here would cancel the pointer that opened it.
class BlendButton extends StatefulWidget {
  const BlendButton({
    super.key,
    required this.open,
    required this.child,
    this.style,
  });

  static Size dockSize(BuildContext context) {
    final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
      1.0,
      1.5,
    );
    return Size(148 + (scale - 1) * 160, 200 * scale);
  }

  final ValueChanged<BlendButtonState> open;
  final Widget child;
  final ButtonStyle? style;

  @override
  BlendButtonState createState() => BlendButtonState();
}

class BlendButtonState extends State<BlendButton> with WidgetsBindingObserver {
  static const modes = LayerBlendMode.values;
  OverlayEntry? _entry;
  Timer? _scrollEnd;
  late LocalHistoryEntry _back;
  final _focus = FocusNode();
  late Completer<LayerBlendMode?> _result;
  late AnimationController _motion;
  late ValueChanged<LayerBlendMode> _preview;
  late void Function(bool, LayerBlendMode) _adjust;
  late ValueChanged<Offset> _outside;
  GlobalKey? _space;
  bool _adjusting = false;
  bool _dragging = false;
  bool _outsidePress = false;
  int _motionGeneration = 0;
  bool _reduceMotion = false;
  double _extent = 40;
  late double _position;
  int get _index => _position.round();
  LayerBlendMode get _mode => modes[_index];

  Future<LayerBlendMode?> choose(
    LayerBlendMode initial,
    ValueChanged<LayerBlendMode> preview, {
    required void Function(bool, LayerBlendMode) onAdjusting,
    required ValueChanged<Offset> onTapOutside,
    required GlobalKey? panelSpace,
  }) {
    _preview = preview;
    _adjust = onAdjusting;
    _outside = onTapOutside;
    _space = panelSpace;
    _position = initial.index.toDouble();
    _adjusting = true;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _extent = BlendButton.dockSize(context).height / 5;
    _result = Completer<LayerBlendMode?>();
    _motion = AnimationController.unbounded(vsync: Navigator.of(context))
      ..addListener(() => _move(_motion.value));
    _back = LocalHistoryEntry(onRemove: _cancel, impliesAppBarDismissal: false);
    ModalRoute.of(context)!.addLocalHistoryEntry(_back);
    WidgetsBinding.instance.addObserver(this);
    _entry = OverlayEntry(builder: _overlay);
    Overlay.of(context).insert(_entry!);
    _focus.requestFocus();
    return _result.future;
  }

  @override
  void dispose() {
    _cancel();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  void _cancel() => _finish(null);
  void _accept() => _finish(_mode);

  void _finish(LayerBlendMode? mode) {
    final entry = _entry;
    if (entry == null) return;
    _stop();
    _entry = null;
    _dragging = false;
    _outsidePress = false;
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    entry.remove();
    entry.dispose();
    _back.remove();
    _result.complete(mode);
  }

  void _beginAdjustment() {
    if (_entry == null) {
      widget.open(this);
    } else if (!_adjusting) {
      _adjusting = true;
      _adjust(true, _mode);
      _entry!.markNeedsBuild();
    }
  }

  void _move(double value) {
    if (_entry == null) return;
    final next = value.clamp(0.0, modes.length - 1.0);
    if (_position == next) return;
    final previous = _index;
    _position = next;
    if (previous != _index) _preview(_mode);
    _entry!.markNeedsBuild();
  }

  // The entry owns the whole draft. Settling only restores the other
  // controls, leaving the same wheel mounted for the next gesture.
  void _settle() {
    if (_entry == null || _dragging) return;
    _scrollEnd?.cancel();
    _move(_index.toDouble());
    _adjusting = false;
    _adjust(false, _mode);
    _entry!.markNeedsBuild();
  }

  void _stop() {
    _motionGeneration++;
    _scrollEnd?.cancel();
    if (_entry != null) _motion.stop();
  }

  void _step(int delta) {
    _stop();
    _beginAdjustment();
    _move((_index + delta).toDouble());
  }

  void _select(int index) {
    if (_entry == null) return;
    _stop();
    _move(index.toDouble());
    _settle();
  }

  void _start(DragStartDetails details) {
    _beginAdjustment();
    _stop();
    _outsidePress = false;
    _dragging = true;
  }

  void _drag(DragUpdateDetails details) {
    if (_dragging) _move(_position - details.delta.dy / _extent);
  }

  void _release(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    if (_reduceMotion) return _settle();

    // Constant deceleration in rows/s². Round the destination before
    // starting so a flick ends directly on a mode without a second bounce.
    final speed = (-(details.primaryVelocity ?? 0) / _extent).clamp(
      -48.0,
      48.0,
    );
    final coast = speed.abs() < 6 ? 0.0 : speed * speed.abs() / (2 * 80);
    final target = (_position + coast).round().clamp(0, modes.length - 1);
    final distance = (target - _position).abs();
    if (distance < .001) return _settle();
    final ms = coast == 0
        ? 100
        : (2000 * distance / speed.abs()).round().clamp(85, 600);
    final generation = _motionGeneration;
    _motion.value = _position;
    _motion
        .animateTo(
          target.toDouble(),
          duration: Duration(milliseconds: ms),
          curve: Curves.decelerate,
        )
        .then((_) {
          if (generation == _motionGeneration) _settle();
        });
  }

  Widget _draggable(Widget child) => Listener(
    onPointerCancel: (_) => _cancel(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: _start,
      onVerticalDragUpdate: _drag,
      onVerticalDragEnd: _release,
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) => _draggable(
    TextButton(
      style: widget.style,
      onPressed: _beginAdjustment,
      child: widget.child,
    ),
  );

  Widget _overlay(BuildContext context) => BlockSemantics(
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.enter): _accept,
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
      },
      child: Focus(
        focusNode: _focus,
        child: Listener(
          // Catch the wheel on contact, before waiting for drag slop.
          onPointerDown: (_) => _stop(),
          onPointerCancel: (_) => _cancel(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                button: true,
                label: 'Keep blend mode',
                onTap: _accept,
                child: ClipPath(
                  clipper: _OutsideRow(
                    _adjusting ? null : this.context,
                    context,
                  ),
                  child: Listener(
                    // A second finger already down when a drag ends isn't
                    // a fresh tap-out, even if it lifts after Layers returns.
                    onPointerDown: (_) => _outsidePress = !_dragging,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: (event) {
                        if (!_outsidePress || _dragging || _entry == null)
                          return;
                        _outside(event.globalPosition);
                        _accept();
                      },
                    ),
                  ),
                ),
              ),
              LayoutBuilder(builder: _wheel),
            ],
          ),
        ),
      ),
    ),
  );

  Rect? _measured;
  bool _checking = false;
  Rect? _measure(RenderObject? overlay) {
    final box = _space?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || overlay == null) {
      return null;
    }
    return MatrixUtils.transformRect(
      box.getTransformTo(overlay),
      Offset.zero & box.size,
    );
  }

  Widget _wheel(BuildContext context, BoxConstraints bounds) {
    EditorDisplay.turnsOf(context);
    final media = MediaQuery.of(context);
    _reduceMotion = media.disableAnimations;
    final safe = EdgeInsets.fromLTRB(
      math.max(media.padding.left, media.viewInsets.left),
      math.max(media.padding.top, media.viewInsets.top),
      math.max(media.padding.right, media.viewInsets.right),
      math.max(media.padding.bottom, media.viewInsets.bottom),
    );
    final screen = safe.deflateRect(Offset.zero & bounds.biggest).deflate(6);
    // The existing panel space follows side rails, the bottom brush bar,
    // and physical tablet turns. It stays laid out while chrome is hidden.
    _measured = _measure(context.findRenderObject());
    if (!_checking && _space != null) {
      _checking = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checking = false;
        if (context.mounted &&
            _measured != _measure(context.findRenderObject())) {
          _entry?.markNeedsBuild();
        }
      });
    }
    final free = _measured?.deflate(6).intersect(screen);
    final area = free != null && free.width >= 120 && free.height >= 135
        ? free
        : screen;
    if (area.isEmpty) return const SizedBox.shrink();
    final preferred = BlendButton.dockSize(context);
    _extent = math.min(preferred.height, area.height) / 5;
    final width = math.min(area.width, preferred.width);
    final center = _reduceMotion ? _index.toDouble() : _position;
    return Padding(
      padding: EdgeInsets.only(
        right: bounds.maxWidth - area.right,
        bottom: bounds.maxHeight - area.bottom,
      ),
      child: Align(
        alignment: Alignment.bottomRight,
        child: ChromeIsland(
          child: SizedBox(
            key: const ValueKey('blend-wheel'),
            width: width,
            height: _extent * 5,
            child: Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  _beginAdjustment();
                  _stop();
                  _move(_position + event.scrollDelta.dy / _extent);
                  _scrollEnd = Timer(
                    const Duration(milliseconds: 150),
                    _settle,
                  );
                }
              },
              child: _draggable(
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      height: _extent,
                      decoration: const BoxDecoration(
                        color: AppAccents.layerSelection,
                        borderRadius: ChromeIsland.normal,
                      ),
                    ),
                    for (var i = 0; i < modes.length; i++)
                      if ((i - _index).abs() <= 2) _row(i, i - center),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(int index, double distance) {
    final mode = modes[index];
    final active = _index == index;
    final fade = (1 - .14 * distance * distance).clamp(0.0, 1.0);
    return Positioned(
      key: ValueKey(mode),
      top: (2 + distance) * _extent,
      height: _extent,
      left: 0,
      right: 0,
      child: Semantics(
        selected: active,
        excludeSemantics: true,
        label: active ? 'Blend mode' : mode.label,
        onTap: () => _select(index),
        button: true,
        onIncrease: active && index < modes.length - 1
            ? () => _select(index + 1)
            : null,
        onDecrease: active && index > 0 ? () => _select(index - 1) : null,
        value: active ? mode.label : null,
        increasedValue: active && index < modes.length - 1
            ? modes[index + 1].label
            : null,
        decreasedValue: active && index > 0 ? modes[index - 1].label : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _select(index),
          child: Opacity(
            opacity: fade,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Row(
                children: [
                  CustomPaint(
                    key: ValueKey('blend-preview-${mode.name}'),
                    size: const Size(30, 20),
                    painter: BlendSample(mode),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        mode.label,
                        style: TextStyle(
                          fontSize: 14,
                          color: active ? AppAccents.layerActive : null,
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
    );
  }
}

// Keep the original Blend row available alongside the dock. Swallow taps
// elsewhere so closing the draft never also paints or edits another control.
class _OutsideRow extends CustomClipper<Path> {
  const _OutsideRow(this.row, this.overlay);
  final BuildContext? row;
  final BuildContext overlay;

  @override
  Path getClip(Size size) {
    final path = Path()..addRect(Offset.zero & size);
    final row = this.row;
    if (row != null && row.mounted && overlay.mounted) {
      final box = row.findRenderObject() as RenderBox;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(overlay.findRenderObject()),
        Offset.zero & box.size,
      );
      path
        ..fillType = PathFillType.evenOdd
        ..addRect(rect);
    }
    return path;
  }

  @override
  bool shouldReclip(_OutsideRow oldClipper) => true;
}

class BlendSample extends CustomPainter {
  const BlendSample(this.mode);
  final LayerBlendMode mode;

  // Opaque blue ink meets two different backdrops, coral and white paper.
  // Cache both results once for the row and wheel. Only the area outside
  // the discs is transparent so neither backdrop depends on the chrome.
  static final _colors = [
    for (final mode in LayerBlendMode.values)
      (
        overlap: _blueOver(canvasAccent, mode),
        upper: _blueOver(Colors.white, mode),
      ),
  ];

  static Color _blueOver(Color backdrop, LayerBlendMode mode) => Color(
    compositeLayerPixel(
      backdrop.toARGB32(),
      AppAccents.moveBlue.toARGB32(),
      1,
      mode,
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final colors = _colors[mode.index];
    final radius = size.height / 2;
    final left = Offset(radius, radius);
    final right = Offset(size.width - radius, radius);
    final paint = Paint()..color = canvasAccent;
    canvas.drawCircle(left, radius, paint);
    // The exposed crescent lies entirely right of the midpoint. Leave
    // coral under the lens's left edge so antialiasing can't add a rim
    // of the paper colour between the two inks.
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(size.width / 2, 0, size.width, size.height),
      doAntiAlias: false,
    );
    canvas.drawCircle(right, radius, paint..color = colors.upper);
    canvas.restore();
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: left, radius: radius)),
    );
    canvas.drawCircle(right, radius, paint..color = colors.overlap);
    canvas.restore();
  }

  @override
  bool shouldRepaint(BlendSample old) => old.mode != mode;
}
