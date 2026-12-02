part of 'sketch.dart';

extension ResolutionReduction on Sketch {
  bool canReduceResolution(int divisor) =>
      (divisor == 2 || divisor == 4) &&
      (width + divisor - 1) ~/ divisor >= 16 &&
      (height + divisor - 1) ~/ divisor >= 16 &&
      _before == null &&
      !liveRecording &&
      !revealArmed;

  /// Resample every paint cel and update every photo pose from its original image.
  /// Prepare the replacement before changing the document, then discard prior
  /// history, whose tile coordinates belong to the old resolution.
  Future<bool> reduceResolution(int divisor) async {
    if (!canReduceResolution(divisor)) return false;
    final w = (width + divisor - 1) ~/ divisor;
    final h = (height + divisor - 1) ~/ divisor;
    final originalGeneration = generation, frame = selectedFrame;
    final oldUndo = _undo.lastOrNull, oldRedo = _redo.lastOrNull;
    final stores = <Map<int, Uint32List>, Map<int, Uint32List>>{};
    final poses = <_Layer, (PhotoLayer, Map<String, PhotoLayer>)>{};
    final yieldTimer = Stopwatch()..start();
    for (final layer in _layers) {
      final photo = layer.photo;
      if (photo != null) {
        final reduced = <PhotoLayer, PhotoLayer>{};
        PhotoLayer pose(PhotoLayer p) => reduced.putIfAbsent(
          p,
          () => p.positioned(
            p.x / divisor,
            p.y / divisor,
            p.scale / divisor,
            p.angle,
          ),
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
            _reduceTile(target, e.key, e.value, divisor);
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
        !canReduceResolution(divisor))
      return false;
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
    _undo.clear();
    _redo.clear();
    _setGeometry(w, h);
    return true;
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
