import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show ChangeNotifier, listEquals;

import '../brush_catalog.dart';
import '../paint_presets.dart';
import '../sketch.dart' show RevealPoint, Sketch, PathCommand;
import '../vector_source.dart';
import '../viewport_ink.dart' show ViewportGrid, ViewportRaster;
import 'paint_patch.dart';
import 'paint_stream.dart';
import 'png_writer.dart';
import 'world_index.dart';

part 'world_view.dart';
part 'world_layers.dart';
part 'world_adaptive.dart';
part 'export_progress.dart';
part 'world_store.dart';
part 'world_geometry.dart';
part 'world_proof.dart';

enum WorldGrade {
  scalable('Scalable · redraw geometry at export size'),
  hybrid('Hybrid · native ink at 1 sample per world unit'),
  rasterOnly('Paint document only');

  const WorldGrade(this.explanation);
  final String explanation;
}

/// The legacy native-density stream has recipe-specific pickup assumptions.
/// Only Adaptive also runs arbitrary bounded dry stamps through ViewportRaster.
String _fingerprint(LibraryBrush b) => jsonEncode(
  // Both are explicit per-contact overrides in WorldStroke.
  LibraryBrush.fromPackage(jsonDecode(jsonEncode(b.package()))).package()
    ..remove('size')
    ..remove('opacity'),
);
final _validated = {
  for (final tip in paintPresets())
    if (const {'paint-wash-v1', 'paint-flat-bristle-v1'}.contains(tip.id))
      tip.id: _fingerprint(tip),
};

// Skip expensive mask encoding for unrelated wet recipes while scrolling.
bool _nativeWet(LibraryBrush tip) =>
    _validated.containsKey(tip.id) && _validated[tip.id] == _fingerprint(tip);

/// Null means the existing pigment grid can paint the complete recipe.
/// This is a working-grid guarantee, not a claim of vector scalability.
String? adaptiveStampIssue(LibraryBrush tip) {
  final d = tip.dynamics;
  if (tip.secondary != null) return 'Dual stamp';
  if (tip.style != TipStyle.stamp ||
      !tip.usesStamps ||
      tip.pencil ||
      tip.finish != null ||
      tip.plume != null ||
      tip.evenPaint ||
      d == null) {
    return 'Different paint engine';
  }
  if (tip.recursiveTransfer ||
      d.wetPaint ||
      d.value('dilution') != 0 ||
      d.value('wetVariation') != 0) {
    // Only the previously tested native wet recipes have a pickup contract.
    // Compare their complete settings even for an edited built-in.
    if (_nativeWet(tip)) return null;
    return 'Wet mixing';
  }
  if (tip.stampBlend.storage != 'NORMAL') return 'Special blending';
  // AdaptiveWindow reserves .75 diameters plus filtering space. An image
  // rotating around its centre reaches at most sqrt(2)/2 diameters.
  if (tip.aspect > 1 ||
      tip.tiltSize != 0 ||
      d.value('speedGrowth') != 0 ||
      d.value('scatter') != 0 ||
      d.value('lateralJitter') != 0 ||
      d.value('linearJitter') != 0)
    return 'Expanded stamp footprint';
  return null;
}

WorldGrade gradeOf(LibraryBrush? tip, {bool adaptive = false}) {
  if (tip == null) return WorldGrade.scalable;
  final supported = adaptive
      ? adaptiveStampIssue(tip) == null
      : _nativeWet(tip);
  return supported ? WorldGrade.hybrid : WorldGrade.rasterOnly;
}

typedef _Cell = (int, int);
const _side = Sketch.tileSize;
int _pixel(Map<_Cell, Uint32List> map, int x, int y) =>
    map[((x / _side).floor(), (y / _side).floor())]?[(y % _side) * _side +
        x % _side] ??
    0;

class _PaintJob {
  _PaintJob(this.command, this.base);
  final WorldStroke command;
  final Map<_Cell, Uint32List> base;
  WorldPaintPatch run() => command.bake(backdrop: (x, y) => _pixel(base, x, y));
}

class _Paint {
  final tiles = <_Cell, Uint32List>{};
  final cells = <_Cell>[];
  final index = WorldIndex();
  Future<Rect> apply(WorldStroke command) async {
    final job = _PaintJob(command, {
      for (final id in index.query(command.bounds))
        cells[id]: tiles[cells[id]]!,
    });
    // Send only the dependency tiles, never all earlier gestures or artwork.
    final patch = await Isolate.run(job.run);
    final r = patch.bounds;
    if (r.isEmpty) return r;
    for (var y = r.top.toInt(); y < r.bottom; y++) {
      final ty = (y / _side).floor();
      for (var x = r.left.toInt(); x < r.right;) {
        final tx = (x / _side).floor(),
            to = math.min((tx + 1) * _side, r.right.toInt());
        final key = (tx, ty);
        var tile = tiles[key];
        for (; x < to; x++) {
          final v = patch.pixel(x, y);
          if (tile == null) {
            if (v == 0) continue;
            final area = Rect.fromLTWH(
              tx * _side.toDouble(),
              ty * _side.toDouble(),
              _side.toDouble(),
              _side.toDouble(),
            );
            index.add(cells.length, area);
            cells.add(key);
            tiles[key] = tile = Uint32List(Sketch.tilePixels);
          }
          tile[(y % _side) * _side + x % _side] = v;
        }
      }
    }
    return r;
  }
}

class _Line implements _Geometry {
  _Line(List<RevealPoint> input, this.color, this.width)
    : samples = List.unmodifiable(input) {
    if (samples.isEmpty ||
        width <= 0 ||
        !width.isFinite ||
        samples.any((s) => !s.point.isFinite || !s.pressure.isFinite))
      throw ArgumentError('Invalid pen contact');
    var r = Rect.fromPoints(samples.first.point, samples.first.point);
    for (final s in samples.skip(1)) {
      r = r.expandToInclude(Rect.fromPoints(s.point, s.point));
    }
    bounds = r.inflate(width / 2);
  }
  final List<RevealPoint> samples;
  final int color;
  final double width;
  late final Rect bounds;
  // Build the outline at the requested density. Subtract the camera's
  // origin in double precision *before* passing anything to the GPU.
  void draw(Canvas canvas, Offset origin, double density) {
    drawRoundPen(
      canvas,
      origin,
      density,
      samples,
      width,
      color,
      display: false,
    );
  }
}

/// Draw the same pressure envelope during contact and in the tile cache.
/// Export retains the original single path. On screen, a dense turn can
/// cover one pixel with hundreds of same-winding discs and connectors.
/// Bound the winding count for stencil renderers, preserving the connector
/// across batches. Apply contact alpha once, even when batches overlap.
void drawRoundPen(
  Canvas canvas,
  Offset origin,
  double density,
  List<RevealPoint> samples,
  double width,
  int color, {
  bool display = true,
}) {
  const batch = 48;
  final split = display && samples.length > batch;
  final group = split && (color >>> 24) != 255;
  if (group) canvas.saveLayer(null, Paint()..color = Color(color));
  final ink = Paint()..color = Color(group ? color | 0xff000000 : color);
  var outline = Path();
  int count = 0;
  Offset? from;
  var prior = 0.0;
  for (final s in samples) {
    if (split && count == batch) {
      canvas.drawPath(outline, ink);
      outline = Path();
      count = 0;
    }
    count++;
    final p = (s.point - origin) * density;
    final radius = width * density * (.2 + .8 * s.pressure.clamp(0.0, 1.0)) / 2;
    if (from != null && from != p) {
      final d = p - from;
      final n = Offset(-d.dy, d.dx) / d.distance;
      final a = from + n * prior,
          b = from - n * prior,
          c = p - n * radius,
          e = p + n * radius;
      outline
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..lineTo(e.dx, e.dy)
        ..close();
    }
    outline.addOval(Rect.fromCircle(center: p, radius: radius));
    prior = radius;
    from = p;
  }
  canvas.drawPath(outline, ink);
  if (group) canvas.restore();
}

/// Two independent planes: editable pressure pen above native-density
/// watercolour. The wet reservoir samples pigment, never the pen overlay.
/// No dimensions, empty canvas allocation or page-sized undo bitmaps.
class WorldBook extends ChangeNotifier {
  WorldBook() : _disk = null;
  WorldBook._(this._disk);
  final _Disk? _disk;

  /// Each successfully completed edit has already been flushed to a local
  /// checkpoint. This private format has no association with gallery files.
  static Future<WorldBook> open(
    Directory directory, {
    int tileCapacity = 32,
    bool adaptive = false,
    void Function(String point)? onStage,
  }) async {
    final disk = await _Disk.open(directory, tileCapacity, onStage, adaptive);
    final book = WorldBook._(disk);
    try {
      disk.mount(book);
      book._layers = await WorldLayers.read(disk);
      return book;
    } catch (_) {
      await disk.release();
      rethrow;
    }
  }

  // Immutable objects only. Never acquire or release an editor's lock,
  // create a checkpoint, repair a cache or publish a missing head here.
  static Future<double?> inspectCover(
    Directory dir,
    bool adaptive,
    Future<double?> Function(WorldBook) inspect,
  ) async {
    final root = Directory(
      '${dir.path}/${adaptive ? 'tip-world-adaptive-1' : 'tip-world-lab-1'}',
    );
    final disk = _Disk(root, 4, null, adaptive ? _Adaptive() : null)
      ..inspecting = true
      .._path = root.path;
    final book = WorldBook._(disk);
    try {
      await disk._recover();
      if (disk.warning != null) return null;
      disk.mount(book);
      book._layers = await WorldLayers.read(disk);
      if (book.paintedCells > 128) return null;
      return await inspect(book);
    } finally {
      await book.close();
    }
  }

  WorldLayers _layers = const WorldLayers();
  WorldLayers get layers => _layers;

  // Keep appearance outside the contact journal: changing opacity must not
  // overwrite redo history, resample wet pickup or change any contact seed.
  Future<void> setLayers(WorldLayers next) => _schedule(() async {
    final disk = _disk;
    if (disk == null || disk.inspecting)
      throw StateError('Requires editable world');
    final bytes = utf8.encode(jsonEncode(next.toJson()));
    if (bytes.length > 16384)
      throw const FormatException('Layer name too long');
    final checked = jsonDecode(utf8.decode(bytes)) as Map;
    PlaneStyle.read(checked['paths']);
    PlaneStyle.read(checked['pigment']);
    await disk._replace(
      disk._file('layers.json'),
      bytes,
      beforeRename: () {
        disk.onStage?.call('layersFlushed');
        _guard();
      },
    );
    _layers = next;
    _revision++;
  });

  int get revision => _revision;
  bool get isClosed => _closed;
  bool get persistent => _disk != null;
  bool get adaptive => _disk?.adaptive != null;
  int get paintedCells =>
      _disk?.adaptive?._active.length ??
      _disk?.refs.length ??
      _paint.tiles.length;
  // Current tree roots follow edits, recovery and undo. Pigment is
  // conservative to the outside of the occupied cells, never the paper.
  Rect? get contentBounds {
    final lines = layers.paths.alpha == 0 ? null : _index.extent;
    final pigment = layers.pigment.alpha == 0
        ? null
        : (_disk?.adaptive?._index ?? _disk?.index ?? _paint.index).extent;
    if (lines == null) return pigment;
    return pigment == null ? lines : lines.expandToInclude(pigment);
  }

  int get adaptiveCacheBytes => _disk?.adaptive?.bytes ?? 0;

  // Preserve smaller marks when an oversize impression covers them.
  bool hasOtherPitch(AdaptiveWindow w, Rect area) {
    final a = _disk?.adaptive;
    return a != null &&
        a._index
            .query(area.inflate(2 * w.pitch))
            .any((id) => a._active[id]!.cell.$1 != w.pitch);
  }

  Future<WetHandoff?> prepareWash(
    AdaptiveWindow window,
    bool Function() cancelled,
  ) async {
    final disk = _disk;
    if (disk == null || disk.adaptive == null || busy || isClosed) return null;
    final rev = revision;
    void guard() {
      if (cancelled() || rev != revision || isClosed || busy)
        throw const WorldCancelled();
    }

    try {
      final map = await disk.adaptive!.pigment(disk, window, guard);
      guard();
      return WetHandoff._(window, rev, map);
    } on WorldCancelled {
      return null;
    }
  }

  int get revisionCount => _disk?.records.length ?? _commands.length;
  int get residentCommands => _commands.length;
  int get sampleCachePeak => _disk?.peak ?? _paint.tiles.length;
  int get generation => _disk?.generation ?? _revision;
  String? get recoveredFrom => _disk?.warning;
  bool get canRedo => length < revisionCount;
  Future<Uint32List?> _read(_Cell c) async =>
      _disk == null ? _paint.tiles[c] : await _disk.read(c);
  Future<Uint32List?> readTile(int tx, int ty) async {
    while (true) {
      final rev = revision;
      try {
        final src = adaptive
            ? await _disk!.adaptive!.tile(_disk, (
                1.0,
                tx,
                ty,
              ), () => _check(this, rev))
            : await _read((tx, ty));
        return src == null ? null : Uint32List.fromList(src);
      } on _Interrupted {
        continue;
      }
    }
  }

  Future<int> readPixel(int x, int y) async {
    final key = ((x / _side).floor(), (y / _side).floor());
    if (adaptive)
      return (await readTile(key.$1, key.$2))?[(y % _side) * _side +
              x % _side] ??
          0;
    return (await _read((
          (x / _side).floor(),
          (y / _side).floor(),
        )))?[(y % _side) * _side + x % _side] ??
        0;
  }

  Future<VectorSource?> readLogo(String id) async =>
      _disk == null ? _logos[id]?.source : (await _disk.logo(id))?.source;
  int _epoch = 0, _editing = 0;
  bool _closing = false;
  Future<void>? _release;
  Directory? _proofScratch;

  /// Invalidates active and already queued contacts up to the publication
  /// point. A new gesture captures the next epoch and can still commit.
  void cancelPending() {
    if (_disk != null) _epoch++;
  }

  void _guard() {
    if (_closed || _editing != _epoch) throw const WorldCancelled();
  }

  Future<void> close() async {
    _closing = true;
    await _tail;
    if (!_closed) dispose();
    await _release;
  }

  /// Only run by explicit local diagnostics after a suspected damaged cache.
  /// Rebuild from signed world coordinates and recorded inputs, verifying
  /// each resulting tile digest against its original keyframe.
  Future<void> repairPigment() => _schedule(() async {
    if (_disk == null) throw StateError('Requires a stored document');
    await _disk.repair(_guard);
    _revision++;
    for (final img in _native.values) {
      img.dispose();
    }
    _native.clear();
  });

  final _commands = <Object>[];
  final _projection = _Projection();
  final _logos = <String, _Logo>{};
  _Geometry _at(int i) {
    final slot = _commands[i] as _Geometry;
    return slot is _Logo ? _logos[slot.id]! : slot;
  }

  final _index = WorldIndex();
  _Paint _paint = _Paint();
  final _native = LinkedHashMap<_Cell, Image>();
  final _cache = LinkedHashMap<_Key, Image>();
  int _position = 0, _pending = 0, _revision = 0;
  bool _closed = false;
  Future<void> _tail = Future.value();
  int get length => _position;
  Offset? get lastEditCenter => _disk != null && length > 0
      ? _disk.records[length - 1].bounds.center
      : null;
  int get paintBytes =>
      (_disk?.cache.length ?? _paint.tiles.length) * Sketch.tilePixels * 4;
  int nativePixel(int x, int y) {
    if (persistent) throw StateError('Use readPixel for a paged document');
    return _pixel(_paint.tiles, x, y);
  }

  int get cacheBytes =>
      _projection.bytes +
      (_cache.length * (_out + 4) * (_out + 4) +
              _native.length * Sketch.tilePixels) *
          4;
  int get cachedTiles => _cache.length;
  int preparedTiles = 0;
  bool get busy => _pending > 0;
  Future<void> get settled => _tail;
  Future<void> _schedule(Future<void> Function() edit) {
    if (_closed || _closing) throw StateError('Closed canvas');
    final epoch = _epoch;
    _pending++;
    final work = _tail.then((_) async {
      try {
        _editing = epoch;
        if (persistent) _guard();
        if (!_closed) await edit();
      } finally {
        _pending--;
        if (!_closed) notifyListeners();
      }
    });
    _tail = work.catchError((Object _) {});
    return work;
  }

  Future<void> pen(
    List<RevealPoint> samples, {
    required int color,
    required double width,
  }) {
    final line = _Line(samples, color, width);
    return _schedule(() => _append(line));
  }

  Future<void> wash(
    WorldStroke command, {
    AdaptiveWindow? window,
    WetHandoff? handoff,
  }) {
    if (gradeOf(command.brush, adaptive: adaptive) != WorldGrade.hybrid)
      throw UnsupportedError('Unverified recipe. Open a paint drawing.');
    if (adaptive) {
      var w = window;
      if (w == null || !w.contains(command)) {
        var bounds = Rect.fromPoints(
          command.samples.first.point,
          command.samples.first.point,
        );
        for (final p in command.samples) {
          bounds = bounds.expandToInclude(Rect.fromPoints(p.point, p.point));
        }
        w = AdaptiveWindow.fit(
          bounds,
          window == null ? 1 : 1 / window.pitch,
          command.width,
        );
      }
      final op = _PaintRequest(command, w, handoff);
      return _schedule(() => _append(op));
    }
    return _schedule(() => _append(command));
  }

  Future<void> _append(Object command, {bool redo = false}) async {
    if (_disk != null) {
      await _disk.commit(this, command);
      return;
    }
    final dirty = switch (command) {
      _Geometry item => item.bounds,
      _EditLogo edit => edit.after.bounds,
      WorldStroke stroke => await _paint.apply(stroke),
      _ => throw UnsupportedError('Invalid command'),
    };
    if (_closed) return;
    if (!redo) {
      _commands.removeRange(_position, _commands.length);
      _commands.add(command);
    }
    if (command is _Geometry) _index.add(_position, dirty);
    if (command is _Logo) _logos[command.id] = command;
    if (command is _EditLogo) _logos[command.after.id] = command.after;
    _position++;
    _invalidate(dirty, wet: command is WorldStroke);
  }

  Future<void> undo() => _schedule(() async {
    if (_position == 0) return;
    if (_disk != null) {
      await _disk.seek(this, false);
      return;
    }
    final last = _commands[_position - 1];
    if (last is _EditLogo) {
      _logos[last.before.id] = last.before;
      _position--;
      _invalidate(last.before.bounds);
    } else if (last is _Geometry) {
      if (last is _Logo) _logos.remove(last.id);
      _index.remove(_position - 1);
      _position--;
      _invalidate(last.bounds);
    } else {
      // Slow but bounded history: replay earlier paint in contact order.
      // Publish atomically, preserving pickup through every crossing.
      final previous = _Paint();
      for (final cmd
          in _commands.take(_position - 1).whereType<WorldStroke>()) {
        await previous.apply(cmd);
      }
      if (_closed) return;
      _paint = previous;
      _position--;
      _invalidate((last as WorldStroke).bounds, wet: true);
    }
  });
  Future<void> redo() => _schedule(() async {
    if (_disk != null) {
      if (canRedo) await _disk.seek(this, true);
      return;
    }
    if (_position < _commands.length)
      await _append(_commands[_position], redo: true);
  });

  void _invalidate(Rect area, {bool wet = false}) {
    _revision++;
    if (wet) {
      _native.removeWhere((cell, image) {
        final tile = Rect.fromLTWH(
          cell.$1 * _side.toDouble(),
          cell.$2 * _side.toDouble(),
          _side.toDouble(),
          _side.toDouble(),
        );
        if (!tile.overlaps(area)) return false;
        image.dispose();
        return true;
      });
      return;
    }
    _cache.removeWhere((key, image) {
      if (!key.padded.overlaps(area)) return false;
      image.dispose();
      return true;
    });
  }

  @override
  void dispose() {
    _closed = true;
    if (_disk != null)
      _release = _tail.then((_) async {
        await _disk.release();
        await _proofScratch?.delete(recursive: true);
      });
    _projection.clear();
    for (final image in _cache.values) {
      image.dispose();
    }
    _cache.clear();
    for (final image in _native.values) {
      image.dispose();
    }
    _native.clear();
    super.dispose();
  }

  Future<Picture> view(Rect area, double pixelsPerUnit) =>
      _scene(this, area, pixelsPerUnit);

  /// Small cancellable whole-art view, independent of the editing camera.
  Future<Picture> previewPicture(Rect area, double density, void Function() check) =>
      _scene(this, area, density, cancel: check, overview: adaptive);

  /// Fast rejection only. The index contains conservative bounds, so the
  /// actual stored pigment and geometry must still be read before display.
  bool inkOutside(Rect inside, Rect outer) {
    bool hits(Rect r) =>
        !r.isEmpty &&
        (_index.overlaps(r) || (_disk?.adaptive?._index.overlaps(r) ?? false));
    if (!inside.overlaps(outer)) return hits(outer);
    inside = inside.intersect(outer);
    return hits(
          Rect.fromLTRB(outer.left, outer.top, outer.right, inside.top),
        ) ||
        hits(
          Rect.fromLTRB(outer.left, inside.bottom, outer.right, outer.bottom),
        ) ||
        hits(
          Rect.fromLTRB(outer.left, inside.top, inside.left, inside.bottom),
        ) ||
        hits(
          Rect.fromLTRB(inside.right, inside.top, outer.right, inside.bottom),
        );
  }

  /// The live pigment worker paints between the two passes. Record both at
  /// one revision so paths stay on top without redrawing or sampling them.
  Future<(Picture?, Picture?)> editorView(
    Rect area,
    double density, {
    void Function()? checkView,
    bool overview = false,
  }) async {
    if (overview && (!adaptive || checkView == null)) {
      throw ArgumentError('Overview requires a cancellable Adaptive view');
    }
    Future<Picture> single() =>
        checkView == null &&
            layers.paths.alpha == 1 &&
            layers.pigment.alpha == 1
        ? view(area, density)
        : _scene(
            this,
            area,
            density,
            cancel: checkView,
            overview: overview,
            rawPlanes: true,
          );
    if (_index.length == 0) return (await single(), null);
    if (paintedCells == 0) return (null, await single());
    Picture? pigment;
    final lines = await _scene(
      this,
      area,
      density,
      cancel: checkView,
      overview: overview,
      split: (picture) => pigment = picture,
    );
    return (pigment, lines);
  }

  /// Samples only existing pigment cells. The returned preimage belongs
  /// exclusively to this contact and never enters the undo or export path.
  Future<Map<int, Uint32List>?> previewPigment(
    ViewportGrid grid,
    bool Function() cancelled,
  ) async {
    final result = <int, Uint32List>{};
    final index = _disk?.index ?? _paint.index;
    final step = grid.step, origin = grid.origin;
    final revision = _revision;
    final ids = index.query(grid.bounds);
    for (final id in ids) {
      if (cancelled() || _closed || revision != _revision) return null;
      final cell = _disk?.cellAt(id) ?? _paint.cells[id];
      final l = cell.$1 * _side - origin.dx.toInt();
      final t = cell.$2 * _side - origin.dy.toInt();
      final sx = (step ~/ 2 - l) % step, sy = (step ~/ 2 - t) % step;
      if (sx >= _side || sy >= _side) continue;
      final data = await _read(cell);
      if (data == null) continue;
      final k = (t ~/ (step * _side)) * grid.columns + l ~/ (step * _side);
      if (step == 1) {
        result[k] = Uint32List.fromList(data);
        continue;
      }
      final out = result[k] ??= Uint32List(Sketch.tilePixels);
      for (int y = sy; y < _side; y += step) {
        final offset = ((t + y) ~/ step % _side) * _side;
        for (int x = sx; x < _side; x += step) {
          out[offset + (l + x) ~/ step % _side] = data[y * _side + x];
        }
      }
    }
    return cancelled() || _closed || revision != _revision ? null : result;
  }

  Future<void> export(
    IOSink out,
    Rect area,
    num density, {
    void Function()? check,
    WorldExportProgress? progress,
  }) => _export(this, out, area, density, check, progress);

  /// Developer-only replay fixture. Never written into a .tipstroke file.
  String checkpoint() {
    if (persistent) throw StateError('This journal is already on disk');
    if (busy) throw StateError('Await settled before checkpoint');
    final recipes = <String, int>{};
    List<List<num>> encode(List<RevealPoint> samples) => [
      for (final p in samples)
        [
          p.point.dx,
          p.point.dy,
          p.pressure,
          p.tilt,
          p.direction,
          p.speed,
          p.micros,
        ],
    ];
    final events = [
      for (final item in _commands.take(_position))
        if (item is _Line)
          ['line', item.color, item.width, encode(item.samples)]
        else if (item is _Logo)
          [
            'logo',
            item.id,
            item.source.metadata,
            item.origin.dx,
            item.origin.dy,
            item.scale,
          ]
        else if (item is _EditLogo)
          ['editLogo', item.after.id, item.after.source.metadata]
        else if (item is WorldStroke)
          [
            'wash',
            item.color,
            item.width,
            encode(item.samples),
            item.seed,
            item.opacity,
            recipes.putIfAbsent(
              jsonEncode(item.brush.package()),
              () => recipes.length,
            ),
          ],
    ];
    return jsonEncode({
      'sandboxVersion': _logos.isEmpty ? 1 : 2,
      'recipes': recipes.keys.map(jsonDecode).toList(),
      'contacts': events,
    });
  }

  static Future<WorldBook> restore(String text) async {
    final src = jsonDecode(text) as Map;
    if (!const {1, 2}.contains(src['sandboxVersion']))
      throw const FormatException('Unsupported experiment');
    final doc = WorldBook();
    try {
      for (final e in src['contacts']) {
        if (e[0] == 'logo') {
          await doc.addLogo(
            e[1],
            VectorSource.read(e[2])!,
            Offset(e[3], e[4]),
            scale: e[5],
          );
          continue;
        }
        if (e[0] == 'editLogo') {
          await doc._append(
            _EditLogo(doc._logos[e[1]]!, VectorSource.read(e[2])!),
          );
          continue;
        }
        final samples = <RevealPoint>[
          for (final p in e[3])
            (
              point: Offset(p[0], p[1]),
              pressure: p[2],
              tilt: p[3],
              direction: p[4],
              speed: p[5],
              micros: p[6],
            ),
        ];
        if (e[0] == 'line') {
          await doc.pen(samples, color: e[1], width: e[2]);
        } else if (e[0] == 'wash') {
          final tip = LibraryBrush.fromPackage(src['recipes'][e[6]]);
          await doc.wash(
            WorldStroke(
              brush: tip,
              samples: samples,
              seed: e[4],
              color: e[1],
              width: e[2],
              opacity: e[5],
            ),
          );
        } else {
          throw const FormatException('Unsupported contact');
        }
      }
      return doc;
    } catch (_) {
      doc.dispose();
      rethrow;
    }
  }
}
