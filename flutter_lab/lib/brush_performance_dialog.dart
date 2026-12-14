import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/services.dart';

import 'brush_performance.dart';

Future<void> showBrushPerformance(
  BuildContext context,
  List<BrushProbe> probes, {
  String scope = 'Current settings',
}) => showDialog<void>(
  context: context,
  builder: (_) => BrushPerformanceDialog(probes, scope),
);

Future<double> _measure(BrushProbe probe) => compute(measureBrush, probe);

class BrushPerformanceDialog extends StatefulWidget {
  const BrushPerformanceDialog(
    this.probes,
    this.scope, {
    super.key,
    this.measure = _measure,
  });
  final List<BrushProbe> probes;
  final String scope;
  final Future<double> Function(BrushProbe) measure;

  @override
  State<BrushPerformanceDialog> createState() => _BrushPerformanceDialogState();
}

class _BrushPerformanceDialogState extends State<BrushPerformanceDialog> {
  final results = <BrushProbe, double?>{};
  String copyLabel = 'Copy report';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => run());
  }

  Future<void> run() async {
    for (final probe in widget.probes) {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      double? ms;
      try {
        ms = await widget.measure(probe);
      } catch (error) {
        debugPrint('Brush test failed for ${probe.id}: $error');
      }
      if (!mounted) return;
      setState(() => results[probe] = ms);
    }
  }

  String summary(BrushProbe probe) {
    final ms = results[probe];
    final rating = ms == null
        ? 'Test failed'
        : ms.isInfinite
        ? 'Likely to lag · Test exceeded 3 s'
        : '${BrushRating.at(ms).label} · ${ms.toStringAsFixed(2)} ms';
    return '${probe.size.round()} px · $rating';
  }

  Future<void> copy() async {
    final mode = kReleaseMode
        ? 'release'
        : kProfileMode
        ? 'profile'
        : 'debug';
    final report = [
      'TipStroke • ${widget.scope} • ${defaultTargetPlatform.name} ($mode)',
      'CPU paint p95, 2 samples/frame at 60 Hz, 1024×768, 1× zoom',
      for (final p in ordered) '${p.name} [${p.id}] — ${summary(p)}',
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: report));
      if (mounted) setState(() => copyLabel = 'Copied');
    } on PlatformException {
      if (mounted) setState(() => copyLabel = 'Retry copy');
    }
  }

  List<BrushProbe> get ordered =>
      results.keys.toList()
        ..sort((a, b) => (results[b] ?? -1).compareTo(results[a] ?? -1));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = results.length == widget.probes.length;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      backgroundColor: theme.colorScheme.surfaceContainerHigh,
      insetPadding: const EdgeInsets.all(16),
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 600),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Brush performance',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const TipIcon(Icons.close, size: 18),
                ),
              ],
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text(
                    '${widget.scope} · This device',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  if (!done) ...[
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: widget.probes.length == 1
                          ? null
                          : results.length / widget.probes.length,
                    ),
                    Text(
                      'Testing ${results.length + 1} of ${widget.probes.length} · ${widget.probes[results.length].name}',
                    ),
                  ],
                  for (final probe in ordered) ...[
                    const Divider(height: 24),
                    Row(
                      children: [
                        if (results[probe] case final ms?) ...[
                          CustomPaint(
                            size: const Size(40, 25),
                            painter: _Gauge(ms, theme.colorScheme.onSurface),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                probe.name,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(summary(probe)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (results.values.whereType<double>().any(
                    (v) => BrushRating.at(v) != BrushRating.smooth,
                  ))
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: Text(
                        'Try a smaller brush or increase stamp spacing to reduce lag.',
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'CPU paint time at 1× zoom. 95% of sample pairs took this long or less. Orange starts at 8.3 ms and red at 16.7 ms, a full frame at 60 Hz.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (done)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: copy,
                  icon: const TipIcon(Icons.copy_outlined, size: 16),
                  label: Text(copyLabel),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Gauge extends CustomPainter {
  const _Gauge(this.ms, this.foreground);
  final double ms;
  final Color foreground;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64);
    const center = Offset(32, 34);
    const colors = [Color(0xff29b47a), Color(0xfff19839), Color(0xffec5252)];
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8;
    for (var i = 0; i < colors.length; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 27),
        math.pi + i * math.pi / 3 + .05,
        math.pi / 3 - .1,
        false,
        paint..color = colors[i],
      );
    }
    final fraction = (ms / 25).clamp(.05, .95);
    canvas.drawLine(
      center,
      center + Offset.fromDirection(math.pi * (1 + fraction), 19),
      paint
        ..color = foreground
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(center, 4, paint..style = PaintingStyle.fill);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Gauge old) =>
      ms != old.ms || foreground != old.foreground;
}
