import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

enum DrawingTool { pencil, pen, eraser, smudge, select }

enum InkNib { pressure, direct, chisel, stabilized, tiltShading }

class _Layer {
  bool visible = true;
  final tiles = <int, Uint32List>{};
}

// Swapping moves tile ownership between history and the document, on both undo and redo.
class _Edit {
  _Edit(this.weight, this.swap);
  final int weight;
  final void Function() swap;
}

typedef _TileState = Map<int, Uint32List?>;

class Sketch {
  Sketch({int width = 768, int height = 1024}) {
    if (!_validSize(width, height))
      throw ArgumentError('Unsupported canvas size');
    _setGeometry(width, height);
  }

  static const tileSize = 128;
  static const tilePixels = tileSize * tileSize;
  static const maxDimension = 8192;
  static const maxLayers = 64;
  static const historyTileBudget = 256;
  // Document tile keys stay stable as canvas dimensions change.
  static const _stride = maxDimension ~/ tileSize;
  late int _width, _height;
  int get width => _width;
  int get height => _height;
  int get columns => (width + tileSize - 1) ~/ tileSize;
  int get rows => (height + tileSize - 1) ~/ tileSize;
  int get tileCount => columns * rows;
  int generation = 0;
  late List<int> revisions;
  final _layers = [_Layer()];
  int _active = 0;
  int get activeLayer => _active;
  int get layerCount => _layers.length;
  int get allocatedTileCount =>
      _layers.fold(0, (n, layer) => n + layer.tiles.length);
  bool get activeLayerVisible => _layers[_active].visible;
  bool get activeLayerOnTop =>
      activeLayerVisible && !_layers.skip(_active + 1).any((l) => l.visible);
  Iterable<Uint32List> get tiles => _layers[_active].tiles.values;

  final _undo = <_Edit>[];
  final _redo = <_Edit>[];
  _TileState? _before;
  Offset? _last;
  double _pressure = 1;
  double _tilt = 0;
  DrawingTool tool = DrawingTool.pencil;
  InkNib nib = InkNib.pressure;
  int color = 0xff292725;
  double size = 10;
  Rect? selection;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get undoCount => _undo.length;
  int get redoCount => _redo.length;

  static bool _validSize(int w, int h) =>
      w > 0 && h > 0 && w <= maxDimension && h <= maxDimension;

  void _setGeometry(int w, int h) {
    _width = w;
    _height = h;
    generation++;
    revisions = List.filled(tileCount, 0);
    for (final layer in _layers) {
      for (final key in layer.tiles.keys) {
        _touch(key);
      }
    }
  }

  void _touch(int key) {
    final x = key % _stride, y = key ~/ _stride;
    if (x < columns && y < rows) revisions[y * columns + x]++;
  }

  Uint32List? compositeTile(int index) {
    final key = (index ~/ columns) * _stride + index % columns;
    Uint32List? result;
    bool owned = false;
    for (final layer in _layers) {
      if (!layer.visible) continue;
      final tile = layer.tiles[key];
      if (tile == null) continue;
      if (result == null) {
        result = tile;
      } else {
        if (!owned) {
          result = Uint32List.fromList(result);
          owned = true;
        }
        for (var i = 0; i < tilePixels; i++) {
          final src = tile[i];
          if (src != 0) result[i] = blend(result[i], src, 1);
        }
      }
    }
    return result;
  }

  int read(int x, int y) {
    if (x < 0 || x >= width || y < 0 || y >= height) return 0;
    final tile =
        _layers[_active].tiles[(y ~/ tileSize) * _stride + x ~/ tileSize];
    return tile?[(y % tileSize) * tileSize + x % tileSize] ?? 0;
  }

  void _write(int x, int y, int value) {
    final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
    final offset = (y % tileSize) * tileSize + x % tileSize;
    final layer = _layers[_active];
    var tile = layer.tiles[key];
    if ((tile?[offset] ?? 0) == value) return;
    final before = _before!;
    if (!before.containsKey(key))
      before[key] = tile == null ? null : Uint32List.fromList(tile);
    tile ??= layer.tiles[key] = Uint32List(tilePixels);
    tile[offset] = value;
    _touch(key);
  }

  static int blend(int dst, int src, double coverage) {
    if (coverage == 1 && (dst == 0 || (src >>> 24) == 255)) return src;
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
    cancel();
    if (!activeLayerVisible) return;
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
    final fixed =
        tool == DrawingTool.pen &&
        nib != InkNib.pressure &&
        nib != InkNib.tiltShading;
    final shading = tool == DrawingTool.pen && nib == InkNib.tiltShading;
    final chisel = tool == DrawingTool.pen && nib == InkNib.chisel;
    final radius = math.max(.75, size * (fixed ? 1 : .22 + .78 * pressure) / 2);
    final minor = chisel ? radius * .32 : radius;
    if (chisel) direction = -math.pi / 4;
    final wide =
        radius *
        (shading
            ? 1 + 3 * (1.5 * tilt).clamp(0, 1)
            : pencil
            ? 1 + 1.7 * tilt
            : 1);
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
        final u = (X * cs + Y * sn) / wide, v = (Y * cs - X * sn) / minor;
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
          if (pencil || shading) {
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

  void _remember(int weight, void Function() swap) {
    _undo.add(_Edit(math.max(1, weight), swap));
    _redo.clear();
    while (_undo.length > 1 &&
        _undo.fold<int>(0, (n, e) => n + e.weight) > historyTileBudget) {
      _undo.removeAt(0);
    }
  }

  void _swapTiles(_Layer layer, _TileState state) {
    for (final key in state.keys.toList()) {
      final previous = layer.tiles.remove(key);
      final restore = state[key];
      if (restore != null) layer.tiles[key] = restore;
      state[key] = previous;
      _touch(key);
    }
  }

  bool finish() {
    _last = null;
    final before = _before;
    _before = null;
    if (before == null || before.isEmpty) return false;
    final layer = _layers[_active];
    for (final key in before.keys) {
      final tile = layer.tiles[key];
      if (tile != null && !tile.any((v) => v != 0)) layer.tiles.remove(key);
    }
    _remember(before.length, () => _swapTiles(layer, before));
    return true;
  }

  void cancel() {
    final before = _before;
    if (before != null) _swapTiles(_layers[_active], before);
    _before = null;
    _last = null;
  }

  void undo() {
    cancel();
    if (canUndo) {
      final edit = _undo.removeLast();
      edit.swap();
      _redo.add(edit);
      selection = null;
    }
  }

  void redo() {
    cancel();
    if (canRedo) {
      final edit = _redo.removeLast();
      edit.swap();
      _undo.add(edit);
      selection = null;
    }
  }

  bool selectLayer(int index) {
    if (index < 0 || index >= layerCount || index == _active) return false;
    cancel();
    selection = null;
    _active = index;
    return true;
  }

  bool addLayer() {
    if (layerCount >= maxLayers) return false;
    cancel();
    selection = null;
    final prior = _active;
    final layer = _Layer();
    _layers.insert(prior + 1, layer);
    _active = prior + 1;
    _remember(1, () {
      if (_layers.remove(layer)) {
        _active = prior;
      } else {
        _layers.insert(prior + 1, layer);
        _active = prior + 1;
      }
    });
    return true;
  }

  bool isLayerVisible(int index) => _layers[index].visible;

  bool setLayerVisible(int index, bool visible) {
    if (index < 0 || index >= layerCount || _layers[index].visible == visible)
      return false;
    cancel();
    selection = null;
    final layer = _layers[index];
    void toggle() {
      layer.visible = !layer.visible;
      layer.tiles.keys.forEach(_touch);
    }

    toggle();
    _remember(1, toggle);
    return true;
  }

  // Anchor the top-left corner. Only tiles clipped by the new boundary need history.
  bool resizeCanvas(int w, int h) {
    if (!_validSize(w, h) || (w == width && h == height)) return false;
    cancel();
    selection = null;
    final changes = <_Layer, _TileState>{};
    for (final layer in _layers) {
      final cropped = <int, Uint32List?>{};
      for (final entry in layer.tiles.entries) {
        final x = (entry.key % _stride) * tileSize,
            y = (entry.key ~/ _stride) * tileSize;
        if (x >= w || y >= h) {
          cropped[entry.key] = null;
        } else if (x + tileSize > w || y + tileSize > h) {
          final tile = Uint32List.fromList(entry.value);
          for (var row = 0; row < tileSize; row++) {
            final keep = y + row >= h ? 0 : math.min(w - x, tileSize);
            tile.fillRange(row * tileSize + keep, (row + 1) * tileSize, 0);
          }
          cropped[entry.key] = tile.any((v) => v != 0) ? tile : null;
        }
      }
      if (cropped.isNotEmpty) changes[layer] = cropped;
    }
    var nextWidth = w, nextHeight = h;
    void resize() {
      final oldWidth = width, oldHeight = height;
      changes.forEach(_swapTiles);
      _setGeometry(nextWidth, nextHeight);
      nextWidth = oldWidth;
      nextHeight = oldHeight;
    }

    resize();
    _remember(changes.values.fold(0, (n, s) => n + s.length), resize);
    return true;
  }

  Rect? clippedSelection(Offset a, Offset b) {
    final r = Rect.fromPoints(
      a,
      b,
    ).intersect(Rect.fromLTWH(0, 0, width * 1.0, height * 1.0));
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
    if (!activeLayerVisible || r == null || (dx == 0 && dy == 0)) return false;
    final w = r.width.toInt(),
        h = r.height.toInt(),
        l = r.left.toInt(),
        t = r.top.toInt();
    dx = dx.clamp(-l, width - l - w);
    dy = dy.clamp(-t, height - t - h);
    if (dx == 0 && dy == 0) return false;
    _before = {};
    final layer = _layers[_active];
    // Keep immutable source tiles in the same snapshots used by undo.
    // A large selection of empty paper needs no backing pixel buffer.
    final picked = <int, Uint32List>{};
    for (final entry in layer.tiles.entries) {
      final x = (entry.key % _stride) * tileSize,
          y = (entry.key ~/ _stride) * tileSize;
      final left = math.max(l - x, 0), right = math.min(l + w - x, tileSize);
      final top = math.max(t - y, 0), bottom = math.min(t + h - y, tileSize);
      if (left >= right || top >= bottom) continue;
      bool found = false;
      for (var row = top; row < bottom; row++) {
        for (var col = left; col < right; col++) {
          if (entry.value[row * tileSize + col] == 0) continue;
          if (!found) {
            _before![entry.key] = picked[entry.key] = Uint32List.fromList(
              entry.value,
            );
            found = true;
          }
          entry.value[row * tileSize + col] = 0;
        }
      }
      if (found) _touch(entry.key);
    }
    for (final entry in picked.entries) {
      final x = (entry.key % _stride) * tileSize,
          y = (entry.key ~/ _stride) * tileSize;
      for (
        var row = math.max(t - y, 0);
        row < math.min(t + h - y, tileSize);
        row++
      ) {
        for (
          var col = math.max(l - x, 0);
          col < math.min(l + w - x, tileSize);
          col++
        ) {
          final pixel = entry.value[row * tileSize + col];
          if (pixel == 0) continue;
          final xx = x + col + dx, yy = y + row + dy;
          _write(xx, yy, blend(read(xx, yy), pixel, 1));
        }
      }
    }
    selection = r.shift(Offset(dx.toDouble(), dy.toDouble()));
    return finish();
  }

  bool clear() {
    if (!activeLayerVisible || _layers[_active].tiles.isEmpty) return false;
    final layer = _layers[_active];
    _before = Map.of(layer.tiles);
    layer.tiles.keys.forEach(_touch);
    layer.tiles.clear();
    selection = null;
    return finish();
  }

  static const _magic = [84, 83, 76, 65, 66];

  Uint8List encode() {
    final data = Uint8List(
      24 + 8 * layerCount + (4 + tilePixels * 4) * allocatedTileCount,
    );
    data.setAll(0, _magic);
    data[5] = 2;
    final words = ByteData.sublistView(data);
    int offset = 8;
    void put(int n) {
      words.setUint32(offset, n, Endian.little);
      offset += 4;
    }

    put(width);
    put(height);
    put(layerCount);
    put(_active);
    for (final layer in _layers) {
      put(layer.visible ? 1 : 0);
      put(layer.tiles.length);
      // Stable ordering makes round trips and undo byte-comparable.
      for (final key in layer.tiles.keys.toList()..sort()) {
        put(key);
        final pixels = layer.tiles[key]!;
        data.setRange(
          offset,
          offset + tilePixels * 4,
          Uint8List.sublistView(pixels),
        );
        offset += tilePixels * 4;
      }
    }
    return data;
  }

  void load(Uint8List bytes) {
    if (bytes.length < 8 ||
        !List.generate(
          _magic.length,
          (i) => bytes[i] == _magic[i],
        ).every((v) => v)) {
      throw const FormatException('Unrecognized lab canvas');
    }
    var w = 768, h = 1024, active = 0;
    final layers = <_Layer>[];
    final words = ByteData.sublistView(bytes);
    int offset = 8;
    int takeWord() {
      if (offset + 4 > bytes.length)
        throw const FormatException('Truncated lab header');
      final value = words.getUint32(offset, Endian.little);
      offset += 4;
      return value;
    }

    Uint32List takeTile() {
      if (offset + tilePixels * 4 > bytes.length)
        throw const FormatException('Truncated lab pixels');
      final result = Uint32List(tilePixels);
      Uint8List.sublistView(result).setRange(0, tilePixels * 4, bytes, offset);
      offset += tilePixels * 4;
      return result;
    }

    if (bytes[5] == 1) {
      // The first lab stored 48 tiles, including empty ones, in a fixed grid.
      if (bytes.length != 8 + 48 * tilePixels * 4)
        throw const FormatException('Invalid original lab sketch');
      final layer = _Layer();
      for (var i = 0; i < 48; i++) {
        final tile = takeTile();
        if (tile.any((v) => v != 0))
          layer.tiles[i ~/ 6 * _stride + i % 6] = tile;
      }
      layers.add(layer);
    } else if (bytes[5] == 2) {
      w = takeWord();
      h = takeWord();
      final count = takeWord();
      active = takeWord();
      if (!_validSize(w, h) ||
          count < 1 ||
          count > maxLayers ||
          active >= count)
        throw const FormatException('Invalid canvas dimensions or layers');
      final cols = (w + tileSize - 1) ~/ tileSize,
          rows = (h + tileSize - 1) ~/ tileSize;
      for (var i = 0; i < count; i++) {
        final layer = _Layer();
        final visible = takeWord(), occupied = takeWord();
        if (visible > 1 || occupied > cols * rows)
          throw const FormatException('Invalid layer header');
        layer.visible = visible != 0;
        for (var t = 0; t < occupied; t++) {
          final key = takeWord();
          if (key % _stride >= cols ||
              key ~/ _stride >= rows ||
              layer.tiles.containsKey(key))
            throw const FormatException('Invalid layer tile');
          layer.tiles[key] = takeTile();
        }
        layers.add(layer);
      }
    } else {
      throw const FormatException('Unknown lab format version');
    }
    if (offset != bytes.length)
      throw const FormatException('Unexpected lab data');
    _layers
      ..clear()
      ..addAll(layers);
    _active = active;
    _undo.clear();
    _redo.clear();
    _last = null;
    _before = null;
    selection = null;
    _setGeometry(w, h);
  }
}
