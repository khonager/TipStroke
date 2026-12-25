part of 'sketch.dart';

enum GuideStyle { point, trail, ink }

typedef GuideSample = ({int us, Offset point, bool start});

/// The source samples never change when trimming or moving a take.
class GuideTake {
  const GuideTake({
    required this.samples,
    required this.duration,
    required this.at,
    required this.begin,
    required this.end,
    required this.color,
    this.style = GuideStyle.trail,
    this.visible = true,
    this.opacity = .85,
  });

  final List<GuideSample> samples;
  final int duration, at, begin, end, color;
  final GuideStyle style;
  final bool visible;
  final double opacity;
  int get length => end - begin;
  int get until => at + length;

  GuideTake edit({
    List<GuideSample>? samples,
    int? at,
    int? begin,
    int? end,
    GuideStyle? style,
    bool? visible,
    double? opacity,
  }) => GuideTake(
    samples: samples ?? this.samples,
    duration: duration,
    at: at ?? this.at,
    begin: begin ?? this.begin,
    end: end ?? this.end,
    color: color,
    style: style ?? this.style,
    visible: visible ?? this.visible,
    opacity: opacity ?? this.opacity,
  );

  Map<String, dynamic> get json => {
    'duration': duration,
    'at': at,
    'begin': begin,
    'end': end,
    'color': color,
    'style': style.name,
    'visible': visible,
    'opacity': opacity,
    'samples': [
      for (final s in samples) [s.us, s.point.dx, s.point.dy, s.start],
    ],
  };

  factory GuideTake.read(Map<String, dynamic> data) {
    final raw = data['samples'] as List;
    final duration = data['duration'] as int;
    final samples = <GuideSample>[];
    if (raw.isEmpty ||
        raw.length > MotionGuides.limit ||
        duration <= 0 ||
        duration > MotionGuides.maxUs) {
      throw const FormatException('Invalid motion recording');
    }
    for (final item in raw) {
      final s = item as List;
      final us = s[0] as int;
      final point = Offset((s[1] as num).toDouble(), (s[2] as num).toDouble());
      if (!point.isFinite ||
          us < (samples.lastOrNull?.us ?? 0) ||
          us > duration) {
        throw const FormatException('Invalid guide sample');
      }
      samples.add((us: us, point: point, start: s[3] as bool));
    }
    final take = GuideTake(
      samples: List.unmodifiable(samples),
      duration: duration,
      at: data['at'] as int,
      begin: data['begin'] as int,
      end: data['end'] as int,
      color: data['color'] as int,
      style: GuideStyle.values.byName(data['style'] as String),
      visible: data['visible'] as bool,
      opacity: (data['opacity'] as num).toDouble(),
    );
    if (take.at < 0 ||
        take.until > maxVideoUs ||
        take.begin < 0 ||
        take.end > duration ||
        take.length <= 0 ||
        !take.opacity.isFinite ||
        take.opacity < 0 ||
        take.opacity > 1) {
      throw const FormatException('Invalid guide trim');
    }
    return take;
  }

  int _after(int us) {
    var low = 0, high = samples.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (samples[mid].us <= us) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  Offset? position(int time) {
    if (time < at || time >= until) return null;
    final t = begin + time - at;
    final i = _after(t);
    if (i == 0) return null;
    final a = samples[i - 1];
    if (i == samples.length || samples[i].start) return a.point;
    final b = samples[i];
    return Offset.lerp(a.point, b.point, (t - a.us) / (b.us - a.us));
  }

  /// Two symmetric passes reduce hand jitter without dragging the guide
  /// behind the pen. Weight by time to preserve uniform velocity even when
  /// the OS delivers uneven batches. Never average across a pen lift.
  GuideTake smooth() {
    var points = samples;
    for (var pass = 0; pass < 2; pass++) {
      final result = points.toList();
      for (var i = 1; i < points.length - 1; i++) {
        final a = points[i - 1], b = points[i], c = points[i + 1];
        if (b.start || c.start || c.us == a.us) continue;
        final line = Offset.lerp(
          a.point,
          c.point,
          (b.us - a.us) / (c.us - a.us),
        )!;
        result[i] = (
          us: b.us,
          point: Offset.lerp(b.point, line, .5)!,
          start: false,
        );
      }
      points = result;
    }
    return edit(samples: List.unmodifiable(points));
  }

  /// Show the spacing between successive drawings when checking a take.
  /// A pen lift breaks the path, even if it falls between drawing times.
  void paintSpacing(Canvas canvas, List<int> times, double scale) {
    if (!visible || opacity == 0) return;
    final pen = Paint()
      ..color = Color(color).withValues(alpha: opacity * .55)
      ..strokeWidth = 1.5 / scale
      ..style = PaintingStyle.stroke;
    final path = Path();
    var connected = false;
    final first = position(at);
    if (first != null) {
      path.moveTo(first.dx, first.dy);
      connected = true;
    }
    for (
      var i = _after(begin);
      i < samples.length && samples[i].us < end;
      i++
    ) {
      final s = samples[i];
      if (!connected || s.start) {
        canvas.drawCircle(s.point, 2 / scale, pen);
        path.moveTo(s.point.dx, s.point.dy);
      } else {
        path.lineTo(s.point.dx, s.point.dy);
      }
      connected = true;
    }
    final last = position(until - 1);
    if (connected && last != null) path.lineTo(last.dx, last.dy);
    canvas.drawPath(path, pen);
    pen.style = PaintingStyle.fill;
    for (final time in times) {
      final p = position(time);
      if (p == null) continue;
      canvas.drawCircle(
        p,
        3.5 / scale,
        pen..color = const Color(0xff242529).withValues(alpha: opacity),
      );
      canvas.drawCircle(
        p,
        2.5 / scale,
        pen..color = Color(color).withValues(alpha: opacity),
      );
    }
  }

  void paint(Canvas canvas, int time, double scale) {
    if (!visible || opacity == 0) return;
    final point = position(time);
    if (point == null) return;
    final t = begin + time - at;
    final paint = Paint()
      ..color = Color(color).withValues(alpha: opacity)
      ..strokeWidth = 3 / scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (style != GuideStyle.point) {
      final from = style == GuideStyle.ink
          ? begin
          : math.max(begin, t - 250000);
      final path = Path();
      final first = position(at + from - begin);
      if (first != null) path.moveTo(first.dx, first.dy);
      for (
        var i = _after(from - 1);
        i < samples.length && samples[i].us <= t;
        i++
      ) {
        final s = samples[i];
        if (s.start) {
          path.moveTo(s.point.dx, s.point.dy);
          canvas.drawCircle(s.point, 1.5 / scale, paint);
        } else {
          path.lineTo(s.point.dx, s.point.dy);
        }
      }
      path.lineTo(point.dx, point.dy);
      canvas.drawPath(path, paint..style = PaintingStyle.stroke);
    }
    canvas.drawCircle(point, 5 / scale, paint..style = PaintingStyle.fill);
    canvas.drawCircle(
      point,
      5 / scale,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3 / scale
        ..color = Color(0xff202126).withValues(alpha: opacity),
    );
  }
}

/// Transient input and preview clock. Only committed takes go into the project.
class MotionGuides extends ChangeNotifier {
  static const limit = 20000, maxUs = 120000000;
  List<GuideTake> _takes = const [];
  List<GuideTake> get takes => _takes;
  GuideTake? draft, editing;
  MotionSelection? subject;
  GestureTake? gesture;
  GuideTake? following;
  void _refresh() => notifyListeners();

  void clearSubject() {
    gesture?._clearInk();
    gesture = null;
    subject?.dispose();
    subject = null;
    following = null;
  }

  bool _muted = false;
  bool get muted => _muted;

  void mute(bool value) {
    if (_muted == value) return;
    _muted = value;
    notifyListeners();
  }

  int? cursor, previewSample;
  GuideTake? spacingTake;
  List<int> spacingTimes = const [];
  int? _pointer;
  int _at = 0, _color = 0;
  List<GuideSample>? _samples;
  bool get recording => _samples != null || gesture?.recording == true;
  bool get full => (_samples?.length ?? 0) >= limit;
  double speed = 1;
  int gestureClock = 0;
  int get elapsed => gesture != null ? gestureClock : (cursor ?? _at) - _at;
  void begin(int us, int color) {
    _at = us;
    _color = color;
    _samples = [];
    _pointer = null;
    seek(us);
  }

  void seek(int? us) {
    previewSample = null;
    spacingTake = null;
    spacingTimes = const [];
    cursor = us;
    notifyListeners();
  }

  void contact(
    int pointer,
    Offset point, {
    bool start = false,
    bool end = false,
  }) {
    final samples = _samples;
    if (samples == null || !point.isFinite || full) return;
    if (start && _pointer == null) _pointer = pointer;
    if (_pointer != pointer) return;
    if (start ||
        samples.isEmpty ||
        samples.last.point != point ||
        (end && samples.last.us != elapsed)) {
      samples.add((us: elapsed, point: point, start: start));
      notifyListeners();
    }
    if (end) _pointer = null;
  }

  GuideTake? finish({bool trimIdle = false, bool syncVideo = false}) {
    final samples = _samples;
    final duration = elapsed.clamp(1, maxUs);
    _samples = null;
    _pointer = null;
    if (samples == null || samples.isEmpty) return null;
    // Keep the entire source so the trim handles can restore a pause.
    // Leave a short hold for a tap and preserve the original video sync.
    final first = trimIdle ? math.min(samples.first.us, duration - 1) : 0;
    final last = trimIdle
        ? math.min(duration, math.max(first + 166667, samples.last.us))
        : duration;
    return GuideTake(
      samples: List.unmodifiable(samples),
      duration: duration,
      at: syncVideo ? _at + first : _at,
      begin: first,
      end: last,
      color: _color,
    );
  }

  void reset() {
    clearSubject();
    _muted = false;
    _samples = null;
    _pointer = null;
    editing = draft = null;
    cursor = previewSample = null;
    spacingTake = null;
    spacingTimes = const [];
    speed = 1;
  }

  void paint(Canvas canvas, int now, double scale) {
    if (_muted) return;
    final time = previewSample ?? cursor ?? now;
    final samples = _samples;
    final live = samples == null || samples.isEmpty
        ? null
        : GuideTake(
            samples: samples,
            duration: elapsed + 1,
            at: _at,
            begin: 0,
            end: elapsed + 1,
            color: _color,
          );
    subject?._paint(canvas, recording ? live : following, time);
    for (final take in _takes) {
      if (take == editing && recording) continue;
      final shown = take == editing ? draft ?? take : take;
      if (shown == spacingTake) shown.paintSpacing(canvas, spacingTimes, scale);
      if (subject == null || shown != following || recording) {
        shown.paint(canvas, time, scale);
      }
    }
    if (subject == null) live?.paint(canvas, time, scale);
  }
}

extension GuideTimeline on Sketch {
  int get guideTime => videoEdit != null
      ? videoPositionUs
      : tickAtFrame(selectedFrame) * 1000000 ~/ fps;

  void changeGuide(GuideTake? original, GuideTake? next) {
    final takes = guides.takes.toList();
    if (original == null) {
      if (next == null) return;
      takes.add(next);
    } else {
      final i = takes.indexOf(original);
      if (i < 0) return;
      if (next == null) {
        takes.removeAt(i);
      } else {
        takes[i] = next;
      }
    }
    _replaceGuides(takes, (next ?? original)!.samples.length);
  }

  void splitGuide(GuideTake take, int time) {
    final index = guides.takes.indexOf(take);
    if (index < 0 || time <= take.at || time >= take.until) return;
    final cut = take.begin + time - take.at;
    final takes = guides.takes.toList()
      ..replaceRange(index, index + 1, [
        take.edit(end: cut),
        take.edit(begin: cut, at: time),
      ]);
    _replaceGuides(takes, take.samples.length);
  }

  void _replaceGuides(List<GuideTake> takes, int samples) {
    var other = List<GuideTake>.unmodifiable(takes);
    void swap() {
      final previous = guides._takes;
      guides._takes = other;
      other = previous;
      guides.editing = guides.draft = null;
      guides.seek(guides.cursor);
    }

    swap();
    _remember(1 + samples * 40 ~/ 65536, swap);
  }

  /// Quantize boundaries, not the recording. Keep the project's playback rate.
  int guideCount(GuideTake take, int rate) =>
      math.max(1, (take.length * rate.clamp(1, fps) / 1000000).round());

  List<int> guideTicks(GuideTake take, int rate) {
    final start = (take.at * fps + 999999) ~/ 1000000;
    final end = start + math.max(1, (take.length * fps / 1000000).round());
    final count = guideCount(take, rate);
    return [
      for (var i = 0; i <= count; i++)
        start + ((end - start) * i / count).round(),
    ];
  }

  // Ordinary projects use ticks, video projects use absolute microseconds.
  // Preview and generation must make exactly the same rounding decisions.
  ({List<int> starts, int end}) _guideRange(GuideTake take, int rate) {
    final video = videoEdit;
    if (video == null) {
      final starts = guideTicks(take, rate);
      final end = starts.removeLast();
      return (starts: starts, end: end);
    }
    final count = guideCount(take, rate);
    final end = math.min(take.until, video.durationUs);
    final starts = <int>[];
    for (var i = 0; i < count; i++) {
      final us = take.at + take.length * i ~/ count;
      if (us >= end) break;
      starts.add(us);
    }
    return (starts: starts, end: end);
  }

  /// Include artwork already inside the cut, excluding the boundary that
  /// resumes the old hold after it.
  List<int> guideDrawingTimes(GuideTake take, int rate) {
    final range = _guideRange(take, rate);
    if (range.starts.isEmpty) return const [];
    final times = range.starts.toSet();
    for (var i = 0; i < frameCount; i++) {
      final t = videoEdit == null ? tickAtFrame(i) : frameSourceTimeUs(i) ?? 0;
      if (t >= range.starts.first && t < range.end) times.add(t);
    }
    final sorted = times.toList()..sort();
    return videoEdit == null
        ? [for (final tick in sorted) tick * 1000000 ~/ fps]
        : sorted;
  }

  /// Split existing holds with shared, copy-on-write artwork. Guide spacing
  /// preserves project FPS. A reviewed take can explicitly set it in the same edit.
  bool makeGuideFrames(GuideTake take, int rate) =>
      _makeGuideFrames(take, rate);

  bool _makeGuideFrames(
    GuideTake? take,
    int rate, {
    int? outputCount,
    MotionSelection? subject,
    Map<int, Map<int, Uint32List>>? motion,
  }) {
    final firstTick = tickAtFrame(selectedFrame);
    final range = outputCount == null
        ? _guideRange(take!, rate)
        : (
            starts: List.generate(outputCount, (i) => firstTick + i),
            end: firstTick + outputCount,
          );
    var otherFps = outputCount == null ? fps : rate;
    if (range.starts.isEmpty) return false;
    final video = videoEdit;
    final media = video != null;
    if (!media && !_hasUntimedSequence) return false;
    final previous = List.of(_frames);
    final selected = selectedFrame, cursor = videoPositionUs;
    final starts = <int, _Frame>{};
    for (var i = 0; i < frameCount; i++) {
      starts[media ? frameSourceTimeUs(i) ?? 0 : tickAtFrame(i)] = _frames[i];
    }
    final times = <int>{...starts.keys, ...range.starts};
    final startTime = range.starts.first, last = range.end;
    // A guide ending inside a held drawing must not shorten that drawing
    // or let the last new drawing run past the trimmed guide.
    if (media && last < video.durationUs && drawingFrameAtUs(last) >= 0) {
      times.add(last);
    }
    if (!media && last < totalTicks) times.add(last);
    if (!media) {
      final finish = math.max(totalTicks, last);
      // Break very long gaps into legal holds without filling every tick.
      final sorted = [...times, finish]..sort();
      for (var i = 1; i < sorted.length; i++) {
        for (var t = sorted[i - 1] + 600; t < sorted[i]; t += 600) {
          times.add(t);
        }
      }
    }
    if (times.length > 10000 || starts.length != previous.length) return false;
    final ordered = times.toList()..sort();
    final next = <_Frame>[];
    final ids = previous.map((f) => f.id).toSet();
    final copies = <(_Layer, String), Map<int, Uint32List>>{};
    final poses = <(_Layer, String), PhotoLayer>{};
    final changed = <_Frame, (int, int?)>{};
    final budget = undoBudgetTiles * Sketch.tilePixels * 4;
    final priorLayer = _layers[_active];
    final sourceLayer = subject?.layer;
    final originalGuides = guides.takes;
    final hidden = subject == null
        ? originalGuides
        : List<GuideTake>.unmodifiable([
            for (final g in originalGuides)
              g == take ? g.edit(visible: false) : g,
          ]);
    final moving = motion == null
        ? null
        : (_Layer(
              name: subject == null
                  ? 'Stroke reveal'
                  : 'Motion · ${subject.layer.name}',
            )
            ..id = Sketch._unusedLayerId(_layers)
            ..group = priorLayer.group
            ..opacity = priorLayer.opacity
            ..blendMode = priorLayer.blendMode);
    final cuts = <String, _TileState>{};
    var references = 0;
    for (var i = 0; i < ordered.length; i++) {
      final t = ordered[i];
      final boundary = i + 1 < ordered.length
          ? ordered[i + 1]
          : (media ? last : math.max(last, totalTicks));
      final existing = starts[t];
      final source = media
          ? drawingFrameAtUs(t)
          : (t < totalTicks
                ? frameAtPlaybackTick(t)
                : outputCount == null
                ? -1
                : frameCount - 1);
      late final _Frame frame;
      if (existing != null) {
        frame = existing;
      } else {
        String id;
        do {
          id = 'frame-${++_frameSerial}';
        } while (!ids.add(id));
        frame = _Frame(id);
        if (media) frame.sourceTimeUs = t;
        if (source >= 0) {
          final prior = frameId(source);
          for (final layer in _layers) {
            if (layer.backgroundTiles != null) continue;
            final tiles = layer.cels[prior];
            if (tiles != null && tiles.isNotEmpty) {
              references += tiles.length;
              if (references * Sketch._tileReferenceBytes > budget)
                return false;
              copies[(layer, id)] = CelTiles.snapshotOf(tiles);
            }
            final pose = layer.photoPoses[prior];
            if (pose != null) poses[(layer, id)] = pose;
          }
        }
      }
      if (moving != null && t >= startTime && t < last) {
        final time = outputCount != null
            ? t - firstTick
            : media
            ? t
            : t * 1000000 ~/ fps;
        final cel = motion![time];
        if (cel == null) return false;
        if (cel.isNotEmpty) moving.cels[frame.id] = cel;
        // Only lift the original from its own cel and any pieces of its
        // hold split by this edit. Other drawings may have unrelated paint.
        if (subject != null &&
            source >= 0 &&
            frameId(source) == subject.frame) {
          cuts[frame.id] = Map.of(subject.pixels.remaining);
        }
      }
      next.add(frame);
      if (!media) {
        final hold = boundary - t;
        if (hold != frame.exposure) changed[frame] = (hold, null);
      } else if (existing == null || (t >= startTime && t < last)) {
        final duration = t == last && source >= 0
            ? (frameSourceTimeUs(source) ?? 0) +
                  (frameDurationUs(source) ??
                      frameExposure(source) * 1000000 ~/ fps) -
                  t
            : math.min(boundary, last) - t;
        if (duration > 0 && duration != frame.durationUs)
          changed[frame] = (frame.exposure, duration);
      }
    }
    if (moving == null && next.length == previous.length && changed.isEmpty)
      return false;
    cancel();
    final target = ordered.indexOf(startTime);
    if (target < 0) return false;
    var applied = false;
    void cut() {
      for (final entry in cuts.entries) {
        _swapTileMap(sourceLayer!.cels[entry.key]!, entry.value);
      }
    }

    void swap() {
      final oldFps = _fps;
      _fps = otherFps;
      otherFps = oldFps;
      _touchDisplay();
      if (applied && moving != null) {
        cut();
        _layers.remove(moving);
        _active = _layers.indexOf(priorLayer);
      }
      if (_onionPreview) _invalidateNeighbors();
      for (final f in changed.keys) {
        final old = (f.exposure, f.durationUs);
        f.exposure = changed[f]!.$1;
        f.durationUs = changed[f]!.$2;
        changed[f] = old;
      }
      copies.forEach((key, tiles) {
        if (applied) {
          key.$1.cels.remove(key.$2);
        } else {
          key.$1.cels[key.$2] = tiles;
        }
      });
      poses.forEach((key, pose) {
        if (applied) {
          key.$1.photoPoses.remove(key.$2);
        } else {
          key.$1.photoPoses[key.$2] = pose;
        }
      });
      if (moving != null) {
        guides._takes = applied ? originalGuides : hidden;
        _additionalLayers.clear();
        if (!applied) {
          cut();
          _active = _layers.indexOf(priorLayer) + 1;
          _layers.insert(_active, moving);
        }
        region = null;
      }
      _frames
        ..clear()
        ..addAll(applied ? previous : next);
      _frameEndTicks = null;
      _mediaCoverage = null;
      _selectedFrame = applied ? selected : target;
      for (final layer in _layers) {
        layer.frameId = frameId(_selectedFrame);
      }
      if (media) {
        if (applied) {
          _videoEdit = video;
        } else {
          _updateDrawingEnd();
        }
        _videoPositionUs = applied ? cursor : startTime;
        _syncVideoCel();
      }
      if (_onionPreview) _invalidateNeighbors();
      _touchDisplay();
      applied = !applied;
    }

    final selection = region;
    swap();
    _remember(
      Sketch._sharedCelHistoryWeight(copies.values) +
          1 +
          (moving == null
              ? 0
              : _retainedCelWeight(moving.cels.values) +
                    (subject?.pixels.picked.length ?? 0)),
      swap,
      selectedBefore: moving == null ? null : selection,
    );
    return true;
  }
}
