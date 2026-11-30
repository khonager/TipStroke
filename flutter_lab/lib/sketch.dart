import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

enum DrawingTool { pencil, pen, eraser, smudge, select }

class Sketch {
  static const tileSize = 128;
  static const width = 768;
  static const height = 1024;
  static const columns = width ~/ tileSize;
  static const rows = height ~/ tileSize;
  static const tilePixels = tileSize * tileSize;
  static const tileCount = columns * rows;
  final tiles = List.generate(tileCount, (_) => Uint32List(tilePixels));
  final revisions = List.filled(tileCount, 0);
  final _undo = <Map<int, Uint32List>>[];
  final _redo = <Map<int, Uint32List>>[];
  Map<int, Uint32List>? _before;
  Offset? _last;
  double _pressure = 1;
  double _tilt = 0;
  DrawingTool tool = DrawingTool.pencil;
  int color = 0xff292725;
  double size = 10;
  Rect? selection;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  int read(int x, int y) {
    if (x < 0 || x >= width || y < 0 || y >= height) return 0;
    return tiles[(y ~/ tileSize) * columns +
        x ~/ tileSize][(y % tileSize) * tileSize + x % tileSize];
  }

  void _write(int x, int y, int value) {
    final index = (y ~/ tileSize) * columns + x ~/ tileSize;
    final offset = (y % tileSize) * tileSize + x % tileSize;
    final tile = tiles[index];
    if (tile[offset] == value) return;
    _before!.putIfAbsent(index, () => Uint32List.fromList(tile));
    tile[offset] = value;
    revisions[index]++;
  }

  static int blend(int dst, int src, double coverage) {
    final sa = (src >>> 24) / 255 * coverage.clamp(0, 1);
    if (sa <= 0) return dst;
    final da = (dst >>> 24) / 255 * (1 - sa);
    final a = sa + da;
    int channel(int shift) =>
        ((((src >> shift) & 255) * sa + ((dst >> shift) & 255) * da) / a)
            .round();
    return ((a * 255).round() << 24) |
        (channel(16) << 16) |
        (channel(8) << 8) |
        channel(0);
  }

  void start(Offset point, double pressure, double tilt, double direction) {
    _before = {};
    _last = point;
    _pressure = pressure;
    _tilt = tilt;
    if (tool != DrawingTool.smudge)
      _dab(point, point, pressure, tilt, direction);
  }

  void extend(Offset point, double pressure, double tilt, double direction) {
    final previous = _last;
    if (previous == null || _before == null) return;
    final distance = (point - previous).distance;
    if (distance < .05) return;
    final spacing = math.max(
      0.65,
      size * (tool == DrawingTool.smudge ? .16 : .11),
    );
    final steps = (distance / spacing).ceil().clamp(1, 2048);
    var source = previous;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      final next = Offset.lerp(previous, point, t)!;
      _dab(
        next,
        source,
        lerpDouble(_pressure, pressure, t)!,
        lerpDouble(_tilt, tilt, t)!,
        direction,
      );
      source = next;
    }
    _last = point;
    _pressure = pressure;
    _tilt = tilt;
  }

  void _dab(
    Offset center,
    Offset previous,
    double pressure,
    double tilt,
    double direction,
  ) {
    final pencil = tool == DrawingTool.pencil;
    final radius = math.max(.75, size * (.22 + .78 * pressure) / 2);
    final wide = radius * (pencil ? 1 + 1.7 * tilt : 1);
    final sn = math.sin(direction), cs = math.cos(direction);
    final left = math.max(0, (center.dx - wide - 1).floor());
    final top = math.max(0, (center.dy - wide - 1).floor());
    final right = math.min(width, (center.dx + wide + 1).ceil());
    final bottom = math.min(height, (center.dy + wide + 1).ceil());
    if (right <= left || bottom <= top) return;
    final ox = (previous.dx - center.dx).round(),
        oy = (previous.dy - center.dy).round();
    final smudge = tool == DrawingTool.smudge;
    // Snapshot the entire source footprint before changing overlapping destination pixels.
    final pickup = smudge ? Uint32List((right - left) * (bottom - top)) : null;
    if (pickup != null) {
      for (int y = top; y < bottom; y++) {
        for (int x = left; x < right; x++) {
          pickup[(y - top) * (right - left) + x - left] = read(x + ox, y + oy);
        }
      }
    }
    for (int y = top; y < bottom; y++) {
      for (int x = left; x < right; x++) {
        final X = x + .5 - center.dx, Y = y + .5 - center.dy;
        final u = (X * cs + Y * sn) / wide, v = (Y * cs - X * sn) / radius;
        final d = math.sqrt(u * u + v * v);
        final edge = ((1 - d) * radius + .5).clamp(0.0, 1.0);
        if (edge <= 0) continue;
        final old = read(x, y);
        if (tool == DrawingTool.eraser) {
          final a = ((old >>> 24) * (1 - edge)).round();
          _write(x, y, a == 0 ? 0 : (old & 0xffffff) | (a << 24));
        } else if (pickup != null) {
          final picked = pickup[(y - top) * (right - left) + x - left];
          // Mix premultiplied colors so wet pigment can also be lifted off paper.
          final t = .65 * edge * (1 - math.min(1.0, d * d));
          final a = (old >>> 24) * (1 - t),
              b = (picked >>> 24) * t,
              alpha = a + b;
          if (alpha < .5) {
            _write(x, y, 0);
            continue;
          }
          int mix(int shift) =>
              ((((old >> shift) & 255) * a + ((picked >> shift) & 255) * b) /
                      alpha)
                  .round();
          _write(
            x,
            y,
            (alpha.round() << 24) | (mix(16) << 16) | (mix(8) << 8) | mix(0),
          );
        } else {
          var amount = edge;
          if (pencil) {
            final grain = ((x * 73856093) ^ (y * 19349663)) & 255;
            amount *= grain < 40
                ? .025
                : (.08 + grain / 255 * .28) * (.3 + .7 * pressure);
          }
          _write(x, y, blend(old, color, amount));
        }
      }
    }
  }

  bool finish() {
    _last = null;
    final before = _before;
    _before = null;
    if (before == null || before.isEmpty) return false;
    _undo.add(before);
    _redo.clear();
    while (_undo.length > 1 &&
        _undo.fold<int>(0, (sum, entry) => sum + entry.length) > 256) {
      _undo.removeAt(0);
    }
    return true;
  }

  void cancel() {
    final before = _before;
    if (before != null) _restore(before);
    _before = null;
    _last = null;
  }

  Map<int, Uint32List> _restore(Map<int, Uint32List> state) {
    final reverse = <int, Uint32List>{};
    for (final e in state.entries) {
      reverse[e.key] = tiles[e.key];
      tiles[e.key] = e.value;
      revisions[e.key]++;
    }
    return reverse;
  }

  void undo() {
    if (canUndo) {
      _redo.add(_restore(_undo.removeLast()));
      selection = null;
    }
  }

  void redo() {
    if (canRedo) {
      _undo.add(_restore(_redo.removeLast()));
      selection = null;
    }
  }

  Rect? clippedSelection(Offset a, Offset b) {
    final r = Rect.fromPoints(
      a,
      b,
    ).intersect(const Rect.fromLTWH(0, 0, width * 1.0, height * 1.0));
    if (r.width < 1 || r.height < 1) return null;
    return Rect.fromLTRB(
      r.left.floorToDouble(),
      r.top.floorToDouble(),
      r.right.ceilToDouble(),
      r.bottom.ceilToDouble(),
    );
  }

  bool moveSelection(int dx, int dy) {
    final r = selection;
    if (r == null || (dx == 0 && dy == 0)) return false;
    final w = r.width.toInt(),
        h = r.height.toInt(),
        l = r.left.toInt(),
        t = r.top.toInt();
    dx = dx.clamp(-l, width - l - w);
    dy = dy.clamp(-t, height - t - h);
    if (dx == 0 && dy == 0) return false;
    _before = {};
    final picked = Uint32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        picked[y * w + x] = read(x + l, y + t);
        _write(x + l, y + t, 0);
      }
    }
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final xx = l + x + dx, yy = t + y + dy;
        _write(xx, yy, blend(read(xx, yy), picked[y * w + x], 1));
      }
    }
    selection = r.shift(Offset(dx.toDouble(), dy.toDouble()));
    return finish();
  }

  bool clear() {
    _before = {};
    for (var t = 0; t < tileCount; t++) {
      if (tiles[t].any((v) => v != 0)) {
        _before![t] = tiles[t];
        tiles[t] = Uint32List(tilePixels);
        revisions[t]++;
      }
    }
    selection = null;
    return finish();
  }

  Uint8List encode() {
    final data = Uint8List(8 + tileCount * tilePixels * 4);
    data.setAll(0, [84, 83, 76, 65, 66, 1, 0, 0]);
    for (var t = 0; t < tileCount; t++) {
      data.setRange(
        8 + t * tilePixels * 4,
        8 + (t + 1) * tilePixels * 4,
        tiles[t].buffer.asUint8List(),
      );
    }
    return data;
  }

  void load(Uint8List bytes) {
    if (bytes.length != 8 + tileCount * tilePixels * 4 ||
        bytes.take(8).join(',') != '84,83,76,65,66,1,0,0') {
      throw const FormatException('Unrecognized lab canvas');
    }
    for (var t = 0; t < tileCount; t++) {
      tiles[t].buffer.asUint8List().setRange(
        0,
        tilePixels * 4,
        bytes,
        8 + t * tilePixels * 4,
      );
      revisions[t]++;
    }
  }
}
