part of 'sketch.dart';

extension FloodFill on Sketch {
  /// Four-connected fill on the active paint layer. Yields periodically so even
  /// a large fill can show progress, and commits the whole operation as one edit.
  Future<bool> fillAt(int startX, int startY, {int tolerance = 0}) async {
    if (!activeLayerVisible ||
        _layers[_active].locked ||
        _layers[_active].photo != null ||
        startX < 0 ||
        startX >= width ||
        startY < 0 ||
        startY >= height ||
        !selectionContains(startX, startY))
      return false;
    cancel();
    if (!_ensureWritableVideoCel()) return false;
    final target = read(startX, startY);
    if (tolerance == 0 && target == color) return false;
    final visited = <int, Uint8List>{};
    bool available(int x, int y) {
      if (x < 0 ||
          x >= width ||
          y < 0 ||
          y >= height ||
          !selectionContains(x, y))
        return false;
      final index = (y ~/ Sketch.tileSize) * columns + x ~/ Sketch.tileSize;
      final bit = (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
      if (((visited[index]?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0)
        return false;
      final value = read(x, y);
      if (value == target) return true;
      if (tolerance == 0) return false;
      for (final shift in [0, 8, 16, 24]) {
        if ((((value >>> shift) & 255) - ((target >>> shift) & 255)).abs() >
            tolerance)
          return false;
      }
      return true;
    }

    final transaction = _before = <int, Uint32List?>{};
    final pending = [startY * width + startX];
    final clock = Stopwatch()..start();
    try {
      while (pending.isNotEmpty) {
        final point = pending.removeLast(), y = point ~/ width;
        int x = point % width;
        if (!available(x, y)) continue;
        while (available(x - 1, y)) {
          x--;
        }
        bool above = false, below = false;
        while (available(x, y)) {
          final index = (y ~/ Sketch.tileSize) * columns + x ~/ Sketch.tileSize;
          final bit =
              (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
          (visited[index] ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
              1 << (bit & 7);
          _write(x, y, color);
          final up = available(x, y - 1), down = available(x, y + 1);
          if (up && !above) pending.add((y - 1) * width + x);
          if (down && !below) pending.add((y + 1) * width + x);
          above = up;
          below = down;
          x++;
        }
        if (clock.elapsedMilliseconds >= 12) {
          await Future<void>.delayed(Duration.zero);
          if (!identical(_before, transaction)) return false;
          clock.reset();
        }
      }
      return finish();
    } catch (_) {
      cancel();
      rethrow;
    }
  }
}
