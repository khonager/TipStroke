part of 'sketch.dart';

extension FloodFill on Sketch {
  /// Speculative preparation reads the current cel without creating one or changing history.
  PreparedFill? prepareFill(int x, int y, int ink, {int tolerance = 0}) {
    final layer = _layers[_active];
    if (_before != null ||
        !_hasActiveCel ||
        !layer.visible ||
        layer.locked ||
        layer.activePhoto != null ||
        layer.alphaLocked ||
        _layers.any((l) => l.reference) ||
        x < 0 ||
        y < 0 ||
        x >= width ||
        y >= height ||
        !selectionContains(x, y))
      return null;
    return PreparedFill._(this, layer, x, y, ink, tolerance);
  }

  /// Four-connected fill on the active paint layer. Yields periodically so even
  /// a large fill can show progress, and commits the whole operation as one edit.
  Future<bool> fillAt(
    int startX,
    int startY, {
    int tolerance = 0,
    PreparedFill? prepared,
    void Function(PreparedFill)? onPreparing,
  }) async {
    if (prepared != null && !prepared.matches(this, color, tolerance)) {
      prepared.cancel();
      prepared = null;
    }
    var plan =
        prepared ?? prepareFill(startX, startY, color, tolerance: tolerance);
    if (plan != null) {
      onPreparing?.call(plan);
      await plan.finishPreparation();
      if (!plan.matches(this, color, tolerance)) return false;
      // A tiny move can cross a closed line. Only reuse the hover seed when it
      // actually reaches the released pixel and both seeds have the same color.
      if ((plan.x != startX || plan.y != startY) &&
          !plan.containsSeed(startX, startY)) {
        plan.cancel();
        plan = prepareFill(startX, startY, color, tolerance: tolerance);
        if (plan == null) return false;
        onPreparing?.call(plan);
        await plan.finishPreparation();
      }
      return plan.commit();
    }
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

/// Copy-on-write scanline fill. Hover and drop advance the same resumable work;
/// the sketch only sees complete, validated tiles when the drop commits.
class PreparedFill {
  PreparedFill._(this.doc, this.layer, this.x, this.y, this.ink, this.tolerance)
    : source = Map.of(layer.tiles),
      generation = doc.generation,
      frame = layer.frameId,
      selection = doc.region,
      revisions = List.of(doc.revisions),
      width = doc.width,
      height = doc.height,
      target = doc.read(x, y) {
    if (target != ink || tolerance != 0) pending.add(y * width + x);
  }
  final Sketch doc;
  final _Layer layer;
  final int x, y, ink, tolerance, width, height, generation, target;
  final String frame;
  final PixelSelection? selection;
  final List<int> revisions;
  final Map<int, Uint32List> source;
  final _after = <int, Uint32List>{};
  final visited = <int, Uint8List>{};
  final pending = <int>[];
  bool _cancelled = false;
  Future<void>? _warming;
  bool get complete => pending.isEmpty;
  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    pending.clear();
    _after.clear();
    visited.clear();
    source.clear();
  }

  bool matches(Sketch current, int color, int margin) {
    if (_cancelled ||
        !identical(current, doc) ||
        doc.generation != generation ||
        doc._before != null ||
        !identical(layer, doc._layers[doc._active]) ||
        !doc._hasActiveCel ||
        layer.frameId != frame ||
        !identical(selection, doc.region) ||
        !layer.visible ||
        layer.locked ||
        layer.activePhoto != null ||
        layer.alphaLocked ||
        doc._layers.any((l) => l.reference) ||
        color != ink ||
        tolerance != margin ||
        revisions.length != doc.revisions.length)
      return false;
    for (var i = 0; i < revisions.length; i++) {
      if (revisions[i] != doc.revisions[i]) return false;
    }
    return true;
  }

  int _key(int x, int y) =>
      (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
  int _bit(int x, int y) =>
      y % Sketch.tileSize * Sketch.tileSize + x % Sketch.tileSize;

  bool containsSeed(int px, int py) {
    if (px < 0 || py < 0 || px >= width || py >= height) return false;
    final key = _key(px, py), bit = _bit(px, py);
    return (source[key]?[bit] ?? 0) == target &&
        ((visited[key]?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0;
  }

  bool _available(int px, int py) {
    if (px < 0 ||
        py < 0 ||
        px >= width ||
        py >= height ||
        (selection != null && !selection!.contains(px, py)))
      return false;
    final key = _key(px, py), bit = _bit(px, py);
    if (((visited[key]?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0) return false;
    final value = source[key]?[bit] ?? 0;
    if (value == target) return true;
    if (tolerance == 0) return false;
    for (final shift in [0, 8, 16, 24]) {
      if ((((value >>> shift) & 255) - ((target >>> shift) & 255)).abs() >
          tolerance)
        return false;
    }
    return true;
  }

  void _line() {
    final point = pending.removeLast(), row = point ~/ width;
    var col = point % width;
    if (!_available(col, row)) return;
    int remaining = 512;
    while (_available(col - 1, row)) {
      col--;
      if (--remaining == 0) {
        pending.add(row * width + col);
        return;
      }
    }
    remaining = 512;
    bool above = false, below = false;
    while (_available(col, row)) {
      if (remaining-- == 0) {
        pending.add(row * width + col);
        return;
      }
      final key = _key(col, row), bit = _bit(col, row);
      (visited[key] ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
          (1 << (bit & 7));
      final tile = source[key];
      if ((tile?[bit] ?? 0) != ink) {
        (_after[key] ??= tile == null
                ? Uint32List(Sketch.tilePixels)
                : Uint32List.fromList(tile))[bit] =
            ink;
      }
      final up = _available(col, row - 1), down = _available(col, row + 1);
      if (up && !above) pending.add((row - 1) * width + col);
      if (down && !below) pending.add((row + 1) * width + col);
      above = up;
      below = down;
      col++;
    }
  }

  /// Bound speculative time and storage. Preserve progress when either limit is
  /// reached, then finish the same scan after release.
  Future<void> warm() => _warming ??= _advance(hover: true);
  Future<void> finishPreparation() async {
    if (_warming != null) await _warming;
    if (!complete) await _advance(hover: false);
  }

  Future<void> _advance({required bool hover}) async {
    int cpuMicros = 0;
    while (!complete && !_cancelled) {
      final slice = Stopwatch()..start();
      do {
        _line();
        if (hover &&
            (_after.length * Sketch.tilePixels * 4 +
                    visited.length * (Sketch.tilePixels ~/ 8)) >=
                8 * 1024 * 1024)
          return;
      } while (!complete && slice.elapsedMicroseconds < 3500);
      cpuMicros += slice.elapsedMicroseconds;
      if (hover && cpuMicros >= 150000) return;
      if (!complete) await Future<void>.delayed(Duration.zero);
    }
  }

  bool commit() {
    if (!complete || !matches(doc, doc.color, tolerance) || _after.isEmpty)
      return false;
    doc._before = {for (final key in _after.keys) key: source[key]};
    for (final entry in _after.entries) {
      layer.tiles[entry.key] = entry.value;
      doc._touch(entry.key);
    }
    return doc.finish();
  }
}
