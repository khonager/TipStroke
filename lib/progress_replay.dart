import 'app_accents.dart' show AppAccents;
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'gallery_resample.dart';

import 'package:flutter/material.dart';

import 'fine_slider.dart';
import 'tip_icon.dart';
import 'progress_recording.dart';
import 'progress_settings_panel.dart';

import 'motion_export.dart';

class ProgressWarning extends StatelessWidget {
  const ProgressWarning({
    super.key,
    required this.recording,
    required this.child,
    this.menu = false,
  });
  final ProgressRecording? recording;
  final Widget child;
  final bool menu;

  @override
  Widget build(BuildContext context) {
    final history = recording;
    if (history == null) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: history.warning,
      builder: (context, visible, _) {
        if (!visible) return child;
        final icon = TipIcon(
          Icons.warning_rounded,
          semanticLabel: history.atLimit
              ? 'Recording paused'
              : 'Drawing progress storage warning',
          color: AppAccents.warning,
          size: menu ? 20 : 15,
        );
        return menu
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: child),
                  const SizedBox(width: 8),
                  icon,
                ],
              )
            : Stack(
                clipBehavior: Clip.none,
                children: [
                  child,
                  Positioned(top: -6, right: -7, child: icon),
                ],
              );
      },
    );
  }
}

Future<void> showDrawingProgress(
  BuildContext context,
  ProgressRecording recording,
  String name, {
  int turns = 0,
}) async {
  await recording.drained;
  if (!context.mounted) return;
  final ready = recording.prepareOriginalPlayback();
  try {
    await showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<void>(
        future: ready,
        builder: (_, state) => state.connectionState == ConnectionState.done
            ? _Replay(recording: recording, name: name, turns: turns)
            : const AlertDialog(
                title: Text('Opening drawing progress'),
                content: LinearProgressIndicator(),
              ),
      ),
    );
  } finally {
    await ready;
    await recording.closePlayback();
  }
}

class _Replay extends StatefulWidget {
  const _Replay({
    required this.recording,
    required this.name,
    required this.turns,
  });
  final int turns;
  final ProgressRecording recording;
  final String name;
  @override
  State<_Replay> createState() => _ReplayState();
}

class _ReplayState extends State<_Replay> {
  ui.Image? image;
  int desired = 0, displayed = -1;
  bool loading = false, playing = false;
  String? error;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    image?.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (loading || widget.recording.count == 0) return;
    loading = true;
    final elapsed = Stopwatch();
    while (mounted && desired != displayed) {
      final requested = desired;
      try {
        elapsed
          ..reset()
          ..start();
        final recording = widget.recording;
        final scale = math.min(
          1.0,
          512 / math.max(recording.width, recording.height),
        );
        final w = math.max(1, (recording.width * scale).round());
        final h = math.max(1, (recording.height * scale).round());
        final rgba = await renderProgressFrame(recording, requested, w, h);
        if (!mounted || desired != requested) continue;
        final next = await decodePreviewPixels(rgba, w, h);
        if (!mounted || desired != requested) {
          next.dispose();
          continue;
        }
        final old = image;
        setState(() {
          displayed = requested;
          image = next;
          error = null;
        });
        old?.dispose();
      } catch (e) {
        if (!mounted) break;
        if (desired != requested) continue;
        setState(() {
          error = 'This recording could not be replayed. $e';
          playing = false;
        });
        break;
      }
    }
    loading = false;
    if (mounted && playing) schedule(elapsed.elapsed);
  }

  void seek(int index) {
    timer?.cancel();
    setState(() {
      desired = index;
      error = null;
    });
    load();
  }

  void schedule([Duration rendered = Duration.zero]) {
    timer?.cancel();
    if (desired >= widget.recording.count - 1) {
      setState(() => playing = false);
      return;
    }
    const interval = Duration(
      microseconds: 1000000 ~/ ProgressRecording.framesPerSecond,
    );
    final wait = interval - rendered;
    timer = Timer(
      wait.isNegative ? Duration.zero : wait,
      () => seek(desired + 1),
    );
  }

  void toggle() {
    timer?.cancel();
    setState(() => playing = !playing);
    if (playing) {
      if (desired >= widget.recording.count - 1) {
        seek(0);
      } else if (!loading) {
        schedule();
      }
    }
  }

  bool saving = false;
  String? settingError;

  Future<void> dismissWarning() async {
    setState(() {
      saving = true;
      settingError = null;
    });
    try {
      await widget.recording.dismissWarning();
    } on Exception {
      settingError = 'Could not save this recording setting.';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recording, n = r.count;
    return AlertDialog(
      title: const Text('Drawing progress'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (n > 0)
              SizedBox(
                width: double.infinity,
                height: (MediaQuery.sizeOf(context).height * .3).clamp(
                  140.0,
                  280.0,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (image != null)
                      Semantics(
                        image: true,
                        label: 'Drawing progress replay',
                        child: RotatedBox(
                          quarterTurns: widget.turns,
                          child: RawImage(image: image, fit: BoxFit.contain),
                        ),
                      ),
                    if (desired != displayed && !playing && error == null)
                      const Align(
                        alignment: Alignment.topCenter,
                        child: LinearProgressIndicator(),
                      ),
                  ],
                ),
              ),
            if (error != null) Text(error!),
            if (r.originalIssue != null) Text(r.originalIssue!),
            if (r.stopped != null) Text(r.stopped!),
            if (r.atLimit)
              const Text('Recording paused at the storage limit.')
            else if (r.disabled)
              const Text('Recording is off for this drawing.')
            else if (r.warning.value) ...[
              const TipIcon(Icons.warning_rounded, color: AppAccents.warning),
              Text(
                'Drawing progress has reached ${r.warnMB} MB. Recording continues.',
              ),
              TextButton(
                onPressed: saving ? null : dismissWarning,
                child: const Text('Dismiss until size doubles'),
              ),
            ],
            Text(
              '${displayed + 1} / $n steps · '
              '${r.replayBytes < 1000000 ? "${(r.replayBytes / 1024).toStringAsFixed(1)} KiB" : "${(r.replayBytes / 1000000).toStringAsFixed(2)} MB"}',
            ),
            if (n > 1)
              FineSlider(
                min: 0,
                max: (n - 1).toDouble(),
                value: desired.toDouble(),
                onChanged: (v) {
                  playing = false;
                  seek(v.round());
                },
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Restart',
                  onPressed: n > 1
                      ? () {
                          playing = false;
                          seek(0);
                        }
                      : null,
                  icon: const TipIcon(Icons.replay),
                ),
                IconButton(
                  tooltip: playing ? 'Pause' : 'Play',
                  onPressed: n > 1 ? toggle : null,
                  icon: TipIcon(playing ? Icons.pause : Icons.play_arrow),
                ),
              ],
            ),
            if (r.sampled)
              const Text('Some middle steps were skipped to save space.'),
            TextButton.icon(
              icon: const TipIcon(Icons.tune),
              label: const Text('Recording settings'),
              onPressed: saving
                  ? null
                  : () async {
                      await showProgressSettings(context, recording: r);
                      if (mounted) setState(() {});
                    },
            ),
            Text(recordingLabel(r.limitMB)),
            if (settingError != null) Text(settingError!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: n == 0
              ? null
              : () {
                  timer?.cancel();
                  setState(() => playing = false);
                  showClipExport(
                    context,
                    progressSource(r, r.width, r.height, turns: widget.turns),
                    '${widget.name} progress',
                    backgroundRecording: r,
                    progressAtSpeed: (speed) => progressSource(
                      r,
                      r.width,
                      r.height,
                      turns: widget.turns,
                      speed: speed,
                    ),
                  );
                },
          child: const Text('Export'),
        ),
      ],
    );
  }
}
