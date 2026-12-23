part of 'sketch.dart';

/// On clear paper the pixel already encodes the strongest applied opacity.
/// A mixed pixel can't tell us how much ink was applied over another colour.
/// Save both inputs only where pigments mix, in copy-on-write 16 px blocks.
class _MixedPaint {
  static const side = 16;
  static const columns = Sketch.tileSize ~/ side;
  static const area = side * side;
  _MixedPaint(_MixedPaint? prior)
    : blocks =
          prior?.blocks.toList(growable: false) ??
          List<Uint32List?>.filled(columns * columns, null);

  final List<Uint32List?> blocks;

  void put(int block, int offset, Uint32List? prior, int base, int ink) {
    var values = blocks[block];
    if (values == null || identical(values, prior)) {
      blocks[block] = values = prior == null
          ? Uint32List(area * 2)
          : Uint32List.fromList(prior);
    }
    values[offset] = base;
    values[offset + area] = ink;
  }
}

class _EvenPaint {
  _EvenPaint(this.reference, this.lockAlpha);
  final _Layer? reference;
  final bool lockAlpha;

  // The key is the exact copy-on-write tile version. Undo restores its
  // coverage too. Never retain a tile, layer, or chain of earlier versions.
  static Expando<_MixedPaint>? _mixed;

  // A normal edit on the other side of a tile should not change this
  // pixel's coverage. Edited pixels are checked against the raster below.
  static Uint32List copyTile(Uint32List original) {
    final copy = Uint32List.fromList(original);
    final data = _mixed?[original];
    if (data != null) _mixed![copy] = data;
    return copy;
  }

  final _pending = <int, _MixedPaint>{};
  Uint32List? _lastTile;
  _MixedPaint? _lastMix;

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
    if (old == 0) return ink;
    if (old & 0xffffff == rgb) return old >>> 24 >= alpha ? old : ink;

    if (!identical(_lastTile, original)) {
      _lastTile = original;
      _lastMix = _mixed?[original!];
    }
    const side = _MixedPaint.side;
    final x = index % Sketch.tileSize, y = index ~/ Sketch.tileSize;
    final block = y ~/ side * _MixedPaint.columns + x ~/ side;
    final offset = y % side * side + x % side;
    final prior = _lastMix?.blocks[block];
    final last = prior?[offset + _MixedPaint.area] ?? 0;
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
    final next = _pending[key] ??= _MixedPaint(_lastMix);
    next.put(block, offset, prior, base, ink);
    return Sketch.blend(base, ink, 1);
  }

  void commit(_TileState before, Map<int, Uint32List> tiles) {
    for (final entry in _pending.entries) {
      // Only publish metadata together with a real, changed tile.
      final tile = tiles[entry.key];
      if (tile != null && before.containsKey(entry.key)) {
        (_mixed ??= Expando<_MixedPaint>())[tile] = entry.value;
      }
    }
  }
}
