part of 'sketch.dart';

extension SmartSelection on Sketch {
  /// Read the whole active cel, independent of the existing selection.
  /// The caller can then add, subtract or intersect the result.
  Future<PixelSelection?> smartSelection(
    int x,
    int y, {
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
    final corners = _SelectionCorners(width + 1);
    final scan = PreparedFill._(
      this,
      layer,
      x,
      y,
      read(x, y) ^ 0xffffffff,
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
    return corners.selection(canvas);
  }
}

/// XOR the corners of reached spans. Shared edges vanish, leaving just
/// turning points, even when the scan splits a long row into chunks.
class _SelectionCorners {
  _SelectionCorners(this.stride);
  final int stride;
  final points = <int>{};

  void add(int row, int first, int end) {
    final a = row * stride + first, b = row * stride + end;
    for (final p in [a, b, a + stride, b + stride]) {
      if (!points.add(p)) points.remove(p);
    }
  }

  PixelSelection? selection(Rect canvas) {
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
    for (final start in sorted) {
      if (!points.contains(start)) continue;
      // Retrace the link to each inner contour so it contributes zero
      // area to the selection's even-odd polygon.
      var p = start;
      do {
        points.remove(p);
        outline.add(point(p));
        p = across[p]!;
        points.remove(p);
        outline.add(point(p));
        p = down[p]!;
      } while (p != start);
      outline.add(point(start));
      if (start != sorted.first) outline.add(outline.first);
    }
    return PixelSelection.polygon(outline, canvas);
  }
}
