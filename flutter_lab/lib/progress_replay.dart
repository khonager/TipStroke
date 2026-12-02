import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'progress_recording.dart';
import 'motion_export.dart';

Future<void> showDrawingProgress(
  BuildContext context,
  ProgressRecording recording,
  String name,
) async {
  await recording.drained;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _Replay(recording: recording, name: name),
  );
}

class _Replay extends StatefulWidget {
  const _Replay({required this.recording, required this.name});
  final ProgressRecording recording;
  final String name;
  @override
  State<_Replay> createState() => _ReplayState();
}

class _ReplayState extends State<_Replay> {
  Uint8List? image;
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
    super.dispose();
  }

  Future<void> load() async {
    if (loading || widget.recording.count == 0) return;
    loading = true;
    try {
      while (mounted && desired != displayed) {
        final requested = desired;
        final doc = await widget.recording.frame(requested);
        final scale = math.min(1.0, 512 / math.max(doc.width, doc.height));
        final w = math.max(1, (doc.width * scale).round()),
            h = math.max(1, (doc.height * scale).round());
        final bytes = await compute(encodeFramePng, (
          w: w,
          h: h,
          rgba: await renderClipFrame(doc, w, h),
        ));
        if (mounted && desired == requested)
          setState(() {
            displayed = requested;
            image = bytes;
            error = null;
          });
      }
    } catch (e) {
      if (mounted)
        setState(() {
          error = 'This recording could not be replayed. $e';
          playing = false;
        });
    } finally {
      loading = false;
    }
    if (mounted && playing) schedule();
  }

  void seek(int index) {
    timer?.cancel();
    setState(() => desired = index);
    load();
  }

  void schedule() {
    timer?.cancel();
    if (desired >= widget.recording.count - 1) {
      setState(() => playing = false);
      return;
    }
    timer = Timer(const Duration(milliseconds: 125), () => seek(desired + 1));
  }

  void toggle() {
    timer?.cancel();
    setState(() => playing = !playing);
    if (playing) {
      if (desired >= widget.recording.count - 1) {
        seek(0);
      } else {
        schedule();
      }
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
            if (image != null)
              Image.memory(image!, height: 180, gaplessPlayback: true),
            if (image == null && n > 0 && error == null)
              const LinearProgressIndicator(),
            if (error != null) Text(error!),
            if (r.stopped != null) Text(r.stopped!),
            Text(
              '${n == 0 ? 0 : desired + 1} / $n · ${(r.bytes / 1048576).toStringAsFixed(1)} MiB',
            ),
            if (n > 1)
              Slider(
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
                  onPressed: n > 1 ? () => seek(0) : null,
                  icon: const Icon(Icons.replay),
                ),
                IconButton(
                  tooltip: playing ? 'Pause' : 'Play',
                  onPressed: n > 1 ? toggle : null,
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                ),
              ],
            ),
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
                    progressSource(r, r.width, r.height),
                    '${widget.name} progress',
                  );
                },
          child: const Text('Export'),
        ),
      ],
    );
  }
}
