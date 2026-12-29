part of 'sketch.dart';

extension ResolutionReduction on Sketch {
  // Round partial pixels up, as for the original half/quarter reductions.
  int get minimumResolutionPercent => 1500 ~/ math.min(width, height) + 1;
  int get maximumResolutionPercent =>
      100 - (100 / math.max(width, height)).ceil();

  bool canReduceToPercent(int percent) =>
      percent >= minimumResolutionPercent &&
      percent <= maximumResolutionPercent &&
      _before == null &&
      !liveRecording &&
      !revealArmed;

  bool canReduceResolution(int divisor) =>
      (divisor == 2 || divisor == 4) && canReduceToPercent(100 ~/ divisor);

  Future<bool> reduceResolution(int divisor) => canReduceResolution(divisor)
      ? reduceToPercent(100 ~/ divisor)
      : Future.value(false);

  /// Prepare all replacement tiles before changing the document or undo history.
  Future<bool> reduceToPercent(int percent) async {
    if (!canReduceToPercent(percent)) return false;
    final w = (width * percent + 99) ~/ 100;
    final h = (height * percent + 99) ~/ 100;
    final scale = percent / 100;
    final originalGeneration = generation, frame = selectedFrame;
    final oldUndo = _undo.lastOrNull, oldRedo = _redo.lastOrNull;
    final stores = <Map<int, Uint32List>, Map<int, Uint32List>>{};
    final poses = <_Layer, (PhotoLayer, Map<String, PhotoLayer>)>{};
    final vectors = <_Layer, VectorSource>{};
    final yieldTimer = Stopwatch()..start();
    for (final layer in List.of(_layers)) {
      if (layer.vectorSource case final source?) {
        final next = source.transformed(
          (point) => point * scale, scale, Size(w.toDouble(), h.toDouble()),
        );
        vectors[layer] = next;
        stores[layer.backgroundTiles!] = await _vectorProjection(next);
        continue;
      }
      final photo = layer.photo;
      if (photo != null) {
        final reduced = <PhotoLayer, PhotoLayer>{};
        PhotoLayer pose(PhotoLayer p) => reduced.putIfAbsent(
          p,
          () =>
              p.positioned(p.x * scale, p.y * scale, p.scale * scale, p.angle),
        );
        final drawn = <PhotoLayer, Map<int, Uint32List>>{};
        Future<Map<int, Uint32List>> render(PhotoLayer original) async {
          if (drawn[original] case final cached?) return cached;
          final image = await pose(original).render(w, h, Sketch.tileSize);
          final cols = (w + Sketch.tileSize - 1) ~/ Sketch.tileSize;
          return drawn[original] = {
            for (final e in image.entries)
              e.key ~/ cols * Sketch._stride + e.key % cols: e.value,
          };
        }

        poses[layer] = (
          pose(photo),
          {for (final e in layer.photoPoses.entries) e.key: pose(e.value)},
        );
        if (layer.backgroundTiles case final bg?)
          stores[bg] = await render(photo);
        for (final e in layer.cels.entries) {
          final source =
              layer.photoPoses[e.key] ?? (e.value.isEmpty ? null : photo);
          stores[e.value] = source == null ? {} : await render(source);
        }
      } else {
        for (final source in [...layer.cels.values, ?layer.backgroundTiles]) {
          if (stores.containsKey(source)) continue;
          final target = <int, Uint32List>{};
          for (final e in source.entries) {
            if (percent == 50 || percent == 25) {
              _reduceTile(target, e.key, e.value, 100 ~/ percent);
            } else {
              _resampleTile(source, target, e.key, scale, w, h);
            }
            if (yieldTimer.elapsedMilliseconds >= 12) {
              await Future<void>.delayed(Duration.zero);
              yieldTimer.reset();
            }
          }
          stores[source] = target;
        }
      }
    }
    if (generation != originalGeneration ||
        selectedFrame != frame ||
        !identical(_undo.lastOrNull, oldUndo) ||
        !identical(_redo.lastOrNull, oldRedo) ||
        !canReduceToPercent(percent))
      return false;
    for (final e in vectors.entries) {
      e.key.vectorSource = e.value;
    }
    for (final e in poses.entries) {
      e.key.photo = e.value.$1;
      e.key.photoPoses
        ..clear()
        ..addAll(e.value.$2);
    }
    for (final e in stores.entries) {
      e.key
        ..clear()
        ..addAll(e.value);
    }
    selection = null;
    _clearHistory();
    _setGeometry(w, h);
    return true;
  }

  // Only visit destinations touched by a populated source tile. A half-pixel
  // halo includes samples straddling a transparent or neighboring tile.
  void _resampleTile(
    Map<int, Uint32List> source,
    Map<int, Uint32List> target,
    int key,
    double scale,
    int w,
    int h,
  ) {
    const n = Sketch.tileSize;
    final left = key % Sketch._stride * n, top = key ~/ Sketch._stride * n;
    int sample(int x, int y) =>
        source[y ~/ n * Sketch._stride + x ~/ n]?[y % n * n + x % n] ?? 0;
    final x0 = math.max(0, ((left - .5) * scale).floor());
    final x1 = math.min(w, ((left + n + .5) * scale).ceil());
    final y0 = math.max(0, ((top - .5) * scale).floor());
    final y1 = math.min(h, ((top + n + .5) * scale).ceil());
    for (var y = y0; y < y1; y++) {
      final sy = math.min(height - 1.0, (y + .5) / scale - .5);
      final iy = sy.floor(), jy = math.min(iy + 1, height - 1);
      for (var x = x0; x < x1; x++) {
        final sx = math.min(width - 1.0, (x + .5) / scale - .5);
        final ix = sx.floor(), jx = math.min(ix + 1, width - 1);
        final color = _bilinearInk(
          sample(ix, iy),
          sample(jx, iy),
          sample(ix, jy),
          sample(jx, jy),
          sx - ix,
          sy - iy,
        );
        if (color == 0) continue;
        final dst = y ~/ n * Sketch._stride + x ~/ n;
        (target[dst] ??= Uint32List(n * n))[y % n * n + x % n] = color;
      }
    }
  }

  /// Linear texture filtering samples the four pixels around the output pixel
  /// center. Integral half/quarter factors keep those centers inside one tile.
  void _reduceTile(
    Map<int, Uint32List> result,
    int key,
    Uint32List pixels,
    int d,
  ) {
    const n = Sketch.tileSize;
    final left = key % Sketch._stride * n, top = key ~/ Sketch._stride * n;
    final limitX = math.min(n, width - left),
        limitY = math.min(n, height - top);
    for (int sy = 0; sy < limitY; sy += d) {
      final iy = math.min(limitY - 1, sy + d ~/ 2 - 1);
      final jy = math.min(limitY - 1, iy + 1);
      final y = (top + sy) ~/ d;
      for (int sx = 0; sx < limitX; sx += d) {
        final ix = math.min(limitX - 1, sx + d ~/ 2 - 1);
        final jx = math.min(limitX - 1, ix + 1);
        final a = pixels[iy * n + ix],
            b = pixels[iy * n + jx],
            c = pixels[jy * n + ix],
            f = pixels[jy * n + jx];
        final aa = a >>> 24, ba = b >>> 24, ca = c >>> 24, fa = f >>> 24;
        final sum = aa + ba + ca + fa, alpha = (sum + 2) ~/ 4;
        if (alpha == 0) continue;
        int channel(int k) =>
            (((a >>> k) & 255) * aa +
                ((b >>> k) & 255) * ba +
                ((c >>> k) & 255) * ca +
                ((f >>> k) & 255) * fa +
                sum ~/ 2) ~/
            sum;
        final x = (left + sx) ~/ d, dst = y ~/ n * Sketch._stride + x ~/ n;
        (result[dst] ??= Uint32List(n * n))[y % n * n + x % n] =
            alpha << 24 | channel(16) << 16 | channel(8) << 8 | channel(0);
      }
    }
  }
}
