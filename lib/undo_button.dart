import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Repeat at most once per frame. A slow edit must never build up a queue
/// of undo operations that fires when the editor catches up.
class UndoButton extends StatefulWidget {
  const UndoButton({
    super.key,
    required this.onPressed,
    required this.icon,
    this.startHold,
    this.tooltip = 'Undo',
  });

  final VoidCallback? onPressed;
  final VoidCallback Function()? startHold;
  final Widget icon;
  final String tooltip;

  @override
  State<UndoButton> createState() => _UndoButtonState();
}

class _UndoButtonState extends State<UndoButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Ticker? _repeat;
  int? _pointer;
  VoidCallback? _step;
  Duration _last = Duration.zero;

  void _start() {
    // Assistive technology may send a long press without a pointer-up.
    if (_pointer != null && _repeat?.isActive != true) {
      _step = widget.startHold?.call();
      _last = Duration.zero;
      WidgetsBinding.instance.addObserver(this);
      (_repeat ??= createTicker(_tick)).start();
    }
    (_step ?? widget.onPressed)?.call();
  }

  void _tick(Duration elapsed) {
    if (elapsed - _last < const Duration(milliseconds: 180)) return;
    if (ModalRoute.isCurrentOf(context) == false || widget.onPressed == null) {
      _stop();
      return;
    }
    _last = elapsed;
    (_step ?? widget.onPressed)!();
  }

  void _stop() {
    _step = null;
    _pointer = null;
    if (_repeat?.isActive == true) {
      _repeat!.stop();
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  void _release(PointerEvent event) {
    if (event.pointer == _pointer) _stop();
  }

  @override
  void didUpdateWidget(UndoButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null) _stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _stop();
  }

  @override
  void deactivate() {
    _stop();
    super.deactivate();
  }

  @override
  void dispose() {
    _repeat?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _pointer ??= event.pointer,
    onPointerUp: _release,
    onPointerCancel: _release,
    child: IconButton(
      tooltip: widget.tooltip,
      onPressed: widget.onPressed,
      onLongPress: widget.onPressed == null ? null : _start,
      icon: widget.icon,
    ),
  );
}
