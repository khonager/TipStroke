import 'app_accents.dart' show AppAccents;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'gallery_resample.dart';

import 'package:flutter/material.dart';

import 'export_destination.dart';
import 'fine_slider.dart';
import 'editor_chrome.dart';
import 'drawing_time.dart';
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

typedef ReplayNavigation = Widget Function(BuildContext, VoidCallback);

Future<void> showDrawingProgress(
  BuildContext context,
  ProgressRecording recording,
  String name, {
  int turns = 0,
  ValueNotifier<int?>? elapsed,
  ValueNotifier<ui.Image?>? frame,
  ReplayNavigation? navigation,
}) async {
  final ready = recording.drained.then((_) => recording.prepareOriginalPlayback());
  try {
    await Navigator.push(
      context,
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => FutureBuilder<void>(
          future: ready,
          builder: (_, state) => state.connectionState == ConnectionState.done
              ? _Replay(elapsed: elapsed, recording: recording, name: name, turns: turns, frame: frame, navigation: navigation)
              : const Scaffold(
                  backgroundColor: Colors.transparent,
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
  const _Replay({
    required this.recording,
    required this.name,
    required this.turns,
    this.elapsed,
    this.frame,
    this.navigation,
  });
  final ValueNotifier<int?>? elapsed;
  final ValueNotifier<ui.Image?>? frame;
  final ReplayNavigation? navigation;
  final int turns;
  final ProgressRecording recording;
  final String name;
  @override
  State<_Replay> createState() => _ReplayState();
}

class _ReplayState extends State<_Replay> {
  ui.Image? image;

  // Keep the contact map alive across ticks, seeks and control changes.
  void toggleControls() {
    if (mounted) setState(() => controls = !controls);
  }

  late final backdrop =
      widget.navigation?.call(context, toggleControls) ??
      GestureDetector(behavior: HitTestBehavior.opaque, onTap: toggleControls);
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
        widget.frame?.value = next;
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
  ReplayTiming get timing =>
      ReplayTiming.toolbar(widget.recording.count, full: full, seconds: seconds, speed: speed);
  double get duration => timing.total / timing.fps;

  void schedule([Duration rendered = Duration.zero]) {
    timer?.cancel();
    final plan = timing;
    final current = plan.indexOf(desired);
    final origin = plan.micros(startStep);
    final wait =
        plan.micros(current + 1) -
        (full ? plan.micros(current) + rendered.inMicroseconds : origin + clock.elapsedMicroseconds);
    timer = Timer(Duration(microseconds: math.max(0, wait)), () {
      if (current + 1 >= plan.count) return pause();
      var next = current + 1;
      if (!full) {
        final elapsed = origin + clock.elapsedMicroseconds;
        // Find the held frame without decoding a backlog after a stall.
        var end = plan.count;
        while (next + 1 < end) {
          final mid = (next + end) ~/ 2;
          if (plan.micros(mid) <= elapsed) {
            next = mid;
          } else {
            end = mid;
          }
        }
      }
      seek(plan.step(next));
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
    startStep = restart ? 0 : timing.indexOf(desired);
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

  String time(double s) => s > 0 && s < 1
      ? "${s.toStringAsFixed(2)}s"
      : '${(s ~/ 60).toString().padLeft(2, "0")}:${(s.floor() % 60).toString().padLeft(2, "0")}';

  ClipFormat format = ClipFormat.gif;
  late String filename = exportBaseName('${widget.name} progress');
  late double scale = math.min(1.0, 512 / math.max(widget.recording.width, widget.recording.height));

  Future<void> export({bool share = false}) async {
    if (saving) return;
    pause();
    setState(() {
      saving = true;
      settingError = null;
    });
    try {
      final r = widget.recording;
      final source = progressSource(r, r.width, r.height, turns: widget.turns, timing: timing);
      final selected = format, fraction = scale, name = '${exportBaseName(filename)}.${format.extension}';
      final destination = share
          ? ExportDestination.share
          : await chooseExportDestination(context, selected.mime);
      if (!mounted || destination == null) return;
      startProgressExport(context, r, source, destination, name, selected, fraction);
      Navigator.pop(context);
    } on Exception catch (e) {
      settingError = 'Could not start export. $e';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> rename() async {
    pause();
    var value = filename;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Export filename'),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          onChanged: (v) => value = v,
          decoration: InputDecoration(suffixText: '.${format.extension}'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, value), child: const Text('Apply')),
        ],
      ),
    );
    if (mounted && result != null) setState(() => filename = exportBaseName(result));
  }

  String multiplier(double v) => '${v == v.round() ? v.round() : v}×';

  Widget outputControls(ProgressRecording r) {
    final sizes = widget.turns.isOdd ? clipSizes(r.height, r.width) : clipSizes(r.width, r.height);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PopupMenuButton<ClipFormat>(
            tooltip: 'Export format',
            initialValue: format,
            itemBuilder: (_) => [
              for (final f in ClipFormat.values) PopupMenuItem(value: f, child: Text(f.label)),
            ],
            onSelected: (f) => setState(() => format = f),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(format == ClipFormat.sequence ? 'PNG ZIP' : format.extension.toUpperCase()),
            ),
          ),
          PopupMenuButton<double>(
            tooltip: 'Export size',
            initialValue: scale,
            itemBuilder: (_) => [
              for (final e in sizes.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
            ],
            onSelected: (v) => setState(() => scale = v),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('${math.max(1, (math.max(r.width, r.height) * scale).round())} px ▾'),
            ),
          ),
          IconButton(tooltip: 'Export filename', onPressed: rename, icon: const TipIcon(Icons.edit_outlined)),
          IconButton(
            tooltip: 'Share',
            onPressed: saving || r.count == 0 ? null : () => export(share: true),
            icon: const TipIcon(Icons.share_outlined),
          ),
        ],
      ),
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
    final safe = MediaQuery.paddingOf(context);
    final inset = math.max(safe.left, safe.right);
    final compactExport = MediaQuery.sizeOf(context).width - 2 * inset <
        280 + MediaQuery.textScalerOf(context).scale(14) * 5;
    final position = n <= 1 ? 0.0 : duration * desired / (n - 1);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          backdrop,
          if (n == 0) const IgnorePointer(child: Center(child: Text('No recorded steps yet'))),
          if (controls)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(left: inset - safe.left, right: inset - safe.right),
                      child: Row(
                        children: [
                        Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: ChromeIsland(
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(context),
                            icon: const TipIcon(Icons.close),
                          ),
                        ))),
                        if (widget.elapsed case final elapsed?)
                          IgnorePointer(child: ValueListenableBuilder<int?>(
                            valueListenable: elapsed,
                            builder: (_, seconds, _) {
                              if (seconds == null) return const SizedBox.shrink();
                              final d = Duration(seconds: seconds);
                              String two(int v) => v.toString().padLeft(2, '0');
                              final label = d.inMinutes < 60
                                  ? '${d.inMinutes}:${two(seconds % 60)}'
                                  : '${d.inHours}h${two(d.inMinutes % 60)}';
                              return Semantics(
                                identifier: 'editor-active-time',
                                label: 'Active time ${activeDuration(seconds * 1000)}',
                                excludeSemantics: true,
                                child: ChromeIsland(child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 64, maxHeight: 26),
                                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label,
                                      style: const TextStyle(color: Colors.white, fontSize: 13,
                                        fontFeatures: [ui.FontFeature.tabularFigures()]))),
                                  ),
                                )),
                              );
                            },
                          )),
                        Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: ChromeIsland(
                          child: compactExport ? IconButton(
                            tooltip: 'Export',
                            onPressed: n == 0 || saving ? null : export,
                            icon: const TipIcon(Icons.ios_share, size: 18),
                          ) : TextButton.icon(
                            onPressed: n == 0 || saving ? null : export,
                            icon: const TipIcon(Icons.ios_share, size: 18),
                            label: const Text('Export'),
                          ),
                        ))),
                      ],
                    )),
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
                                            PopupMenuItem(value: 'quick', child: Text('Quick · up to 15 s')),
                                            PopupMenuItem(value: 'full', child: Text('Full · all steps')),
                                            PopupMenuItem(value: 'custom', child: Text('Custom duration…')),
                                          ],
                                          onSelected: (value) {
                                            if (value == 'custom') {
                                              pause();
                                              ProgressSpeedPicker(
                                                value: ProgressExportSpeed.custom(seconds ?? 15),
                                                steps: n,
                                                onChanged: (v) => setState(() {
                                                  seconds = v.seconds;
                                                  speed = 1;
                                                  full = false;
                                                }),
                                              ).chooseDuration(context);
                                            } else {
                                              changeTiming(() {
                                                full = value == 'full';
                                                if (full && speed > 4) speed = 4;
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
                                            for (final v in [
                                              .25,
                                              .5,
                                              1.0,
                                              2.0,
                                              4.0,
                                              if (!full) ...[8.0, 16.0, 32.0],
                                            ])
                                              PopupMenuItem(value: v, child: Text(multiplier(v))),
                                          ],
                                          onSelected: (v) => changeTiming(() => speed = v),
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Text(multiplier(speed)),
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
                                  outputControls(r),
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
            ),
        ],
      ),
    );
  }
}
