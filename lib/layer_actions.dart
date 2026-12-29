part of 'sketch.dart';

/// The display number follows the slot. IDs, names and links stay with the art.
String layerNumber(int n) {
  assert(n > 0 && n <= Sketch.maxLayers);
  const ones = ['', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
  final tens = n ~/ 10;
  return '${tens > 1 ? ones[tens] : ''}${tens > 0 ? '十' : ''}${ones[n % 10]}';
}

extension LayerActions on Sketch {
  String get layerPosition =>
      '${layerNumber(activeLayer + 1)} / ${layerNumber(layerCount)}';

  bool canEditPaint(int index) => layerCapabilities(index).canPaint;

  /// The original stays in the stack. Hiding a layer that supplies another
  /// layer's mask, adjustment or character would change the rest of the art.
  String? paintCopyUnavailableReason(int index) {
    if (!_validLayer(index) || _layers[index].vectorSource == null) {
      return 'Choose an SVG layer.';
    }
    if (_before != null || liveRecording || hasFloatingMove) {
      return 'Finish the current edit first.';
    }
    if (layerCount >= Sketch.maxLayers) return 'Free a layer slot first.';
    final source = _layers[index];
    if (source.userLocked) return 'Unlock this SVG first.';
    if (!source.shown) return 'Show this SVG and its group first.';
    if (source.existingTiles.isEmpty) return 'No visible paths to copy.';
    if (source.reference) return 'Turn off Reference first.';
    if (source.part != null) return 'This is a character part.';
    for (final other in _layers) {
      if (other.clipSourceId == source.id) return 'Used as a clipping mask.';
      if (other.filterSourceId == source.id ||
          other.colorize?.lineArtId == source.id ||
          other.colorize?.hintsId == source.id) {
        return 'Used by an adjustment layer.';
      }
    }
    if (videoEdit?.clips.any((clip) => clip.abovePaintLayer == source.id) ??
        false) {
      return 'Move the media overlay first.';
    }
    return null;
  }

  /// Explicit raster alternative. Share the immutable committed buffers only
  /// until the first paint edit replaces them. Preserve shared backgrounds in
  /// animations without turning a still drawing into an animation.
  bool makePaintCopy(int index) {
    if (paintCopyUnavailableReason(index) != null) return false;
    final source = _layers[index];
    final paint = _Layer(name: '${source.name} paint')
      ..frameId = frameId(selectedFrame)
      ..group = source.group
      ..opacity = source.opacity
      ..blendMode = source.blendMode
      ..clipSourceId = source.clipSourceId;
    if (hasAnimationTimeline) paint.backgroundTiles = {};
    paint.tiles.addAll(source.existingTiles);
    return _insertLayers(
      [paint],
      index + 1,
      0,
      onToggle: (adding) {
        source.visible = !adding;
        _touchLayerAppearance(source);
      },
    );
  }

  /// Keep an in-document copy of the current cel. Committed tiles are
  /// copy-on-write, just like duplicated frames.
  bool copyPaint(int index) {
    final layer = _layers[index];
    if (layer.photo != null || layer.vectorSource != null || layer.existingTiles.isEmpty) return false;
    _copiedPaint = (
      name: layer.name,
      width: width,
      height: height,
      tiles: {
        for (final entry in layer.existingTiles.entries)
          entry.key: layer.paintTile(entry.value)!,
      },
    );
    return true;
  }

  bool get canPastePaint =>
      _copiedPaint?.width == width &&
      _copiedPaint?.height == height &&
      layerCount < Sketch.maxLayers &&
      mediaDrawingActive;
  bool pastePaint() {
    final source = _copiedPaint;
    if (!canPastePaint || source == null) return false;
    final pasted = _Layer(name: '${source.name} copy')
      ..frameId = frameId(selectedFrame);
    pasted.tiles.addAll(source.tiles);
    return _insertLayer(pasted);
  }

  /// A normal paint layer at zero opacity supplies editable coverage. The
  /// existing clip compositor reads alpha independently of display opacity.
  bool addCoverageMask() {
    final target = _layers[_active];
    if (layerCount >= Sketch.maxLayers ||
        target.userLocked ||
        target.clipSourceId != null ||
        columns * rows > undoBudgetTiles)
      return false;
    final white = Uint32List(Sketch.tilePixels)
      ..fillRange(0, Sketch.tilePixels, 0xffffffff);
    final mask = _Layer(name: 'Mask')
      ..opacity = 0
      ..backgroundTiles = {};
    for (int y = 0; y < rows; y++) {
      for (int x = 0; x < columns; x++) {
        final w = math.min(Sketch.tileSize, width - x * Sketch.tileSize);
        final h = math.min(Sketch.tileSize, height - y * Sketch.tileSize);
        var tile = white;
        if (w != Sketch.tileSize || h != Sketch.tileSize) {
          tile = Uint32List(Sketch.tilePixels);
          for (int row = 0; row < h; row++) {
            tile.fillRange(
              row * Sketch.tileSize,
              row * Sketch.tileSize + w,
              0xffffffff,
            );
          }
        }
        mask.tiles[y * Sketch._stride + x] = tile;
      }
    }
    return _insertLayer(
      mask,
      onToggle: (added) {
        target.clipSourceId = added ? mask.id : null;
        _touchLayerAppearance(target);
      },
    );
  }

  /// Replace only changed tiles and commit the entire command as one edit.
  bool recolorPaint({required bool invert}) {
    if (!canEditPaint(_active) || layerLinkedColor(_active) != null)
      return false;
    final layer = _layers[_active];
    final sparse = invert || layer.alphaLocked;
    final size = Sketch.tileSize;
    if (!sparse && rows * columns > undoBudgetTiles) return false;
    cancel();
    final before = <int, Uint32List?>{};
    final keys = sparse
        ? layer.existingTiles.keys.toList()
        : [
            for (int y = 0; y < rows; y++)
              for (int x = 0; x < columns; x++) y * Sketch._stride + x,
          ];
    for (final key in keys) {
      final old = layer.tiles[key];
      final w = math.min(size, width - key % Sketch._stride * size);
      final h = math.min(size, height - key ~/ Sketch._stride * size);
      final next = Uint32List(Sketch.tilePixels);
      bool changed = false;
      for (int y = 0; y < h; y++) {
        for (int p = y * size; p < y * size + w; p++) {
          final src = old?[p] ?? 0;
          final value = invert
              ? (src >>> 24 == 0 ? 0 : src ^ 0xffffff)
              : layer.alphaLocked
              ? Sketch._preserveAlpha(src, color)
              : color;
          next[p] = value;
          changed |= value != src;
        }
      }
      if (!changed) continue;
      before[key] = old;
      layer.tiles[key] = next;
      _touch(key);
    }
    if (before.isEmpty) return false;
    _rememberTileChanges(layer, before, before.length);
    return true;
  }

  /// Coalesce identical spans across scanlines before building the selection.
  /// The limit bounds path complexity for noisy, highly fragmented artwork.
  bool selectLayerPixels(int index) {
    final layer = _layers[index];
    final rects = <Rect>[];
    const size = Sketch.tileSize;
    for (final entry in layer.existingTiles.entries) {
      final x0 = entry.key % Sketch._stride * size,
          y0 = entry.key ~/ Sketch._stride * size;
      final data = entry.value;
      var previous = <(int, int), int>{};
      for (int y = 0; y < size && y + y0 < height; y++) {
        final current = <(int, int), int>{};
        int x = 0;
        while (x < size && x + x0 < width) {
          if (data[y * size + x] >>> 24 == 0) {
            x++;
            continue;
          }
          final start = x;
          while (x < size && x + x0 < width && data[y * size + x] >>> 24 != 0) {
            x++;
          }
          final old = previous[(start, x)];
          final r = Rect.fromLTWH(
            (x0 + start).toDouble(),
            (y0 + y).toDouble(),
            (x - start).toDouble(),
            1,
          );
          current[(start, x)] = old ?? rects.length;
          if (old != null) {
            rects[old] = rects[old].expandToInclude(r);
          } else {
            if (rects.length >= 32768)
              throw const FormatException(
                'Too many separate areas. Select a smaller area with the wand.',
              );
            rects.add(r);
          }
        }
        previous = current;
      }
    }
    if (rects.isEmpty) return false;
    region = PixelSelection.coverage(rects);
    return true;
  }
}
