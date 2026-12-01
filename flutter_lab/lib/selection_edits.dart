part of 'sketch.dart';

extension SelectionEdits on Sketch {
  bool selectionContains(int x, int y) => region?.contains(x, y) ?? true;
  bool canTransformSelection() =>
      _hasActiveCel &&
      region != null &&
      activeLayerVisible &&
      !_layers[_active].locked &&
      _layers[_active].photo == null &&
      !_layers[_active].alphaLocked;
  Rect get _canvasRect =>
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());

  /// Replace the previous preview from the original tiles. The active transaction
  /// remains excluded from save snapshots until committed.
  void previewSelection(PixelTransform transform) {
    final source = _previewSource ?? region;
    if (!_hasActiveCel ||
        source == null ||
        !activeLayerVisible ||
        _layers[_active].locked ||
        _layers[_active].alphaLocked ||
        transform.scale <= 0 ||
        !transform.scale.isFinite)
      return;
    cancel();
    _previewSource = source;
    _before = {};
    final moved = source.outline.map(transform.forward).toList();
    final transformed = transform.translationOnly && source.vertices == null
        ? PixelSelection.rectangle(
            source.bounds.shift(transform.offset).intersect(_canvasRect),
          )
        : PixelSelection.polygon(moved, _canvasRect);
    final base = _layers[_active].tiles,
        picked = <int, Uint32List>{},
        destinations = <int>{};
    for (final entry in base.entries.toList()) {
      final x = (entry.key % Sketch._stride) * Sketch.tileSize,
          y = (entry.key ~/ Sketch._stride) * Sketch.tileSize;
      final hit = Rect.fromLTWH(
        x.toDouble(),
        y.toDouble(),
        Sketch.tileSize.toDouble(),
        Sketch.tileSize.toDouble(),
      ).intersect(source.bounds);
      if (hit.isEmpty) continue;
      final tile = entry.value;
      bool touched = false;
      for (var yy = hit.top.floor(); yy < hit.bottom.ceil(); yy++) {
        for (var xx = hit.left.floor(); xx < hit.right.ceil(); xx++) {
          if (tile[(yy - y) * Sketch.tileSize + xx - x] == 0 ||
              !source.contains(xx, yy))
            continue;
          touched = true;
          _write(xx, yy, 0);
        }
      }
      if (!touched) continue;
      picked[entry.key] = tile;
      final area = PixelSelection.extent(
        [
          hit.topLeft,
          hit.topRight,
          hit.bottomRight,
          hit.bottomLeft,
        ].map(transform.forward).toList(),
      ).intersect(_canvasRect);
      if (area.isEmpty) continue;
      for (
        int ty = area.top.floor() ~/ Sketch.tileSize;
        ty <= (area.bottom.ceil() - 1) ~/ Sketch.tileSize;
        ty++
      ) {
        for (
          int tx = area.left.floor() ~/ Sketch.tileSize;
          tx <= (area.right.ceil() - 1) ~/ Sketch.tileSize;
          tx++
        ) {
          destinations.add(ty * Sketch._stride + tx);
        }
      }
    }
    if (transformed != null) {
      for (final key in destinations) {
        final x = (key % Sketch._stride) * Sketch.tileSize,
            y = (key ~/ Sketch._stride) * Sketch.tileSize;
        final hit = Rect.fromLTWH(
          x.toDouble(),
          y.toDouble(),
          Sketch.tileSize.toDouble(),
          Sketch.tileSize.toDouble(),
        ).intersect(transformed.bounds);
        if (hit.isEmpty) continue;
        for (var yy = hit.top.floor(); yy < hit.bottom.ceil(); yy++) {
          for (var xx = hit.left.floor(); xx < hit.right.ceil(); xx++) {
            final original = transform.inverse(Offset(xx + .5, yy + .5));
            final sx = original.dx.floor(), sy = original.dy.floor();
            if (!source.contains(sx, sy)) continue;
            final value =
                picked[(sy ~/ Sketch.tileSize) * Sketch._stride +
                    sx ~/ Sketch.tileSize]?[(sy % Sketch.tileSize) *
                        Sketch.tileSize +
                    sx % Sketch.tileSize] ??
                0;
            if (value != 0)
              _write(xx, yy, Sketch.blend(read(xx, yy), value, 1));
          }
        }
      }
    }
    region = transformed;
  }

  bool commitSelectionPreview() {
    if (_previewSource == null) return false;
    _previewSource = null;
    return finish();
  }
}
