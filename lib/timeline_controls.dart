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
    final count = compact && doc.frameCount * 3 < size.width
        ? doc.frameCount
        : 1;
    final gap = count == 1 ? 0.0 : 2.0;
    final unit = (size.width - gap * (count - 1)) / total;
    for (int i = 0; i < count; i++) {
      final start = count == 1 ? 0.0 : doc.tickAtFrame(i) * unit + gap * i;
      final end = count == 1
          ? size.width
          : doc.tickAtFrame(i + 1) * unit + gap * i;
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
