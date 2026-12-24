import 'app_accents.dart' show AppAccents;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'gallery_resample.dart';

import 'package:flutter/material.dart';

import 'fine_slider.dart';
import 'editor_chrome.dart';
import 'tip_icon.dart';
import 'progress_recording.dart';
import 'progress_settings_panel.dart';

import 'motion_export.dart';

class ProgressWarning extends StatelessWidget {
  const ProgressWarning({super.key, required this.recording, required this.child, this.menu = false});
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
          semanticLabel: history.atLimit ? 'Recording paused' : 'Drawing progress storage warning',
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
    await Navigator.push(
      context,
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => FutureBuilder<void>(
          future: ready,
          builder: (_, state) => state.connectionState == ConnectionState.done
              ? _Replay(recording: recording, name: name, turns: turns)
              : const Scaffold(
                  backgroundColor: canvasDesk,
                  body: Center(child: CircularProgressIndicator()),
                ),
        ),
      ),
    );
  } finally {
    await ready;
    await recording.closePlayback();
  }
}

class _Replay extends StatefulWidget {
  const _Replay({required this.recording, required this.name, required this.turns});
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
        final scale = math.min(1.0, 512 / math.max(recording.width, recording.height));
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

  // Full advances one recorded edit at a time. Timed modes sample the
  // recording by elapsed time, so slow decodes do not accumulate a backlog.
  final clock = Stopwatch();
  int startStep = 0;
  int? seconds;
  bool full = false, controls = true;
  double speed = 1;
  double get duration => full
      ? widget.recording.count / ProgressRecording.framesPerSecond
      : seconds?.toDouble() ?? math.min(15, widget.recording.count / ProgressRecording.framesPerSecond);
  double get interval => duration * 1000000 / (math.max(1, widget.recording.count - 1) * speed);

  void schedule([Duration rendered = Duration.zero]) {
    timer?.cancel();
    final last = widget.recording.count - 1;
    if (desired >= last) {
      clock.stop();
      setState(() => playing = false);
      return;
    }
    final wait = full
        ? interval.round() - rendered.inMicroseconds
        : ((desired + 1 - startStep) * interval).round() - clock.elapsedMicroseconds;
    timer = Timer(Duration(microseconds: math.max(0, wait)), () {
      final next = full
          ? desired + 1
          : math.max(desired + 1, startStep + (clock.elapsedMicroseconds / interval).floor());
      seek(math.min(last, next));
    });
  }

  void pause() {
    timer?.cancel();
    clock.stop();
    setState(() => playing = false);
  }

  void toggle() {
    if (playing) return pause();
    setState(() => playing = true);
    final restart = desired >= widget.recording.count - 1;
    startStep = restart ? 0 : desired;
    clock
      ..reset()
      ..start();
    if (restart) {
      seek(0);
    } else if (!loading) {
      schedule();
    }
  }

  void changeTiming(VoidCallback change) {
    final resume = playing;
    pause();
    setState(change);
    if (resume) toggle();
  }

  String time(double s) =>
      '${(s ~/ 60).toString().padLeft(2, "0")}:${(s.floor() % 60).toString().padLeft(2, "0")}';

  void export() {
    pause();
    final r = widget.recording;
    final initial = full || seconds == null && r.count <= 15 * ProgressRecording.framesPerSecond
        ? ProgressExportSpeed.normal
        : ProgressExportSpeed.custom(seconds ?? 15);
    showClipExport(
      context,
      progressSource(r, r.width, r.height, turns: widget.turns),
      '${widget.name} progress',
      backgroundRecording: r,
      initialSpeed: initial,
      progressAtSpeed: (speed) => progressSource(r, r.width, r.height, turns: widget.turns, speed: speed),
    );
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
    final warning =
        error != null ||
        r.originalIssue != null ||
        r.stopped != null ||
        r.atLimit ||
        r.disabled ||
        r.warning.value ||
        settingError != null ||
        r.sampled;
    final length = full
        ? 'Full'
        : seconds == null
        ? 'Quick'
        : '${seconds}s';
    final position = n <= 1 ? 0.0 : duration * desired / (n - 1);
    return Scaffold(
      backgroundColor: canvasDesk,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => controls = !controls),
              child: InteractiveViewer(
                maxScale: 8,
                child: Center(
                  child: n == 0
                      ? const Text('No recorded steps yet')
                      : image == null
                      ? const SizedBox.shrink()
                      : Semantics(
                          image: true,
                          label: 'Drawing progress replay',
                          child: RotatedBox(
                            quarterTurns: widget.turns,
                            child: RawImage(
                              image: image,
                              filterQuality: image!.width < 256 ? FilterQuality.none : FilterQuality.low,
                              fit: BoxFit.contain,
                              width: double.infinity,
                              height: double.infinity,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            if (controls)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        ChromeIsland(
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(context),
                            icon: const TipIcon(Icons.close),
                          ),
                        ),
                        const Spacer(),
                        ChromeIsland(
                          child: TextButton.icon(
                            onPressed: n == 0 ? null : export,
                            icon: const TipIcon(Icons.ios_share, size: 18),
                            label: const Text('Export'),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Flexible(
                      flex: 3,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: ChromeIsland(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (warning) ...[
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
                                    if (r.sampled)
                                      const Text('Some middle steps were skipped to save space.'),
                                    if (settingError != null) Text(settingError!),
                                  ],
                                  SizedBox(
                                    height: 3,
                                    child: desired != displayed && !playing && error == null && n > 0
                                        ? const LinearProgressIndicator()
                                        : null,
                                  ),
                                  if (n > 1)
                                    Row(
                                      children: [
                                        Text(time(position)),
                                        Expanded(
                                          child: FineSlider(
                                            min: 0,
                                            max: (n - 1).toDouble(),
                                            value: desired.toDouble(),
                                            onChanged: (v) {
                                              pause();
                                              seek(v.round());
                                            },
                                          ),
                                        ),
                                        Text(time(duration)),
                                      ],
                                    ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        PopupMenuButton<String>(
                                          tooltip: 'Replay length',
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                              value: 'quick',
                                              child: Text('Quick · up to 15 s'),
                                            ),
                                            PopupMenuItem(value: 'full', child: Text('Full · all steps')),
                                            PopupMenuItem(
                                              value: 'custom',
                                              child: Text('Custom duration…'),
                                            ),
                                          ],
                                          onSelected: (value) {
                                            if (value == 'custom') {
                                              pause();
                                              ProgressSpeedPicker(
                                                value: ProgressExportSpeed.custom(seconds ?? 15),
                                                steps: n,
                                                onChanged: (v) => setState(() {
                                                  seconds = v.seconds;
                                                  full = false;
                                                }),
                                              ).chooseDuration(context);
                                            } else {
                                              changeTiming(() {
                                                full = value == 'full';
                                                seconds = null;
                                              });
                                            }
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.all(10),
                                            child: Row(
                                              children: [
                                                Text(length),
                                                const TipIcon(Icons.expand_more, size: 17),
                                              ],
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Restart',
                                          onPressed: n > 1
                                              ? () {
                                                  pause();
                                                  seek(0);
                                                }
                                              : null,
                                          icon: const TipIcon(Icons.replay),
                                        ),
                                        IconButton.filled(
                                          tooltip: playing ? 'Pause' : 'Play',
                                          onPressed: n > 1 ? toggle : null,
                                          icon: TipIcon(playing ? Icons.pause : Icons.play_arrow),
                                        ),
                                        PopupMenuButton<double>(
                                          tooltip: 'Playback speed',
                                          itemBuilder: (_) => [
                                            for (final v in [.5, 1.0, 2.0, 4.0, 8.0, 16.0, 32.0])
                                              PopupMenuItem(
                                                value: v,
                                                child: Text('${v.toStringAsFixed(v < 1 ? 1 : 0)}×'),
                                              ),
                                          ],
                                          onSelected: (v) => changeTiming(() => speed = v),
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Text('${speed.toStringAsFixed(speed < 1 ? 1 : 0)}×'),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Recording settings',
                                          icon: const TipIcon(Icons.tune),
                                          onPressed: saving
                                              ? null
                                              : () async {
                                                  pause();
                                                  await showProgressSettings(context, recording: r);
                                                  if (mounted) setState(() {});
                                                },
                                        ),
                                      ],
                                    ),
                                  ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${displayed + 1} / $n steps · '
                                      '${r.replayBytes < 1000000 ? "${(r.replayBytes / 1024).toStringAsFixed(1)} KiB" : "${(r.replayBytes / 1000000).toStringAsFixed(2)} MB"}',
                                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
