part of 'sketch.dart';

enum GestureMode { move, stretch, rotate, ink }

/// Temporary input in document coordinates. No frame or guide owns this data.
class GestureTake {
  GestureTake._(this.doc, this.mode)
    : layer = doc._layers[doc._active],
      revision = doc.artworkRevision,
      frame = doc.frameId(doc.selectedFrame),
      mask = doc.region,
      subject = doc.guides.subject {
    if (subject != null)
      pose = PixelTransform(center: subject!.region.bounds.center);
  }

  static const maxFrames = 240;
  final Sketch doc;
  final _Layer layer;
  final MotionSelection? subject;
  final PixelSelection? mask;
  final String frame;
  final int revision;
  GestureMode mode;
  bool recording = true;
  PixelTransform? pose;
  final _poses = <PixelTransform>[];
  final _points = <RevealPoint>[];
  int? _pointer, _epoch;
  late Offset _down;
  late PixelTransform _initial;
  double _angle = 0;
  bool get full =>
      _points.length >= MotionGuides.limit ||
      duration >= MotionGuides.maxUs ||
      overflow;
  bool overflow = false;
  bool get empty => _points.isEmpty;
  int get duration => empty ? 0 : _points.last.micros;
  bool get valid =>
      doc.guides.gesture == this &&
      doc.artworkRevision == revision &&
      doc.frameId(doc.selectedFrame) == frame &&
      doc._layers[doc._active] == layer &&
      identical(doc.region, mask) &&
      (subject?.current ?? doc.canTakeInk);

  void contact(
    int id,
    Offset point,
    int micros, {
    bool start = false,
    bool end = false,
    double pressure = 1,
    double tilt = 0,
    double direction = 0,
    double scale = 1,
  }) {
    if (!recording || full || !point.isFinite) return;
    if (start && _pointer == null) {
      if (subject == null && !empty) return;
      _pointer = id;
      _epoch ??= micros;
      _down = point;
      if (pose != null) {
        _initial = pose!;
        _angle = (point - _initial.center - _initial.offset).direction;
      } else {
        _canvasScale = scale;
      }
    }
    if (_pointer != id) return;
    var us = (micros - _epoch!).clamp(duration, MotionGuides.maxUs);
    if (end) _pointer = null;
    final previous = empty ? null : _points.last;
    if (previous != null &&
        previous.point == point &&
        previous.micros == us &&
        !start)
      return;
    // Some hosts coalesce contacts under a single clock tick.
    if (previous != null && us == previous.micros) us++;
    _points.add((
      point: point,
      micros: us,
      pressure: end && previous != null ? previous.pressure : pressure,
      tilt: tilt,
      direction: direction,
      speed: previous == null || us == previous.micros
          ? 0.0
          : (point - previous.point).distance *
                1000000 /
                (us - previous.micros),
    ));
    if (subject == null) {
      _previewInk(us);
    } else {
      final p = _initial;
      final delta = point - _down;
      var offset = p.offset, sx = p.scaleX, sy = p.scaleY, degrees = p.degrees;
      switch (mode) {
        case GestureMode.move:
          offset += delta;
        case GestureMode.stretch:
          // Drag up to stretch, keeping the character's feet planted.
          final bounds = subject!.region.bounds;
          sx = (sx + (delta.dx * p.cs + delta.dy * p.sn) / bounds.width).clamp(
            .05,
            8.0,
          );
          sy = (sy + (delta.dx * p.sn - delta.dy * p.cs) / bounds.height).clamp(
            .05,
            8.0,
          );
          offset += Offset(-p.sn, p.cs) * ((p.scaleY - sy) * bounds.height / 2);
        case GestureMode.rotate:
          final angle = (point - p.center - p.offset).direction;
          degrees =
              pose!.degrees +
              math.atan2(math.sin(angle - _angle), math.cos(angle - _angle)) *
                  180 /
                  math.pi;
          _angle = angle;
        case GestureMode.ink:
          return;
      }
      pose = PixelTransform(
        center: p.center,
        offset: offset,
        scaleX: sx,
        scaleY: sy,
        degrees: degrees,
      );
      _poses.add(pose!);
    }
    doc.guides._refresh();
  }

  int _index(int us) {
    var lo = 0, hi = _points.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_points[mid].micros <= us) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return math.max(0, lo - 1);
  }

  PixelTransform at(int us) {
    if (us >= duration) return _poses.last;
    if (us <= 0) return _poses.first;
    final i = _index(us);
    final a = _poses[i], b = _poses[i + 1];
    final t =
        (us - _points[i].micros) / (_points[i + 1].micros - _points[i].micros);
    return PixelTransform(
      center: a.center,
      offset: Offset.lerp(a.offset, b.offset, t)!,
      scaleX: lerpDouble(a.scaleX, b.scaleX, t)!,
      scaleY: lerpDouble(a.scaleY, b.scaleY, t)!,
      degrees: lerpDouble(a.degrees, b.degrees, t)!,
    );
  }

  void seek(int us) {
    if (empty || recording) return;
    if (subject != null) {
      pose = at(us);
    } else {
      _previewInk(us);
    }
    doc.guides._refresh();
  }

  double _canvasScale = 1;
  Sketch? _ink;
  int _cursor = 0;
  late final _brush = doc._revealBrush();
  int _lastUs = -1;
  int _segmentStep = 0;
  void _clearInk() {
    if (subject != null) return;
    for (final key in _ink?._layers.first.existingTiles.keys ?? const <int>[]) {
      doc._touch(key, appearanceOnly: true);
    }
    _ink = null;
    _cursor = _segmentStep = 0;
    _lastUs = -1;
  }

  // Interpolate gaps in sparse tablet input at fixed source times, independent
  // of the preview refresh rate and requested output frame count.
  Map<int, Uint32List> _advance(int us) {
    if (us < _lastUs) _clearInk();
    final ink = _ink ??= _brush._revealBrush();
    if (_cursor > 0) ink._before = {};
    while (_cursor < _points.length) {
      final p = _points[_cursor];
      ink.strokeSpeed = p.speed;
      if (_cursor == 0) {
        ink.start(
          p.point,
          p.pressure,
          p.tilt,
          p.direction,
          canvasScale: _canvasScale,
        );
      } else {
        final prior = _points[_cursor - 1];
        final span = p.micros - prior.micros;
        final steps = ((p.point - prior.point).distance.ceil()).clamp(
          1,
          (span / 8333).ceil().clamp(1, 240),
        );
        final t = (_segmentStep + 1) / steps;
        if (prior.micros + (span * t).round() > us) break;
        ink.extend(
          Offset.lerp(prior.point, p.point, t)!,
          lerpDouble(prior.pressure, p.pressure, t)!,
          p.tilt,
          p.direction,
        );
        if (ink._layers.first.tiles.length > 256) {
          overflow = true;
          break;
        }
        if (++_segmentStep < steps) continue;
        _segmentStep = 0;
      }
      _cursor++;
    }
    if (!recording && _cursor == _points.length && _lastUs != duration) {
      ink._finishPendingMark();
      ink._closeBubble();
    }
    _lastUs = us;
    return ink._layers.first.tiles;
  }

  void _previewInk(int us) {
    if (us == _lastUs) return;
    _advance(us);
    for (final key in _ink!._before?.keys ?? const <int>[]) {
      doc._touch(key, appearanceOnly: true);
    }
  }

  // Blend only tiles requested by the screen compositor, never by export.
  Uint32List? _inkTile(int key) {
    final paint = _ink?._layers.first.existingTiles[key];
    final base = layer.existingTiles[key];
    if (paint == null) return base;
    if (base == null) return paint;
    final result = Uint32List(Sketch.tilePixels);
    for (var i = 0; i < result.length; i++) {
      result[i] = Sketch.blend(base[i], paint[i], 1);
    }
    return result;
  }

  Future<bool> apply(int frames, int fps) async {
    if (!valid ||
        empty ||
        recording ||
        overflow ||
        frames < 2 ||
        frames > maxFrames ||
        fps < 1 ||
        fps > 60)
      return false;
    final cels = <int, Map<int, Uint32List>>{};
    final budget = AnimationCelBudget();
    final clock = Stopwatch()..start();
    var bytes = 0;
    (Offset, double, double, double)? previous;
    _clearInk();
    for (var i = 0; i < frames; i++) {
      final us = duration * i ~/ (frames - 1);
      final sample = subject == null ? null : at(us);
      if (sample != null) {
        final key = (
          sample.offset,
          sample.scaleX,
          sample.scaleY,
          sample.degrees,
        );
        if (previous == key) {
          cels[i] = CelTiles.snapshotOf(cels[i - 1]!);
          continue;
        }
        previous = key;
      }
      final raw = sample == null
          ? Map<int, Uint32List>.of(_advance(us))
          : await _render(sample, clock);
      if (!valid || raw == null || overflow) return false;
      final cel = await budget.retain(raw);
      bytes += cel is CelTiles
          ? cel.retainedData.fold<int>(0, (n, d) => n + d.lengthInBytes)
          : cel.length * Sketch.tilePixels * 4;
      if (bytes > 96 * 1024 * 1024) return false;
      cels[i] = cel;
      if (clock.elapsedMilliseconds >= 6) {
        await Future<void>.delayed(Duration.zero);
        clock.reset();
      }
      if (!valid) return false;
    }
    if (cels.values.every((cel) => cel.isEmpty)) return false;
    _clearInk();
    return doc._makeGuideFrames(
      null,
      fps,
      subject: subject,
      motion: cels,
      outputCount: frames,
    );
  }

  Future<Map<int, Uint32List>?> _render(
    PixelTransform p,
    Stopwatch clock,
  ) async {
    final cut = subject!;
    final delta = Offset(
      p.offset.dx.roundToDouble(),
      p.offset.dy.roundToDouble(),
    );
    if (p.translationOnly && cut.pixels.picked.length <= 64)
      return cut._translate(delta);
    final area = p.footprint(cut.region.bounds).intersect(doc._canvasRect);
    if (area.isEmpty) return {};
    if (area.width * area.height > 16000000) return null;
    final out = <int, Uint32List>{};
    const side = Sketch.tileSize;
    for (var y = area.top.floor(); y < area.bottom.ceil(); y++) {
      for (var x = area.left.floor(); x < area.right.ceil(); x++) {
        final src = p.inverseAffine(Offset(x + .5, y + .5));
        final u = src.dx.floor(), v = src.dy.floor();
        if (u < 0 || v < 0 || u >= doc.width || v >= doc.height) continue;
        final color =
            cut.pixels.picked[v ~/ side * Sketch._stride +
                u ~/ side]?[v % side * side + u % side];
        if (color == null || color == 0) continue;
        final key = y ~/ side * Sketch._stride + x ~/ side;
        (out[key] ??= Uint32List(
          Sketch.tilePixels,
        ))[y % side * side + x % side] = color;
      }
      if (out.length > 512) return null;
      if (clock.elapsedMilliseconds >= 6) {
        await Future<void>.delayed(Duration.zero);
        clock.reset();
        if (!valid) return null;
      }
    }
    return out;
  }
}

extension GestureRecording on Sketch {
  bool get canTakeInk =>
      videoEdit == null &&
      _hasUntimedSequence &&
      canRecordStrokeReveal &&
      selectedLayerCount == 1 &&
      layerCount < Sketch.maxLayers &&
      !hasFloatingMove &&
      (tool == DrawingTool.pencil || tool == DrawingTool.pen) &&
      !_layers[_active].alphaLocked &&
      !_layers[_active].reference &&
      !aids.paintInside;

  GestureTake? beginTake({bool ink = false}) {
    if (videoEdit != null ||
        !_hasUntimedSequence ||
        guides.recording ||
        liveRecording ||
        (ink
            ? !canTakeInk || guides.subject != null
            : guides.subject?.current != true))
      return null;
    cancelReveal();
    guides.following = null;
    guides.gesture?._clearInk();
    return guides.gesture = GestureTake._(
      this,
      ink ? GestureMode.ink : GestureMode.move,
    );
  }
}
