part of 'sketch.dart';

/// Immutable coverage of the selected paint, retained for one shadow gesture.
class ShadowPull {
  ShadowPull._(this.layer, this.frame, this.tint);
  final _Layer layer;
  final String frame;
  final int tint;
  final _masks = <int, Uint8List>{};
  final _occupied = <Rect>[];
  Offset? _offset;
  int _alphaAt(int x, int y) {
    if (x < 0 || y < 0 || x >= Sketch.maxDimension || y >= Sketch.maxDimension)
      return 0;
    final tile =
        _masks[(y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize];
    return tile?[(y % Sketch.tileSize) * Sketch.tileSize +
            x % Sketch.tileSize] ??
        0;
  }
}

extension ShadowEditing on Sketch {
  ShadowPull? captureShadow(double opacity) {
    final selection = region;
    if (selection == null || !canTransformSelection()) return null;
    final layer = _layers[_active];
    final tintAlpha = ((color >>> 24) * opacity.clamp(0, 1)).round();
    if (tintAlpha == 0) return null;
    final source = ShadowPull._(
      layer,
      layer.frameId,
      (tintAlpha << 24) | (color & 0xffffff),
    );
    for (final entry in layer.tiles.entries) {
      final ox = entry.key % Sketch._stride * Sketch.tileSize;
      final oy = entry.key ~/ Sketch._stride * Sketch.tileSize;
      final area = Rect.fromLTWH(
        ox.toDouble(),
        oy.toDouble(),
        Sketch.tileSize.toDouble(),
        Sketch.tileSize.toDouble(),
      ).intersect(selection.bounds);
      if (area.isEmpty) continue;
      Uint8List? tile;
      int left = width, top = height, right = 0, bottom = 0;
      for (int y = area.top.floor(); y < area.bottom.ceil(); y++) {
        for (int x = area.left.floor(); x < area.right.ceil(); x++) {
          final index = (y - oy) * Sketch.tileSize + x - ox;
          final a = entry.value[index] >>> 24;
          if (a == 0 || !selection.contains(x, y)) continue;
          (tile ??= Uint8List(Sketch.tilePixels))[index] = a;
          left = math.min(left, x);
          top = math.min(top, y);
          right = math.max(right, x + 1);
          bottom = math.max(bottom, y + 1);
        }
      }
      if (tile != null) {
        source._masks[entry.key] = tile;
        source._occupied.add(
          Rect.fromLTRB(
            left.toDouble(),
            top.toDouble(),
            right.toDouble(),
            bottom.toDouble(),
          ),
        );
      }
    }
    return source._masks.isEmpty ? null : source;
  }

  /// Frame-coalesced preview uses the same transient tile transaction as a stroke.
  /// Autosave reads the unchanged tiles until finish commits the offset.
  void previewShadow(ShadowPull shadow, Offset offset) {
    if (shadow._offset == offset) return;
    cancel();
    shadow._offset = offset;
    if (offset.distance < .5 ||
        shadow.layer != _layers[_active] ||
        shadow.frame != shadow.layer.frameId ||
        !canTransformSelection())
      return;
    _before = {};
    final targets = <int>{};
    for (final box in shadow._occupied) {
      final hit = box.shift(offset).inflate(1).intersect(_canvasRect);
      if (hit.isEmpty) continue;
      for (
        int y = hit.top.floor() ~/ Sketch.tileSize;
        y <= (hit.bottom.ceil() - 1) ~/ Sketch.tileSize;
        y++
      ) {
        for (
          int x = hit.left.floor() ~/ Sketch.tileSize;
          x <= (hit.right.ceil() - 1) ~/ Sketch.tileSize;
          x++
        ) {
          targets.add(y * Sketch._stride + x);
        }
      }
    }
    final dx = offset.dx.floor(), dy = offset.dy.floor();
    final fx = offset.dx - dx, fy = offset.dy - dy;
    final a = shadow.tint >>> 24;
    for (final target in targets) {
      final x0 = target % Sketch._stride * Sketch.tileSize,
          y0 = target ~/ Sketch._stride * Sketch.tileSize;
      final x1 = math.min(width, x0 + Sketch.tileSize),
          y1 = math.min(height, y0 + Sketch.tileSize);
      for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
          final sx = x - dx, sy = y - dy;
          double coverage = shadow._alphaAt(sx, sy) * (1 - fx) * (1 - fy);
          if (fx != 0) coverage += shadow._alphaAt(sx - 1, sy) * fx * (1 - fy);
          if (fy != 0) coverage += shadow._alphaAt(sx, sy - 1) * (1 - fx) * fy;
          if (fx != 0 && fy != 0)
            coverage += shadow._alphaAt(sx - 1, sy - 1) * fx * fy;
          final alpha = (coverage * a / 255).round();
          if (alpha == 0) continue;
          final under = (alpha << 24) | (shadow.tint & 0xffffff);
          _write(
            x,
            y,
            Sketch.blend(under, read(x, y), 1),
            strokeCoverage: false,
          );
        }
      }
    }
  }
}
