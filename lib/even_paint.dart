part of 'sketch.dart';

class _EvenPaint {
  _EvenPaint(this.reference, this.lockAlpha);
  final _Layer? reference;
  final bool lockAlpha;

  // A normal edit on the other side of a tile should not change this
  // pixel's coverage. Edited pixels are checked against the raster below.
  static Uint32List copyTile(Uint32List original) {
    final copy = Uint32List.fromList(original);
    final data = PaintCoverage.lookup(original);
    if (data != null) {
      (data.packed == null ? data : PaintCoverage(data)).attach(copy);
    }
    return copy;
  }

  final _pending = <int, PaintCoverage>{};
  Uint32List? _lastTile;
  PaintCoverage? _lastMix;

  int over(
    int key,
    int index,
    Uint32List? original,
    int pigment,
    int level,
    bool inside,
  ) {
    final old = original?[index] ?? 0;
    final rgb = pigment & 0xffffff;
    // Reference alpha is part of the incoming coverage. Applying it after
    // comparison would slowly darken feathered edges with every stroke.
    if (!inside && reference != null) {
      final mask = (reference!.tiles[key]?[index] ?? 0) >>> 24;
      level = (level * mask + 127) ~/ 255;
    }
    final alpha = ((pigment >>> 24) * level + 127) ~/ 255;
    final ink = (alpha << 24) | rgb;
    if (alpha == 0) return old;
    if (old == 0 || alpha == 255) return ink;
    if (old & 0xffffff == rgb) return old >>> 24 >= alpha ? old : ink;

    if (!identical(_lastTile, original)) {
      _lastTile = original;
      _lastMix = PaintCoverage.lookup(original!);
    }
    const side = PaintCoverage.side;
    final x = index % Sketch.tileSize, y = index ~/ Sketch.tileSize;
    final block = y ~/ side * PaintCoverage.columns + x ~/ side;
    final offset = y % side * side + x % side;
    final prior = _lastMix?.blocks[block];
    final last = prior?[offset + PaintCoverage.area] ?? 0;
    var base = inside ? old | 0xff000000 : old;
    // A clipped stroke, alpha lock or opaque span can supersede an entry.
    // Only reuse it if its blend still matches the actual pen-down pixel.
    if (last != 0 && last & 0xffffff == rgb) {
      final under = prior![offset];
      final blend = Sketch.blend(under, last, 1);
      final expected = lockAlpha ? Sketch._preserveAlpha(under, blend) : blend;
      if (expected == base) {
        if (last >>> 24 >= alpha) return old;
        base = under;
      }
    }
    final next = _pending[key] ??= PaintCoverage(_lastMix);
    next.put(block, offset, prior, base, ink);
    return Sketch.blend(base, ink, 1);
  }

  void commit(_TileState before, Map<int, Uint32List> tiles) {
    for (final entry in _pending.entries) {
      // Only publish metadata together with a real, changed tile.
      final tile = tiles[entry.key];
      if (tile != null && before.containsKey(entry.key)) {
        entry.value.attach(tile);
      }
    }
  }
}
