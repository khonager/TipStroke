part of 'sketch.dart';

enum PixelTip {
  pencil('Pixel pencil'),
  line('Pixel line'),
  dither('Dither');

  const PixelTip(this.label);
  final String label;
}

extension PixelStroke on Sketch {
  // Save the old tiles once per stroke. Replacing the provisional line restores
  // its background without touching history or pictures retained by other cels.
  void _restorePixelLine() {
    final layer = _layers[_active], base = _strokeBase!, transaction = _before!;
    if (identical(base, transaction)) {
      _swapTiles(layer, transaction);
      transaction.clear();
      return;
    }
    // Recording a progressive animation uses a fresh transaction per frame.
    for (final entry in base.entries) {
      final key = entry.key;
      transaction.putIfAbsent(key, () => layer.tiles[key]);
      final original = entry.value;
      if (original == null) {
        layer.tiles.remove(key);
      } else {
        layer.tiles[key] = Uint32List.fromList(original);
      }
      _touch(key);
    }
  }

  void _pixelSegment(Offset from, Offset to) {
    final diameter = _strokeDiameter.round().clamp(1, 32);
    final offset = (diameter - 1) ~/ 2;
    final erasing = tool == DrawingTool.eraser;
    final dither = activePixelTip == PixelTip.dither && !erasing;
    final opacity = tipOpacity;
    void stamp(int cx, int cy) {
      final left = cx - offset, top = cy - offset;
      for (
        int y = math.max(top, 0);
        y < math.min(top + diameter, height);
        y++
      ) {
        for (
          int x = math.max(left, 0);
          x < math.min(left + diameter, width);
          x++
        ) {
          if ((dither && (x + y).isOdd) || !selectionContains(x, y)) continue;
          final original = _beforePixel(x, y, read(x, y));
          int next;
          if (erasing) {
            final alpha = ((original >>> 24) * (1 - opacity)).round();
            next = alpha == 0 ? 0 : ((alpha << 24) | (original & 0xffffff));
          } else {
            next = _inkOver(original, color, opacity);
          }
          _write(x, y, next);
        }
      }
    }

    for (int i = 0; i < aids.mirrorCopies; i++) {
      final a = aids.copyPoint(from, i, documentSize),
          b = aids.copyPoint(to, i, documentSize);
      // Strict Bresenham tie handling matches the native painter. Step only
      // along the interval whose square stamp can intersect the canvas.
      final x = a.dx.floor(),
          y = a.dy.floor(),
          endX = b.dx.floor(),
          endY = b.dy.floor();
      final dx = (endX - x).abs(), dy = (endY - y).abs();
      if (dx == 0 && dy == 0) {
        stamp(x, y);
        continue;
      }
      final horizontal = dx >= dy;
      final major = horizontal ? dx : dy, minor = horizontal ? dy : dx;
      final start = horizontal ? x : y, end = horizontal ? endX : endY;
      final sign = end >= start ? 1 : -1;
      final lo = offset - diameter + 1,
          hi = (horizontal ? width : height) - 1 + offset;
      final first = math.max(0, sign > 0 ? lo - start : start - hi),
          last = math.min(major, sign > 0 ? hi - start : start - lo);
      for (int n = first; n <= last; n++) {
        final m = (2 * n * minor + major - 1) ~/ (2 * major);
        stamp(
          x + (endX >= x ? 1 : -1) * (horizontal ? n : m),
          y + (endY >= y ? 1 : -1) * (horizontal ? m : n),
        );
      }
    }
  }
}
