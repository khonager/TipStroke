part of 'sketch.dart';

typedef _SelectionPixels = ({
  Map<int, Uint32List> picked,
  _TileState remaining,
});

// Only the Select all command implies automatic framing. A drawn mask can
// span the canvas too, including a lasso or a rectangle with holes.
class _SelectAll extends PixelSelection {
  _SelectAll(Rect canvas) : super.rectangle(canvas);
}

class _SelectionEdit {
  _SelectionEdit(this.original, this.source, this.frame, this.floating);
  final PixelSelection original;
  final PixelSelection source;
  final String frame;
  final bool floating;
  // Path objects are immutable. Never partition or transform their proof tiles.
  Set<int>? paths;
  final paintLayers = <_Layer>[];
  final renderedPhotos = <_Layer, Map<int, Uint32List>>{};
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

  bool get _canFloatPaths =>
      region != null &&
      selectedLayerCount == 1 &&
      !liveRecording &&
      layerCapabilities(activeLayer).target(LayerOperation.move) == LayerTarget.geometry;

  bool get canMoveSelection => _canFloatPaths || _canMovePixels;

  bool get _canMovePixels =>
      region != null &&
      _selectedLayers.every(
        (l) =>
            (mediaDrawingActive || l.backgroundTiles != null) &&
            l.shown &&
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
      _canMovePixels && _selectedLayers.every((l) => l.photo == null);

  Rect get _canvasRect =>
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());

  void applySelection(PixelSelection? drawn, SelectionOperation operation) {
    if (drawn == null) return;
    final previous = region;
    region = previous == null ? drawn : previous.combined(drawn, operation);
  }

  // Measure once at pickup. The original mask stays live for other tools,
  // cancellation and undo. Photos keep their independent placement geometry.
  PixelSelection? transformRegion() {
    if (hasFloatingMove) return _selectionEdit!.source;
    final mask = region;
    if (mask == null || !canTransformSelection()) return mask;
    return paintedSelection(preserve: mask is _SelectAll ? null : mask);
  }

  // An unbounded Transform starts around the ink, even on a large sparse
  // canvas. Skip tiles already enclosed by the running bounds.
  // For a hand-drawn selection, keep its exact geometry (including holes
  // and deliberate margins) as soon as we find one selected paint pixel.
  PixelSelection? paintedSelection({PixelSelection? preserve}) {
    var left = width, top = height, right = 0, bottom = 0;
    const size = Sketch.tileSize;
    for (final layer in _selectedLayers) {
      for (final entry in layer.existingTiles.entries) {
        final ox = entry.key % Sketch._stride * size;
        final oy = entry.key ~/ Sketch._stride * size;
        if (ox >= left && ox + size <= right && oy >= top && oy + size <= bottom) continue;
        final pixels = entry.value;
        final columns = math.min(size, width - ox);
        final rows = math.min(size, height - oy);
        if (preserve != null) {
          final bounds = preserve.bounds;
          if (ox >= bounds.right || ox + columns <= bounds.left ||
              oy >= bounds.bottom || oy + rows <= bounds.top) continue;
        }
        for (var y = 0; y < rows; y++) {
          final row = y * size;
          var x = 0;
          while (x < columns) {
            if (pixels[row + x] >>> 24 != 0) {
              if (preserve == null) break;
              if (preserve.contains(ox + x, oy + y)) return preserve;
            }
            x++;
          }
          if (x == columns) continue;
          left = math.min(left, ox + x);
          x = columns - 1;
          while (pixels[row + x] >>> 24 == 0) {
            x--;
          }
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

  void selectAllPixels() => region = _SelectAll(_canvasRect);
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
            l.shown &&
            l.vectorSource == null &&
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
  Set<int>? get floatingPaths => _selectionEdit?.paths;
  PixelTransform? get floatingPose => hasFloatingMove ? _selectionEdit!.pose : null;
  Offset get floatingMoveOffset => floatingPose?.offset ?? Offset.zero;

  _SelectionEdit? _captureSelection({
    required bool floating,
    PixelSelection? source,
  }) {
    if (!(floating ? canMoveSelection : canTransformSelection())) return null;
    if (floating && _canFloatPaths) {
      final geometry = vectorSource(activeLayer)!;
      final chosen = selectedPaths(geometry, region);
      final bounds = pathBounds(geometry, chosen)?.intersect(_canvasRect);
      if (bounds == null || bounds.isEmpty) return null;
      final box = PixelSelection.rectangle(Rect.fromLTRB(
        bounds.left.floorToDouble(), bounds.top.floorToDouble(),
        bounds.right.ceilToDouble(), bounds.bottom.ceilToDouble(),
      ));
      return _SelectionEdit(region!, box, frameId(selectedFrame), true)
        ..paths = Set.unmodifiable(chosen);
    }
    source ??= transformRegion();
    if (source == null) return null;
    final edit = _SelectionEdit(region!, source, frameId(selectedFrame), floating);
    for (final layer in _selectedLayers) {
      if (layer.activePhoto case final photo?) {
        edit.photos[layer] = photo;
      } else {
        edit.paintLayers.add(layer);
      }
    }
    return edit;
  }

  // Keep the original tiles in place until the one full-resolution pass.
  void _pickPaint(_SelectionEdit edit) {
    for (final layer in edit.paintLayers) {
      final pixels = _partitionSelection(layer, copy: true, remove: true);
      if (pixels.picked.isNotEmpty) edit.pixels[layer] = pixels;
    }
    edit.paintLayers.clear();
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
    if (edit.paths != null && (pose.mesh != null || pose.scaleX != pose.scaleY)) return;
    final old = edit.pose;
    if (old.offset == pose.offset && old.scale == pose.scale &&
        old.degrees == pose.degrees) return;
    edit.pose = pose;
    edit.renderedPose = null;
    edit.renderedPhotos.clear();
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
    edit.renderedPhotos.addAll(exact);
    edit.renderedPose = requested;
    return true;
  }

  /// Keep showing the floating geometry until the exact vector projection
  /// is ready. Cancellation or a new gesture invalidates the pending swap.
  Future<bool> commitFloatingPaths({bool Function()? stillOpen}) async {
    final edit = _selectionEdit, indices = edit?.paths;
    if (edit == null || indices == null || !_canFloatPaths) return false;
    final layer = activeLayer, pose = edit.pose;
    final source = vectorSource(layer)!;
    final next = transformPaths(source, indices, pose);
    if (next.metadata == source.metadata) {
      cancelFloatingMove();
      return false;
    }
    return _commitVector(
      next,
      replace: layer,
      floating: edit,
      stillOpen: () => identical(edit.pose, pose) && identical(region, edit.original) &&
          activeLayer == layer && _canFloatPaths && stillOpen?.call() != false,
    );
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
    region = edit.original;
    _selectionEdit = null;
  }

  void previewSelection(
    PixelTransform transform, {
    Set<String> hiddenParts = const {},
    PixelSelection? source,
  }) {
    if (!transform.valid) return;
    _selectionEdit ??= _captureSelection(floating: false, source: source);
    final edit = _selectionEdit;
    if (edit == null || edit.floating) return;
    if (hiddenParts.isNotEmpty && edit.paintLayers.isNotEmpty) {
      for (final l in _layers) {
        if (hiddenParts.contains(l.id) && l.part != null && !l.visible &&
            !l.locked && !l.alphaLocked && l.photo == null) {
          edit.paintLayers.add(l);
        }
      }
    }
    _previewTransform(edit, transform);
  }

  void _previewTransform(_SelectionEdit edit, PixelTransform transform) {
    _restoreSelectionTiles(edit);
    region = edit.source;
    if (transform.translationOnly && transform.offset == Offset.zero) return;
    _pickPaint(edit);
    final transformed = edit.source.transformed(transform, _canvasRect);
    for (final entry in edit.pixels.entries) {
      _transformPixels(edit.source, transformed, entry.key, entry.value,
          transform, edit.before[entry.key] = {});
    }
    for (final entry in edit.renderedPhotos.entries) {
      final tiles = entry.key.tiles;
      final before = edit.before[entry.key] = {};
      for (final key in {...tiles.keys, ...entry.value.keys}) {
        before[key] = tiles[key];
        _touch(key);
      }
      tiles
        ..clear()
        ..addAll(entry.value);
    }
    edit.renderedPhotos.clear();
    region = transformed;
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
      return _bilinearInk(
        pixelAt(left, top),
        pixelAt(left + 1, top),
        pixelAt(left, top + 1),
        pixelAt(left + 1, top + 1),
        u,
        v,
      );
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
    if (edit == null || edit.paths != null) return false;
    if (edit.photos.isNotEmpty &&
        !edit.unchanged &&
        edit.renderedPose != edit.pose)
      return false;
    if (edit.floating && !edit.unchanged) _previewTransform(edit, edit.pose);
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
      selectedBefore: keepSelection ? edit.original : null,
      selectedAfter: keepSelection ? after : null,
    );
    return true;
  }
}

int _bilinearInk(int tl, int tr, int bl, int br, double u, double v) {
  double alpha = 0, red = 0, green = 0, blue = 0;
  void add(int pixel, double weight) {
    final a = (pixel >>> 24) * weight;
    alpha += a;
    red += (pixel >>> 16 & 255) * a;
    green += (pixel >>> 8 & 255) * a;
    blue += (pixel & 255) * a;
  }

  add(tl, (1 - u) * (1 - v));
  add(tr, u * (1 - v));
  add(bl, (1 - u) * v);
  add(br, u * v);
  if (alpha.round() == 0) return 0;
  return alpha.round() << 24 |
      (red / alpha).round() << 16 |
      (green / alpha).round() << 8 |
      (blue / alpha).round();
}
