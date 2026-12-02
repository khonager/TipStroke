part of 'sketch.dart';

extension SketchEffects on Sketch {
  (int, int, Uint32List) effectPreview(int index, int maxEdge) {
    final layer = _layers[index];
    final source =
        _layers.where((l) => l.id == layer.filterSourceId).firstOrNull ?? layer;
    final scale = math.min(1.0, maxEdge / math.max(width, height));
    final w = math.max(1, (width * scale).round()),
        h = math.max(1, (height * scale).round());
    final input = _capture(source);
    final pixels = Uint32List(w * h);
    for (int y = 0; y < h; y++)
      for (int x = 0; x < w; x++) {
        pixels[y * w + x] = input.read(
          ((x + .5) * width / w).floor(),
          ((y + .5) * height / h).floor(),
        );
      }
    return (w, h, pixels);
  }

  String layerId(int i) => _layers[i].id;
  ColorizeInputs? colorizeInputs(int i) => _layers[i].colorize;
  FilterSettings? layerFilter(int i) => _layers[i].filter;
  int indexOfLayerId(String id) => _layers.indexWhere((l) => l.id == id);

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

  FilterInput _capture(_Layer layer) => FilterInput(
    width,
    height,
    Sketch.tileSize,
    Sketch._stride,
    Map.of(layer.tiles),
    region,
  );
  bool _current(_Layer layer, String frame, FilterInput input) =>
      width == input.width &&
      height == input.height &&
      _layers.contains(layer) &&
      layer.frameId == frame &&
      identical(region, input.selection) &&
      input.tiles.length == layer.tiles.length &&
      input.tiles.entries.every(
        (entry) => identical(entry.value, layer.tiles[entry.key]),
      );

  Future<bool> applyFilter(
    int index,
    FilterSettings settings, {
    bool preserveSource = true,
  }) async {
    if (!_validLayer(index) || _layers[index].locked || !settings.valid)
      return false;
    cancel();
    final layer = _layers[index];
    final source =
        _layers.where((l) => l.id == layer.filterSourceId).firstOrNull ?? layer;
    final oldResult = source == layer ? null : layer;
    if (source.tiles.isEmpty)
      throw const FormatException('The layer has no painted pixels.');
    final create =
        oldResult == null && (preserveSource || source.photo != null);
    if (create && layerCount >= Sketch.maxLayers)
      throw const FormatException('The layer limit has been reached.');
    final input = _capture(source), frame = source.frameId;
    final prior = _capture(layer);
    final output = await filterInWorker(input, settings);
    if (!_current(source, frame, input) || !_current(layer, frame, prior))
      return false;
    if (create) {
      final result = _Layer(name: '${source.name} · ${settings.kind.label}')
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
    if (!_validLayer(lines) ||
        !_validLayer(hints) ||
        lines == hints ||
        (updateOutput != null &&
            (!_validLayer(updateOutput) ||
                updateOutput == hints ||
                updateOutput == lines)))
      return false;
    if (updateOutput == null && layerCount >= Sketch.maxLayers)
      throw const FormatException('The layer limit has been reached.');
    cancel();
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
    if (!_current(a, af, ink) ||
        !_current(b, bf, seeds) ||
        (target != null && !_current(target, tf!, prior!)))
      return false;
    if (target != null)
      return _replaceGenerated(target, output, colorize: data);
    return _installGenerated(
      _Layer(name: 'Colorize')..colorize = data,
      output,
      math.min(_layers.indexOf(a), _layers.indexOf(b)),
    );
  }

  bool _replaceGenerated(
    _Layer target,
    SparsePixels next, {
    FilterSettings? filter,
    ColorizeInputs? colorize,
  }) {
    final frame = target.frameId;
    Map<int, Uint32List> replacement = next;
    void swap() {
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
    generated.groupId = hide?.groupId;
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
      for (final layer in [..._layers, generated])
        layer.tiles.keys.forEach(_touch);
    }

    selection = null;
    swap();
    _remember(pixels.length, swap);
    return true;
  }
}
