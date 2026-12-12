import 'dart:math' as math;
import 'dart:typed_data';

/// Original artwork moves by the left and top amounts. Positive edge values add paper.
class CanvasEdges {
  const CanvasEdges(this.left, this.top, this.right, this.bottom);
  static const zero = CanvasEdges(0, 0, 0, 0);
  final int left, top, right, bottom;
  int width(int original) => original + left + right;
  int height(int original) => original + top + bottom;
  bool valid(int w, int h) =>
      width(w) >= 16 &&
      width(w) <= 8192 &&
      height(h) >= 16 &&
      height(h) <= 8192;
  CanvasEdges dragged(
    int horizontal,
    int vertical,
    int dx,
    int dy,
    int w,
    int h,
  ) => CanvasEdges(
    horizontal < 0 ? (left - dx).clamp(16 - w - right, 8192 - w - right) : left,
    vertical < 0 ? (top - dy).clamp(16 - h - bottom, 8192 - h - bottom) : top,
    horizontal > 0 ? (right + dx).clamp(16 - w - left, 8192 - w - left) : right,
    vertical > 0 ? (bottom + dy).clamp(16 - h - top, 8192 - h - top) : bottom,
  );
}

Map<int, Uint32List> shiftTiles(
  Map<int, Uint32List> source,
  int w,
  int h,
  int dx,
  int dy,
  int tileSize,
  int stride,
) {
  final result = <int, Uint32List>{};
  for (final e in source.entries) {
    final x = e.key % stride * tileSize + dx,
        y = e.key ~/ stride * tileSize + dy;
    final left = math.max(0, x),
        top = math.max(0, y),
        right = math.min(w, x + tileSize),
        bottom = math.min(h, y + tileSize);
    if (left >= right || top >= bottom) continue;
    if (x >= 0 &&
        y >= 0 &&
        x % tileSize == 0 &&
        y % tileSize == 0 &&
        right - x == tileSize &&
        bottom - y == tileSize) {
      result[y ~/ tileSize * stride + x ~/ tileSize] = e.value;
      continue;
    }
    for (int yy = top; yy < bottom; yy++) {
      for (int start = left; start < right;) {
        final end = math.min(right, (start ~/ tileSize + 1) * tileSize);
        final src = (yy - y) * tileSize + start - x;
        var found = false;
        for (int i = src; i < src + end - start; i++) {
          if (e.value[i] != 0) {
            found = true;
            break;
          }
        }
        if (found) {
          final key = yy ~/ tileSize * stride + start ~/ tileSize;
          final tile = result.putIfAbsent(
            key,
            () => Uint32List(tileSize * tileSize),
          );
          final dst = yy % tileSize * tileSize + start % tileSize;
          tile.setRange(dst, dst + end - start, e.value, src);
        }
        start = end;
      }
    }
  }
  return result;
}
