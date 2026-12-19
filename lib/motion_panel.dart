part of 'timeline_panel.dart';

class _MotionPanel extends StatefulWidget {
  const _MotionPanel({
    super.key,
    required this.doc,
    required this.change,
    required this.playing,
    required this.preview,
    required this.close,
  });
  final Sketch doc;
  final VoidCallback change, preview, close;
  final ValueChanged<bool> playing;
  @override
  State<_MotionPanel> createState() => _MotionPanelState();
}

enum _GuideTab { trim, place, look, frames }

class _MotionPanelState extends State<_MotionPanel>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Sketch get doc => widget.doc;
  MotionGuides get track => doc.guides;
  late final ticker = createTicker(tick);
  late int index = math.max(0, track.takes.length - 1);
  late int rate = math.min(6, doc.fps);
  GuideTake? get saved => track.takes.isEmpty
      ? null
      : track.takes[math.min(index, track.takes.length - 1)];
  GuideTake? get clip => track.draft ?? saved;
  int get now => track.cursor ?? doc.guideTime;
  double speed = 1;
  int start = 0, stopAt = 0;
  _GuideTab tab = _GuideTab.trim;
  bool get running => ticker.isActive;
  GuideTake? replacing;
  bool generating = false;
  void toggleSelection() {
    if (track.subject != null) {
      track.clearSubject();
    } else if (!doc.captureMotionSelection(
      onReady: () {
        if (mounted) widget.preview();
      },
    )) {
      message('Select painted pixels on one unlocked drawing layer first.');
      return;
    }
    seek(clip?.at ?? now);
    widget.preview();
  }

  List<int> drawingTimes = const [];

  List<int> get previewTimes {
    final subject = track.subject;
    if (subject == null) return drawingTimes;
    return [
      for (final time in drawingTimes)
        subject.sampleTime(clip!, time, drawingTimes),
    ];
  }

  int get drawingIndex {
    var low = 0, high = drawingTimes.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (drawingTimes[mid] <= now) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return math.max(0, low - 1);
  }

  int snapTime(num us) => doc.videoEdit == null
      ? (us * doc.fps / 1000000).round() * 1000000 ~/ doc.fps
      : us.round();

  void reviewFrames() {
    final take = clip;
    if (take == null) return;
    drawingTimes = doc.guideDrawingTimes(take, rate);
    seek(drawingTimes.isEmpty ? take.at : drawingTimes[drawingIndex]);
  }

  String seconds(int us) => '${(us / 1000000).toStringAsFixed(2)}s';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(_MotionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.doc != oldWidget.doc) {
      ticker.stop();
      oldWidget.doc.guides.reset();
      index = math.max(0, track.takes.length - 1);
      rate = math.min(6, doc.fps);
      tab = _GuideTab.trim;
      replacing = null;
      drawingTimes = const [];
    } else if (track.subject != null && !track.subject!.current) {
      track.clearSubject();
    } else if (tab == _GuideTab.frames &&
        !running &&
        clip != null &&
        (track.spacingTake != clip || track.cursor == null)) {
      track.following = track.subject == null ? null : clip;
      drawingTimes = doc.guideDrawingTimes(clip!, rate);
      if (drawingTimes.isNotEmpty) {
        track.spacingTake = clip;
        track.spacingTimes = previewTimes;
        track.previewSample =
            track.subject?.sampleTime(
              clip!,
              drawingTimes[drawingIndex],
              drawingTimes,
            ) ??
            drawingTimes[drawingIndex];
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && running) stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    track.reset();
    super.dispose();
  }

  void seek(int us) {
    final video = doc.videoEdit;
    final t = us.clamp(0, video == null ? maxVideoUs : video.durationUs - 1);
    track.seek(t);
    track.following = track.subject == null ? null : clip;
    if (tab == _GuideTab.frames &&
        !track.recording &&
        clip != null &&
        drawingTimes.isNotEmpty) {
      track.previewSample =
          track.subject?.sampleTime(
            clip!,
            drawingTimes[drawingIndex],
            drawingTimes,
          ) ??
          drawingTimes[drawingIndex];
      if (!running) {
        track.spacingTake = clip;
        track.spacingTimes = previewTimes;
      }
    }
    if (!running && (tab == _GuideTab.trim || tab == _GuideTab.place)) {
      track.spacingTake = clip;
    }
    if (video != null) {
      if (doc.seekVideo(t)) widget.preview();
    } else {
      final tick = math.min(
        doc.totalTicks - 1,
        ((t + 1) * doc.fps - 1) ~/ 1000000,
      );
      if (doc.selectFrame(doc.frameAtPlaybackTick(tick))) widget.preview();
    }
    setState(() {});
  }

  void tick(Duration elapsed) {
    final time = start + (elapsed.inMicroseconds * track.speed).round();
    if (time >= stopAt || track.full) {
      seek(math.min(stopAt - 1, time));
      stop();
    } else {
      seek(time);
    }
  }

  void run({required bool record, bool retake = false}) {
    final take = clip;
    final video = doc.videoEdit;
    replacing = retake ? saved : null;
    start = replacing?.at ?? (record ? snapTime(now) : take!.at);
    if (video != null && start >= video.durationUs - 1) start = 0;
    stopAt = math.min(
      video?.durationUs ?? maxVideoUs,
      record ? start + MotionGuides.maxUs : take!.until,
    );
    if (stopAt <= start) return;
    if (record) {
      doc.cancelReveal();
      const colors = [
        0xffff645c,
        0xff38dbff,
        0xffffc648,
        0xff8ce577,
        0xffdf8cff,
      ];
      track.begin(
        start,
        replacing?.color ?? colors[track.takes.length % colors.length],
      );
      track.editing = replacing;
    }
    track.speed = record ? speed : 1;
    widget.playing(true);
    ticker.start();
    seek(start);
  }

  void stop() {
    ticker.stop();
    final recording = track.recording;
    final take = recording
        ? track.finish(trimIdle: true, syncVideo: doc.videoEdit != null)
        : null;
    final original = replacing;
    replacing = null;
    track.editing = null;
    track.speed = 1;
    widget.playing(false);
    if (take != null) {
      final next = original == null
          ? take
          : take.edit(style: original.style, opacity: original.opacity);
      doc.changeGuide(original, next);
      index = math.max(0, track.takes.indexOf(next));
      tab = track.subject == null ? _GuideTab.trim : _GuideTab.frames;
      if (tab == _GuideTab.frames)
        drawingTimes = doc.guideDrawingTimes(next, rate);
      seek(take.at);
      widget.change();
    } else {
      if (recording) {
        seek(start);
        message('No marks recorded. Draw on the canvas while recording.');
      } else if (tab == _GuideTab.frames) {
        reviewFrames();
      } else {
        seek(now);
      }
    }
  }

  void message(String text) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text)));

  void preview(GuideTake take, int time) {
    track.editing = saved;
    track.draft = take;
    seek(time);
  }

  void commit(GuideTake? take) {
    if (saved == null) return;
    doc.changeGuide(saved, take);
    index = index.clamp(0, math.max(0, track.takes.length - 1));
    widget.change();
    if (tab == _GuideTab.frames && saved != null) {
      reviewFrames();
    } else {
      seek(take == null ? saved?.at ?? doc.guideTime : now);
    }
  }

  void close() {
    track.reset();
    widget.close();
  }

  Future<void> generate() async {
    final take = clip!;
    final subject = track.subject;
    if (subject != null) {
      setState(() => generating = true);
      try {
        final ok = await subject.apply(take, rate);
        if (!mounted) return;
        if (ok) {
          track.clearSubject();
          widget.change();
          close();
        } else {
          message(
            'Could not apply motion. Check the selection or shorten the take.',
          );
        }
      } catch (error) {
        if (mounted) message('Could not create motion layer. $error');
      } finally {
        if (mounted) setState(() => generating = false);
      }
      return;
    }
    if (doc.makeGuideFrames(take, rate)) {
      widget.change();
      close();
    } else {
      message(
        'No new frames needed, or the timeline is full. Existing drawings are kept.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final take = clip;
    final video = doc.videoEdit;
    if (generating) {
      return const ChromeIsland(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Creating motion layer…'),
              SizedBox(height: 8),
              LinearProgressIndicator(color: canvasAccent),
            ],
          ),
        ),
      );
    }
    final moving = track.subject != null;
    final end =
        video?.durationUs ??
        math.max(
          doc.totalTicks * 1000000 ~/ doc.fps,
          track.takes.fold<int>(0, (n, c) => math.max(n, c.until)),
        );
    final minTime = take?.at ?? 0;
    final maxTime = math.max(minTime + 1, (take?.until ?? end) - 1);
    final checking = tab == _GuideTab.frames && drawingTimes.isNotEmpty;
    Widget icon(
      String label,
      IconData glyph,
      VoidCallback? action, {
      Color? color,
    }) => IconButton(
      tooltip: label,
      visualDensity: VisualDensity.compact,
      onPressed: action,
      icon: TipIcon(glyph, color: color, size: 21),
    );
    Widget slider(String label, Widget child) => Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        Expanded(child: child),
      ],
    );
    final recording = track.recording;
    final maxAt = take == null
        ? 0
        : math.max(
            0,
            (video?.durationUs ??
                    math.min(maxVideoUs, math.max(end + 5000000, 10000000))) -
                take.length,
          );
    final rateOptions = <int>{
      1,
      2,
      3,
      4,
      6,
      8,
      10,
      12,
      15,
      20,
      24,
      30,
      doc.fps,
    }.where((n) => n <= doc.fps).toList()..sort();
    return ChromeIsland(
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          activeTrackColor: canvasAccent,
          inactiveTrackColor: Colors.white24,
          thumbColor: canvasAccent,
          overlayColor: canvasAccent.withValues(alpha: .15),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .48,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (running)
                      icon(
                        recording ? 'Stop guide recording' : 'Pause guide',
                        recording ? Icons.stop_circle_outlined : Icons.pause,
                        stop,
                        color: const Color(0xffff8270),
                      )
                    else if (take == null)
                      Tooltip(
                        message: 'Record motion guide',
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xffff8270),
                          ),
                          onPressed: () => run(record: true),
                          icon: const Icon(Icons.fiber_manual_record, size: 16),
                          label: const Text('Record'),
                        ),
                      )
                    else
                      icon(
                        'Record another guide',
                        Icons.fiber_manual_record,
                        () => run(record: true),
                        color: const Color(0xffff8270),
                      ),
                    if (!running && take != null)
                      icon(
                        'Play guide',
                        Icons.play_arrow,
                        () => run(record: false),
                      ),
                    Expanded(
                      child: recording
                          ? Text(
                              'Recording  ${seconds(track.elapsed)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : take == null
                          ? const Text(
                              'Motion guides',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : PopupMenuButton<int>(
                              tooltip: 'Choose guide',
                              enabled: !running,
                              onSelected: (i) {
                                index = i;
                                if (tab == _GuideTab.frames) {
                                  drawingTimes = doc.guideDrawingTimes(
                                    saved!,
                                    rate,
                                  );
                                }
                                seek(saved!.at);
                              },
                              itemBuilder: (_) => [
                                for (var i = 0; i < track.takes.length; i++)
                                  PopupMenuItem(
                                    value: i,
                                    child: Text(
                                      'Guide ${i + 1}  ·  ${seconds(track.takes[i].at)}',
                                    ),
                                  ),
                              ],
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 10,
                                    color: Color(take.color),
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      'Guide ${track.takes.indexOf(saved!) + 1}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const Icon(Icons.arrow_drop_down),
                                ],
                              ),
                            ),
                    ),
                    if (!running)
                      PopupMenuButton<double>(
                        tooltip: 'Recording speed',
                        onSelected: (v) => setState(() => speed = v),
                        itemBuilder: (_) => [
                          for (final v in [1.0, .5, .25])
                            PopupMenuItem(
                              value: v,
                              child: Text('${v == 1 ? '1' : v}× speed'),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text('${speed == 1 ? '1' : speed}×'),
                        ),
                      ),
                    if (!running)
                      icon('Close motion guides', Icons.check, close),
                  ],
                ),
                if (!running && (moving || doc.region != null))
                  TextButton.icon(
                    onPressed: toggleSelection,
                    icon: Icon(
                      moving ? Icons.check_circle : Icons.open_with,
                      size: 18,
                    ),
                    label: Text(
                      moving
                          ? 'Moving selection · Switch to guides'
                          : 'Move selection',
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xffffa698),
                    ),
                  ),
                if (recording)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      moving
                          ? 'Drag your selection along its path.'
                          : 'Trace the movement or tap to mark positions.',
                    ),
                  )
                else if (take == null) ...[
                  if (video != null || doc.totalTicks > 1)
                    slider(
                      'Start ${seconds(now)}',
                      FineSlider(
                        value: now.clamp(0, maxTime).toDouble(),
                        max: maxTime.toDouble(),
                        onChanged: (v) => seek(v.round()),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Text(
                      moving
                          ? 'Tap Record, then drag the artwork. Stop to preview it before creating a motion layer.'
                          : 'Trace a path or tap dots. Choose Frames to preview the timing. To move artwork, select it first.',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ] else ...[
                  Row(
                    children: [
                      if (checking && !running)
                        icon(
                          'Previous guide drawing',
                          Icons.chevron_left,
                          drawingIndex == 0
                              ? null
                              : () => seek(drawingTimes[drawingIndex - 1]),
                        ),
                      Expanded(
                        child: slider(
                          checking
                              ? '${drawingIndex + 1} / ${drawingTimes.length}'
                              : seconds(now),
                          Semantics(
                            label: 'Scrub guides',
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Positioned.fill(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 24,
                                    ),
                                    child: CustomPaint(
                                      painter: _GuideBar(
                                        take,
                                        maxTime,
                                        checking ? drawingTimes : const [],
                                      ),
                                    ),
                                  ),
                                ),
                                SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 0,
                                    thumbColor: Colors.white,
                                    activeTrackColor: Colors.transparent,
                                    inactiveTrackColor: Colors.transparent,
                                  ),
                                  child: FineSlider(
                                    value: now
                                        .clamp(minTime, maxTime)
                                        .toDouble(),
                                    min: minTime.toDouble(),
                                    max: maxTime.toDouble(),
                                    semanticFormatterCallback: (v) =>
                                        seconds(v.round()),
                                    onChanged: running
                                        ? null
                                        : (v) => seek(v.round()),
                                    onChangeEnd: checking && !running
                                        ? (_) =>
                                              seek(drawingTimes[drawingIndex])
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (checking && !running)
                        icon(
                          'Next guide drawing',
                          Icons.chevron_right,
                          drawingIndex >= drawingTimes.length - 1
                              ? null
                              : () => seek(drawingTimes[drawingIndex + 1]),
                        ),
                    ],
                  ),
                  if (!running) ...[
                    Row(
                      children: [
                        for (final option in _GuideTab.values)
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                backgroundColor: option == tab
                                    ? canvasAccent.withValues(alpha: .14)
                                    : null,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                foregroundColor: option == tab
                                    ? const Color(0xffff8270)
                                    : Colors.white,
                              ),
                              onPressed: () {
                                tab = option;
                                if (tab == _GuideTab.frames) {
                                  reviewFrames();
                                } else {
                                  seek(now);
                                }
                              },
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(switch (option) {
                                  _GuideTab.trim => 'Trim',
                                  _GuideTab.place => 'Position',
                                  _GuideTab.look => 'Style',
                                  _GuideTab.frames => 'Frames',
                                }),
                              ),
                            ),
                          ),
                        PopupMenuButton<String>(
                          tooltip: 'Guide actions',
                          onSelected: (action) {
                            if (action == 'retake')
                              run(record: true, retake: true);
                            if (action == 'smooth') commit(take.smooth());
                            if (action == 'delete') commit(null);
                            if (action == 'hide')
                              commit(take.edit(visible: !take.visible));
                            if (action == 'split') {
                              doc.splitGuide(take, now);
                              index++;
                              if (tab == _GuideTab.frames) reviewFrames();
                              widget.change();
                              setState(() {});
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'retake',
                              child: Text('Record again from start'),
                            ),
                            PopupMenuItem(
                              value: 'smooth',
                              enabled: take.samples.length > 2,
                              child: const Text('Smooth path'),
                            ),
                            PopupMenuItem(
                              value: 'hide',
                              child: Text(
                                take.visible ? 'Hide guide' : 'Show guide',
                              ),
                            ),
                            PopupMenuItem(
                              value: 'split',
                              enabled: now > take.at && now < take.until,
                              child: const Text('Split at playhead'),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete guide'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (tab == _GuideTab.trim)
                      slider(
                        'Keep ${seconds(take.length)}',
                        FineSlider.range(
                          values: RangeValues(
                            take.begin.toDouble(),
                            take.end.toDouble(),
                          ),
                          max: take.duration.toDouble(),
                          onChanged: (range) {
                            final a = range.start.round(),
                                b = range.end.round();
                            if (b <= a) return;
                            final source = saved!;
                            final at = snapTime(
                              math.max(0, source.at + a - source.begin),
                            );
                            final limit = video?.durationUs ?? maxVideoUs;
                            if (at >= limit) return;
                            final next = source.edit(
                              begin: a,
                              end: math.min(b, a + limit - at),
                              at: at,
                            );
                            preview(
                              next,
                              a != take.begin ? next.at : next.until - 1,
                            );
                          },
                          onChangeEnd: (_) {
                            if (track.draft != null) commit(track.draft);
                          },
                        ),
                      ),
                    if (tab == _GuideTab.place)
                      slider(
                        'Start ${seconds(take.at)}',
                        FineSlider(
                          value: take.at.clamp(0, maxAt).toDouble(),
                          max: math.max(1, maxAt).toDouble(),
                          onChanged: maxAt == 0
                              ? null
                              : (v) {
                                  final at = snapTime(v).clamp(0, maxAt);
                                  preview(take.edit(at: at), at);
                                },
                          onChangeEnd: (_) {
                            if (track.draft != null) commit(track.draft);
                          },
                        ),
                      ),
                    if (tab == _GuideTab.look)
                      Row(
                        children: [
                          PopupMenuButton<GuideStyle>(
                            tooltip: 'Guide style',
                            onSelected: (s) => commit(take.edit(style: s)),
                            itemBuilder: (_) => [
                              for (final style in GuideStyle.values)
                                PopupMenuItem(
                                  value: style,
                                  child: Text(style.name),
                                ),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text('${take.style.name} ▼'),
                            ),
                          ),
                          Expanded(
                            child: Semantics(
                              label: 'Guide opacity',
                              child: FineSlider(
                                value: take.opacity,
                                onChanged: (v) =>
                                    preview(take.edit(opacity: v), now),
                                onChangeEnd: (_) {
                                  if (track.draft != null) commit(track.draft);
                                },
                              ),
                            ),
                          ),
                          Text('${(take.opacity * 100).round()}%  '),
                        ],
                      ),
                    if (tab == _GuideTab.frames)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 0, 8, 6),
                        child: Row(
                          children: [
                            PopupMenuButton<int>(
                              tooltip: 'Drawing rate',
                              onSelected: (v) {
                                rate = v;
                                reviewFrames();
                              },
                              itemBuilder: (_) => [
                                for (final n in rateOptions)
                                  PopupMenuItem(
                                    value: n,
                                    child: Text('$n fps'),
                                  ),
                              ],
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('$rate fps'),
                                    const Icon(Icons.arrow_drop_down),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                drawingTimes.length == 1
                                    ? '1 drawing'
                                    : '${drawingTimes.length} drawings',
                                textAlign: TextAlign.center,
                              ),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                backgroundColor: canvasAccent,
                                foregroundColor: canvasDesk,
                              ),
                              onPressed: drawingTimes.isEmpty ? null : generate,
                              child: Text(moving ? 'Apply' : 'Generate'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GuideBar extends CustomPainter {
  const _GuideBar(this.take, this.end, this.ticks);
  final GuideTake take;
  final int end;
  final List<int> ticks;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final px = size.width / (end - take.at);
    final paint = Paint()..color = const Color(0x33ffffff);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, y - 3, size.width, 6),
        const Radius.circular(3),
      ),
      paint,
    );
    canvas.clipRect(Offset.zero & size);
    final rect = Rect.fromLTRB(0, y - 8, size.width, y + 8);
    paint.color = Color(take.color).withValues(alpha: take.visible ? .68 : .25);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      paint,
    );
    paint.color = const Color(0xafffffff);
    if (ticks.isEmpty) {
      for (final sample in take.samples) {
        if (!sample.start || sample.us < take.begin || sample.us >= take.end)
          continue;
        final x = (sample.us - take.begin) * px;
        canvas.drawCircle(Offset(x, y), 2, paint);
      }
    } else {
      var previous = -5.0;
      for (final tick in ticks) {
        final x = (tick - take.at) * px;
        if (x - previous < 3) continue;
        canvas.drawLine(Offset(x, y - 7), Offset(x, y + 7), paint);
        previous = x;
      }
    }
  }

  @override
  bool shouldRepaint(_GuideBar old) =>
      old.take != take || old.end != end || old.ticks != ticks;
}
