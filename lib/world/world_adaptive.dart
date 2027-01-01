part of 'world_book.dart';

// A world-anchored power-of-two lattice. The sampling pitch is part of the
// command, independent of the display used when reopening it. No native-
// resolution shadow render is queued. A contact which outgrows the captured
// viewport is refitted to include its complete pressure path before commit.
final class AdaptiveWindow {
  AdaptiveWindow._(this.pitch, this.grid);
  final double pitch; // World units per pigment sample.
  final ViewportGrid grid;
  Rect get bounds => Rect.fromLTRB(
    grid.bounds.left * pitch,
    grid.bounds.top * pitch,
    grid.bounds.right * pitch,
    grid.bounds.bottom * pitch,
  );
  static double sampling(double density) {
    if (!density.isFinite || density <= 0) throw ArgumentError.value(density);
    return math.pow(2, (-math.log(density) / math.ln2).ceil()).toDouble();
  }

  static AdaptiveWindow fit(Rect area, double density, double diameter) {
    if (!area.isFinite || !diameter.isFinite || diameter <= 0)
      throw ArgumentError('Invalid paint region');
    // The dry stamp admission rule in adaptiveStampIssue and the native
    // paint recipes fit this margin, including rotated square masks.
    final r = area.inflate(diameter * .75);
    var step = sampling(density);
    // When zooming out, avoid a nearly two-display-pixel sample if the
    // finer lattice fits 512 Ki samples and a 128-sample brush footprint.
    // Never supersample past native density or change a recorded grid.
    if (step > 1 && step * density >= 1.5 && diameter <= 64 * step) {
      final fine = _fit(r, step / 2);
      if (fine != null && fine.grid.count <= 32) {
        return fine;
      }
    }
    while (step > 0 && step.isFinite) {
      final grid = _fit(r, step);
      if (grid != null) return grid;
      step *= 2;
    }
    throw RangeError('Paint region outside floating point precision');
  }

  static AdaptiveWindow? _fit(Rect r, double step) {
    final a = r.inflate(3 * step);
    final l = (a.left / (128 * step)).floor(),
        t = (a.top / (128 * step)).floor();
    final nx = (a.right / (128 * step)).ceil() - l,
        ny = (a.bottom / (128 * step)).ceil() - t;
    if (nx <= 0 || ny <= 0 || nx > 16 || ny > 16 || nx * ny > 64) return null;
    return AdaptiveWindow._(step, ViewportGrid.aligned(l, t, nx, ny));
  }

  bool contains(WorldStroke stroke) {
    final safe = bounds.deflate(stroke.width * .75 + 2 * pitch);
    return stroke.samples.every((p) => safe.contains(p.point));
  }

  RevealPoint sample(RevealPoint p) => (
    point: p.point / pitch,
    pressure: p.pressure,
    tilt: p.tilt,
    direction: p.direction,
    speed: p.speed / pitch,
    micros: p.micros,
  );
  List<num> get data => [
    pitch,
    grid.origin.dx ~/ 128,
    grid.origin.dy ~/ 128,
    grid.width ~/ 128,
    grid.height ~/ 128,
  ];
  static AdaptiveWindow read(List row) {
    final step = (row[0] as num).toDouble();
    if (step <= 0 || !step.isFinite || sampling(1 / step) != step)
      throw const FormatException('Bad paint pitch');
    return AdaptiveWindow._(
      step,
      ViewportGrid.aligned(row[1], row[2], row[3], row[4]),
    );
  }

  _GridCell cell(int k) => (
    pitch,
    grid.origin.dx ~/ 128 + k % grid.columns,
    grid.origin.dy ~/ 128 + k ~/ grid.columns,
  );
}

typedef _Pixels = Map<int, Uint32List>;
typedef _GridCell = (double, int, int);

extension on _GridCell {
  Rect get area =>
      Rect.fromLTWH($2 * 128 * $1, $3 * 128 * $1, 128 * $1, 128 * $1);
}

final class _Pass {
  _Pass(this.index, this.cell, this.before, this.after, this.id);
  final int index, id;
  final _GridCell cell;
  final String? before;
  final String after;
}

// An active stroke can donate its completed pigment only for the exact
// preimage that started it. All other paths replay on the same bounded grid.
final class _Predecessor {
  bool published = false;
}

final class WetHandoff {
  final AdaptiveWindow window;
  final int revision;
  final _Pixels base;
  final _ready = Completer<_Pixels?>();
  WetHandoff._(this.window, this.revision, this.base, [this._parent]);
  final _Predecessor? _parent;
  final _status = _Predecessor();
  _Pixels? _terminal;
  bool _used = false;
  bool get _eligible => _parent?.published ?? true;

  // Permit one same-grid successor to paint on the terminal straight
  // pigment before the head rename. Commit still requires that rename and
  // actual use of the predecessor's result, not just a matching revision.
  WetHandoff? follow(AdaptiveWindow next) {
    final pigment = _terminal;
    if (pigment == null || !_eligible || !listEquals(window.data, next.data))
      return null;
    return WetHandoff._(next, revision + 1, pigment, _status);
  }

  void finish(_Pixels? value) {
    if (_ready.isCompleted) return;
    _terminal = value;
    _ready.complete(value);
  }
}

class _PaintRequest {
  _PaintRequest(this.stroke, this.window, this.live);
  final WorldStroke stroke;
  final AdaptiveWindow window;
  final WetHandoff? live;
}

class _RepaintJob {
  _RepaintJob(this.stroke, this.window, this.base);
  final WorldStroke stroke;
  final AdaptiveWindow window;
  final _Pixels base;
  _Pixels render() {
    final brush = stroke.brush..opacity = stroke.opacity;
    final raster = ViewportRaster(
      window.grid,
      brush,
      stroke.width / window.pitch,
      stroke.color,
      stroke.seed,
      null,
      pigment: base,
    );
    raster.advance(
      stroke.samples.map(window.sample).toList(),
      true,
      () => false,
    );
    if (!raster.done) throw StateError('Incomplete paint');
    return {
      for (int i = 0; i < window.grid.count; i++)
        if (raster.paint.rawPaintTile(i, 0) case final tile?) i: tile,
    };
  }
}

// Retain sub-sample contrast when coarse paint lands over fine pigment.
// A preimage hit always takes the exact working result. Other samples apply
// the same premultiplied change with residual weight from opacity gain.
// This is an approximation for wet exchange between different resolutions.
int _rebase(int under, int before, int after) {
  if (before == after) return under;
  if (under == before) return after;
  final a = before >>> 24, b = after >>> 24, c = under >>> 24;
  final den = a == 255 ? 255 : 255 - a;
  final keep = a == 255 ? 0 : 255 - b;
  final out = (b + ((c - a) * keep / den).round()).clamp(0, 255);
  if (out == 0) return 0;
  int component(int shift) {
    final src = ((after >>> shift) & 255) * b;
    final residual =
        ((under >>> shift) & 255) * c - ((before >>> shift) & 255) * a;
    return ((src + residual * keep / den) / out).round().clamp(0, 255);
  }

  return (out << 24) |
      (component(16) << 16) |
      (component(8) << 8) |
      component(0);
}

final class _PigmentBatch {
  _PigmentBatch(this.path, this.repair, this.entries);
  final String path;
  final bool repair;
  final List<(int, Uint32List?, Uint32List)> entries;

  // Runs only while the owning book's single writer is awaiting this call.
  // Do not open another head, lock or history. Publication remains on the
  // owner after the revision and cancellation checks.
  Future<({List<(int, String?, String)> rows, Set<String> created})>
  write() async {
    final writer = _Disk(Directory(path), 1, null, null)
      .._path = path
      .._created = <String>{};
    final rows = <(int, String?, String)>[];
    Future<String> put(Uint32List raw) => writer._put(
      writer._codec.encode(Uint8List.sublistView(raw)),
      repair: repair,
    );
    try {
      for (final (k, original, result) in entries) {
        final before = original == null ? null : await put(original);
        rows.add((k, before, await put(result)));
      }
      return (rows: rows, created: writer._created!);
    } catch (_) {
      await writer._dropOwned(writer._created!);
      rethrow;
    }
  }
}

class _Adaptive {
  final WorldIndex _index = WorldIndex();
  final _active = <int, _Pass>{};
  final _last = <_GridCell, _Pass>{};
  final _cache = LinkedHashMap<_GridCell, Uint32List?>();
  final _images = LinkedHashMap<_GridCell, Image>();
  int _serial = 0;
  int get bytes =>
      _cache.length * Sketch.tilePixels * 4 +
      _images.length * Sketch.tilePixels * 4;
  void clear() {
    _cache.clear();
    for (final im in _images.values) im.dispose();
    _images.clear();
  }

  void _remove(_Pass p) {
    _index.remove(p.id);
    _active.remove(p.id);
    _last.remove(p.cell);
  }

  void _add(int cursor, _GridCell key, String? before, String after) {
    final p = _Pass(cursor, key, before, after, _serial++);
    _active[p.id] = p;
    _last[key] = p;
    _index.add(p.id, key.area);
  }

  // One active patch per tile within a continuous run at the same
  // resolution. Undo retains only disk links to the superseded versions.
  void install(_Doc node, bool forward) {
    if (node['kind'] != 'wash') return;
    final w = AdaptiveWindow.read(node['window']);
    final list = node['wet'] as List;
    if (list.length > w.grid.count)
      throw const FormatException('Invalid pigment count');
    final seen = <int>{};
    for (final d in list) {
      final k = d[0] as int;
      if (k < 0 || k >= w.grid.count || !seen.add(k))
        throw const FormatException('Invalid cell index');
      final key = w.cell(k);
      final String? before = d[1] == null ? null : _valid(d[1]);
      final String after = _valid(d[2]);
      final prior = d[3] as List?;
      if (forward) {
        if (prior != null) {
          final prev = _last[key];
          if (prev == null || prev.index != prior[0] || prev.after != prior[1])
            throw const FormatException('Invalid tile predecessor');
          _remove(prev);
        }
        _add(node['at'], key, before, after);
      } else {
        _remove(_last[key]!);
        if (prior != null) {
          _add(prior[0], key, before, _valid(prior[1]));
        } else {
          for (final id in _index.query(key.area)) {
            final p = _active[id]!;
            if (p.cell == key && (_last[key]?.index ?? -1) < p.index)
              _last[key] = p;
          }
        }
      }
      _cache.removeWhere((c, _) => c.area.overlaps(key.area));
      _images.removeWhere((c, image) {
        if (!c.area.overlaps(key.area)) return false;
        image.dispose();
        return true;
      });
    }
  }

  double finest(Rect area) {
    var pitch = double.infinity;
    for (final id in _index.query(area)) {
      pitch = math.min(pitch, _active[id]!.cell.$1);
    }
    return pitch;
  }

  // Filter one continuous premultiplied surface, never individual clamped
  // tiles. The outer sample on all four edges includes diagonal neighbours.
  // Signed positions are snapped in world space, even for fractional crops.
  // Keep each transient upload below the regular eight-tile upload budget.
  Future<void> magnified(
    Canvas canvas,
    _Disk disk,
    Rect area,
    double density,
    double pitch,
    void Function() guard,
  ) async {
    final endX = (area.right / pitch).ceil(),
        endY = (area.bottom / pitch).ceil();
    const side = 254;
    final scale = density * pitch;
    for (int y = (area.top / pitch).floor(); y < endY; y += side) {
      final bottom = math.min(endY, y + side);
      for (int x = (area.left / pitch).floor(); x < endX; x += side) {
        final right = math.min(endX, x + side);
        final width = right - x + 2, height = bottom - y + 2;
        Uint32List? data;
        for (int ty = (y - 1) >> 7; ty <= bottom >> 7; ty++) {
          for (int tx = (x - 1) >> 7; tx <= right >> 7; tx++) {
            final k = (pitch, tx, ty);
            if (!_index.overlaps(k.area)) continue;
            final raw = await tile(disk, k, guard);
            if (raw == null) continue;
            final buf = data ??= Uint32List(width * height);
            final fx = tx * 128, fy = ty * 128;
            final from = math.max(x - 1, fx),
                to = math.min(right + 1, fx + 128);
            for (
              int row = math.max(y - 1, fy);
              row < math.min(bottom + 1, fy + 128);
              row++
            ) {
              final j = (row - y + 1) * width + from - x + 1;
              buf.setRange(j, j + to - from, raw, (row - fy) * 128 + from - fx);
            }
          }
        }
        if (data == null) continue;
        guard();
        final image = await _texture(data, width: width, height: height);
        try {
          guard();
          final dx = (x * pitch - area.left) * density,
              dy = (y * pitch - area.top) * density;
          canvas
            ..save()
            ..clipRect(
              Rect.fromLTWH(dx, dy, (right - x) * scale, (bottom - y) * scale),
              doAntiAlias: false,
            )
            ..translate(dx, dy)
            ..scale(scale)
            ..drawImage(
              image,
              const Offset(-1, -1),
              Paint()
                ..isAntiAlias = false
                ..filterQuality = FilterQuality.low,
            )
            ..restore();
        } finally {
          image.dispose();
        }
      }
    }
  }

  List<_Pass> _patches(Rect r) =>
      [for (final id in _index.query(r)) _active[id]!]
        ..sort((a, b) => a.index.compareTo(b.index));
  Future<Uint32List?> tile(
    _Disk disk,
    _GridCell dest,
    void Function() guard,
  ) async {
    guard();
    if (_cache.containsKey(dest)) return _cache[dest] = _cache.remove(dest);
    final patches = _patches(dest.area);
    Uint32List? result;
    if (patches.isNotEmpty && patches.last.cell == dest) {
      result = await disk._pixels(patches.last.after);
    } else {
      // All coordinates are binary lattice multiples. Point sample centers,
      // including for negative coordinates. Never look up paper or path ink.
      final slice = Stopwatch()..start();
      for (final p in patches) {
        if (slice.elapsedMilliseconds >= 6) {
          await Future<void>.delayed(Duration.zero);
          slice.reset();
          guard();
        }
        final r = dest.area, s = p.cell.area;
        final ix = math.max(0, ((s.left - r.left) / dest.$1 - .5).ceil());
        final iy = math.max(0, ((s.top - r.top) / dest.$1 - .5).ceil());
        final ex = math.min(128, ((s.right - r.left) / dest.$1 - .5).ceil());
        final ey = math.min(128, ((s.bottom - r.top) / dest.$1 - .5).ceil());
        if (ix >= ex || iy >= ey) continue;
        guard();
        final next = await disk._pixels(p.after);
        final base = await disk._pixels(p.before);
        guard();
        final pixels = result ??= Uint32List(Sketch.tilePixels);
        final step = dest.$1 / p.cell.$1;
        final x0 = (r.left - s.left) / p.cell.$1 + .5 * step;
        final y0 = (r.top - s.top) / p.cell.$1 + .5 * step;
        for (int y = iy; y < ey; y++) {
          final row = (y0 + y * step).floor() * 128;
          for (int x = ix; x < ex; x++) {
            final k = row + (x0 + x * step).floor();
            final j = 128 * y + x;
            pixels[j] = _rebase(pixels[j], base?[k] ?? 0, next![k]);
          }
        }
      }
    }
    guard();
    _cache[dest] = result;
    while (_cache.length > 64) _cache.remove(_cache.keys.first);
    return result;
  }

  Future<_Pixels> pigment(
    _Disk disk,
    AdaptiveWindow window,
    void Function() guard,
  ) async {
    final out = <int, Uint32List>{};
    if (_active.isEmpty) return out;
    for (int i = 0; i < window.grid.count; i++) {
      final key = window.cell(i);
      if (!_index.overlaps(key.area)) continue;
      final data = await tile(disk, key, guard);
      if (data != null) out[i] = data;
    }
    return out;
  }

  Future<_Doc> stage(
    _Disk disk,
    _PaintRequest op,
    int revision,
    void Function() guard, {
    bool repair = false,
  }) async {
    final w = op.window;
    final live = op.live;
    final reuse =
        live != null &&
        live._eligible &&
        identical(live.window, w) &&
        live.revision == revision;
    final base = reuse ? live.base : await pigment(disk, w, guard);
    guard();
    final donated = reuse
        ? await live._ready.future.timeout(
            const Duration(milliseconds: 250),
            onTimeout: () => null,
          )
        : null;
    guard();
    final output =
        donated ??
        await Isolate.run<_Pixels>(_RepaintJob(op.stroke, w, base).render);
    guard();
    if (live != null && donated != null) live._used = true;
    final diff = <List<Object?>>[];
    final anchors = <int, _Pass>{};
    final entries = <(int, Uint32List?, Uint32List)>[];
    for (final e in output.entries) {
      final key = w.cell(e.key);
      final old = base[e.key];
      if (old != null && listEquals(e.value, old)) continue;
      final prev = _last[key];
      if (prev != null && _patches(key.area).last == prev) {
        anchors[e.key] = prev;
      }
      entries.add((e.key, anchors.containsKey(e.key) ? null : old, e.value));
    }
    if (entries.isNotEmpty) {
      final batch = await Isolate.run(
        _PigmentBatch(disk._path, repair, entries).write,
      );
      disk._created?.addAll(batch.created);
      for (final (k, before, after) in batch.rows) {
        disk.onStage?.call('tileStaged');
        guard();
        disk._remember(after, output[k]!);
        final prev = anchors[k];
        diff.add([
          k,
          prev?.before ?? before,
          after,
          if (prev != null) [prev.index, prev.after] else null,
        ]);
      }
    }
    guard();
    return {'window': w.data, 'wet': diff};
  }
}

Future<void> _adaptiveLayer(
  Canvas c,
  WorldBook book,
  Rect area,
  double density,
  int rev,
  void Function()? cancel,
  double? exportPitch,
) async {
  final disk = book._disk!, atlas = disk.adaptive!;
  void guard() {
    cancel?.call();
    _check(book, rev);
  }

  final finest = exportPitch ?? atlas.finest(area);
  if (!finest.isFinite) return;
  // A native or finer working sample can also span many display pixels.
  // Filter with neighbouring cells at zoom, without changing export sampling.
  if ((exportPitch == null || finest > 1) && finest * density >= 2) {
    return atlas.magnified(c, disk, area, density, finest, guard);
  }
  // The next finer octave prevents nearest-neighbor zoom from losing a
  // sample at an intermediate transform. Avoid inventing a finer wash.
  final d = math.max(
    finest,
    math.pow(2, (math.log(1 / density) / math.ln2).floor()).toDouble(),
  );
  final span = 128 * d;
  final ink = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.none;
  final left = (area.left / span).floor(), top = (area.top / span).floor();
  final right = (area.right / span).ceil(),
      bottom = (area.bottom / span).ceil();
  final keys = <_GridCell>[];
  for (int y = top; y < bottom; y++)
    for (int x = left; x < right; x++) {
      final k = (d, x, y);
      if (atlas._index.overlaps(k.area)) keys.add(k);
    }
  Future<Image?> fetch(_GridCell k) async {
    guard();
    final hit = atlas._images.remove(k);
    if (hit != null) {
      atlas._images[k] = hit;
      return hit.clone();
    }
    final raw = await atlas.tile(disk, k, guard);
    if (raw == null) return null;
    final im = await _texture(raw);
    try {
      guard();
      atlas._images.remove(k)?.dispose();
      atlas._images[k] = im.clone();
      while (atlas._images.length > 32)
        atlas._images.remove(atlas._images.keys.first)!.dispose();
      return im;
    } catch (_) {
      im.dispose();
      rethrow;
    }
  }

  for (int i = 0; i < keys.length; i += 8) {
    final images = await Future.wait(
      keys.skip(i).take(8).map(fetch),
      cleanUp: (v) => v?.dispose(),
    );
    try {
      guard();
      for (int j = 0; j < images.length; j++) {
        final im = images[j];
        if (im == null) continue;
        final r = keys[i + j].area;
        c.drawImageRect(
          im,
          const Rect.fromLTWH(0, 0, 128, 128),
          Rect.fromLTRB(
            (r.left - area.left) * density,
            (r.top - area.top) * density,
            (r.right - area.left) * density,
            (r.bottom - area.top) * density,
          ),
          ink,
        );
      }
    } finally {
      for (final im in images) im?.dispose();
    }
  }
}
