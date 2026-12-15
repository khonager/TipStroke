part of 'sketch.dart';

typedef _Appearance = ({double width, double opacity, int color, double light});

class _Gesture {
  _Gesture(Sketch doc, this.layer)
    : frame = layer.frameId,
      tool = doc.tool,
      nib = doc.nib,
      brush = doc.activeBrush?.package(),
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
  final bool glass;
  final double diameter;
  final clock = Stopwatch()..start();
  final points = <RevealPoint>[];
  late _TileState base;
  late int revision;
  _Appearance appearance;

  void commit(Sketch doc, _TileState before) {
    clock.stop();
    base = before;
    revision = doc.artworkRevision;
  }
}

extension EditableStroke on Sketch {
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

  bool get canEditLastStroke {
    final gesture = _lastStroke;
    return gesture != null &&
        _eligibleLayer &&
        gesture.revision == artworkRevision &&
        gesture.layer == _layers[_active] &&
        gesture.frame == gesture.layer.frameId &&
        (_before == null || _previewOwner != null);
  }

  LastStrokeEdit? editLastStroke() => canEditLastStroke && _before == null
      ? LastStrokeEdit._(this, _lastStroke!)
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
  LastStrokeEdit._(this._doc, this._source) : _revision = _source.revision {
    reset();
  }
  final Sketch _doc;
  final _Gesture _source;
  final int _revision;
  int _request = 0;
  bool _closed = false;
  _TileState? _nextBase;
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
      identical(_source, _doc._lastStroke) &&
      (_doc._previewOwner == null || identical(_doc._previewOwner, this));

  Future<bool> preview() async {
    final request = ++_request;
    final values = _values;
    if (!_valid ||
        !values.width.isFinite ||
        values.width <= 0 ||
        values.width > math.max(originalWidth, Sketch.maxDimension) ||
        !values.light.isFinite ||
        !(values.opacity > 0 && values.opacity <= 1))
      return false;
    if (_shown == values && _doc._previewOwner == this) return true;
    final layer = _source.layer;
    final tiles = _ReplayTiles(
      _source.base,
      _doc._before ?? const {},
      layer.tiles,
    );
    final painter = Sketch(width: _doc.width, height: _doc.height)
      ..tool = _source.tool
      ..nib = _source.nib
      ..size = values.width
      ..color = values.color
      .._lightRotation = values.light;
    final target = painter._layers.first;
    target.cels[target.frameId] = tiles;
    try {
      final brush = _source.brush;
      if (brush != null) painter.libraryBrush = LibraryBrush.fromPackage(brush);
      painter.tipOpacity = values.opacity;
      final slice = Stopwatch()..start();
      for (final sample in _source.points) {
        painter.strokeSpeed = sample.speed;
        if (painter._before == null) {
          painter.start(
            sample.point,
            sample.pressure,
            sample.tilt,
            sample.direction,
          );
        } else {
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
      painter._closeBubble();
    } on FormatException {
      return false;
    }
    final base = painter._before;
    if (base == null || base.isEmpty || !_valid) return false;
    final replacement = <int, Uint32List?>{
      ..._source.base,
      for (final key in base.keys) key: tiles[key],
    };
    if (replacement.length > Sketch.historyTileBudget) return false;
    // Publish atomically using the normal unfinished-stroke transaction.
    // Autosave sees committed pixels, and cancel swaps those exact tiles back.
    if (_doc._previewOwner == this) _doc.cancel();
    _doc._swapTiles(layer, replacement);
    _doc._before = replacement;
    _doc._previewOwner = this;
    _nextBase = base;
    _shown = values;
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
    _doc._lastStroke = _source
      ..appearance = _shown!
      ..commit(_doc, _nextBase!);
    return true;
  }
}
