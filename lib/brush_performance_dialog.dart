import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_accents.dart' show AppAccents;
import 'brush_performance.dart';
import 'brush_performance_run.dart';
import 'tip_icon.dart';

Future<void> showBrushPerformance(
  BuildContext context,
  List<BrushProbe> probes, {
  String scope = 'Current tuning',
  BrushMeasurement measure = measureTipInWorker,
}) {
  if (tipTest.value?.active != true) {
    final run = BrushPerformanceRun(
      probes,
      scope,
      measure: measure,
      host: tipTestHost,
    );
    tipTest.value = run;
    unawaited(run.start());
  }
  return viewTipTest(context);
}

Future<void> viewTipTest(BuildContext context) async {
  final run = tipTest.value;
  if (run == null) return;
  await showDialog<void>(
    context: context,
    builder: (_) => BrushPerformanceDialog.view(run),
  );
  if (!context.mounted || run.finished || run.stopped) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      // A persistent action would cover the drawing controls after leaving Studio.
      persist: false,
      duration: const Duration(seconds: 3),
      content: ListenableBuilder(
        listenable: run,
        builder: (_, _) => Text(
          run.stopped
              ? 'Tip test stopped'
              : run.finished
              ? 'Tip test complete'
              : 'Tip test running in the background',
        ),
      ),
      action: SnackBarAction(
        label: 'View',
        onPressed: () {
          if (navigator.mounted && navigator.overlay != null) {
            viewTipTest(navigator.overlay!.context);
          }
        },
      ),
    ),
  );
}

// Keep the report reachable from the same Studio even after a test finishes.
class StudioTestButton extends StatelessWidget {
  const StudioTestButton({super.key, required this.start});
  final VoidCallback start;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: tipTest,
    builder: (context, run, _) => ListenableBuilder(
      listenable: run ?? tipTest,
      builder: (context, _) => Wrap(
        children: [
          if (run != null)
            TextButton.icon(
              icon: const TipIcon(Icons.speed, size: 16),
              label: Text(run.label),
              onPressed: () => viewTipTest(context),
            ),
          if (run == null || run.finished)
            TextButton.icon(
              icon: const TipIcon(Icons.speed, size: 16),
              label: const Text('Test tip performance'),
              onPressed: start,
            ),
        ],
      ),
    ),
  );
}

class BrushPerformanceDialog extends StatefulWidget {
  BrushPerformanceDialog(
    List<BrushProbe> probes,
    String scope, {
    super.key,
    BrushMeasurement measure = measureTipInWorker,
  }) : run = BrushPerformanceRun(probes, scope, measure: measure);

  const BrushPerformanceDialog.view(this.run, {super.key});
  final BrushPerformanceRun run;
  @override
  State<BrushPerformanceDialog> createState() => _BrushPerformanceDialogState();
}

class _BrushPerformanceDialogState extends State<BrushPerformanceDialog> {
  BrushPerformanceRun get run => widget.run;
  Map<BrushProbe, Map<int, BrushTiming?>> get results => run.results;
  String copyLabel = 'Copy report';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(run.start());
    });
  }

  double score(BrushProbe p) => results[p]!.values
      .whereType<BrushTiming>()
      .fold<double>(-1, (v, r) => math.max(v, r.worst));

  int timeouts(BrushProbe p) => results[p]!.values
      .whereType<BrushTiming>()
      .fold(0, (n, row) => n + row.timeouts);

  String summary(BrushProbe p) {
    final rows = results[p]!;
    final ms = score(p);
    final empty = rows.values.whereType<BrushTiming>().any((r) => r.empty);
    if (ms < 0) return empty ? 'No mark on canvas' : 'Test failed';
    if (ms.isInfinite) {
      final count = timeouts(p);
      final sizes = rows.keys.where(
        (size) => rows[size]?.timeouts != 0 && rows[size] != null,
      );
      return 'Test exceeded 750 ms on $count ${count == 1 ? 'path' : 'paths'} · first at ${sizes.first} px';
    }
    final size = rows.keys.firstWhere((size) => rows[size]?.worst == ms);
    final path = rows[size]!.limitingPath;
    final rating = '${BrushRating.at(ms).label} · ${ms.toStringAsFixed(2)} ms';
    final status = rows.containsValue(null) || empty && ms < 1000 / 120
        ? 'Incomplete'
        : rows.length < p.sizes.length
        ? (run.stopped ? 'Incomplete' : 'Testing')
        : rating;
    final spike = rows.values.whereType<BrushTiming>().fold<double>(
      0,
      (peak, t) => math.max(peak, t.peak),
    );
    final warning = status == rating && ms < 1000 / 120 && spike >= 1000 / 60;
    if (warning) {
      final spikeSize = rows.keys.firstWhere(
        (size) => rows[size]?.peak == spike,
      );
      return 'Frame spike · ${spike.toStringAsFixed(2)} ms at $spikeSize px · worst p95 ${ms.toStringAsFixed(2)} ms';
    }
    return '$status · $size px $path';
  }

  String details(BrushProbe p) {
    String time(double ms, int frames) => ms.isNaN
        ? 'no mark'
        : ms.isInfinite
        ? 'timeout ($frames/48 frames)'
        : '${ms.toStringAsFixed(2)} ms';
    return results[p]!.entries
        .map((entry) {
          final r = entry.value;
          return '${entry.key} px · ' +
              (r == null
                  ? 'Test failed'
                  : 'curve ${time(r.curve, r.curveFrames)} · sweep ${time(r.sweep, r.sweepFrames)}' +
                        (r.side == null
                            ? ''
                            : ' · side ${time(r.side!, r.sideFrames)}') +
                        (r.peak > 0 && r.worst >= 0
                            ? ' · observed peak ${r.peak.toStringAsFixed(2)} ms'
                            : ''));
        })
        .join('\n');
  }

  Widget breakdown(BrushProbe probe) {
    Widget cell(String value) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Text(value),
      ),
    );
    String time(double ms, int frames) => ms.isNaN
        ? 'no mark'
        : ms.isInfinite
        ? 'limit $frames/48'
        : ms.toStringAsFixed(2);
    return Column(
      children: [
        const Text('Paint time in milliseconds'),
        Table(
          children: [
            TableRow(
              children: [
                for (final label in [
                  'Size (px)',
                  'Curve',
                  'Sweep',
                  if (probe.testSide) 'Side',
                  'Peak',
                ])
                  cell(label),
              ],
            ),
            for (final row in results[probe]!.entries)
              TableRow(
                children: [
                  cell(row.key.toString()),
                  if (row.value case final timing?) ...[
                    cell(time(timing.curve, timing.curveFrames)),
                    cell(time(timing.sweep, timing.sweepFrames)),
                    if (probe.testSide)
                      cell(
                        timing.side == null
                            ? '—'
                            : time(timing.side!, timing.sideFrames),
                      ),
                    cell(
                      timing.peak > 0 && timing.worst >= 0
                          ? timing.peak.toStringAsFixed(2)
                          : '—',
                    ),
                  ] else ...[
                    cell('failed'),
                    if (probe.testSide) cell('—'),
                    cell('—'),
                    cell('—'),
                  ],
                ],
              ),
          ],
        ),
      ],
    );
  }

  Future<void> copy() async {
    final mode = kReleaseMode
        ? 'release'
        : kProfileMode
        ? 'profile'
        : 'debug';
    final report = [
      'TipStroke • ${run.scope} • ${defaultTargetPlatform.name} ($mode)',
      'Stress v2.2 · CPU paint p95, 2 samples/frame at 60 Hz, 1024×768, 1× zoom',
      '48 frames/path · 750 ms per path including warmup · no mark means no changed pixels',
      if (run.stopped) 'Stopped after ${run.completed}/${run.total} sizes',
      if (run.ranOffscreen) 'App backgrounded during this test',
      for (final p in ordered)
        '${p.name} [${p.id}] — ${summary(p)}\n${details(p)}',
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: report));
      if (mounted) setState(() => copyLabel = 'Copied');
    } on PlatformException {
      if (mounted) setState(() => copyLabel = 'Retry copy');
    }
  }

  List<BrushProbe> get ordered => results.keys.toList()
    ..sort((a, b) {
      final limits = timeouts(b).compareTo(timeouts(a));
      if (limits != 0) return limits;
      final cost = score(b).compareTo(score(a));
      return cost != 0 ? cost : a.name.compareTo(b.name);
    });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: run,
      builder: (context, _) => panel(context),
    );
  }

  Widget panel(BuildContext context) {
    final theme = Theme.of(context);
    final done = run.finished;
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
                    'Tip performance',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: done ? 'Close' : 'Hide test',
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
                    '${run.scope} · This device',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  if (!done) ...[
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: run.total == 0 ? 0 : run.completed / run.total,
                    ),
                    Text(
                      run.stopped
                          ? 'Stopping…'
                          : run.paused
                          ? 'Paused'
                          : 'Testing ${math.min(run.completed + 1, run.total)} of ${run.total} · ${run.testing}',
                    ),
                    if (run.limited)
                      const Text(
                        'This device may pause the test outside TipStroke.',
                      ),
                  ] else if (run.stopped) ...[
                    Text(
                      'Stopped after ${run.completed} of ${run.total} sizes',
                    ),
                  ],
                  for (final probe in ordered) ...[
                    const Divider(height: 24),
                    ExpansionTile(
                      key: PageStorageKey(probe),
                      tilePadding: EdgeInsets.zero,
                      enabled: done,
                      leading: score(probe) < 0
                          ? null
                          : CustomPaint(
                              size: const Size(36, 24),
                              painter: _Gauge(
                                score(probe),
                                theme.colorScheme.onSurface,
                              ),
                            ),
                      title: Text(
                        probe.name,
                        style: theme.textTheme.titleMedium,
                      ),
                      subtitle: Text(summary(probe)),
                      children: [breakdown(probe)],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    'Limit shows how many frames finished in 750 ms. No mark means the tip changed no pixels. Timings show CPU paint p95 and observed peak. The curve varies pressure and tilt. The fast sweep uses full pressure. Orange starts at 8.3 ms and red at 16.7 ms at 60 Hz. GPU and display time are excluded.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (!done)
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: run.stopped ? null : run.stop,
                    child: const Text('Stop'),
                  ),
                  FilledButton.tonal(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Run in background'),
                  ),
                ],
              )
            else if (results.isNotEmpty)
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
    const colors = [
      AppAccents.performanceGood,
      AppAccents.performanceBusy,
      AppAccents.performanceSlow,
    ];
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
