part of 'sketch.dart';

typedef _Appearance = ({double width, double opacity, int color, double light});

class _Gesture {
  _Gesture(Sketch doc, this.layer)
    : colorSeed = doc._colorSeed,
      frame = layer.frameId,
      tool = doc.tool,
      nib = doc.nib,
      pixel = doc.tool == DrawingTool.pen ? doc.pixelTip : null,
      brush = doc.activeBrush?.package(),
      textureBytes =
          (doc.activeBrush?.mask?.length ?? 0) +
          (doc.activeBrush?.shapePixels?.length ?? 0) +
          (doc.activeBrush?.secondary?.mask?.length ?? 0) +
          (doc.activeBrush?.secondary?.shapePixels?.length ?? 0),
      name =
          doc.activePixelTip?.label ??
          doc.activeBrush?.name ??
          (doc.tool == DrawingTool.pencil ? 'Sketch pencil' : doc.nib.name),
      glass = doc.activeBrush?.glassStroke == true,
      diameter = doc._strokeDiameter,
      appearance = (
        width: doc._strokeDiameter,
        opacity: doc.tipOpacity,
        color: doc.color,
        light: 0.0,
      );

  final int colorSeed;
  final _Layer layer;
  final String frame;
  final DrawingTool tool;
  final InkNib nib;
  final PixelTip? pixel;
  final Map<String, dynamic>? brush;
  final String name;
  final int textureBytes;
  final bool glass;
  final double diameter;
  final clock = Stopwatch()..start();
  // Keep the original double precision without retaining a record and
  // an Offset per stylus event. Grow in small blocks without recopying.
  static const _block = 32, _fields = 8;
  final _samples = <Float64List>[];
  int length = 0;

  void add(
    Offset point,
    double pressure,
    double tilt,
    double direction,
    double speed,
    double width,
  ) {
    final offset = (length % _block) * _fields;
    if (offset == 0) _samples.add(Float64List(_block * _fields));
    final data = _samples.last;
    data[offset] = point.dx;
    data[offset + 1] = point.dy;
    data[offset + 2] = pressure;
    data[offset + 3] = tilt;
    data[offset + 4] = direction;
    data[offset + 5] = speed;
    data[offset + 6] = clock.elapsedMicroseconds.toDouble();
    data[offset + 7] = width;
    length++;
  }

  double widthAt(int i) => _samples[i ~/ _block][(i % _block) * _fields + 7];

  Iterable<RevealPoint> get points sync* {
    for (var i = 0; i < length; i++) {
      final data = _samples[i ~/ _block];
      final offset = (i % _block) * _fields;
      yield (
        point: Offset(data[offset], data[offset + 1]),
        pressure: data[offset + 2],
        tilt: data[offset + 3],
        direction: data[offset + 4],
        speed: data[offset + 5],
        micros: data[offset + 6].toInt(),
      );
    }
  }

  Object? undoToken;
  late _TileState base;
  late int revision, populatedTiles;
  _Appearance appearance;

  void commit(Sketch doc, _TileState before) {
    clock.stop();
    undoToken = doc.undoToken;
    base = before;
    populatedTiles = before.values.whereType<Uint32List>().length;
    revision = doc.artworkRevision;
  }
}

extension EditableStroke on Sketch {
  // These are usually references into undo. Charge every populated tile
  // anyway, since a later history eviction could leave us as its only owner.
  void _trimStrokes() {
    var samples = 0, tiles = 0, populated = 0, textures = 0;
    for (var i = _strokes.length - 1; i >= 0; i--) {
      final gesture = _strokes[i];
      samples += gesture.length;
      tiles += gesture.base.length;
      populated += gesture.populatedTiles;
      textures += gesture.textureBytes;
      if (_strokes.length - i > 128 ||
          samples > 16384 ||
          tiles > Sketch.historyTileBudget ||
          populated > 64 ||
          textures > 1024 * 1024) {
        // Keep a single large gesture while its originals are in undo.
        _strokes.removeRange(0, math.min(i + 1, _strokes.length - 1));
        break;
      }
    }
  }

  void clearStrokeSession() {
    _previewOwner?.cancel();
    _pendingStroke = null;
    _strokes = [];
  }

  bool get _eligibleLayer {
    final layer = _layers[_active];
    return _live == null &&
        _capture == null &&
        !hasFloatingMove &&
        activeLayerVisible &&
        !layer.locked &&
        !layer.alphaLocked &&
        layer.linkedColor == null &&
        layer.photo == null &&
        !hasReferenceLayer;
  }

  bool get _canCaptureStroke =>
      (tool == DrawingTool.pen || tool == DrawingTool.pencil) &&
      region == null &&
      !aids.paintInside &&
      aids.mirrorCopies == 1 &&
      _eligibleLayer;

  bool _onActiveCel(_Gesture mark) =>
      mark.layer == _layers[_active] &&
      (mark.layer.backgroundTiles != null || mark.frame == mark.layer.frameId);

  int get editableStrokeCount =>
      canEditLastStroke ? _strokes.where(_onActiveCel).length : 0;

  bool get canEditLastStroke =>
      _strokes.lastOrNull?.revision == artworkRevision &&
      _eligibleLayer &&
      _strokes.any(_onActiveCel) &&
      (_before == null || _previewOwner != null);

  LastStrokeEdit? editLastStroke() => canEditLastStroke && _before == null
      ? LastStrokeEdit._(this, _strokes.where(_onActiveCel).toList())
      : null;

  StrokeErase? beginStrokeErase(Offset point, {double canvasScale = 1}) {
    if (region != null || selectedLayerCount != 1 || _capture != null)
      return null;
    final edit = editLastStroke();
    if (edit == null) return null;
    return StrokeErase._(edit, (3 / canvasScale).clamp(1.0, 8.0))
      ..extend(point);
  }
}

// Read through to the pre-gesture image. The normal stroke writer copies a tile
// on its first write. Even on a large canvas no untouched tiles are duplicated.
class _ReplayTiles extends MapBase<int, Uint32List> {
  _ReplayTiles(this.base, this.committed, this.visible);
  final _TileState base, committed;
  final Map<int, Uint32List> visible;
  final _TileState writes = {};

  @override
  Uint32List? operator [](Object? key) {
    if (writes.containsKey(key)) return writes[key];
    if (base.containsKey(key)) return base[key];
    if (committed.containsKey(key)) return committed[key];
    return visible[key];
  }

  @override
  void operator []=(int key, Uint32List value) {
    if (writes.length >= Sketch.historyTileBudget && !writes.containsKey(key)) {
      throw const FormatException('Stroke exceeds the preview budget');
    }
    writes[key] = value;
  }

  @override
  Iterable<int> get keys => {
    ...visible.keys,
    ...committed.keys,
    ...base.keys,
    ...writes.keys,
  }.where((key) => this[key] != null);
  @override
  Uint32List? remove(Object? key) {
    final old = this[key];
    if (key is int) writes[key] = null;
    return old;
  }

  @override
  void clear() {
    for (final key in keys.toList()) {
      remove(key);
    }
  }
}

class LastStrokeEdit {
  LastStrokeEdit._(this._doc, this._history)
    : _session = _doc._strokes,
      _revision = _doc.artworkRevision,
      _index = _history.length - 1 {
    reset();
  }
  final Sketch _doc;
  final List<_Gesture> _history, _session;
  int _index;
  _Gesture get _source => _history[_index];
  int get count => _history.length;
  int get index => _index;
  String label(int i) {
    final stroke = _history[i];
    return '${i + 1} · ${stroke.name} · ${stroke.appearance.width.round()} px';
  }

  int strokeColor(int i) => _history[i].appearance.color;

  bool select(int index) {
    if (!_valid || index < 0 || index >= count || changed) return false;
    restore();
    _index = index;
    reset();
    return true;
  }

  final int _revision;
  int _request = 0;
  bool _closed = false;
  List<_TileState>? _nextBases;
  _Appearance? _shown;
  late double width, opacity, light;
  late int color;
  bool get canRelight => _source.glass;
  double get originalWidth => _source.diameter;
  _Appearance get _values =>
      (width: width, opacity: opacity, color: color, light: light);
  bool get changed => _values != _source.appearance;

  void reset() {
    final start = _source.appearance;
    width = start.width;
    opacity = start.opacity;
    light = start.light;
    color = start.color;
  }

  bool get _valid =>
      !_closed &&
      _doc.canEditLastStroke &&
      _doc.artworkRevision == _revision &&
      identical(_session, _doc._strokes) &&
      _doc._onActiveCel(_source) &&
      (_doc._previewOwner == null || identical(_doc._previewOwner, this));

  void restore() {
    _request++;
    if (_doc._previewOwner == this) _doc.cancel();
    _shown = null;
    _nextBases = null;
  }

  Future<bool> preview({bool hide = false}) =>
      _replay(hide ? {index} : const {});

  Future<bool> _replay(Set<int> omitted) async {
    final hide = omitted.isNotEmpty;
    final request = ++_request;
    final values = _values;
    if (!_valid ||
        !values.width.isFinite ||
        values.width <= 0 ||
        values.width > math.max(originalWidth, Sketch.maxDimension) ||
        !values.light.isFinite ||
        !(values.opacity > 0 && values.opacity <= 1))
      return false;
    if (!hide && _shown == values && _doc._previewOwner == this) return true;
    final layer = _source.layer;
    // The earliest preimage of each affected tile removes exactly the
    // selected stroke and its successors, including any overlapping paint.
    final original = <int, Uint32List?>{};
    for (var i = count - 1; i >= index; i--) {
      original.addAll(_history[i].base);
    }
    final tiles = _ReplayTiles(original, _doc._before ?? const {}, layer.tiles);
    final nextBases = <_TileState>[];
    final slice = Stopwatch()..start();
    var tileCount = 0;
    try {
      for (var i = index; i < count; i++) {
        if (omitted.contains(i)) continue;
        final gesture = _history[i];
        final settings = i == index ? values : gesture.appearance;
        final painter = Sketch(width: _doc.width, height: _doc.height)
          ..tool = gesture.tool
          ..nib = gesture.nib
          ..pixelTip = gesture.pixel
          ..size = settings.width
          ..color = settings.color
          .._lightRotation = settings.light;
        final target = painter._layers.first;
        target.cels[target.frameId] = tiles;
        final brush = gesture.brush;
        if (brush != null)
          painter.libraryBrush = LibraryBrush.fromPackage(brush);
        painter.tipOpacity = settings.opacity;
        final ratio = settings.width / gesture.diameter;
        for (final (index, sample) in gesture.points.indexed) {
          painter.strokeSpeed = sample.speed;
          if (painter._before == null) {
            painter.start(
              sample.point,
              sample.pressure,
              sample.tilt,
              sample.direction,
              colorSeed: gesture.colorSeed,
            );
          } else {
            painter._resizeStroke(gesture.widthAt(index) * ratio);
            painter.extend(
              sample.point,
              sample.pressure,
              sample.tilt,
              sample.direction,
            );
          }
          if (slice.elapsedMilliseconds >= 6) {
            await Future<void>.delayed(Duration.zero);
            if (request != _request || !_valid) return false;
            slice.reset();
          }
        }
        painter._finishPendingMark();
        painter._closeBubble();
        final base = painter._before;
        if (base == null) return false;
        tileCount += base.length;
        if (tileCount > Sketch.historyTileBudget) return false;
        painter._evenPaint?.commit(base, tiles);
        nextBases.add(base);
      }
    } on FormatException {
      return false;
    }
    if (!_valid || (!hide && nextBases.first.isEmpty)) return false;
    final replacement = <int, Uint32List?>{...original, ...tiles.writes};
    if (replacement.length > Sketch.historyTileBudget) return false;
    // Publish atomically using the normal unfinished-stroke transaction.
    // Autosave sees committed pixels, and cancel swaps those exact tiles back.
    if (_doc._previewOwner == this) _doc.cancel();
    _doc._swapTiles(layer, replacement);
    _doc._before = replacement;
    _doc._previewOwner = this;
    _nextBases = nextBases;
    _shown = hide ? null : values;
    return true;
  }

  void cancel() {
    _closed = true;
    _request++;
    if (_doc._previewOwner == this) _doc.cancel();
  }

  bool apply() {
    if (!_valid || _doc._previewOwner != this || _shown != _values || !changed)
      return false;
    return _commit(const {});
  }

  bool _commit(Set<int> omitted) {
    if (!_valid || _doc._previewOwner != this) return false;
    _request++;
    if (!_doc.finish(selectedBefore: _doc.region, selectedAfter: _doc.region))
      return false;
    if (omitted.isEmpty) _source.appearance = _shown!;
    var baseIndex = 0;
    for (var i = index; i < count; i++) {
      if (omitted.contains(i)) continue;
      _history[i].commit(_doc, _nextBases![baseIndex++]);
      // This edit can replace several strokes and is not one pen gesture.
      _history[i].undoToken = null;
    }
    final removed = {for (final i in omitted) _history[i]};
    _session.removeWhere(removed.contains);
    _session.lastOrNull?.revision = _doc.artworkRevision;
    _doc._strokes = _session;
    _doc._trimStrokes();
    _closed = true;
    return true;
  }
}

/// A short-lived guide for revealing the old pixels during a held Undo.
/// No layer, texture, history edit or full gesture survives in the guide.
typedef UndoTrail = ({
  List<Offset> points,
  double length,
  double radius,
  Set<int> tiles,
});

extension UndoTrails on Sketch {
  Map<Object, UndoTrail> undoTrails() {
    final result = <Object, UndoTrail>{};
    if (!canEditLastStroke) return result;
    for (final stroke in _strokes.reversed.take(24)) {
      final token = stroke.undoToken;
      if (token == null ||
          stroke.length < 2 ||
          stroke.base.length > 32 ||
          stroke.diameter > 256)
        continue;
      final points = <Offset>[];
      var length = 0.0;
      final count = math.min(49, stroke.length);
      for (var i = 0; i < count; i++) {
        final index = i * (stroke.length - 1) ~/ (count - 1);
        final data = stroke._samples[index ~/ _Gesture._block];
        final offset = (index % _Gesture._block) * _Gesture._fields;
        final point = Offset(data[offset], data[offset + 1]);
        if (points.isNotEmpty) {
          if (point == points.last) continue;
          length += (point - points.last).distance;
        }
        points.add(point);
      }
      if (points.length < 2 || !length.isFinite) continue;
      result[token] = (
        points: points,
        length: length,
        radius: stroke.diameter * .6 + 2,
        tiles: {
          for (final key in stroke.base.keys)
            key ~/ Sketch._stride * columns + key % Sketch._stride,
        },
      );
    }
    return result;
  }
}

/// One contact. Hit-test the original paint even while previews reveal older
/// strokes, so holding still at a crossing never drills through the stack.
class StrokeErase {
  StrokeErase._(this._edit, this._radius) {
    for (final (i, mark) in _edit._history.indexed) {
      for (final key in mark.base.keys) {
        (_indices[key] ??= []).add(i);
      }
    }
  }

  final LastStrokeEdit _edit;
  final double _radius;
  final _indices = <int, List<int>>{};
  final _hits = <int>{};
  Offset? _last;
  int _shown = 0;
  bool get changed => _hits.isNotEmpty;

  // Opaque ink over the same color can leave no pixel difference at a
  // crossing. Use the saved pen path to break that tie at the contact point.
  bool _crosses(_Gesture mark, int x, int y) {
    final p = Offset(x + .5, y + .5);
    Offset? previous;
    for (final sample in mark.points) {
      final a = previous ?? sample.point;
      final v = sample.point - a;
      final w = p - a;
      final t = v.distanceSquared == 0
          ? 0.0
          : ((v.dx * w.dx + v.dy * w.dy) / v.distanceSquared).clamp(0.0, 1.0);
      if ((w - v * t).distanceSquared <= 1) return true;
      previous = sample.point;
    }
    return false;
  }

  int? _hit(int x, int y, {bool direct = false}) {
    final doc = _edit._doc;
    if (x < 0 || y < 0 || x >= doc.width || y >= doc.height) return null;
    const side = Sketch.tileSize;
    final key = y ~/ side * Sketch._stride + x ~/ side;
    final indices = _indices[key];
    if (indices == null) return null;
    final offset = y % side * side + x % side;
    final saved = doc._before;
    final tile = saved != null && saved.containsKey(key)
        ? saved[key]
        : _edit._source.layer.existingTiles[key];
    final pixel = tile?[offset] ?? 0;
    for (var j = indices.length - 1; j >= 0; j--) {
      final i = indices[j];
      final mark = _edit._history[i];
      if ((mark.base[key]?[offset] ?? 0) != pixel) {
        if (direct && pixel >>> 24 == 255) {
          for (var k = indices.length - 1; k > j; k--) {
            final newer = _edit._history[indices[k]];
            if (newer.appearance.color == pixel &&
                newer.pixel == null &&
                newer.tool == DrawingTool.pen &&
                _crosses(newer, x, y)) {
              return indices[k];
            }
          }
        }
        return i;
      }
    }
    return null;
  }

  bool extend(Offset point) {
    if (!_edit._valid || point == _last) return false;
    final count = _hits.length;
    final start = _last ?? point;
    _last = point;
    final delta = point - start;
    final steps = (delta.distance / _radius).ceil().clamp(1, 8192);
    for (var i = 1; i <= steps; i++) {
      final p = start + delta * (i / steps);
      final x = p.dx.floor(), y = p.dy.floor();
      int? hit = _hit(x, y, direct: true);
      if (hit == null) {
        var best = _radius * _radius + .01;
        final r = _radius.floor();
        for (var dy = -r; dy <= r; dy++) {
          for (var dx = -r; dx <= r; dx++) {
            final distance = dx * dx + dy * dy;
            if (distance == 0 || distance >= best) continue;
            final nearby = _hit(x + dx, y + dy);
            if (nearby != null) {
              hit = nearby;
              best = distance.toDouble();
            }
          }
        }
      }
      if (hit != null) _hits.add(hit);
    }
    return _hits.length != count;
  }

  Future<bool>? _pending;
  Future<bool> preview() =>
      _pending ??= _refresh().whenComplete(() => _pending = null);

  Future<bool> _refresh() async {
    while (_shown != _hits.length) {
      if (!_edit._valid) return false;
      final omitted = _hits.toSet();
      _edit._index = omitted.reduce(math.min);
      _edit.reset();
      if (!await _edit._replay(omitted)) return false;
      _shown = omitted.length;
    }
    return changed;
  }

  Future<bool> finish() async {
    while (_shown != _hits.length || _pending != null) {
      if (!await preview()) {
        cancel();
        return false;
      }
    }
    if (changed && _edit._commit(_hits)) return true;
    cancel();
    return false;
  }

  void cancel() => _edit.cancel();
}
