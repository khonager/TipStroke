part of 'sketch.dart';

enum ShadeTransfer { rgbOffsets, lightness, flat }

/// Compare straight RGB, leaving coverage (including antialiased edges) intact.
class ColorReplacement {
  const ColorReplacement({
    required this.source,
    required this.target,
    this.tolerance = 0,
    this.shading = ShadeTransfer.rgbOffsets,
  });
  final int source, target, tolerance;
  final ShadeTransfer shading;

  int map(int pixel) {
    if (pixel >>> 24 == 0) return pixel;
    if (tolerance == 0) {
      return (pixel ^ source) & 0xffffff == 0
          ? (pixel & 0xff000000) | (target & 0xffffff)
          : pixel;
    }
    final r = ((pixel >> 16) & 255) - ((source >> 16) & 255);
    final g = ((pixel >> 8) & 255) - ((source >> 8) & 255);
    final b = (pixel & 255) - (source & 255);
    if (r.abs() > tolerance || g.abs() > tolerance || b.abs() > tolerance) {
      return pixel;
    }
    final alpha = pixel & 0xff000000;
    if (shading == ShadeTransfer.flat) return alpha | (target & 0xffffff);
    // Keep channel differences even when adjacent colors share a lightness.
    // Clamp independently so a clipped channel cannot spill into its neighbor.
    if (shading == ShadeTransfer.rgbOffsets) {
      final red = (((target >> 16) & 255) + r).clamp(0, 255);
      final green = (((target >> 8) & 255) + g).clamp(0, 255);
      final blue = ((target & 255) + b).clamp(0, 255);
      return alpha | (red << 16) | (green << 8) | blue;
    }
    if ((target ^ source) & 0xffffff == 0) return pixel;
    // Transfer relative lightness toward black or white. A dark red shade
    // must become dark blue even when the blue component started at zero.
    int lightness(int rgb) {
      final red = (rgb >> 16) & 255, green = (rgb >> 8) & 255, blue = rgb & 255;
      return math.max(red, math.max(green, blue)) +
          math.min(red, math.min(green, blue));
    }

    final base = lightness(source), shade = lightness(pixel);
    if (shade == base) return alpha | (target & 0xffffff);
    int channel(int c) => shade < base
        ? (c * shade + base ~/ 2) ~/ base
        : 255 - ((255 - c) * (510 - shade) + (510 - base) ~/ 2) ~/ (510 - base);
    return alpha |
        (channel((target >> 16) & 255) << 16) |
        (channel((target >> 8) & 255) << 8) |
        channel(target & 255);
  }
}

extension ReplacePaint on Sketch {
  bool canReplacePaint(int index) {
    final layer = _layers[index];
    return !layer.locked &&
        layer.linkedColor == null &&
        layer.photo == null &&
        layer.photoPoses.isEmpty &&
        layer.filterSourceId == null &&
        layer.colorize == null;
  }

  /// Pick the underlying ink before layer opacity or paper changes its RGB.
  int? samplePaint(int frame, int x, int y, Set<int> layers) {
    if (x < 0 || y < 0 || x >= width || y >= height) return null;
    final key = y ~/ Sketch.tileSize * Sketch._stride + x ~/ Sketch.tileSize;
    for (var i = layerCount - 1; i >= 0; i--) {
      final layer = _layers[i];
      if (!layers.contains(i) || !layer.visible || layer.opacity == 0) continue;
      final tile = _framePreviewTile(layer, frameId(frame), key);
      final pixel =
          tile?[(y % Sketch.tileSize) * Sketch.tileSize +
              x % Sketch.tileSize] ??
          0;
      if (pixel >>> 24 != 0) return pixel | 0xff000000;
    }
    return null;
  }

  /// Stage changed tiles only. No frame switch, partial commit or mutation of
  /// buffers shared by duplicate frames and pending saves.
  Future<int> replacePaint(
    ColorReplacement rule, {
    required Set<int> layers,
    required int first,
    required int last,
    PixelSelection? area,
    Map<int, PixelSelection> overrides = const {},
    bool Function()? cancelled,
  }) async {
    if (first < 0 ||
        last >= frameCount ||
        first > last ||
        hasFloatingMove ||
        liveRecording ||
        _before != null)
      return 0;
    final revision = artworkRevision;
    final budget = undoBudgetTiles;
    final changes = <(_Layer, String?, _TileState)>[];
    final slice = Stopwatch()..start();
    int count = 0, weight = 0;
    bool stale() => revision != artworkRevision || cancelled?.call() == true;
    for (final index in layers) {
      if (!_validLayer(index) || !canReplacePaint(index)) continue;
      final layer = _layers[index];
      final shared = layer.backgroundTiles != null;
      if (shared &&
          (first != 0 || last != frameCount - 1 || overrides.isNotEmpty))
        continue;
      for (var frame = first; frame <= (shared ? first : last); frame++) {
        final id = shared ? null : frameId(frame);
        final tiles = layer.backgroundTiles ?? layer.cels[id];
        if (tiles == null || tiles.isEmpty) continue;
        final mask = overrides[frame] ?? area;
        final delta = <int, Uint32List?>{};
        for (final key in tiles.keys) {
          if (slice.elapsedMilliseconds >= 5) {
            await Future<void>.delayed(Duration.zero);
            if (stale()) return 0;
            slice.reset();
          }
          const side = Sketch.tileSize;
          final x = key % Sketch._stride * side,
              y = key ~/ Sketch._stride * side;
          if (mask != null &&
              !mask.bounds.overlaps(
                Rect.fromLTWH(
                  x.toDouble(),
                  y.toDouble(),
                  side.toDouble(),
                  side.toDouble(),
                ),
              ))
            continue;
          final tile = (tiles is CelTiles
              ? tiles.previewTile(key)
              : tiles[key])!;
          Uint32List? next;
          for (int p = 0; p < tile.length; p++) {
            final replacement = rule.map(tile[p]);
            if (tile[p] == replacement) continue;
            final px = x + p % side, py = y + p ~/ side;
            if (px >= width ||
                py >= height ||
                (mask != null && !mask.contains(px, py)))
              continue;
            (next ??= Uint32List.fromList(tile))[p] = replacement;
            count++;
          }
          if (next != null) {
            if (++weight > budget) {
              throw const FormatException(
                'Too much paint for one undo. Choose fewer frames or a smaller area.',
              );
            }
            delta[key] = next;
          }
        }
        if (delta.isNotEmpty) changes.add((layer, id, delta));
      }
    }
    if (changes.isEmpty || stale()) return 0;
    void swap() {
      for (final (layer, id, delta) in changes) {
        _swapTileMap(
          id == null ? layer.backgroundTiles! : layer.cels[id]!,
          delta,
        );
      }
    }

    swap();
    _remember(weight, swap, selectedBefore: region, selectedAfter: region);
    return count;
  }
}
