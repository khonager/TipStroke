import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'sketch.dart';
import 'photo_motion_dialog.dart';

class TimelinePanel extends StatefulWidget {
  const TimelinePanel({
    super.key,
    required this.doc,
    required this.change,
    required this.preview,
    required this.playing,
  });
  final Sketch doc;
  final VoidCallback change, preview;
  final ValueChanged<bool> playing;
  @override
  State<TimelinePanel> createState() => _TimelineState();
}

class _TimelineState extends State<TimelinePanel>
    with SingleTickerProviderStateMixin {
  late final Ticker ticker = createTicker(onTick);
  int startTick = 0, videoStart = 0;
  Sketch get doc => widget.doc;
  bool get running => ticker.isActive;
  void stop() {
    ticker.stop();
    doc.stopLiveRecording();
    widget.playing(false);
    widget.change();
  }

  void onTick(Duration elapsed) {
    if (doc.liveRecording) {
      if (doc.advanceLiveRecording(elapsed)) widget.preview();
      if (doc.selectedFrame >= 9999) stop();
      return;
    }
    if (doc.videoEdit != null) {
      final pos = videoStart + elapsed.inMicroseconds;
      if (doc.seekVideo(pos)) widget.preview();
      if (pos >= doc.videoEdit!.durationUs - 1) stop();
      return;
    }
    final tick = startTick + elapsed.inMicroseconds * doc.fps ~/ 1000000;
    final changed = doc.selectFrame(doc.frameAtPlaybackTick(tick));
    if (changed) widget.preview();
    if (doc.playbackMode == PlaybackMode.once && tick >= doc.totalTicks) stop();
  }

  void play() {
    if (running) {
      stop();
      return;
    }
    videoStart =
        doc.videoEdit != null &&
            doc.videoPositionUs >= doc.videoEdit!.durationUs - 2000
        ? 0
        : doc.videoPositionUs;
    startTick =
        doc.playbackMode == PlaybackMode.once &&
            doc.selectedFrame == doc.frameCount - 1
        ? 0
        : doc.tickAtFrame(doc.selectedFrame);
    widget.playing(true);
    ticker.start();
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget action(String label, IconData icon, bool Function() callback) =>
        IconButton(
          tooltip: label,
          icon: Icon(icon),
          onPressed: running
              ? null
              : () {
                  if (callback()) widget.change();
                },
        );
    return Material(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                IconButton(
                  tooltip: running ? 'Pause animation' : 'Play animation',
                  onPressed: play,
                  icon: Icon(running ? Icons.pause : Icons.play_arrow),
                ),
                action(
                  'Add blank frame',
                  Icons.add_box_outlined,
                  () => doc.videoEdit == null
                      ? doc.addFrame()
                      : doc.addMediaDrawing(),
                ),
                action(
                  'Duplicate frame',
                  Icons.copy,
                  () => doc.videoEdit == null
                      ? doc.addFrame(duplicate: true)
                      : doc.addMediaDrawing(duplicate: true),
                ),
                IconButton(
                  tooltip: 'Delete frame',
                  onPressed:
                      running || doc.frameCount == 1 || !doc.mediaDrawingActive
                      ? null
                      : () {
                          doc.deleteFrame();
                          if (doc.videoEdit != null)
                            doc.seekVideo(
                              doc.frameSourceTimeUs(doc.selectedFrame) ?? 0,
                            );
                          widget.change();
                        },
                  icon: const Icon(Icons.delete_outline),
                ),
                IconButton(
                  tooltip: doc.liveRecording
                      ? 'Stop live drawing'
                      : 'Record live drawing',
                  onPressed: running
                      ? (doc.liveRecording ? stop : null)
                      : () {
                          if (!doc.startLiveRecording()) return;
                          widget.playing(true);
                          ticker.start();
                          widget.change();
                        },
                  icon: Icon(
                    doc.liveRecording
                        ? Icons.stop_circle_outlined
                        : Icons.fiber_manual_record_outlined,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Frame actions',
                  enabled: !running,
                  onSelected: (action) async {
                    if (action == 'copyCel' || action == 'moveCel') {
                      if (doc.copyCelToLayer(move: action == 'moveCel'))
                        widget.change();
                      return;
                    }
                    if (action == 'earlier' || action == 'later') {
                      if (doc.moveFrame(
                        doc.selectedFrame,
                        doc.selectedFrame + (action == 'earlier' ? -1 : 1),
                      ))
                        widget.change();
                      return;
                    }
                    if (action == 'background') {
                      doc.setTimelineBackground(
                        doc.activeLayer,
                        !doc.isTimelineBackground(doc.activeLayer),
                      );
                      widget.change();
                      return;
                    }
                    if (action == 'cancel') {
                      doc.cancelReveal();
                      widget.preview();
                      return;
                    }
                    final range = await showDialog<(int, RecordingTiming)>(
                      context: context,
                      builder: (_) => _RecordRange(doc),
                    );
                    if (!mounted || range == null) return;
                    if (action == 'reveal') {
                      doc.armStrokeReveal(range.$1, range.$2);
                      widget.preview();
                    } else if (action == 'motion') {
                      await recordPhotoGesture(
                        context,
                        doc,
                        range.$1,
                        range.$2,
                      );
                      if (mounted) widget.change();
                    }
                  },
                  itemBuilder: (_) => [
                    if (doc.layerPhoto(doc.activeLayer) == null) ...[
                      const PopupMenuItem(
                        value: 'copyCel',
                        child: Text('Copy cel to new layer'),
                      ),
                      const PopupMenuItem(
                        value: 'moveCel',
                        child: Text('Move cel to new layer'),
                      ),
                    ],
                    if (doc.videoEdit == null && doc.selectedFrame > 0)
                      const PopupMenuItem(
                        value: 'earlier',
                        child: Text('Move frame earlier'),
                      ),
                    if (doc.videoEdit == null &&
                        doc.selectedFrame + 1 < doc.frameCount)
                      const PopupMenuItem(
                        value: 'later',
                        child: Text('Move frame later'),
                      ),
                    CheckedPopupMenuItem(
                      value: 'background',
                      checked: doc.isTimelineBackground(doc.activeLayer),
                      child: const Text('Show layer on all frames'),
                    ),
                    if (doc.revealArmed)
                      const PopupMenuItem(
                        value: 'cancel',
                        child: Text('Cancel stroke recording'),
                      )
                    else if (!doc.isTimelineBackground(doc.activeLayer) &&
                        doc.activeLayerVisible &&
                        doc.layerPhoto(doc.activeLayer) == null)
                      const PopupMenuItem(
                        value: 'reveal',
                        child: Text('Record stroke reveal'),
                      ),
                    if (!doc.isTimelineBackground(doc.activeLayer) &&
                        doc.layerPhoto(doc.activeLayer) != null)
                      const PopupMenuItem(
                        value: 'motion',
                        child: Text('Record image motion'),
                      ),
                  ],
                ),
                TextButton(
                  onPressed: running
                      ? null
                      : () async {
                          final result =
                              await showDialog<
                                (int, int, PlaybackMode, int, int, double)
                              >(
                                context: context,
                                builder: (context) => _Timing(doc),
                              );
                          if (result != null && mounted) {
                            doc.setFps(result.$1);
                            if (doc.videoEdit == null) {
                              doc.setExposure(result.$2);
                            } else {
                              doc.setMediaDurationTicks(result.$2);
                            }
                            doc.setPlaybackMode(result.$3);
                            doc.setOnionSettings(
                              result.$4,
                              result.$5,
                              result.$6,
                            );
                            widget.change();
                          }
                        },
                  child: Text(
                    '${doc.fps} fps · Hold ${doc.frameExposure(doc.selectedFrame)}',
                  ),
                ),
              ],
            ),
          ),
          if (doc.revealArmed)
            const Text('Draw one stroke to record its reveal.'),
          if (doc.videoEdit != null)
            Row(
              children: [
                Expanded(
                  child: Slider(
                    min: 0,
                    max: (doc.videoEdit!.durationUs - 1)
                        .clamp(1, 1 << 52)
                        .toDouble(),
                    value: doc.videoPositionUs.toDouble(),
                    onChanged: running
                        ? null
                        : (v) {
                            if (doc.seekVideo(v.round())) widget.preview();
                          },
                    onChangeEnd: (_) => widget.change(),
                  ),
                ),
                Text('${(doc.videoPositionUs / 1000000).toStringAsFixed(2)} s'),
              ],
            ),
          SizedBox(
            height: 36,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              scrollDirection: Axis.horizontal,
              itemCount: doc.frameCount,
              separatorBuilder: (_, __) => const SizedBox(width: 4),
              itemBuilder: (context, i) => ChoiceChip(
                label: Text(
                  doc.frameExposure(i) == 1
                      ? '${i + 1}'
                      : '${i + 1} ×${doc.frameExposure(i)}',
                ),
                selected: doc.mediaDrawingActive && doc.selectedFrame == i,
                onSelected: running
                    ? null
                    : (_) {
                        if (doc.videoEdit != null) {
                          doc.seekVideo(doc.frameSourceTimeUs(i) ?? 0);
                          widget.change();
                        } else if (doc.selectFrame(i))
                          widget.change();
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Timing extends StatefulWidget {
  const _Timing(this.doc);
  final Sketch doc;
  @override
  State<_Timing> createState() => _TimingState();
}

class _TimingState extends State<_Timing> {
  late final fps = TextEditingController(text: widget.doc.fps.toString());
  late final hold = TextEditingController(
    text: widget.doc.frameExposure(widget.doc.selectedFrame).toString(),
  );
  late final before = TextEditingController(
        text: widget.doc.onionBefore.toString(),
      ),
      after = TextEditingController(text: widget.doc.onionAfter.toString());
  late double opacity = widget.doc.onionOpacity;
  late var mode = widget.doc.playbackMode;
  final key = GlobalKey<FormState>();
  @override
  void dispose() {
    fps.dispose();
    hold.dispose();
    before.dispose();
    after.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget field(
      String label,
      TextEditingController c,
      int max, {
      int min = 1,
    }) => TextFormField(
      controller: c,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      validator: (v) {
        final n = int.tryParse(v ?? '');
        return n == null || n < min || n > max ? 'Enter $min–$max' : null;
      },
    );
    return AlertDialog(
      title: const Text('Animation timing'),
      content: SingleChildScrollView(
        child: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              field('Frames per second', fps, 60),
              field('Hold this frame (ticks)', hold, 600),
              field('Previous onion frames', before, 6, min: 0),
              field('Next onion frames', after, 6, min: 0),
              Text('Onion opacity ${(opacity * 100).round()}%'),
              Slider(
                value: opacity,
                onChanged: (v) => setState(() => opacity = v),
              ),
              DropdownButton<PlaybackMode>(
                isExpanded: true,
                value: mode,
                items: [
                  for (final m in PlaybackMode.values)
                    DropdownMenuItem(
                      value: m,
                      child: Text(switch (m) {
                        PlaybackMode.loop => 'Loop',
                        PlaybackMode.once => 'Once',
                        PlaybackMode.pingPong => 'Ping-pong',
                      }),
                    ),
                ],
                onChanged: (m) {
                  if (m != null) setState(() => mode = m);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate())
              Navigator.pop(context, (
                int.parse(fps.text),
                int.parse(hold.text),
                mode,
                int.parse(before.text),
                int.parse(after.text),
                opacity,
              ));
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _RecordRange extends StatefulWidget {
  const _RecordRange(this.doc);
  final Sketch doc;
  @override
  State<_RecordRange> createState() => _RecordRangeState();
}

class _RecordRangeState extends State<_RecordRange> {
  late final end = TextEditingController(
    text: widget.doc.frameCount.toString(),
  );
  var timing = RecordingTiming.fitRange;
  String? error;
  @override
  void dispose() {
    end.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Recording range'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('From frame ${widget.doc.selectedFrame + 1}'),
        TextField(
          controller: end,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Through frame',
            errorText: error,
          ),
        ),
        DropdownButton<RecordingTiming>(
          value: timing,
          items: const [
            DropdownMenuItem(
              value: RecordingTiming.fitRange,
              child: Text('Fit range'),
            ),
            DropdownMenuItem(
              value: RecordingTiming.realTime,
              child: Text('Real time'),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => timing = v);
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final n = int.tryParse(end.text);
          if (n == null ||
              n <= widget.doc.selectedFrame ||
              n > widget.doc.frameCount) {
            setState(() => error = 'Enter a frame within this timeline');
            return;
          }
          Navigator.pop(context, (n - 1, timing));
        },
        child: const Text('Record'),
      ),
    ],
  );
}
