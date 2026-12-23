part of 'sketch.dart';

/// Transient document-space anchors. A cancelled contact must not reset the
/// previous source or establish the offset for the next aligned stroke.
class CloneStamp extends ChangeNotifier {
  Offset? _source, _candidate, _offset, _strokeOffset, _target;
  final choosing = ValueNotifier(true);
  bool _aligned = true, _allVisible = true;
  bool get _armed => choosing.value;
  set _armed(bool value) => choosing.value = value;
  void refresh() => notifyListeners();

  bool get picking => _armed;
  bool get aligned => _aligned;
  bool get allVisible => _allVisible;
  Offset? get target => _armed ? null : _target;
  Offset? get source =>
      _candidate ??
      (_armed
          ? null
          : _target != null && _strokeOffset != null
          ? _target! + _strokeOffset!
          : _source);

  void setPicking() {
    _armed = !_armed || _source == null;
    _target = null;
    notifyListeners();
  }

  void setAligned(bool value) {
    _aligned = value;
    _offset = null;
    _target = null;
    notifyListeners();
  }

  void sampleVisible(bool value) {
    _allVisible = value;
    notifyListeners();
  }

  void _pick(Offset point) {
    _candidate = point;
    notifyListeners();
  }

  void _begin(Offset point) {
    _target = null;
    final delta = Offset(
      (_source!.dx.floor() - point.dx.floor()).toDouble(),
      (_source!.dy.floor() - point.dy.floor()).toDouble(),
    );
    _strokeOffset = _offset ?? delta;
  }

  void _end({required bool commit}) {
    if (_candidate == null && _strokeOffset == null) return;
    if (commit && _candidate != null) {
      _source = _candidate;
      _armed = false;
      _offset = null;
    }
    if (commit && _aligned && _strokeOffset != null) _offset = _strokeOffset;
    _candidate = _strokeOffset = null;
    if (!commit || !_aligned) _target = null;
    notifyListeners();
  }

  Offset? sourceAt(Offset? hover) {
    if (_armed || _strokeOffset != null) return source;
    final at = hover ?? _target;
    return at != null && _offset != null ? at + _offset! : _source;
  }
}

extension Cloning on Sketch {
  // Read before-images only for changed tiles. Never sample pixels deposited
  // earlier in the same gesture, including when cloning a clipping source.
  int clonePixel(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return 0;
    final layer = _layers[_active];
    final original = _beforePixel(x, y, _readLayer(layer, x, y));
    final color = layer.paintPixel(original);
    return cloneStamp.allVisible
        ? compositePixel(x, y, previewActivePixel: color, originalMasks: true)
        : color;
  }

  void _cloneDab(Offset center) {
    final stamp = cloneStamp;
    final delta = stamp._strokeOffset!;
    final dx = delta.dx.toInt(), dy = delta.dy.toInt();
    final radius = _strokeDiameter / 2;
    final radius2 = radius * radius;
    final selection = region;
    final opacity = tipOpacity;
    final photo = _paintingLayer.activePhoto != null;
    final cx = center.dx.floor() + .5, cy = center.dy.floor() + .5;
    // Dabs use the same source offset and opacity for the whole gesture.
    // Avoid recompositing the interior of the previous dab on every sample.
    final previous = stamp._target;
    final px = previous?.dx.floor() ?? 0, py = previous?.dy.floor() ?? 0;
    final left = math.max(0, (cx - radius).floor());
    final right = math.min(width, (cx + radius).ceil());
    final top = math.max(0, (cy - radius).floor());
    final bottom = math.min(height, (cy + radius).ceil());
    for (var y = top; y < bottom; y++) {
      final sy = y + .5 - cy;
      for (var x = left; x < right; x++) {
        final sx = x + .5 - cx;
        if (sx * sx + sy * sy > radius2) continue;
        if (previous != null &&
            (x - px) * (x - px) + (y - py) * (y - py) <= radius2)
          continue;
        if (selection != null && !selection.contains(x, y)) continue;
        final src = clonePixel(x + dx, y + dy);
        if (src >>> 24 == 0) continue;
        final old = _beforePixel(x, y, read(x, y));
        if (photo && old >>> 24 == 0) continue;
        final value = Sketch.blend(old, src, opacity);
        _write(x, y, photo ? Sketch._preserveAlpha(old, value) : value);
      }
    }
    stamp._target = center;
  }
}
