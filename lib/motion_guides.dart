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
    int? at,
    int? begin,
    int? end,
    GuideStyle? style,
    bool? visible,
    double? opacity,
  }) => GuideTake(
    samples: samples,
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
  int? cursor, previewSample;
  int? _pointer;
  int _at = 0, _color = 0;
  List<GuideSample>? _samples;
  bool get recording => _samples != null;
  bool get full => (_samples?.length ?? 0) >= limit;
  double speed = 1;
  int get elapsed => (cursor ?? _at) - _at;
  void begin(int us, int color) {
    _at = us;
    _color = color;
    _samples = [];
    _pointer = null;
    seek(us);
  }

  void seek(int? us) {
    previewSample = null;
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
    if (start || samples.isEmpty || samples.last.point != point) {
      samples.add((us: elapsed, point: point, start: start));
      notifyListeners();
    }
    if (end) _pointer = null;
  }

  GuideTake? finish() {
    final samples = _samples;
    final duration = elapsed.clamp(1, maxUs);
    _samples = null;
    _pointer = null;
    if (samples == null || samples.isEmpty) return null;
    return GuideTake(
      samples: List.unmodifiable(samples),
      duration: duration,
      at: _at,
      begin: 0,
      end: duration,
      color: _color,
    );
  }

  void reset() {
    _samples = null;
    _pointer = null;
    editing = draft = null;
    cursor = previewSample = null;
    speed = 1;
  }

  void paint(Canvas canvas, int now, double scale) {
    final time = previewSample ?? cursor ?? now;
    for (final take in _takes) {
      (take == editing ? draft ?? take : take).paint(canvas, time, scale);
    }
    final samples = _samples;
    if (samples != null && samples.isNotEmpty) {
      GuideTake(
        samples: samples,
        duration: elapsed + 1,
        at: _at,
        begin: 0,
        end: elapsed + 1,
        color: _color,
      ).paint(canvas, time, scale);
    }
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

  /// Split existing holds with shared, copy-on-write artwork. Never remove a
  /// drawing, reset the project fps, or bake the reference marks into export.
  bool makeGuideFrames(GuideTake take, int rate) {
    final ticks = guideTicks(take, rate);
    final video = videoEdit;
    final media = video != null;
    if (!media && !_hasUntimedSequence) return false;
    final previous = List.of(_frames);
    final selected = selectedFrame, cursor = videoPositionUs;
    final starts = <int, _Frame>{};
    for (var i = 0; i < frameCount; i++) {
      starts[media ? frameSourceTimeUs(i) ?? 0 : tickAtFrame(i)] = _frames[i];
    }
    final times = <int>{...starts.keys};
    final count = ticks.length - 1;
    final startTime = media ? take.at : ticks.first;
    final last = media ? math.min(video.durationUs, take.until) : ticks.last;
    if (last <= startTime) return false;
    for (var i = 0; i < count; i++) {
      final time = media ? take.at + take.length * i ~/ count : ticks[i];
      if (time < last) times.add(time);
    }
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
    var references = 0;
    for (var i = 0; i < ordered.length; i++) {
      final t = ordered[i];
      final boundary = i + 1 < ordered.length
          ? ordered[i + 1]
          : (media ? last : math.max(last, totalTicks));
      final existing = starts[t];
      final source = media
          ? drawingFrameAtUs(t)
          : (t < totalTicks ? frameAtPlaybackTick(t) : -1);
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
    if (next.length == previous.length && changed.isEmpty) return false;
    cancel();
    final target = ordered.indexOf(startTime);
    if (target < 0) return false;
    var applied = false;
    void swap() {
      _touchDisplay();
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

    swap();
    _remember(Sketch._sharedCelHistoryWeight(copies.values) + 1, swap);
    return true;
  }
}
