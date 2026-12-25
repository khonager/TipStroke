import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'editor_chrome.dart' show ChromeIsland;
import 'ink_mode.dart';
import 'sketch.dart';
import 'tip_icon.dart';

/// One opt-in, local comparison per open editor. No paths or pixels retained.
class InkTrials {
  final _latest = <InkMode, _Trial>{};
  _Trial? _active;

  void begin(Sketch doc, double scale) {
    _active = null;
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
    _active = trial;
    // Register before any raster continuation, including on pointer down.
    // This measures a Flutter frame boundary, not presentation by the display.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      trial.frame = trial.watch.elapsedMicroseconds;
    });
  }

  void moved() {
    _active?.moves++;
  }

  void lift() {
    final trial = _active;
    if (trial != null) trial.lift = trial.watch.elapsedMicroseconds;
  }

  void complete(bool changed) {
    final trial = _active;
    _active = null;
    if (trial == null || !changed || trial.lift == null) return;
    trial.drain = trial.watch.elapsedMicroseconds - trial.lift!;
    _latest[trial.mode] = trial;
  }

  bool get measuring => _active != null;
  void cancel() => _active = null;
  String? result(InkMode mode) => _latest[mode]?.result;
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
  String _ms(int us) => (us / 1000).toStringAsFixed(1);
  String get result {
    final first = frame == null ? '–' : _ms(frame!);
    return '$name · ${size.round()} px · $moves moves\n'
        'Frame $first ms · Finish ${_ms(drain)} ms';
  }
}

Future<InkMode?> chooseInkMode(
  BuildContext context,
  InkMode current,
  InkTrials trials,
) => showDialog<InkMode>(
  context: context,
  builder: (context) => SimpleDialog(
    title: const Text('Brush rendering'),
    constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
    shape: RoundedRectangleBorder(
      borderRadius: ChromeIsland.normal,
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    children: [
      for (final mode in InkMode.values)
        ListTile(
          title: Text(mode.label),
          selected: mode == current,
          trailing: mode == current ? const TipIcon(Icons.check) : null,
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                mode.description,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (trials.result(mode) case final result?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    result,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
          onTap: () => Navigator.pop(context, mode),
        ),
      const Divider(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: Text(
          'Try a large stamp, undo, then switch modes. Final detail stays the same. Results reset on close.\n\n'
          'Frame is the wait for the next Flutter frame callback. Finish is the time from lift to commit.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  ),
);
