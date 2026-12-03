part of 'sketch.dart';

enum PixelTip {
  pencil('pixel-pencil-v1', 'Pixel pencil'),
  line('pixel-line-v1', 'Pixel line'),
  dither('pixel-dither-v1', 'Dither');

  const PixelTip(this.id, this.label);
  final String id;
  final String label;
}

extension PixelStroke on Sketch {
  // Save the old tiles once per stroke. Replacing the provisional line restores
  // its background without touching history or pictures retained by other cels.
  void _restorePixelLine() {
    if (_imageErase != null) _photoMask?.clear();
    final layer = _paintingLayer, base = _strokeBase!, transaction = _before!;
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

  void _pixelSegment(Offset from, Offset to, {bool replace = false}) {
    if (_eraseTargets != null && _eraseTarget == null) {
      _forEraseTargets(() => _pixelSegment(from, to, replace: replace));
      return;
    }
    if (replace) _restorePixelLine();
    final diameter = _strokeDiameter.round().clamp(1, 32);
    final offset = (diameter - 1) ~/ 2;
    final erasing = tool == DrawingTool.eraser;
    final dither = activePixelTip == PixelTip.dither && !erasing;
    final opacity = tipOpacity;
    int? prevLeft, prevTop;
    void stamp(int cx, int cy) {
      final left = cx - offset,
          top = cy - offset,
          oldLeft = prevLeft,
          oldTop = prevTop;
      prevLeft = left;
      prevTop = top;
      for (
        int y = math.max(top, 0);
        y < math.min(top + diameter, height);
        y++
      ) {
        int begin = math.max(left, 0), end = math.min(left + diameter, width);
        // Consecutive integer cells overlap. Only blend the newly covered
        // strips so large square tips take work proportional to their width.
        if (oldLeft != null &&
            oldTop != null &&
            y >= oldTop &&
            y < oldTop + diameter) {
          if (left == oldLeft) continue;
          if (left > oldLeft) {
            begin = math.max(begin, oldLeft + diameter);
          } else {
            end = math.min(end, oldLeft);
          }
        }
        for (int x = begin; x < end; x++) {
          if ((dither && (x + y).isOdd) || !selectionContains(x, y)) continue;
          if (erasing) {
            _eraseAt(x, y, opacity * (color >>> 24) / 255, accumulate: false);
          } else {
            final original = _beforePixel(x, y, read(x, y));
            _write(x, y, _inkOver(original, color, opacity));
          }
        }
      }
    }

    for (int i = 0; i < (_imageErase != null ? 1 : aids.mirrorCopies); i++) {
      prevLeft = null;
      prevTop = null;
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
