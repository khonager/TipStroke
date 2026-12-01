part of 'sketch.dart';

typedef _SelectionPixels = ({
  Map<int, Uint32List> picked,
  _TileState remaining,
});

class _FloatingMove {
  _FloatingMove(this.source, this.pixels);
  final PixelSelection source;
  final _SelectionPixels pixels;
  Offset offset = Offset.zero;
}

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

  void applySelection(PixelSelection? drawn, SelectionOperation operation) {
    if (drawn == null) return;
    final previous = region;
    region = previous == null ? drawn : previous.combined(drawn, operation);
  }

  void selectAllPixels() => region = PixelSelection.rectangle(_canvasRect);
  void invertSelection() {
    final all = PixelSelection.rectangle(_canvasRect);
    region = region == null
        ? all
        : all.combined(region!, SelectionOperation.subtract);
  }

  bool get canCopySelection =>
      region != null &&
      _hasActiveCel &&
      _layers[_active].photo == null &&
      activeLayerVisible &&
      layerCount < Sketch.maxLayers;

  _SelectionPixels _partitionSelection({
    required bool copy,
    required bool remove,
  }) {
    final selection = region!;
    final picked = <int, Uint32List>{}, remaining = <int, Uint32List?>{};
    for (final entry in _layers[_active].tiles.entries) {
      final ox = entry.key % Sketch._stride * Sketch.tileSize;
      final oy = entry.key ~/ Sketch._stride * Sketch.tileSize;
      final area = selection.bounds.intersect(
        Rect.fromLTWH(
          ox.toDouble(),
          oy.toDouble(),
          Sketch.tileSize.toDouble(),
          Sketch.tileSize.toDouble(),
        ),
      );
      if (area.isEmpty) continue;
      Uint32List? extracted, rest;
      for (var y = area.top.floor(); y < area.bottom.ceil(); y++) {
        for (var x = area.left.floor(); x < area.right.ceil(); x++) {
          final index = (y - oy) * Sketch.tileSize + x - ox,
              pixel = entry.value[index];
          if (pixel == 0 || !selection.contains(x, y)) continue;
          if (copy)
            (extracted ??= Uint32List(Sketch.tilePixels))[index] = pixel;
          if (remove) (rest ??= Uint32List.fromList(entry.value))[index] = 0;
        }
      }
      if (extracted != null) picked[entry.key] = extracted;
      if (rest != null)
        remaining[entry.key] = rest.any((p) => p != 0) ? rest : null;
    }
    return (picked: picked, remaining: remaining);
  }

  bool eraseSelectedPixels() {
    if (!canTransformSelection()) return false;
    cancel();
    final selected = _partitionSelection(copy: false, remove: true);
    if (selected.remaining.isEmpty) return false;
    final target = _layers[_active].tiles, frame = frameId(selectedFrame);
    void swap() {
      final index = _frames.indexWhere((f) => f.id == frame);
      if (index >= 0) selectFrame(index);
      _swapTileMap(target, selected.remaining);
    }

    swap();
    _remember(selected.remaining.length, swap);
    return true;
  }

  bool copySelectionToLayer({bool cut = false}) {
    if (!canCopySelection || cut && !canTransformSelection()) return false;
    cancel();
    final src = _layers[_active],
        target = src.tiles,
        frame = frameId(selectedFrame);
    final selected = _partitionSelection(copy: true, remove: cut);
    if (selected.picked.isEmpty) return false;
    final dst = _Layer(name: '${src.name} selection')..frameId = frame;
    dst.tiles.addAll(selected.picked);
    return _insertLayer(
      dst,
      extraHistoryTiles: selected.remaining.length,
      onToggle: (_) {
        final index = _frames.indexWhere((f) => f.id == frame);
        if (index >= 0) selectFrame(index);
        if (cut) _swapTileMap(target, selected.remaining);
      },
    );
  }

  bool get hasFloatingMove => _floatingMove != null;
  Offset get floatingMoveOffset => _floatingMove?.offset ?? Offset.zero;

  /// Keep original layer pixels, including their straight alpha, until the
  /// artist explicitly applies or cancels the move across one or more drags.
  bool beginFloatingMove() {
    if (_floatingMove != null) return true;
    if (!canTransformSelection()) return false;
    cancel();
    final selected = _partitionSelection(copy: true, remove: true);
    if (selected.picked.isEmpty) return false;
    _floatingMove = _FloatingMove(region!, selected);
    return true;
  }

  /// The offset is measured from pickup. Dragging outside the canvas retains
  /// the complete source so it can be brought back in a later drag.
  void previewFloatingMove(Offset totalOffset) {
    final moving = _floatingMove;
    if (moving == null || !totalOffset.dx.isFinite || !totalOffset.dy.isFinite)
      return;
    final snapped = Offset(
      totalOffset.dx.roundToDouble(),
      totalOffset.dy.roundToDouble(),
    );
    if (moving.offset == snapped) return;
    _previewSource = moving.source;
    _previewPixels = moving.pixels;
    previewSelection(
      PixelTransform(center: moving.source.bounds.center, offset: snapped),
    );
    moving.offset = snapped;
    _floatingMove = moving;
  }

  bool commitFloatingMove() {
    if (_floatingMove == null) return false;
    _floatingMove = null;
    return commitSelectionPreview();
  }

  void cancelFloatingMove() {
    if (_floatingMove != null) cancel();
  }

  /// Replace the previous preview from the original tiles. The active transaction
  /// remains excluded from save snapshots until committed.
  void previewSelection(PixelTransform transform) {
    final source = _previewSource ?? region;
    if (!_hasActiveCel ||
        source == null ||
        !activeLayerVisible ||
        _layers[_active].locked ||
        _layers[_active].photo != null ||
        _layers[_active].alphaLocked ||
        !transform.valid)
      return;
    final cached = _previewPixels;
    cancel();
    if (transform.translationOnly && transform.offset == Offset.zero) return;
    final original = cached ?? _partitionSelection(copy: true, remove: true);
    if (original.picked.isEmpty) return;
    _previewSource = source;
    _previewPixels = original;
    final before = _before = {};
    final transformed = source.transformed(transform, _canvasRect);
    final base = _layers[_active].tiles,
        picked = original.picked,
        destinations = <int>{};
    for (final entry in original.remaining.entries) {
      before[entry.key] = base[entry.key];
      if (entry.value == null) {
        base.remove(entry.key);
      } else {
        // Destination sampling is allowed to write over this tile in this preview.
        base[entry.key] = Uint32List.fromList(entry.value!);
      }
      _touch(entry.key);
    }
    if (transform.translationOnly &&
        transform.offset.dx == transform.offset.dx.roundToDouble() &&
        transform.offset.dy == transform.offset.dy.roundToDouble()) {
      // Integer placement copies exact ARGB values into a restored destination.
      // Transparent source pixels leave the destination paint and lower layers visible.
      final dx = transform.offset.dx.toInt(), dy = transform.offset.dy.toInt();
      for (final entry in picked.entries) {
        final ox = (entry.key % Sketch._stride) * Sketch.tileSize + dx,
            oy = (entry.key ~/ Sketch._stride) * Sketch.tileSize + dy;
        final left = math.max(0, -ox),
            right = math.min(Sketch.tileSize, width - ox);
        final top = math.max(0, -oy),
            bottom = math.min(Sketch.tileSize, height - oy);
        for (var y = top; y < bottom; y++) {
          for (var x = left; x < right; x++) {
            final pixel = entry.value[y * Sketch.tileSize + x];
            if (pixel == 0) continue;
            final xx = ox + x, yy = oy + y;
            _write(
              xx,
              yy,
              Sketch.blend(read(xx, yy), pixel, 1),
              strokeCoverage: false,
            );
          }
        }
      }
      region = transformed;
      return;
    }
    for (final key in picked.keys) {
      final x = (key % Sketch._stride) * Sketch.tileSize,
          y = (key ~/ Sketch._stride) * Sketch.tileSize;
      final tile = Rect.fromLTWH(
        x.toDouble(),
        y.toDouble(),
        Sketch.tileSize.toDouble(),
        Sketch.tileSize.toDouble(),
      );
      final hit = (transform.bilinear ? tile.inflate(.5) : tile).intersect(
        source.bounds,
      );
      final area = transform.footprint(hit).intersect(_canvasRect);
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
    int pixelAt(int x, int y) {
      if (x < 0 || y < 0) return 0;
      return picked[(y ~/ Sketch.tileSize) * Sketch._stride +
              x ~/ Sketch.tileSize]?[y % Sketch.tileSize * Sketch.tileSize +
              x % Sketch.tileSize] ??
          0;
    }

    int sample(Offset p) {
      if (!transform.bilinear) return pixelAt(p.dx.floor(), p.dy.floor());
      final x = p.dx - .5,
          y = p.dy - .5,
          left = x.floor(),
          top = y.floor(),
          u = x - left,
          v = y - top;
      double alpha = 0, red = 0, green = 0, blue = 0;
      void add(int pixel, double weight) {
        final a = (pixel >>> 24) * weight;
        alpha += a;
        red += (pixel >>> 16 & 255) * a;
        green += (pixel >>> 8 & 255) * a;
        blue += (pixel & 255) * a;
      }

      add(pixelAt(left, top), (1 - u) * (1 - v));
      add(pixelAt(left + 1, top), u * (1 - v));
      add(pixelAt(left, top + 1), (1 - u) * v);
      add(pixelAt(left + 1, top + 1), u * v);
      if (alpha.round() == 0) return 0;
      return alpha.round() << 24 |
          (red / alpha).round() << 16 |
          (green / alpha).round() << 8 |
          (blue / alpha).round();
    }

    if (!transformed.bounds.isEmpty) {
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
            final original = transform.sourceAt(Offset(xx + .5, yy + .5));
            if (original == null) continue;
            final value = sample(original);
            if (value != 0)
              _write(
                xx,
                yy,
                Sketch.blend(read(xx, yy), value, 1),
                strokeCoverage: false,
              );
          }
        }
      }
    }
    region = transformed;
  }

  bool commitSelectionPreview() {
    _floatingMove = null;
    final before = _previewSource;
    if (before == null) return false;
    _previewSource = null;
    _previewPixels = null;
    return finish(selectedBefore: before, selectedAfter: region);
  }
}
