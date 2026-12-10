part of 'sketch.dart';

extension SketchEffects on Sketch {
  _Layer _filterSource(_Layer layer) =>
      _layers.where((l) => l.id == layer.filterSourceId).firstOrNull ?? layer;

  bool canPreviewFilterOnCanvas(int index) {
    final layer = _layers[index];
    if (!layer.visible || layer.opacity == 0) return false;
    final source = _filterSource(layer);
    // Even the widest motion kernel reaches at most two neighboring tiles on
    // either side. Keep the transient full-resolution replacement under 3 MiB.
    final tiles = source.existingTiles;
    const limit = 48;
    if (tiles.isEmpty || tiles.length > limit) return false;
    if (math.min(tileCount, tiles.length * 25) <= limit) return true;
    if (canOverlayFilterPreview(index)) return false;
    // Adjacent source tiles share their halo. Count distinct output tiles before
    // sending lower, clipped or blended artwork to an isolated preview.
    final input = FilterInput(
      width,
      height,
      Sketch.tileSize,
      Sketch._stride,
      tiles,
    );
    const widest = FilterSettings(kind: RasterFilter.motion);
    return input.targetTiles(widest.maxRadius + 2, limit: limit).length <=
        limit;
  }

  bool canOverlayFilterPreview(int index) {
    final layer = _layers[index];
    return layer.visible &&
        layer.opacity > 0 &&
        layer.blendMode == LayerBlendMode.normal &&
        layer.clipSourceId == null &&
        layer.activePhoto?.coverageOnly != true &&
        !_hasOnionNeighbors &&
        (mediaDrawingActive || layer.backgroundTiles != null) &&
        !_layers.skip(index + 1).any((other) => other.visible);
  }

  Future<Map<int, Uint32List>?> renderFilterPreview(
    int index,
    FilterSettings settings,
  ) async {
    final layer = _layers[index], source = _filterSource(layer);
    final input = _capture(source), frame = source.frameId;
    final output = await filterInWorker(input, settings);
    if (!_current(source, frame, input) || !_layers.contains(layer))
      return null;
    return {
      for (final entry in output.entries)
        entry.key ~/ Sketch._stride * columns + entry.key % Sketch._stride:
            entry.value,
    };
  }

  Future<(int, int, Uint32List, Uint8List?)?> effectPreview(
    int index,
    int maxEdge, {
    required bool Function() stillNeeded,
  }) async {
    if (!stillNeeded()) return null;
    final source = _filterSource(_layers[index]);
    final original = source.existingTiles, linkedColor = source.linkedColor;
    final tiles = CelTiles.snapshotOf(original);
    final srcWidth = width, srcHeight = height;
    final scale = math.min(1.0, maxEdge / math.max(srcWidth, srcHeight));
    final w = math.max(1, (srcWidth * scale).round());
    final h = math.max(1, (srcHeight * scale).round());
    final xs = List.generate(w, (x) => ((x + .5) * srcWidth / w).floor());
    final ys = List.generate(h, (y) => ((y + .5) * srcHeight / h).floor());
    final pixels = Uint32List(w * h);
    final selection = region;
    final mask = selection == null ? null : Uint8List(w * h);
    const size = Sketch.tileSize;
    final slice = Stopwatch()..start();
    for (var y = 0; y < h;) {
      final tileY = ys[y] ~/ size;
      var bottom = y + 1;
      while (bottom < h && ys[bottom] ~/ size == tileY) bottom++;
      for (var x = 0; x < w;) {
        final tileX = xs[x] ~/ size;
        var right = x + 1;
        while (right < w && xs[right] ~/ size == tileX) right++;
        final key = tileY * Sketch._stride + tileX;
        final tile = tiles[key];
        if (tile != null || selection != null) {
          for (var row = y; row < bottom; row++) {
            final offset = (ys[row] % size) * size;
            for (var col = x; col < right; col++) {
              final pos = row * w + col;
              if (tile != null) pixels[pos] = linkedPaintPixel(tile[offset + xs[col] % size], linkedColor);
              if (selection != null && selection.contains(xs[col], ys[row]))
                mask![pos] = 1;
            }
          }
        }
        // The snapshot owns its decode cache. Release this tile after its final
        // sample; a large saved layer must not become resident to open a filter.
        if (tiles is CelTiles) tiles.evict();
        if (slice.elapsedMicroseconds >= 2000) {
          await Future<void>.delayed(Duration.zero);
          if (!stillNeeded()) return null;
          slice.reset();
        }
        x = right;
      }
      y = bottom;
    }
    return (w, h, pixels, mask);
  }

  String layerId(int i) => _layers[i].id;
  ColorizeInputs? colorizeInputs(int i) => _layers[i].colorize;
  FilterSettings? layerFilter(int i) => _layers[i].filter;
  int indexOfLayerId(String id) => _layers.indexWhere((l) => l.id == id);

  int get activeColorizeOutput {
    final active = _layers[_active];
    if (active.colorize != null) return _active;
    return _layers.indexWhere(
      (layer) =>
          layer.colorize?.lineArtId == active.id ||
          layer.colorize?.hintsId == active.id,
    );
  }

  bool createColorizeMask() {
    if (hasAnimationTimeline ||
        layerCount + 2 > Sketch.maxLayers ||
        _layers[_active].photo != null ||
        activeColorizeOutput >= 0)
      return false;
    final line = _layers[_active];
    final hints = _Layer(name: 'Colorize hints')..groupId = line.groupId;
    final output = _Layer(name: 'Colorize mask')..groupId = line.groupId;
    return _insertLayers(
      [output, hints],
      _active + 1,
      1,
      onToggle: (added) {
        if (!added) return;
        output.colorize = ColorizeInputs(line.id, hints.id);
        _layers.remove(output);
        _layers.insert(_layers.indexOf(line), output);
        _active = _layers.indexOf(hints);
        _additionalLayers.clear();
      },
    );
  }

  bool editColorizeHints(int outputIndex) {
    if (!_validLayer(outputIndex)) return false;
    final mask = _layers[outputIndex].colorize;
    if (mask == null) return false;
    final hints = indexOfLayerId(mask.hintsId);
    if (hints < 0 || _layers[hints].locked) return false;
    setLayerVisible(hints, true);
    selectLayer(hints);
    return true;
  }

  bool setColorizeInputs(
    int output,
    int lines,
    int hints, {
    int gap = 1,
    double threshold = .2,
    int transparentColor = 0xffff00ff,
  }) {
    if (!_validLayer(output) ||
        !_validLayer(lines) ||
        !_validLayer(hints) ||
        lines == hints ||
        lines == output ||
        hints == output)
      return false;
    return setColorizeLinks(
      output,
      ColorizeInputs(
        _layers[lines].id,
        _layers[hints].id,
        gap: gap,
        threshold: threshold,
        transparentColor: transparentColor,
      ),
    );
  }

  bool setColorizeLinks(int output, ColorizeInputs data) {
    if (!_validLayer(output)) return false;
    final validated = ColorizeInputs.fromMetadata(data.metadata);
    return _changeLayer<ColorizeInputs?>(
      output,
      validated,
      (l) => l.colorize,
      (l, v) => l.colorize = v,
    );
  }

  FilterInput _capture(_Layer layer) {
    final tiles = layer.existingTiles;
    return FilterInput(
      width, height, Sketch.tileSize, Sketch._stride,
      CelTiles.snapshotOf(tiles), region, layer.linkedColor,
    );
  }
  bool _current(_Layer layer, String frame, FilterInput input) =>
      width == input.width &&
      height == input.height &&
      _layers.contains(layer) &&
      layer.frameId == frame && layer.linkedColor == input.linkedColor &&
      identical(region, input.selection) &&
      input.tiles.length == layer.existingTiles.length &&
      input.tiles.keys.every((key) => identical(
        CelTiles.identityOf(input.tiles, key),
        CelTiles.identityOf(layer.existingTiles, key),
      ));

  Future<bool> applyFilter(
    int index,
    FilterSettings settings, {
    bool preserveSource = true,
  }) async {
    if (!_validLayer(index) || _layers[index].locked || !settings.valid)
      return false;
    cancel();
    final layer = _layers[index];
    final source = _filterSource(layer);
    final oldResult = source == layer ? null : layer;
    if (source.tiles.isEmpty)
      throw const FormatException('The layer has no painted pixels.');
    final create =
        oldResult == null && (preserveSource || source.photo != null);
    if (create && layerCount >= Sketch.maxLayers)
      throw const FormatException('The layer limit has been reached.');
    final input = _capture(source), frame = source.frameId;
    final prior = identical(source, layer) ? input : _capture(layer);
    final output = await filterInWorker(input, settings);
    if (!_current(source, frame, input) ||
        (!identical(prior, input) && !_current(layer, frame, prior)))
      return false;
    if (create) {
      final result = _Layer(name: '${source.name} · ${settings.kind.label}')
        ..groupId = source.groupId
        ..opacity = source.opacity
        ..blendMode = source.blendMode
        ..clipSourceId = source.clipSourceId
        ..filter = settings
        ..filterSourceId = source.id;
      return _installGenerated(result, output, index + 1, hide: source);
    }
    return _replaceGenerated(
      layer,
      output,
      filter: oldResult == null ? null : settings,
    );
  }

  Future<bool> generateColors(
    int lines,
    int hints, {
    int? updateOutput,
    int gap = 1,
    double threshold = .2,
    int transparentColor = 0xffff00ff,
  }) async {
    final preview = await prepareColors(
      lines,
      hints,
      updateOutput: updateOutput,
      gap: gap,
      threshold: threshold,
      transparentColor: transparentColor,
    );
    return preview?.apply() ?? false;
  }

  Future<ColorizePreview?> prepareColors(
    int lines,
    int hints, {
    int? updateOutput,
    int gap = 1,
    double threshold = .2,
    int transparentColor = 0xffff00ff,
  }) async {
    if (!_validLayer(lines) ||
        !_validLayer(hints) ||
        lines == hints ||
        (updateOutput != null &&
            (!_validLayer(updateOutput) ||
                updateOutput == hints ||
                updateOutput == lines)))
      return null;
    if (updateOutput == null && layerCount >= Sketch.maxLayers)
      throw const FormatException('The layer limit has been reached.');
    final a = _layers[lines],
        b = _layers[hints],
        target = updateOutput == null ? null : _layers[updateOutput];
    final data = ColorizeInputs.fromMetadata(
      ColorizeInputs(
        a.id,
        b.id,
        gap: gap,
        threshold: threshold,
        transparentColor: transparentColor,
      ).metadata,
    );
    final ink = _capture(a),
        seeds = _capture(b),
        prior = target == null ? null : _capture(target);
    final af = a.frameId, bf = b.frameId, tf = target?.frameId;
    final output = await colorizeInWorker(ink, seeds, data);
    bool current() =>
        _current(a, af, ink) &&
        _current(b, bf, seeds) &&
        (target == null || _current(target, tf!, prior!));
    if (!current()) return null;
    final image = snapshotForFramePreview(selectedFrame);
    image.layers[_layers.indexOf(b)].metadata['visible'] = false;
    if (target == null) {
      final displayLayer = _Layer(name: 'Colorize')
        ..id = Sketch._unusedLayerId(_layers);
      image.layers.insert(
        _layers.indexOf(a),
        SketchDiskLayer(displayLayer.metadata(), output),
      );
    } else {
      final index = _layers.indexOf(target);
      image.layers[index] = SketchDiskLayer(
        image.layers[index].metadata,
        output,
      );
    }
    return ColorizePreview._(image, () {
      if (!current() || (target?.locked ?? false)) return false;
      cancel();
      if (target != null) {
        return _replaceGenerated(target, output, colorize: data, hide: b);
      }
      return _installGenerated(
        _Layer(name: 'Colorize')
          ..groupId = a.groupId
          ..colorize = data,
        output,
        _layers.indexOf(a),
        hide: b,
      );
    });
  }

  bool _replaceGenerated(
    _Layer target,
    SparsePixels next, {
    FilterSettings? filter,
    ColorizeInputs? colorize,
    _Layer? hide,
  }) {
    var nextVisibility = false;
    final frame = target.frameId;
    Map<int, Uint32List> replacement = next;
    void swap() {
      if (hide != null && hide.visible != nextVisibility) {
        final previous = hide.visible;
        hide.visible = nextVisibility;
        nextVisibility = previous;
        _touchLayerAppearance(hide);
      }
      final old = target.cels[frame] ?? {};
      target.cels[frame] = replacement;
      for (final k in {...old.keys, ...replacement.keys}) _touch(k);
      replacement = old;
      final f = target.filter, c = target.colorize;
      target.filter = filter;
      target.colorize = colorize;
      filter = f;
      colorize = c;
    }

    final weight = target.tiles.length + next.length;
    swap();
    _remember(weight, swap);
    return true;
  }

  bool _installGenerated(
    _Layer generated,
    SparsePixels pixels,
    int pos, {
    _Layer? hide,
  }) {
    if (layerCount >= Sketch.maxLayers) return false;
    final previous = _layers[_active], wasVisible = hide?.visible ?? false;
    generated.id = Sketch._unusedLayerId(_layers);
    generated.frameId = previous.frameId;
    generated.tiles.addAll(pixels);
    void swap() {
      if (_layers.remove(generated)) {
        _active = _layers.indexOf(previous);
        if (hide != null) hide.visible = wasVisible;
      } else {
        _layers.insert(pos, generated);
        _active = pos;
        if (hide != null) hide.visible = false;
      }
      _touchLayerAppearance(generated);
      if (hide != null) _touchLayerAppearance(hide);
    }

    selection = null;
    swap();
    _remember(pixels.length, swap);
    return true;
  }
}

class ColorizePreview {
  ColorizePreview._(this.artwork, this._commit);
  final SketchDiskImage artwork;
  bool Function()? _commit;

  bool apply() {
    final commit = _commit;
    _commit = null;
    return commit?.call() ?? false;
  }
}
