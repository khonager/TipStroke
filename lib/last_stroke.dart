part of 'sketch.dart';

typedef _Appearance = ({double width, double opacity, int color, double light});

class _Gesture {
  _Gesture(Sketch doc, this.layer)
    : frame = layer.frameId,
      tool = doc.tool,
      nib = doc.nib,
      brush = doc.activeBrush?.package(),
      textureBytes =
          (doc.activeBrush?.mask?.length ?? 0) +
          (doc.activeBrush?.shapePixels?.length ?? 0),
      name =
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

  final _Layer layer;
  final String frame;
  final DrawingTool tool;
  final InkNib nib;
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
      activePixelTip == null &&
      region == null &&
      !aids.paintInside &&
      aids.mirrorCopies == 1 &&
      _eligibleLayer;

  int get editableStrokeCount => canEditLastStroke ? _strokes.length : 0;

  bool get canEditLastStroke {
    final gesture = _strokes.lastOrNull;
    return gesture != null &&
        _eligibleLayer &&
        gesture.revision == artworkRevision &&
        gesture.layer == _layers[_active] &&
        gesture.frame == gesture.layer.frameId &&
        (_before == null || _previewOwner != null);
  }

  LastStrokeEdit? editLastStroke() => canEditLastStroke && _before == null
      ? LastStrokeEdit._(this, _strokes)
      : null;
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
    : _revision = _doc.artworkRevision,
      _index = _history.length - 1 {
    reset();
  }
  final Sketch _doc;
  final List<_Gesture> _history;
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
      identical(_history, _doc._strokes) &&
      (_doc._previewOwner == null || identical(_doc._previewOwner, this));

  void restore() {
    _request++;
    if (_doc._previewOwner == this) _doc.cancel();
    _shown = null;
    _nextBases = null;
  }

  Future<bool> preview({bool hide = false}) async {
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
      for (var i = hide ? index + 1 : index; i < count; i++) {
        final gesture = _history[i];
        final settings = i == index ? values : gesture.appearance;
        final painter = Sketch(width: _doc.width, height: _doc.height)
          ..tool = gesture.tool
          ..nib = gesture.nib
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
        painter._finishTuft();
        painter._closeBubble();
        final base = painter._before;
        if (base == null) return false;
        tileCount += base.length;
        if (tileCount > Sketch.historyTileBudget) return false;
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
    _nextBases = hide ? null : nextBases;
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
    _request++;
    if (!_doc.finish(selectedBefore: _doc.region, selectedAfter: _doc.region))
      return false;
    _source.appearance = _shown!;
    for (var i = index; i < count; i++) {
      _history[i].commit(_doc, _nextBases![i - index]);
      // This edit can replace several strokes and is not one pen gesture.
      _history[i].undoToken = null;
    }
    _doc._strokes = _history;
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
