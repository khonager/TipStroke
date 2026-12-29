part of 'timeline_panel.dart';

class _TimelineNumber extends StatefulWidget {
  const _TimelineNumber(this.label, this.value, this.max);
  final String label;
  final int value, max;
  @override
  State<_TimelineNumber> createState() => _TimelineNumberState();
}

class _TimelineNumberState extends State<_TimelineNumber> {
  late final input = TextEditingController(text: widget.value.toString());
  String? error;
  void apply() {
    final n = int.tryParse(input.text, radix: 10);
    if (n == null || n < 1 || n > widget.max) {
      setState(() => error = 'Enter 1–${widget.max}');
    } else {
      Navigator.pop(context, n);
    }
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.label),
    content: TextFormField(
      controller: input,
      autofocus: true,
      selectAllOnFocus: true,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(errorText: error),
      onFieldSubmitted: (_) => apply(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: apply, child: const Text('Apply')),
    ],
  );
}

class _TickRail extends StatelessWidget {
  const _TickRail({
    required this.doc,
    required this.compact,
    required this.tick,
    required this.position,
    required this.child,
  });
  final Sketch doc;
  final int tick;
  final double position;
  final bool compact;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final end = doc.totalTicks - 1;
    final reverse =
        doc.playbackMode == PlaybackMode.pingPong &&
        end > 0 &&
        tick % (2 * end) > end;
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: CustomPaint(
              painter: _Pills(doc, compact, position, reverse),
            ),
          ),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: Colors.transparent,
            inactiveTrackColor: Colors.transparent,
            tickMarkShape: SliderTickMarkShape.noTickMark,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            thumbColor: canvasAccent,
          ),
          child: child,
        ),
      ],
    );
  }
}

class _Pills extends CustomPainter {
  _Pills(this.doc, this.compact, this.position, this.reverse);
  final Sketch doc;
  final bool compact, reverse;
  final double position;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    final height = compact ? 6.0 : 3.0;
    final total = doc.totalTicks;
    final count = compact && doc.playbackFrameCount * 3 < size.width
        ? doc.playbackFrameCount
        : 1;
    final gap = count == 1 ? 0.0 : 2.0;
    final unit = (size.width - gap * (count - 1)) / total;
    final sequence=doc.playbackFrames.iterator;
    var tick=0;
    for (int i = 0; i < count; i++) {
      final start = count == 1 ? 0.0 : tick * unit + gap * i;
      if(count>1 && sequence.moveNext()) tick+=doc.frameExposure(sequence.current);
      final end = count == 1
          ? size.width
          : tick * unit + gap * i;
      path.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(start, (size.height - height) / 2, end - start, height),
          Radius.circular(height / 2),
        ),
      );
    }
    final paint = Paint()..color = const Color(0xff65666b);
    canvas.drawPath(path, paint);
    final x = size.width * position / (total - 1);
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(reverse ? x : 0, 0, reverse ? size.width : x, size.height),
    );
    canvas.drawPath(path, paint..color = canvasAccent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Pills old) => true;
}

/// Enter the gesture arena with the first finger, but claim it only when a
/// second finger arrives before a tap, drag or long press has won.
class _TimelinePinch extends OneSequenceGestureRecognizer {
  _TimelinePinch() : super(supportedDevices: {PointerDeviceKind.touch});

  final _points = <int, Offset>{};
  late ValueChanged<double> start;
  late void Function(double center, double scale) update;
  double _span = 0;

  @override
  String get debugDescription => 'timeline pinch';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _points[event.pointer] = event.localPosition;
    if (_points.length < 2) return;
    resolve(GestureDisposition.accepted);
    if (_points.length == 2) {
      final a = _points.values.first, b = _points.values.last;
      _span = math.max(1.0, (a - b).distance);
      start((a.dx + b.dx) / 2);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _points.remove(event.pointer);
      stopTrackingPointer(event.pointer);
      _span = 0;
    } else if (event is PointerMoveEvent) {
      _points[event.pointer] = event.localPosition;
      if (_points.length != 2 || _span == 0) return;
      final a = _points.values.first, b = _points.values.last;
      update((a.dx + b.dx) / 2, (a - b).distance / _span);
    }
  }

  @override
  void rejectGesture(int pointer) {
    _points.remove(pointer);
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    resolve(GestureDisposition.rejected);
  }
}

/// Below thumbnail size, paint the entire sequence without requesting
/// thousands of thumbnail decodes or constructing one widget per frame.
class _FrameOverview extends CustomPainter {
  _FrameOverview(this.ends, this.gap, this.active, this.range);
  final List<double> ends;
  final double gap;
  final int active;
  final (int, int)? range;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xff65666b);
    final track = Path();
    double start(int i) => i == 0 ? 0 : ends[i - 1] + gap;
    for (var i = 0; i < ends.length; i++) {
      track.addRect(Rect.fromLTRB(start(i), 5, ends[i], size.height - 5));
    }
    canvas.drawPath(track, paint);
    if (range case (final first, final last)) {
      canvas.drawRect(
        Rect.fromLTRB(start(first), 5, ends[last], size.height - 5),
        paint..color = canvasAccent.withValues(alpha: .35),
      );
    }
    canvas.drawRect(
      Rect.fromLTRB(
        start(active),
        2,
        math.max(start(active) + 2, ends[active]),
        size.height - 2,
      ),
      paint..color = canvasAccent,
    );
  }

  @override
  bool shouldRepaint(_FrameOverview old) => true;
}
