part of 'sketch.dart';

extension SmartSelection on Sketch {
  /// Read the whole active cel, independent of the existing selection.
  /// The caller can then add, subtract or intersect the result.
  Future<PixelSelection?> smartSelection(
    int x,
    int y, {
    bool automatic = false,
    int tolerance = 0,
    int gap = 0,
    bool Function()? continueWork,
  }) async {
    final layer = _layers[_active];
    if (x < 0 ||
        y < 0 ||
        x >= width ||
        y >= height ||
        layer.photo != null ||
        !_hasActiveCel ||
        !layer.shown)
      return null;
    final canvas = Offset.zero & documentSize;
    if (layer.existingTiles.isEmpty) return PixelSelection.rectangle(canvas);
    final cleanEdges = automatic && pixelTip == null;
    final seed = read(x, y);
    if (automatic) {
      // Flat colors need little tolerance. Estimate variation in the local
      // patch without letting a few high-contrast outline pixels dominate.
      tolerance = 0;
      if (cleanEdges && seed >>> 24 != 0) {
        final differences = <int>[];
        for (
          var j = math.max(0, y - 2);
          j <= math.min(height - 1, y + 2);
          j++
        ) {
          for (
            var i = math.max(0, x - 2);
            i <= math.min(width - 1, x + 2);
            i++
          ) {
            final pixel = read(i, j);
            var delta = 0;
            for (final shift in const [0, 8, 16, 24]) {
              delta = math.max(
                delta,
                (((pixel >>> shift) & 255) - ((seed >>> shift) & 255)).abs(),
              );
            }
            differences.add(delta);
          }
        }
        differences.sort();
        tolerance = (differences[differences.length ~/ 2] * 2).clamp(6, 28);
        tolerance = math.min(tolerance, (seed >>> 24) - 1);
      }
    }
    final corners = _SelectionCorners(width + 1, cleanEdges);
    final scan = PreparedFill._(
      this,
      layer,
      x,
      y,
      seed ^ 0xffffffff,
      tolerance.clamp(0, 255),
      gap.clamp(0, maxFillGap),
      corners: corners,
    );
    if (scan._uniformCanvas) return PixelSelection.rectangle(canvas);
    await scan.finishPreparation(continueWork: continueWork);
    if (!scan.complete ||
        !(continueWork?.call() ?? true) ||
        scan.generation != generation ||
        !identical(layer, _layers[_active]) ||
        scan.frame != layer.frameId ||
        !identical(scan.tileRevision, _preparedFillRevision))
      return null;
    return corners.selection(canvas, scan);
  }
}

/// XOR the corners of reached spans. Shared edges vanish, leaving just
/// turning points, even when the scan splits a long row into chunks.
class _SelectionCorners {
  _SelectionCorners(this.stride, this.cleanEdges);
  final bool cleanEdges;
  final int stride;
  final points = <int>{};

  void add(int row, int first, int end) {
    final a = row * stride + first, b = row * stride + end;
    for (final p in [a, b, a + stride, b + stride]) {
      if (!points.add(p)) points.remove(p);
    }
  }

  PixelSelection? selection(Rect canvas, PreparedFill scan) {
    if (points.isEmpty) return null;
    final sorted = points.toList()..sort();
    final across = <int, int>{}, down = <int, int>{};
    final columns = <int, int>{};
    for (var i = 0; i < sorted.length; i++) {
      final p = sorted[i], x = p % stride;
      across[p] = sorted[i ^ 1];
      final other = columns.remove(x);
      if (other == null) {
        columns[x] = p;
      } else {
        down[p] = other;
        down[other] = p;
      }
    }
    Offset point(int p) =>
        Offset((p % stride).toDouble(), (p ~/ stride).toDouble());
    final outline = <Offset>[];
    final repairs = <int>[];
    for (final start in sorted) {
      if (!points.contains(start)) continue;
      // Retrace the link to each inner contour so it contributes zero
      // area to the selection's even-odd polygon.
      final first = outline.length;
      var p = start;
      do {
        points.remove(p);
        outline.add(point(p));
        p = across[p]!;
        points.remove(p);
        outline.add(point(p));
        p = down[p]!;
      } while (p != start);
      // Ignore enclosed hairline voids in paint. Keep larger cutouts,
      // colored details and pixel art exact. Never bridge to the exterior.
      if (first > 0 &&
          cleanEdges &&
          scan.target >>> 24 >= 192 &&
          !scan.reached(start % stride, start ~/ stride)) {
        var area2 = 0.0, perimeter = 0.0;
        var prev = outline.last;
        for (var i = first; i < outline.length; i++) {
          final pt = outline[i];
          area2 += prev.dx * pt.dy - prev.dy * pt.dx;
          perimeter += (pt - prev).distance;
          prev = pt;
        }
        if (area2.abs() <= 2 * perimeter &&
            area2.abs() <= 512 &&
            perimeter <= 1024) {
          final hole = PixelSelection.polygon(outline.sublist(first), canvas);
          if (hole != null) {
            for (var y = hole.bounds.top.toInt(); y < hole.bounds.bottom; y++) {
              final edges = hole.polygonCrossings(y);
              for (var i = 0; i + 1 < edges.length; i += 2) {
                for (var x = edges[i].toInt(); x < edges[i + 1]; x++) {
                  final pixel = scan.doc.read(x, y);
                  if ((pixel >>> 24 == 0 || pixel == 0xffffffff) &&
                      !scan.reached(x, y)) {
                    repairs.add(y * stride + x);
                  }
                }
              }
            }
          }
        }
      }
      outline.add(point(start));
      if (start != sorted.first) outline.add(outline.first);
    }
    if (repairs.isNotEmpty) {
      final cleaned = _SelectionCorners(stride, false);
      cleaned.points.addAll(sorted);
      for (final p in repairs) {
        cleaned.add(p ~/ stride, p % stride, p % stride + 1);
      }
      return cleaned.selection(canvas, scan);
    }
    return PixelSelection.polygon(outline, canvas);
  }
}
