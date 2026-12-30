part of 'sketch.dart';

/// What can be edited without discarding this layer's source. Appearance,
/// stacking, clipping and history belong to the layer for every medium.
enum LayerMedium { paint, image, lettering, paths, adjustment }

/// Tool dispatch is a property of the target layer. The editor retains one
/// set of shortcuts, controls and gesture recognizers across media.
enum LayerOperation { draw, erase, fill, lassoFill, select, move, editPixels }

enum LayerTarget { normal, geometry, paintCopy, unavailable }

class LayerCapabilities {
  const LayerCapabilities._(this.medium, this._editable, this._available);
  final LayerMedium medium;
  final bool _editable, _available;
  // Adjustment layers can still paint their existing pixel masks.
  bool get canPaint =>
      _editable &&
      _available &&
      (medium == LayerMedium.paint || medium == LayerMedium.adjustment);
  LayerTarget target(LayerOperation operation) {
    if (medium != LayerMedium.paths) return LayerTarget.normal;
    if (operation == LayerOperation.select) return LayerTarget.normal;
    if (!canInkPaths) return LayerTarget.unavailable;
    return operation == LayerOperation.editPixels
        ? LayerTarget.paintCopy
        : LayerTarget.geometry;
  }

  bool get canInkPaths => canEditPaths && _available;
  bool get canEditPaths => _editable && medium == LayerMedium.paths;
  bool get canTransform =>
      _editable &&
      _available &&
      (medium == LayerMedium.paint ||
          medium == LayerMedium.image ||
          medium == LayerMedium.paths);
  bool get sharedSource =>
      medium == LayerMedium.paths || medium == LayerMedium.lettering;
}

extension LayerContent on Sketch {
  LayerCapabilities layerCapabilities(int i) {
    final l = _layers[i];
    final medium = l.vectorSource != null
        ? LayerMedium.paths
        : l.lettering != null
        ? LayerMedium.lettering
        : l.photo != null
        ? LayerMedium.image
        : l.filter != null
        ? LayerMedium.adjustment
        : LayerMedium.paint;
    return LayerCapabilities._(
      medium,
      !l.userLocked,
      l.shown && (mediaDrawingActive || l.backgroundTiles != null),
    );
  }

  VectorSource? vectorSource(int i) => _layers[i].vectorSource;

  /// The zoomed editor can display the paths themselves between paint planes.
  /// Keep temporary media, animation and effect projections on the ordinary
  /// tile compositor. This never changes the authoritative document pixels.
  List<({int index, double opacity, LayerBlendMode mode})>? svgDisplayStack(
    Rect visible,
  ) {
    if (!_layers.any((l) => l.vectorSource?.bounds.overlaps(visible) == true) ||
        _hasOnionNeighbors ||
        _motionLayer != null ||
        _videoEdit != null ||
        previewBase != null ||
        previewMediaAbove.isNotEmpty ||
        _fillPreview != null ||
        guides.subject != null ||
        guides.gesture != null ||
        !mediaDrawingActive) {
      return null;
    }
    final stack = <({int index, double opacity, LayerBlendMode mode})>[];
    for (final layer in _dropPreviewOrder ?? _layers) {
      if (!_displayVisible(layer) || layer.activePhoto?.coverageOnly == true) {
        continue;
      }
      final draft = identical(layer, _layerPreview?.layer)
          ? _layerPreview
          : null;
      final opacity = draft?.opacity ?? _displayOpacity(layer);
      if (opacity <= 0) continue;
      stack.add((
        index: _layers.indexOf(layer),
        opacity: opacity,
        mode: draft?.mode ?? layer.blendMode,
      ));
    }
    return stack;
  }

  bool addPathLayer() {
    if (layerCount >= Sketch.maxLayers ||
        vectorFrames != null ||
        liveRecording ||
        hasFloatingMove ||
        _before != null)
      return false;
    return _insertLayer(
      _Layer(name: 'SVG')
        ..vectorSource = VectorSource.blank(documentSize)
        ..backgroundTiles = {},
    );
  }

  Future<bool> importSvg(String svg, {String name = 'SVG'}) async =>
      commitVector(VectorSource.importSvg(svg, documentSize), name: name);

  Future<bool> transformVector(
    int index,
    PixelTransform pose, {
    Set<int>? objects,
    bool Function()? stillOpen,
  }) async {
    if (!_validLayer(index) ||
        !layerCapabilities(index).canTransform ||
        !pose.valid ||
        pose.mesh != null ||
        pose.scaleX != pose.scaleY)
      return false;
    final source = vectorSource(index);
    if (source == null) return false;
    return commitVector(
      objects == null
          ? source.transformed(
              pose.forward,
              pose.scale * pose.scaleX,
              documentSize,
            )
          : transformPaths(source, objects, pose),
      replace: index,
      stillOpen: stillOpen,
    );
  }

  /// Stop stale async projections at the command boundary. Geometry is the
  /// editable source; the sparse ARGB projection is shared by all raster
  /// consumers (eyedropper, layer picker, filters, thumbnails, PNG and replay).
  Future<bool> commitVector(
    VectorSource source, {
    int? replace,
    bool appended = false,
    String name = 'SVG',
    bool Function()? stillOpen,
  }) => _commitVector(
    source,
    replace: replace,
    appended: appended,
    name: name,
    stillOpen: stillOpen,
  );

  Future<bool> _commitVector(
    VectorSource source, {
    int? replace,
    bool appended = false,
    String name = 'SVG',
    bool Function()? stillOpen,
    _SelectionEdit? floating,
  }) async {
    // A floating placement owns its own preview. Every other edit still
    // waits until the preview has been placed or cancelled.
    bool blocked() => floating == null
        ? hasFloatingMove
        : !identical(floating, _selectionEdit);
    if (source.size != documentSize ||
        vectorFrames != null ||
        _before != null ||
        blocked() ||
        liveRecording ||
        (replace == null
            ? layerCount >= Sketch.maxLayers
            : !_validLayer(replace) ||
                  !layerCapabilities(replace).canEditPaths ||
                  vectorSource(replace)!.metadata == source.metadata))
      return false;
    final revision = artworkRevision,
        geometry = generation,
        frame = selectedFrame;
    final target = _layers[replace ?? activeLayer];
    // A new mark can only affect tiles under its control hull. Compose
    // those tiles from paths in their original order, including old marks.
    final dirty =
        appended && replace != null && target.vectorSource!.isPrefixOf(source)
        ? source.lastCoverage
        : null;
    final proof = await _vectorProjection(source, dirty: dirty);
    if (dirty != null) {
      if (proof.isEmpty) return false;
      for (final entry in target.tiles.entries) {
        proof.putIfAbsent(entry.key, () => entry.value);
      }
      if (proof.length > undoBudgetTiles) {
        throw const FormatException('Not enough layer memory for this SVG.');
      }
    }
    if (revision != artworkRevision ||
        geometry != generation ||
        frame != selectedFrame ||
        _before != null ||
        blocked() ||
        liveRecording ||
        !_validLayer(replace ?? activeLayer) ||
        !identical(_layers[replace ?? activeLayer], target) ||
        stillOpen?.call() == false)
      return false;
    if (proof.isEmpty && (replace == null || !source.isEmpty))
      throw const FormatException('No visible paths on the canvas.');
    if (replace == null) {
      return _insertLayer(
        _Layer(name: name.trim().isEmpty ? 'SVG' : name.trim())
          ..vectorSource = source
          ..backgroundTiles = proof,
        extraHistoryTiles: _sourceWeight(source),
      );
    }
    if (!layerCapabilities(replace).canEditPaths) return false;
    return _replaceSource<VectorSource>(
      target,
      source,
      proof,
      (layer) => layer.vectorSource!,
      (layer, value) => layer.vectorSource = value,
      selectedBefore: floating?.original,
      selectedAfter: floating?.original.transformed(floating.pose, _canvasRect),
      extra: math.max(
        _sourceWeight(source),
        _sourceWeight(target.vectorSource!),
      ),
    );
  }

  int _sourceWeight(VectorSource source) =>
      (source.metadata.length * 2 + Sketch.tilePixels * 4 - 1) ~/
      (Sketch.tilePixels * 4);

  Future<Map<int, Uint32List>> _vectorProjection(
    VectorSource source, {
    Rect? dirty,
  }) async {
    final proof = await source.rasterize(
      maxTiles: undoBudgetTiles,
      dirty: dirty,
    );
    final cols =
        (source.size.width.ceil() + Sketch.tileSize - 1) ~/ Sketch.tileSize;
    return {
      for (final e in proof.entries)
        (e.key ~/ cols) * Sketch._stride + e.key % cols: e.value,
    };
  }

  /// One edit and one exchange of tile ownership for a source-backed layer.
  /// Do not invalidate the order or replace the layer's identity and links.
  bool _replaceSource<T>(
    _Layer layer,
    T next,
    Map<int, Uint32List> proof,
    T Function(_Layer) get,
    void Function(_Layer, T) set, {
    int extra = 0,
    PixelSelection? selectedBefore,
    PixelSelection? selectedAfter,
  }) {
    cancel();
    var other = proof;
    var recipe = next;
    void swap() {
      _touchLayerAppearance(layer);
      final previous = get(layer), old = layer.tiles;
      if (layer.backgroundTiles != null) {
        layer.backgroundTiles = other;
      } else {
        layer.cels[layer.frameId] = other;
      }
      set(layer, recipe);
      other = old;
      recipe = previous;
      _touchLayerAppearance(layer);
    }

    swap();
    _remember(
      math.max(other.length, proof.length) + extra,
      swap,
      selectedBefore: selectedBefore,
      selectedAfter: selectedAfter,
    );
    return true;
  }
}
