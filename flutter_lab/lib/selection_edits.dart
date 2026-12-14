part of 'sketch.dart';

typedef _SelectionPixels = ({
  Map<int, Uint32List> picked,
  _TileState remaining,
});

class _SelectionEdit {
  _SelectionEdit(this.source, this.frame, this.floating);
  final PixelSelection source;
  final String frame;
  final bool floating;
  final pixels = <_Layer, _SelectionPixels>{};
  final photos = <_Layer, PhotoLayer>{};
  final before = <_Layer, _TileState>{};
  late PixelTransform pose = PixelTransform(center: source.bounds.center);
  PixelTransform? renderedPose, requestedPose;
  bool get unchanged => pose.translationOnly && pose.offset == Offset.zero;

  PhotoLayer positioned(PhotoLayer photo) {
    final center = pose.forward(Offset(photo.x, photo.y));
    return photo.positioned(center.dx, center.dy, photo.scale * pose.scale,
        photo.angle + pose.degrees);
  }

  Future<bool>? rendering;
}

extension SelectionEdits on Sketch {
  bool selectionContains(int x, int y) => region?.contains(x, y) ?? true;

  bool get canMoveSelection =>
      region != null &&
      _selectedLayers.every(
        (l) =>
            (mediaDrawingActive || l.backgroundTiles != null) &&
            l.visible &&
            !l.locked &&
            (l.photo != null
                ? photoAtFrame(_layers.indexOf(l), selectedFrame) != null
                : !l.alphaLocked),
      );
  Future<bool> cropPhotoToSelection() async {
    final area = region, index = activeLayer, photo = layerPhoto(activeLayer);
    if (area == null || photo == null || isLayerLocked(index)) return false;
    final applied = await placePhoto(
      index,
      photo.croppedToCanvasRect(area.bounds),
      prepareCommit: () =>
          activeLayer == index &&
          identical(region, area) &&
          identical(layerPhoto(index), photo) &&
          !isLayerLocked(index),
    );
    if (applied) region = null;
    return applied;
  }

  bool canTransformSelection() =>
      canMoveSelection && _selectedLayers.every((l) => l.photo == null);

  Rect get _canvasRect =>
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());

  void applySelection(PixelSelection? drawn, SelectionOperation operation) {
    if (drawn == null) return;
    final previous = region;
    region = previous == null ? drawn : previous.combined(drawn, operation);
  }

  // An unbounded Transform starts around the ink, even on a large sparse
  // canvas. Skip tiles already enclosed by the running bounds.
  PixelSelection? paintedSelection() {
    var left = width, top = height, right = 0, bottom = 0;
    const size = Sketch.tileSize;
    for (final layer in _selectedLayers) {
      for (final entry in layer.existingTiles.entries) {
        final ox = entry.key % Sketch._stride * size;
        final oy = entry.key ~/ Sketch._stride * size;
        if (ox >= left && ox + size <= right && oy >= top && oy + size <= bottom) continue;
        final pixels = entry.value;
        for (var y = 0; y < size; y++) {
          final row = y * size;
          var x = 0;
          while (x < size && pixels[row + x] == 0) { x++; }
          if (x == size) continue;
          left = math.min(left, ox + x);
          x = size - 1;
          while (pixels[row + x] == 0) { x--; }
          right = math.max(right, ox + x + 1);
          top = math.min(top, oy + y);
          bottom = math.max(bottom, oy + y + 1);
        }
      }
    }
    if (right <= left || bottom <= top) return null;
    return PixelSelection.rectangle(Rect.fromLTRB(
      left.toDouble(), top.toDouble(), right.toDouble(), bottom.toDouble(),
    ).intersect(_canvasRect));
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
      _selectedLayers.every(
        (l) =>
            (mediaDrawingActive || l.backgroundTiles != null) &&
            l.visible &&
            l.photo == null,
      ) &&
      layerCount + selectedLayerCount <= Sketch.maxLayers;

  _SelectionPixels _partitionSelection(
    _Layer layer, {
    required bool copy,
    required bool remove,
  }) {
    final selection = region!;
    final picked = <int, Uint32List>{}, remaining = <int, Uint32List?>{};
    for (final entry in layer.tiles.entries) {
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
            (extracted ??= Uint32List(Sketch.tilePixels))[index] = layer.paintPixel(pixel);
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
    final changes = <_Layer, _TileState>{};
    for (final layer in _selectedLayers) {
      final result = _partitionSelection(layer, copy: false, remove: true);
      if (result.remaining.isNotEmpty) changes[layer] = result.remaining;
    }
    if (changes.isEmpty) return false;
    final id = frameId(selectedFrame);
    void swap() {
      selectFrame(_frames.indexWhere((f) => f.id == id));
      for (final entry in changes.entries) _swapTiles(entry.key, entry.value);
    }

    swap();
    _remember(changes.values.fold<int>(0, (n, m) => n + m.length), swap);
    return true;
  }

  bool copySelectionToLayer({bool cut = false}) {
    if (!canCopySelection || cut && !canTransformSelection()) return false;
    cancel();
    final selected = _selectedLayers, frame = frameId(selectedFrame);
    final copies = <_Layer>[], cuts = <_Layer, _TileState>{};
    var primary = 0;
    for (final src in selected) {
      final pixels = _partitionSelection(src, copy: true, remove: cut);
      if (pixels.picked.isEmpty) continue;
      if (src == _layers[_active]) primary = copies.length;
      copies.add(
        _Layer(name: '${src.name} selection')
          ..frameId = frame
          ..blendMode = src.blendMode
          ..opacity = src.opacity
          ..tiles.addAll(pixels.picked),
      );
      if (cut) cuts[src] = pixels.remaining;
    }
    return _insertLayers(
      copies,
      _layers.indexOf(selected.last) + 1,
      primary,
      extraHistoryTiles: cuts.values.fold<int>(0, (n, m) => n + m.length),
      onToggle: (_) {
        selectFrame(_frames.indexWhere((f) => f.id == frame));
        for (final e in cuts.entries) _swapTiles(e.key, e.value);
      },
    );
  }

  bool get hasFloatingMove => _selectionEdit?.floating == true;
  bool get floatingPhotos => _selectionEdit?.photos.isNotEmpty == true;
  PixelTransform? get floatingPose => hasFloatingMove ? _selectionEdit!.pose : null;
  Offset get floatingMoveOffset => floatingPose?.offset ?? Offset.zero;

  _SelectionEdit? _captureSelection({required bool floating}) {
    if (!(floating ? canMoveSelection : canTransformSelection())) return null;
    final edit = _SelectionEdit(region!, frameId(selectedFrame), floating);
    for (final layer in _selectedLayers) {
      if (layer.activePhoto case final photo?) {
        edit.photos[layer] = photo;
        // Move the entire image. Keep the current raster for the responsive
        // preview. Placement rerenders the original to recover off-canvas detail.
        edit.pixels[layer] = (
          picked: Map.of(layer.tiles),
          remaining: {for (final k in layer.tiles.keys) k: null},
        );
      } else {
        final pixels = _partitionSelection(layer, copy: true, remove: true);
        if (pixels.picked.isNotEmpty) edit.pixels[layer] = pixels;
      }
    }
    return edit.pixels.isEmpty ? null : edit;
  }

  bool beginFloatingMove() {
    if (hasFloatingMove) return true;
    cancel();
    _selectionEdit = _captureSelection(floating: true);
    return hasFloatingMove;
  }

  void previewFloatingMove(Offset totalOffset) {
    final edit = _selectionEdit;
    if (edit == null ||
        !edit.floating ||
        !totalOffset.dx.isFinite ||
        !totalOffset.dy.isFinite)
      return;
    final offset = Offset(
      totalOffset.dx.roundToDouble(),
      totalOffset.dy.roundToDouble(),
    );
    previewFloatingPose(PixelTransform(
      center: edit.pose.center,
      offset: offset,
      scale: edit.pose.scale,
      degrees: edit.pose.degrees,
    ));
  }

  void previewFloatingPose(PixelTransform pose) {
    final edit = _selectionEdit;
    if (edit == null || !edit.floating || !pose.valid) return;
    final old = edit.pose;
    if (old.offset == pose.offset && old.scale == pose.scale &&
        old.degrees == pose.degrees) return;
    edit.pose = pose;
    edit.renderedPose = null;
    _previewTransform(edit, pose);
  }

  /// Refine transformed photo rasters against their original encoded image and
  /// mask. Rendering can finish after another drag or cancellation.
  Future<bool> renderFloatingPhotos() {
    final edit = _selectionEdit;
    if (edit == null) return Future.value(false);
    if (edit.rendering case final pending?) {
      if (edit.requestedPose == edit.pose) return pending;
      final wanted = edit.pose;
      // Coalesce rapid pickups and releases to one source-image decode at a time.
      return pending.then((_) {
        if (_selectionEdit != edit || edit.pose != wanted) return false;
        return renderFloatingPhotos();
      });
    }
    final requested = edit.pose;
    edit.requestedPose = requested;
    return edit.rendering = _renderFloatingPhotos().whenComplete(() {
      if (edit.requestedPose == requested) edit.rendering = null;
    });
  }

  Future<bool> _renderFloatingPhotos() async {
    final edit = _selectionEdit;
    if (edit == null || !edit.floating) return false;
    final requested = edit.pose;
    if (edit.photos.isEmpty || edit.unchanged || requested == edit.renderedPose)
      return true;
    final exact = <_Layer, Map<int, Uint32List>>{};
    for (final entry in edit.photos.entries) {
      final pose = edit.positioned(entry.value);
      final tiles = await pose.render(width, height, Sketch.tileSize);
      if (_selectionEdit != edit || edit.pose != requested) return false;
      exact[entry.key] = {
        for (final tile in tiles.entries)
          tile.key ~/ columns * Sketch._stride + tile.key % columns: tile.value,
      };
    }
    for (final entry in exact.entries) {
      final base = entry.key.tiles,
          before = edit.before.putIfAbsent(entry.key, () => {});
      for (final key in {...base.keys, ...entry.value.keys}) {
        if (!before.containsKey(key)) before[key] = base[key];
        _touch(key);
      }
      base
        ..clear()
        ..addAll(entry.value);
    }
    edit.renderedPose = requested;
    return true;
  }

  bool commitFloatingMove() => hasFloatingMove && commitSelectionPreview();
  void cancelFloatingMove() {
    if (hasFloatingMove) cancel();
  }

  void _restoreSelectionTiles(_SelectionEdit edit) {
    for (final e in edit.before.entries) _swapTiles(e.key, e.value);
    edit.before.clear();
  }

  void _cancelSelectionPreview() {
    final edit = _selectionEdit;
    if (edit == null) return;
    _restoreSelectionTiles(edit);
    region = edit.source;
    _selectionEdit = null;
  }

  void previewSelection(PixelTransform transform) {
    if (!transform.valid) return;
    _selectionEdit ??= _captureSelection(floating: false);
    final edit = _selectionEdit;
    if (edit != null && !edit.floating) _previewTransform(edit, transform);
  }

  void _previewTransform(_SelectionEdit edit, PixelTransform transform) {
    _restoreSelectionTiles(edit);
    region = edit.source;
    if (transform.translationOnly && transform.offset == Offset.zero) return;
    final transformed = edit.source.transformed(transform, _canvasRect);
    for (final entry in edit.pixels.entries) {
      final before = edit.before[entry.key] = {};
      final photo = edit.photos.containsKey(entry.key);
      if (photo && transform.translationOnly) {
        _translatePhotoPreview(
          entry.key,
          entry.value.picked,
          transform.offset,
          before,
        );
        continue;
      }
      final source = photo ? PixelSelection.rectangle(_canvasRect) : edit.source;
      _transformPixels(
        source,
        photo ? source.transformed(transform, _canvasRect) : transformed,
        entry.key,
        entry.value,
        transform,
        before,
      );
    }
    region = transformed;
  }

  // Photo layers move as a unit, so copy contiguous scanlines instead of
  // blending each pixel into a transparent destination.
  void _translatePhotoPreview(
    _Layer layer,
    Map<int, Uint32List> source,
    Offset offset,
    _TileState before,
  ) {
    final dest = layer.tiles;
    before.addAll(dest);
    dest.clear();
    const size = Sketch.tileSize;
    for (final entry in source.entries) {
      final left = entry.key % Sketch._stride * size + offset.dx.toInt();
      final top = entry.key ~/ Sketch._stride * size + offset.dy.toInt();
      final x0 = math.max(0, left), x1 = math.min(width, left + size);
      if (x0 >= x1) continue;
      final y0 = math.max(0, top), y1 = math.min(height, top + size);
      if (y0 >= y1) continue;
      if (left % size == 0 &&
          top % size == 0 &&
          x1 - x0 == size &&
          y1 - y0 == size) {
        final key = top ~/ size * Sketch._stride + left ~/ size;
        before.putIfAbsent(key, () => null);
        dest[key] = entry.value;
        continue;
      }
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1;) {
          final key = y ~/ size * Sketch._stride + x ~/ size;
          before.putIfAbsent(key, () => null);
          final tile = dest.putIfAbsent(
            key,
            () => Uint32List(Sketch.tilePixels),
          );
          final destIndex = y % size * size + x % size;
          final n = math.min(x1 - x, size - x % size);
          tile.setRange(
            destIndex,
            destIndex + n,
            entry.value,
            (y - top) * size + x - left,
          );
          x += n;
        }
      }
    }
    before.keys.forEach(_touch);
  }

  void _transformPixels(
    PixelSelection source,
    PixelSelection transformed,
    _Layer layer,
    _SelectionPixels original,
    PixelTransform transform,
    _TileState before,
  ) {
    final base = layer.tiles, picked = original.picked, destinations = <int>{};
    void write(int x, int y, int pixel) {
      final key = y ~/ Sketch.tileSize * Sketch._stride + x ~/ Sketch.tileSize;
      final index = y % Sketch.tileSize * Sketch.tileSize + x % Sketch.tileSize;
      var tile = base[key];
      if (!before.containsKey(key)) {
        before[key] = tile;
        _touch(key);
        if (tile != null) base[key] = tile = Uint32List.fromList(tile);
      }
      tile ??= base[key] = Uint32List(Sketch.tilePixels);
      tile[index] = Sketch.blend(tile[index], pixel, 1);
    }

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
            write(xx, yy, pixel);
          }
        }
      }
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
            if (value != 0) write(xx, yy, value);
          }
        }
      }
    }
  }

  bool commitSelectionPreview({bool keepSelection = true}) {
    final edit = _selectionEdit;
    if (edit == null) return false;
    if (edit.photos.isNotEmpty &&
        !edit.unchanged &&
        edit.renderedPose != edit.pose)
      return false;
    _selectionEdit = null;
    if (edit.before.isEmpty) return false;
    final after = region;
    final poses = <_Layer, PhotoLayer?>{}, oldCels = <_Layer, PhotoLayer?>{};
    for (final entry in edit.photos.entries) {
      final l = entry.key,
          next = edit.positioned(entry.value);
      if (l.backgroundTiles != null) {
        poses[l] = l.photo;
        l.photo = next;
      } else {
        oldCels[l] = l.photoPoses[edit.frame];
        l.photoPoses[edit.frame] = next;
      }
    }
    void swap() {
      selectFrame(_frames.indexWhere((f) => f.id == edit.frame));
      for (final e in edit.before.entries) _swapTiles(e.key, e.value);
      for (final layer in poses.keys.toList()) {
        final other = layer.photo;
        layer.photo = poses[layer];
        poses[layer] = other;
      }
      for (final layer in oldCels.keys.toList()) {
        final other = layer.photoPoses.remove(edit.frame);
        if (oldCels[layer] case final pose?)
          layer.photoPoses[edit.frame] = pose;
        oldCels[layer] = other;
      }
    }

    // Drop captured selection pixels as soon as the move enters history.
    edit.pixels.clear();
    edit.photos.clear();
    _remember(
      edit.before.values.fold<int>(0, (n, s) => n + s.length),
      swap,
      selectedBefore: keepSelection ? edit.source : null,
      selectedAfter: keepSelection ? after : null,
    );
    return true;
  }
}
