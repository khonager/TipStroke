part of 'sketch.dart';

extension LassoFill on Sketch {
  LassoFillStroke? beginLassoFill(Offset point) {
    cancel();
    if (!activeLayerVisible ||
        _layers[_active].locked ||
        _layers[_active].photo != null ||
        !_ensureWritableVideoCel())
      return null;
    final transaction = _before = {};
    beginPaintInside();
    return LassoFillStroke._(this, transaction, point);
  }
}

/// Adding a vertex toggles the even-odd interior of just the triangle between
/// the first vertex, previous tip and new tip. Retracing toggles it back. Each
/// copy keeps four subpixel samples per reached pixel for antialiased edges.
class LassoFillStroke {
  LassoFillStroke._(this.doc, this.transaction, Offset first)
    : ink = doc.color,
      opacity = doc.tipOpacity,
      anchors = doc.brushAidCopies(first).toList() {
    previous = anchors;
    coverage = [for (final _ in anchors) <int, Uint8List>{}];
  }
  final Sketch doc;
  final _TileState transaction;
  final int ink;
  final double opacity;
  final List<Offset> anchors;
  late List<Offset> previous;
  late final List<Map<int, Uint8List>> coverage;

  void extend(Offset point) {
    if (!identical(doc._before, transaction) || !point.isFinite) return;
    final next = doc.brushAidCopies(point).toList();
    if (next.length != anchors.length) return;
    for (var i = 0; i < next.length; i++) {
      _triangle(i, anchors[i], previous[i], next[i]);
    }
    previous = next;
  }

  void _triangle(int copy, Offset a, Offset b, Offset c) {
    if (a == b || b == c || a == c) return;
    final ymin = math
        .min(a.dy, math.min(b.dy, c.dy))
        .floor()
        .clamp(0, doc.height);
    final ymax = math
        .max(a.dy, math.max(b.dy, c.dy))
        .ceil()
        .clamp(0, doc.height);
    (double, double) span(double y) {
      double lo = double.infinity, hi = double.negativeInfinity;
      void edge(Offset u, Offset v) {
        if ((u.dy > y) == (v.dy > y)) return;
        final x = u.dx + (y - u.dy) * (v.dx - u.dx) / (v.dy - u.dy);
        lo = math.min(lo, x);
        hi = math.max(hi, x);
      }

      edge(a, b);
      edge(b, c);
      edge(c, a);
      return (lo, hi);
    }

    final layer = doc._layers[doc._active], tiles = layer.tiles;
    final constrained =
        doc._inside || layer.alphaLocked || doc._layers.any((l) => l.reference);
    final region = doc.region;
    const n = Sketch.tileSize;
    const samples = [0, 1, 1, 2, 1, 2, 2, 3, 1, 2, 2, 3, 2, 3, 3, 4];
    for (int y = ymin; y < ymax; y++) {
      final (topL, topR) = span(y + .25);
      final (lowL, lowR) = span(y + .75);
      final left = math.min(topL, lowL), right = math.max(topR, lowR);
      if (!(left < right)) continue;
      final end = right.ceil().clamp(0, doc.width);
      int x = left.floor().clamp(0, doc.width);
      while (x < end) {
        final tileX = x ~/ n, key = y ~/ n * Sketch._stride + tileX;
        final tileEnd = math.min(end, (tileX + 1) * n);
        final maskTile = coverage[copy].putIfAbsent(
          key,
          () => Uint8List(Sketch.tilePixels),
        );
        final otherMasks = [
          for (var i = 0; i < coverage.length; i++)
            if (i != copy && coverage[i][key] != null) coverage[i][key]!,
        ];
        var current = tiles[key],
            owned = transaction.containsKey(key),
            touched = false;
        final originalTile = owned ? transaction[key] : current;
        var pos = y % n * n + x % n;
        for (; x < tileEnd; x++, pos++) {
          if (region != null && !region.contains(x, y)) continue;
          int toggled = 0;
          if (x + .25 >= topL && x + .25 < topR) toggled |= 1;
          if (x + .75 >= topL && x + .75 < topR) toggled |= 2;
          if (x + .25 >= lowL && x + .25 < lowR) toggled |= 4;
          if (x + .75 >= lowL && x + .75 < lowR) toggled |= 8;
          if (toggled == 0) continue;
          maskTile[pos] ^= toggled;
          var mask = maskTile[pos];
          for (int i = 0; i < otherMasks.length; i++) {
            mask |= otherMasks[i][pos];
          }
          final original = originalTile?[pos] ?? 0;
          final value = mask == 0
              ? original
              : doc._inkOver(original, ink, opacity * samples[mask] / 4);
          if (constrained) {
            // Apply masks to the original each time, so soft coverage and alpha
            // locks don't compound as the live outline crosses the same pixel.
            if (owned && current != null && current[pos] != original) {
              current[pos] = original;
              touched = true;
            }
            doc._write(x, y, value);
            if (!owned && transaction.containsKey(key)) {
              owned = true;
              current = tiles[key];
            }
          } else if ((current?[pos] ?? 0) != value) {
            if (!owned) {
              transaction[key] = originalTile;
              current = tiles[key] = originalTile == null
                  ? Uint32List(Sketch.tilePixels)
                  : Uint32List.fromList(originalTile);
              owned = true;
            }
            current![pos] = value;
            touched = true;
          }
        }
        if (touched) doc._touch(key);
      }
    }
  }

  bool finish() {
    if (!identical(doc._before, transaction)) return false;
    final tiles = doc._layers[doc._active].tiles;
    transaction.removeWhere((key, original) {
      final current = tiles[key];
      if (current == null) return original == null;
      for (int i = 0; i < current.length; i++) {
        if (current[i] != (original?[i] ?? 0)) return false;
      }
      if (original == null) {
        tiles.remove(key);
      } else {
        tiles[key] = original;
      }
      return true;
    });
    return doc.finish();
  }
}
