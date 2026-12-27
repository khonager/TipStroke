import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'editor_chrome.dart' show ChromeIsland;
import 'ink_mode.dart';
import 'processing_trail.dart';
import 'sketch.dart';
import 'tip_icon.dart';

/// Enabled only after opening Brush rendering. Keep a single bounded input
/// stream locally until the next contact. Never serialize it or copy paths.
class InkTrials {
  InkTrials(this._trail);
  final ProcessingTrail _trail;
  int _startFrames = 0;
  final _latest = <InkMode, _Trial>{};
  _Trial? _active;
  _Capture? _capture;

  void begin(Sketch doc, double scale, RevealPoint down, Rect viewport) {
    cancel();
    final brush = doc.activeBrush;
    if (doc.tool != DrawingTool.pen ||
        brush == null ||
        !brush.usesStamps ||
        brush.dynamics == null ||
        doc.liveRecording ||
        doc.revealArmed ||
        doc.aids.hasRuler ||
        doc.activePixelTip != null)
      return;
    final trial = _Trial(doc.inkMode, brush.name, doc.diameterAtScale(scale));
    _startFrames = _trail.viewportFrames;
    _active = trial;
    _capture = _Capture(trial, doc.contactId + 1, viewport, down);
    // Register before any raster continuation, including on pointer down.
    // This measures a Flutter frame boundary, not presentation by the display.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      trial.frame = trial.watch.elapsedMicroseconds;
    });
  }

  void moved(RevealPoint point) {
    _active?.moves++;
    final capture = _capture;
    if (capture == null || _active == null) return;
    if (capture.samples.length >= 8192) {
      _capture = null;
      return;
    }
    capture.samples.add(point);
  }

  void lift(RevealPoint? endpoint) {
    final trial = _active;
    if (trial == null) return;
    trial.lift = trial.watch.elapsedMicroseconds;
    _capture?.endpoint = endpoint;
  }

  void complete(Sketch doc, bool changed) {
    final trial = _active;
    _active = null;
    if (trial == null || !changed || trial.lift == null) {
      _capture = null;
      return;
    }
    trial.drain = trial.watch.elapsedMicroseconds - trial.lift!;
    if (trial.mode == InkMode.viewport) {
      final count = _trail.viewportFrames - _startFrames;
      trial.detail = count == 0
          ? 'Worker preview frames 0 · guide or final paint only'
          : 'Worker preview frames $count';
    } else if (trial.mode == InkMode.throughput) {
      trial.detail = doc.usedShapeRows ? 'Row cache used' : 'Sliced fallback';
    }
    _latest[trial.mode] = trial;
    _capture?.revision = doc.artworkRevision;
  }

  bool get measuring => _active != null;
  void cancel() {
    _active = null;
    _capture = null;
  }

  String? result(InkMode mode) => _latest[mode]?.result;

  _Comparison? _comparison(Sketch doc) {
    final c = _capture;
    if (c == null || c.revision == null) return null;
    final original = InkReplay.last(doc, c.contact, c.revision!);
    return original == null ? null : _Comparison(c, original);
  }
}

class _Capture {
  _Capture(this.trial, this.contact, this.viewport, RevealPoint first)
    : samples = [first];
  final _Trial trial;
  final int contact;
  final Rect viewport;
  final List<RevealPoint> samples;
  RevealPoint? endpoint;
  int? revision;
}

class _Comparison {
  _Comparison(this.capture, this.original);
  final _Capture capture;
  final InkReplay original;

  // Compare the pre-queue stream with what actually reached _captureInput.
  // Exclude only Sketch.extend's stationary points. Processing timestamps
  // differ from event timestamps, so compare the physical channels instead.
  bool get ordered {
    final actual = original.accepted.iterator;
    Offset? previous;
    for (final p in [...capture.samples, ?capture.endpoint]) {
      if (previous != null && (p.point - previous).distance < .05) continue;
      if (!actual.moveNext()) return false;
      final a = actual.current;
      if (p.point != a.point ||
          p.pressure != a.pressure ||
          p.speed != a.speed ||
          p.tilt != a.tilt ||
          p.direction != a.direction)
        return false;
      previous = p.point;
    }
    return !actual.moveNext();
  }

  String get summary {
    int maxGap = 0, ties = 0, last = 0;
    double low = 1, high = 0;
    for (final (i, p) in capture.samples.indexed) {
      if (i > 0 && p.micros <= last) ties++;
      maxGap = math.max(maxGap, p.micros - last);
      last = p.micros;
      low = math.min(low, p.pressure);
      high = math.max(high, p.pressure);
    }
    final trial = capture.trial;
    final color = original.color.toRadixString(16).padLeft(8, '0');
    return '${trial.mode.label} · ${trial.name} · ${trial.size.round()} px\n'
        '#$color · seed ${original.seed}\n'
        '${trial.timing}\n'
        '${trial.moves} moves · ${original.count} accepted points\n'
        'Pressure ${low.toStringAsFixed(2)}–${high.toStringAsFixed(2)} · '
        'max gap ${(maxGap / 1000).toStringAsFixed(1)} ms · $ties tied or earlier\n'
        'Input order and values ${ordered ? 'match' : 'differ'}';
  }

  /// Same event channels, stabilized point and terminal sample as the editor.
  /// Re-exercise the actual queue, including post-frame continuations. Yield
  /// before backpressure to avoid forcing dozens of full stamps in the dialog.
  Future<({int changed, int different})?> run(
    InkMode mode,
    bool Function() stop,
  ) async {
    final copy = original.scratch(mode);
    if (mode == InkMode.visible) copy.inkViewport = capture.viewport;
    final trail = ProcessingTrail(() {});
    final frames = SchedulerBinding.instance;
    final points = capture.samples;
    final first = points.first;
    bool cancelled() => stop() || !original.valid;
    void start(bool Function()? limit) => copy.start(
      first.point,
      first.pressure,
      first.tilt,
      first.direction,
      colorSeed: original.seed,
      deadline: limit,
    );
    try {
      copy.strokeSpeed = first.speed;
      if (copy.sliceLargeStamps) {
        trail.contact(copy, first, start);
      } else {
        start(null);
      }
      int since = first.micros;
      final watch = Stopwatch()..start();
      for (final p in points.skip(1)) {
        if (p.micros - since >= 16000 ||
            watch.elapsedMilliseconds >= 6 ||
            trail.backlogged) {
          do {
            await frames.endOfFrame;
            if (cancelled()) return null;
          } while (trail.backlogged);
          since = p.micros;
          watch.reset();
        }
        copy.strokeSpeed = p.speed;
        trail.add(copy, p);
      }
      final endpoint = capture.endpoint;
      if (copy.sliceLargeStamps &&
          !trail.pending &&
          copy.awaitingBearing &&
          (endpoint == null || endpoint.point == copy.wetEndpoint)) {
        trail.contact(copy, first, copy.stampTap);
      }
      if (trail.sliced) {
        trail.release(() {
          copy.finish();
        }, endpoint: endpoint);
        while (trail.releasing) {
          await frames.endOfFrame;
          if (cancelled()) return null;
        }
      } else {
        trail.finish();
        if (endpoint != null)
          copy.extend(
            endpoint.point,
            endpoint.pressure,
            endpoint.tilt,
            endpoint.direction,
          );
        copy.finish();
      }
      if (cancelled()) return null;
      return original.measure(copy);
    } finally {
      trail.clear();
    }
  }
}

class _CheckDialog extends StatefulWidget {
  const _CheckDialog(this.comparison);
  final _Comparison comparison;
  @override
  State<_CheckDialog> createState() => _CheckDialogState();
}

class _CheckDialogState extends State<_CheckDialog> {
  late final String _input = widget.comparison.summary;
  final _results = <String>[];
  String? _progress = 'Preparing…';
  bool _stop = false;
  String get _report => [_input, ..._results].join('\n');

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    bool stop() =>
        !mounted || _stop || ModalRoute.of(context)?.isCurrent == false;
    try {
      for (final mode in InkMode.values) {
        await SchedulerBinding.instance.endOfFrame;
        if (stop()) return;
        setState(() => _progress = 'Checking ${mode.label}…');
        final counts = await widget.comparison.run(mode, stop);
        if (stop()) return;
        if (counts == null) {
          _results.add('Drawing changed. Compare a new stroke.');
          break;
        }
        if (_results.isEmpty)
          _results.add(
            '${counts.changed} pixels changed by the original stroke.\n\nDifferent pixels vs painted layer',
          );
        _results.add('${mode.label}   ${counts.different}');
      }
    } on FormatException {
      _results.add('Outside the editable stroke budget. Try a shorter stroke.');
    }
    if (mounted) setState(() => _progress = null);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Compare last stroke'),
    scrollable: true,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_report),
        if (_progress != null) ...[
          const SizedBox(height: 12),
          Text(_progress!),
        ],
      ],
    ),
    actions: [
      if (_progress == null)
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _report));
          },
          child: const Text('Copy results'),
        ),
      TextButton(
        onPressed: () {
          _stop = true;
          Navigator.pop(context);
        },
        child: Text(_progress == null ? 'Close' : 'Cancel'),
      ),
    ],
  );
}

class _Trial {
  _Trial(this.mode, this.name, this.size);
  final InkMode mode;
  final String name;
  final double size;
  final watch = Stopwatch()..start();
  int moves = 0;
  int? frame, lift;
  late int drain;
  String? detail;
  String _ms(int us) => (us / 1000).toStringAsFixed(1);
  String get timing {
    final first = frame == null ? '–' : _ms(frame!);
    final time = 'Frame $first ms · Finish ${_ms(drain)} ms';
    return detail == null ? time : '$time\n$detail';
  }

  String get result => '$name · ${size.round()} px · $moves moves\n$timing';
}

enum InkTestAction { quick, stress, phases, timeline, masks, lease, paired, latest }

Future<InkMode?> chooseInkMode(
  BuildContext context,
  Sketch doc,
  InkTrials trials, {
  required ValueChanged<InkTestAction> onTest,
  Future<bool>? waitingForInk,
}) => showDialog<InkMode>(
  context: context,
  builder: (context) => waitingForInk == null
      ? _choices(context, doc, trials, onTest, ready: true)
      : FutureBuilder<bool>(
          future: waitingForInk,
          builder: (context, state) => _choices(
            context,
            doc,
            trials,
            onTest,
            ready: state.data == true,
            invalid: state.data == false,
          ),
        ),
);

Widget _choices(
  BuildContext context,
  Sketch doc,
  InkTrials trials,
  ValueChanged<InkTestAction> onTest, {
  required bool ready,
  bool invalid = false,
}) {
  VoidCallback? launch(InkTestAction action) {
    if (!ready) return null;
    return () {
      onTest(action);
      Navigator.pop(context);
    };
  }

  return SimpleDialog(
    title: const Text('Brush rendering'),
    constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
    shape: RoundedRectangleBorder(
      borderRadius: ChromeIsland.normal,
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    children: [
      if (!ready)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Text(
            invalid
                ? 'Drawing changed. Reopen Brush rendering.'
                : 'Finishing strokes…',
          ),
        )
      else if (trials._comparison(doc) case final comparison?)
        TextButton.icon(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => _CheckDialog(comparison),
          ),
          icon: const TipIcon(Icons.compare),
          label: const Text('Compare last stroke'),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              icon: const TipIcon(Icons.play_arrow),
              label: const Text('Run quick test'),
              onPressed: launch(InkTestAction.quick),
            ),
            TextButton(
              child: const Text('Stress test'),
              onPressed: launch(InkTestAction.stress),
            ),
            TextButton(
              child: const Text('Eight-stroke test'),
              onPressed: launch(InkTestAction.phases),
            ),
            if (showInkExperiments)
              TextButton(
                onPressed: launch(InkTestAction.paired),
                child: const Text('Compare worker timing'),
              ),
            if (showInkExperiments)
              TextButton(
                onPressed: launch(InkTestAction.masks),
                child: const Text('Compare mask processing'),
              ),
            if (showInkExperiments)
              TextButton(
                onPressed: launch(InkTestAction.lease),
                child: const Text('Compare 4K workers'),
              ),
            if (showInkExperiments)
              TextButton(
                onPressed: launch(InkTestAction.timeline),
                child: const Text('Eight strokes + timeline'),
              ),
            TextButton(
              child: const Text('Latest report'),
              onPressed: launch(InkTestAction.latest),
            ),
          ],
        ),
      ),
      const Divider(),
      for (final mode in InkMode.values)
        ListTile(
          enabled: ready,
          title: Text(mode.label),
          selected: mode == doc.inkMode,
          trailing: mode == doc.inkMode ? const TipIcon(Icons.check) : null,
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                mode.description,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if ((ready ? trials.result(mode) : null) case final result?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    result,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
          onTap: ready ? () => Navigator.pop(context, mode) : null,
        ),
      const Divider(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: Text(
          'Draw one stamp brush stroke on an unlocked paint layer, then return here before undoing. Compare replays your last input locally on private copies. Results reset on close.\n\n'
          'Frame is the wait for the next Flutter frame callback. Finish is the time from lift to commit.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}
