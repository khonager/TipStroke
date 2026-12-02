import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show FrameTiming, SchedulerBinding;

import 'sketch.dart';

class CanvasMeasurements {
  String? report;
  int samples = 0, paints = 0, textures = 0;
  double pressure = 0, tilt = 0;

  // Engine timings can arrive in batches after the interaction ends.
  final _frameActivities = <int, String>{};
  void markFrame(int frame, String activity) {
    _frameActivities[frame] = activity;
    if (_frameActivities.length > 512)
      _frameActivities.remove(_frameActivities.keys.first);
  }

  void sample(double pressure, double tilt) {
    samples++;
    this.pressure = pressure;
    this.tilt = tilt;
  }
}

class CanvasDiagnostics extends StatefulWidget {
  const CanvasDiagnostics({
    super.key,
    required this.doc,
    required this.measurements,
  });
  final Sketch doc;
  final CanvasMeasurements measurements;

  @override
  State<CanvasDiagnostics> createState() => _CanvasDiagnosticsState();
}

class _CanvasDiagnosticsState extends State<CanvasDiagnostics> {
  late final Timer timer;
  final clock = Stopwatch()..start();
  final recentFrames = <FrameTiming>[];
  final interactionFrames = <String, List<FrameTiming>>{};
  int paints = 0, samples = 0, textures = 0, memory = 0;
  int _lastTextureCount = 0;
  String frameStats = 'Waiting for frame timings';
  String device = Platform.operatingSystem;

  Future<void> readDevice() async {
    try {
      final label = await const MethodChannel(
        'dev.tipstroke/media',
      ).invokeMethod<String>('diagnosticDevice');
      if (mounted && label != null) setState(() => device = label);
    } on MissingPluginException {
      // Desktop renderers keep reporting their operating system.
    } on PlatformException {
      // Frame measurements remain available without package information.
    }
  }

  @override
  void initState() {
    super.initState();
    widget.measurements
      ..paints = 0
      ..samples = 0;
    _lastTextureCount = widget.measurements.textures;
    readDevice();
    SchedulerBinding.instance.addTimingsCallback(recordFrames);
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) => read());
  }

  void recordFrames(List<FrameTiming> frames) {
    const sampleLimit = 120;
    for (final frame in frames) {
      final activity = widget.measurements._frameActivities.remove(
        frame.frameNumber,
      );
      if (activity == null) continue;
      final window = interactionFrames.putIfAbsent(activity, () => []);
      window.add(frame);
      if (window.length > sampleLimit) window.removeAt(0);
    }
    recentFrames.addAll(frames);
    if (recentFrames.length > sampleLimit) {
      recentFrames.removeRange(0, recentFrames.length - sampleLimit);
    }
  }

  String summarizeFrames(
    List<FrameTiming> frames,
    double refreshRate, {
    String? activity,
  }) {
    if (frames.isEmpty) return 'Waiting for frame timings';
    final budget = refreshRate.isFinite && refreshRate > 0
        ? 1000000 / refreshRate
        : null;
    final buildTimes = <int>[], rasterTimes = <int>[];
    var overBudget = 0;
    for (final frame in frames) {
      final build = frame.buildDuration.inMicroseconds;
      final raster = frame.rasterDuration.inMicroseconds;
      buildTimes.add(build);
      rasterTimes.add(raster);
      if (budget != null && (build > budget || raster > budget)) overBudget++;
    }
    buildTimes.sort();
    rasterTimes.sort();
    final p95 = (frames.length * .95).ceil() - 1;
    final buildMs = (buildTimes[p95] / 1000).toStringAsFixed(1);
    final rasterMs = (rasterTimes[p95] / 1000).toStringAsFixed(1);
    final pacing = budget == null
        ? '${frames.length} recent frames'
        : '$overBudget / ${frames.length} over '
              '${(budget / 1000).toStringAsFixed(1)} ms per stage '
              '(${refreshRate.toStringAsFixed(0)} Hz)';
    if (activity != null) {
      return '$activity · p95 $buildMs / $rasterMs ms (build / raster), ${frames.length} frames';
    }
    return 'p95 build $buildMs ms · raster $rasterMs ms\n$pacing';
  }

  void read() {
    final counters = widget.measurements;
    final seconds = clock.elapsedMicroseconds / 1000000;
    if (seconds == 0) return;
    clock.reset();
    setState(() {
      paints = (counters.paints / seconds).round();
      samples = (counters.samples / seconds).round();
      textures = ((counters.textures - _lastTextureCount) / seconds).round();
      _lastTextureCount = counters.textures;
      counters.paints = counters.samples = 0;
      memory = ProcessInfo.currentRss;
      final hz = View.of(context).display.refreshRate;
      frameStats = [
        summarizeFrames(recentFrames, hz),
        for (final e in interactionFrames.entries)
          summarizeFrames(e.value, hz, activity: e.key),
      ].join('\n');
    });
  }

  @override
  void dispose() {
    timer.cancel();
    SchedulerBinding.instance.removeTimingsCallback(recordFrames);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc, counters = widget.measurements;
    const mib = 1024 * 1024;
    final undo = doc.undoTileWeight * Sketch.tilePixels * 4 / mib;
    final report =
        '$paints canvas paints/s · $samples input samples/s\n'
        '$textures display tiles prepared/s\n'
        '$frameStats\n'
        '${doc.tool.name} · pressure ${counters.pressure.toStringAsFixed(2)}'
        ' · tilt ${counters.tilt.toStringAsFixed(2)} rad\n'
        '${doc.allocatedTileCount} paint tiles · ${doc.undoCount} undo edits\n'
        'Undo estimate ${undo.toStringAsFixed(1)} MiB / ${(doc.undoBudgetTiles * Sketch.tilePixels * 4 / mib).round()} MiB budget · Process ${(memory / mib).toStringAsFixed(1)} MiB';
    counters.report =
        'TipStroke · $device · ${doc.width} × ${doc.height} · Layers ${doc.layerCount} · Frames ${doc.frameCount}\n$report';
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: const Color(0xe617181b),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            report,
            style: const TextStyle(
              color: Color(0xffdddce0),
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ),
      ),
    );
  }
}
