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
    if (tab == _GuideTab.frames && !track.recording && clip != null) {
      final take = clip!;
      if (t >= take.at && t < take.until) {
        final count = doc.guideCount(take, rate);
        final sample = (t - take.at) * count ~/ take.length;
        track.previewSample = take.at + sample * take.length ~/ count;
      }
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

  void run({required bool record}) {
    final take = clip;
    final video = doc.videoEdit;
    start = record
        ? now
        : (now >= take!.at && now < take.until - 1 ? now : take.at);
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
      track.begin(start, colors[track.takes.length % colors.length]);
    }
    track.speed = record ? speed : 1;
    widget.playing(true);
    seek(start);
    ticker.start();
  }

  void stop() {
    ticker.stop();
    final recording = track.recording;
    final take = recording ? track.finish() : null;
    track.speed = 1;
    widget.playing(false);
    if (take != null) {
      doc.changeGuide(null, take);
      index = track.takes.length - 1;
      tab = _GuideTab.trim;
      seek(take.at);
      widget.change();
    } else {
      if (recording) {
        seek(start);
        message('No marks recorded. Draw on the canvas while recording.');
      }
      setState(() {});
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
    setState(() {});
  }

  void close() {
    track.reset();
    widget.close();
  }

  void generate() {
    final take = clip!;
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
    final end =
        video?.durationUs ??
        math.max(
          doc.totalTicks * 1000000 ~/ doc.fps,
          track.takes.fold<int>(0, (n, c) => math.max(n, c.until)),
        );
    final maxTime = math.max(1, math.max(end - 1, now));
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
            (video?.durationUs ?? math.max(end + 5000000, 10000000)) -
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
                  else
                    icon(
                      'Record motion guide',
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
                  if (!running) icon('Close motion guides', Icons.check, close),
                ],
              ),
              if (recording)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text('Draw dots or follow the movement.'),
                )
              else if (take == null)
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Text(
                    'Tap record and trace the motion. Trim it and choose a drawing rate afterward. Guides stay out of exports.',
                    style: TextStyle(fontSize: 13),
                  ),
                )
              else ...[
                slider(
                  seconds(now),
                  Semantics(
                    label: 'Scrub guides',
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: CustomPaint(
                              painter: _GuideBar(
                                take,
                                maxTime,
                                tab == _GuideTab.frames
                                    ? doc.guideTicks(take, rate)
                                    : const [],
                                doc.fps,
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
                          child: Slider(
                            value: now.toDouble(),
                            max: maxTime.toDouble(),
                            semanticFormatterCallback: (v) =>
                                seconds(v.round()),
                            onChanged: running ? null : (v) => seek(v.round()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!running) ...[
                  Row(
                    children: [
                      for (final option in _GuideTab.values)
                        Expanded(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              foregroundColor: option == tab
                                  ? const Color(0xffff8270)
                                  : Colors.white,
                            ),
                            onPressed: () {
                              tab = option;
                              seek(now);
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
                          if (action == 'delete') commit(null);
                          if (action == 'hide')
                            commit(take.edit(visible: !take.visible));
                          if (action == 'split') {
                            doc.splitGuide(take, now);
                            index++;
                            widget.change();
                            setState(() {});
                          }
                        },
                        itemBuilder: (_) => [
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
                      RangeSlider(
                        values: RangeValues(
                          take.begin.toDouble(),
                          take.end.toDouble(),
                        ),
                        max: take.duration.toDouble(),
                        onChanged: (range) {
                          final a = range.start.round(), b = range.end.round();
                          if (b <= a) return;
                          final next = take.edit(
                            begin: a,
                            end: b,
                            at: math.max(0, take.at + a - take.begin),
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
                      'At ${seconds(take.at)}',
                      Slider(
                        value: take.at.clamp(0, maxAt).toDouble(),
                        max: math.max(1, maxAt).toDouble(),
                        onChanged: maxAt == 0
                            ? null
                            : (v) {
                                final at = v.round();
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
                            child: Slider(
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
                    Row(
                      children: [
                        PopupMenuButton<int>(
                          tooltip: 'Drawing rate',
                          onSelected: (v) {
                            rate = v;
                            seek(now);
                          },
                          itemBuilder: (_) => [
                            for (final n in rateOptions)
                              PopupMenuItem(value: n, child: Text('$n fps')),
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
                            '${doc.guideCount(take, rate)} drawings',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            backgroundColor: canvasAccent,
                            foregroundColor: canvasDesk,
                          ),
                          onPressed: generate,
                          child: const Text('Generate'),
                        ),
                      ],
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GuideBar extends CustomPainter {
  const _GuideBar(this.take, this.end, this.ticks, this.fps);
  final GuideTake take;
  final int end, fps;
  final List<int> ticks;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final px = size.width / end;
    final paint = Paint()..color = const Color(0x33ffffff);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, y - 3, size.width, 6),
        const Radius.circular(3),
      ),
      paint,
    );
    canvas.clipRect(Offset.zero & size);
    final rect = Rect.fromLTRB(take.at * px, y - 8, take.until * px, y + 8);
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
        final x = (take.at + sample.us - take.begin) * px;
        canvas.drawCircle(Offset(x, y), 2, paint);
      }
    } else {
      var previous = -5.0;
      for (final tick in ticks) {
        final x = tick * 1000000 / fps * px;
        if (x - previous < 3) continue;
        canvas.drawLine(Offset(x, y - 7), Offset(x, y + 7), paint);
        previous = x;
      }
    }
  }

  @override
  bool shouldRepaint(_GuideBar old) =>
      old.take != take ||
      old.end != end ||
      old.ticks.length != ticks.length ||
      old.fps != fps;
}
