import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'brush_catalog.dart';
import 'ink_mode.dart';
import 'sketch.dart';
import 'tile_overview.dart';

/// Sample a visible power-of-two grid anchored to document coordinates.
/// Rotation is applied once by the existing paper camera. No dimensions in
/// this class constrain the brush diameter or the actual drawing.
class ViewportGrid {
  const ViewportGrid._(this.origin, this.step, this.width, this.height);

  /// Aligned grid in a stored contact's working units, including its halo.
  static ViewportGrid aligned(int tx, int ty, int nx, int ny) {
    if (nx <= 0 ||
        ny <= 0 ||
        nx > 16 ||
        ny > 16 ||
        nx * ny > 64 ||
        tx.abs() > (1 << 43) ||
        ty.abs() > (1 << 43))
      throw const FormatException('Invalid working grid');
    return ViewportGrid._(
      ui.Offset(tx * 128.0, ty * 128.0),
      1,
      nx * 128,
      ny * 128,
    );
  }

  final ui.Offset origin;
  final int step, width, height;
  static const side = Sketch.tileSize;
  int get columns => (width + side - 1) ~/ side;
  int get count => columns * ((height + side - 1) ~/ side);
  ui.Rect get bounds =>
      origin & ui.Size((width * step).toDouble(), (height * step).toDouble());
  ui.Offset project(ui.Offset p) => (p - origin) / step.toDouble();

  static ViewportGrid? fit(
    ui.Rect area,
    double physicalScale, {
    required bool occupied,
    double diameter = 0,
  }) {
    if (area.isEmpty ||
        !area.isFinite ||
        !physicalScale.isFinite ||
        physicalScale <= 0)
      return null;
    // When one radius spans the viewport, avoid waiting for several
    // entire tiles before the worker can replace the initial color guide.
    final limit = occupied || diameter >= 2 * area.longestSide
        ? side
        : 2 * side;
    var step = occupied ? 2 : 1;
    while (step < Sketch.maxDimension && step * physicalScale < 1) {
      step *= 2;
    }
    while (step <= Sketch.maxDimension * 2) {
      final x = (area.left / step).floor(), y = (area.top / step).floor();
      final w = (area.right / step).ceil() - x;
      final h = (area.bottom / step).ceil() - y;
      if (w <= limit && h <= limit) {
        return ViewportGrid._(
          ui.Offset((x * step).toDouble(), (y * step).toDouble()),
          step,
          w,
          h,
        );
      }
      step *= 2;
    }
    return null;
  }

  /// A Hybrid document has signed world coordinates and no page edge. Keep
  /// the live plane aligned to native tiles, including a pickup margin when
  /// possible. Only this disposable worker has a screen-size pixel budget.
  static ViewportGrid world(ui.Rect area, double density, double diameter) {
    if (!area.isFinite ||
        area.isEmpty ||
        density <= 0 ||
        !density.isFinite ||
        !diameter.isFinite ||
        diameter <= 0) {
      throw ArgumentError('Invalid live pigment view');
    }
    // A dab can pick up pigment outside the camera and carry it back in.
    // Prefer its entire footprint, but never coarsen the visible samples or
    // exceed the existing worker budget just to extend the pickup margin.
    final margin = diameter * .5 + 2;
    final compact = area.inflate(math.min(margin, area.longestSide / 8));
    final full = margin > area.longestSide / 8 ? area.inflate(margin) : null;
    ViewportGrid? fit(ui.Rect r, int step) {
      final span = step * side;
      if (r.longestSide > 16 * span) return null;
      final l = (r.left / span).floor(), t = (r.top / span).floor();
      final cols = (r.right / span).ceil() - l;
      final rows = (r.bottom / span).ceil() - t;
      if (cols > 16 || rows > 16 || cols * rows > 64) return null;
      return ViewportGrid._(
        ui.Offset((l * span).toDouble(), (t * span).toDouble()),
        step,
        cols * side,
        rows * side,
      );
    }

    var step = 1;
    while (step * density < 1) {
      step *= 2;
    }
    while (true) {
      final grid =
          (full == null ? null : fit(full, step)) ?? fit(compact, step);
      if (grid != null) return grid;
      step *= 2;
    }
  }

  /// Before the deferred first stamp, copy at most one 128-square preimage.
  /// Never enqueue a layer, a palette or an undo chain.
  Uint32List? sampleBase(Sketch doc) {
    if (doc.tiles.isEmpty) return null;
    assert(count == 1);
    Uint32List? result;
    final sx = origin.dx.toInt() + step ~/ 2;
    final sy = origin.dy.toInt() + step ~/ 2;
    for (int y = 0; y < height; y++) {
      final py = math.min(doc.height - 1, sy + y * step);
      final row = (py ~/ side) * doc.columns;
      final offset = (py % side) * side;
      for (int x = 0; x < width;) {
        final px = math.min(doc.width - 1, sx + x * step);
        final tile = doc.rawPaintTile(row + px ~/ side, doc.activeLayer);
        final end = math.min(width, x + 1 + (side - 1 - px % side) ~/ step);
        if (tile != null) {
          final dst = result ??= Uint32List(Sketch.tilePixels);
          for (int j = x; j < end; j++) {
            dst[y * side + j] =
                tile[offset + math.min(doc.width - 1, sx + j * step) % side];
          }
        }
        x = end;
      }
    }
    return result;
  }
}

/// A display-only crop in local pigment coordinates. Upload the complete
/// visible rectangle plus one neighbouring texel on every edge, regardless
/// of how many off-camera tiles are changed by the actual paint. All samples
/// are still calculated on the original contact grid for pickup and history.
final class WetCrop {
  const WetCrop._(this.left, this.top, this.width, this.height, this.relative);
  final int left, top, width, height;
  final bool relative;
  static WetCrop? inside(
    ViewportGrid grid,
    ui.Rect samples, {
    required bool relative,
  }) {
    final area = samples.shift(-grid.origin);
    final x = area.left.floor() - 1, y = area.top.floor() - 1;
    final right = area.right.ceil() + 1, bottom = area.bottom.ceil() + 1;
    if (grid.step != 1 ||
        x < 0 ||
        y < 0 ||
        right > grid.width ||
        bottom > grid.height)
      return null;
    return WetCrop._(x, y, right - x, bottom - y, relative);
  }

  ui.Rect get inner =>
      ui.Rect.fromLTWH(left + 1.0, top + 1.0, width - 2.0, height - 2.0);
}

/// The worker reuses normal stamp, texture, pigment and dual engines.
/// Spacing and travel stay in document units. Destination sampling and
/// the footprint available to pickup are approximate.
class ViewportRaster {
  ViewportRaster(
    this.grid,
    LibraryBrush brush,
    double diameter,
    int color,
    this.seed,
    this.base, {
    this.pigment,
  }) : paint =
           Sketch.forTipPreview(
               width: grid.width,
               height: grid.height,
               documentPixelsPerSample: grid.step,
               documentOrigin: grid.origin,
             )
             // Hybrid replaces changed display samples over the existing
             // pigment. Publish only at whole-dab boundaries, otherwise an
             // interrupted dab shows a hard horizontal edge. This work runs
             // on the disposable, bounded worker grid, never the UI isolate.
             ..inkMode = pigment == null ? InkMode.sliced : InkMode.baseline
             ..tool = DrawingTool.pen
             ..libraryBrush = brush
             ..color = color
             ..size = diameter {
    if (base != null) paint.addImportedTiles(0, {0: base!});
    if (pigment case final tiles?) {
      paint.tips.useScreenSize = false;
      paint.tipOpacity = brush.opacity;
      paint.addImportedTiles(0, tiles);
    }
    _sent = List.of(paint.revisions);
  }
  final ViewportGrid grid;
  final Sketch paint;
  final int seed;
  final Uint32List? base;
  final Map<int, Uint32List>? pigment;
  late final List<int> _sent;
  bool _started = false;
  bool _lifting = false;
  bool done = false;
  final List<RevealPoint> _input = [];
  bool get more =>
      !done && (_input.isNotEmpty || paint.hasPendingStamps || _lifting);

  // A suspended impression and the rest of its segment stay on the worker.
  void advance(List<RevealPoint> input, bool lift, bool Function() spent) {
    assert(!done);
    _input.addAll(input);
    _lifting = _lifting || lift;
    while (more) {
      if (paint.hasPendingStamps) {
        paint.resumeStamps(spent);
      } else if (_input.isNotEmpty) {
        final sample = _input.removeAt(0);
        paint.strokeSpeed = sample.speed;
        final p = grid.project(sample.point);
        if (!_started) {
          _started = true;
          paint.start(
            p,
            sample.pressure,
            sample.tilt,
            sample.direction,
            colorSeed: seed,
            deadline: spent,
          );
        } else {
          paint.extend(
            p,
            sample.pressure,
            sample.tilt,
            sample.direction,
            deadline: spent,
          );
        }
      } else if (paint.awaitingBearing) {
        paint.stampTap(spent);
      } else {
        paint.finish();
        done = true;
      }
      if (spent()) break;
    }
  }

  // Recover added coverage for compositing over existing ink. A fully
  // opaque preimage has no invertible alpha. Replace just changed samples.
  static int overlay(int old, int value) {
    if (old == value) return 0;
    final a = old >>> 24, b = value >>> 24;
    if (a == 0 || a >= b) return value;
    final gain = (b - a) / (255 - a);
    int channel(int shift) =>
        ((((value >> shift) & 255) * b -
                    ((old >> shift) & 255) * a * (1 - gain)) /
                (255 * gain))
            .round()
            .clamp(0, 255);
    return ((gain * 255).round() << 24) |
        (channel(16) << 16) |
        (channel(8) << 8) |
        channel(0);
  }

  // Hybrid displays its transparent pigment plane over opaque white. When
  // alpha has rounded to the same byte after pigment exchange, recovering
  // a source-over delta is ambiguous. Replace only changed display samples,
  // matching the committed tile's premultiplication. Keep raw pigment intact.
  static int _worldDisplay(int old, int next) {
    if (old == next) return 0;
    final a = next >>> 24;
    int channel(int shift) =>
        (((next >>> shift & 255) * a + 127) ~/ 255) + 255 - a;
    return 0xff000000 | channel(16) << 16 | channel(8) << 8 | channel(0);
  }

  // A coarse wash over finer marks must only add its own coverage.
  // Replacing the preimage with a white-composited coarse tile would hide
  // fine ink until lift. Same-grid paint can replace the whole wet plane.
  Map<int, Uint8List> _window(WetCrop w) {
    final firstX = w.left >> 7, firstY = w.top >> 7;
    final endX = (w.left + w.width + 127) >> 7,
        endY = (w.top + w.height + 127) >> 7;
    var dirty = false;
    for (var y = firstY; y < endY; y++) {
      for (var x = firstX; x < endX; x++) {
        final k = y * grid.columns + x;
        if (_sent[k] != paint.revisions[k]) dirty = true;
        _sent[k] = paint.revisions[k];
      }
    }
    if (!dirty) return const {};
    final bytes = Uint8List(w.width * w.height * 4);
    var changed = false;
    for (var y = w.top; y < w.top + w.height; y++) {
      var j = (y - w.top) * w.width * 4;
      for (int x = w.left; x < w.left + w.width;) {
        final k = (y >> 7) * grid.columns + (x >> 7);
        final tile = paint.rawPaintTile(k, 0), old = pigment![k];
        final end = math.min(w.left + w.width, ((x >> 7) + 1) * 128);
        for (int i = (y & 127) * 128 + (x & 127); x < end; x++, i++) {
          final p = tile?[i] ?? 0, prior = old?[i] ?? 0;
          if (p != prior) changed = true;
          final v = w.relative ? overlay(prior, p) : p;
          final a = v >>> 24;
          bytes[j++] = ((v & 255) * a + 127) ~/ 255;
          bytes[j++] = (((v >>> 8) & 255) * a + 127) ~/ 255;
          bytes[j++] = (((v >>> 16) & 255) * a + 127) ~/ 255;
          bytes[j++] = a;
        }
      }
    }
    return {0: changed ? bytes : Uint8List(0)};
  }

  Map<int, Uint8List> dirty({WetCrop? crop, bool relative = false}) {
    if (crop != null) return _window(crop);
    final out = <int, Uint8List>{};
    for (int k = 0; k < _sent.length; k++) {
      if (_sent[k] == paint.revisions[k]) continue;
      _sent[k] = paint.revisions[k];
      final tile = paint.rawPaintTile(k, 0);
      final prior = pigment?[k] ?? base;
      if (tile == null) {
        out[k] = Uint8List(0);
      } else if (prior == null) {
        out[k] = tileBgra(tile, Sketch.tileSize, 1);
      } else {
        final delta = Uint32List(Sketch.tilePixels);
        for (int i = 0; i < delta.length; i++) {
          delta[i] = pigment == null || relative
              ? overlay(prior[i], tile[i])
              : _worldDisplay(prior[i], tile[i]);
        }
        // Hybrid deltas are exclusively opaque display colors or zero.
        // They are already premultiplied BGRA words on little-endian hosts.
        out[k] = !relative && pigment != null && Endian.host == Endian.little
            ? Uint8List.sublistView(delta)
            : tileBgra(delta, Sketch.tileSize, 1);
      }
    }
    return out;
  }
}

typedef _Start = ({
  SendPort reply,
  bool relative,
  WetCrop? crop,
  ViewportGrid grid,
  LibraryBrush brush,
  double size,
  int color,
  int seed,
  Uint32List? base,
  Map<int, Uint32List>? pigment,
});
typedef _Packet = ({List<RevealPoint> points, bool lift});
typedef _Update = ({
  Map<int, Uint8List> pixels,
  int dabs,
  bool more,
  bool done,
  Map<int, Uint32List>? pigment,
});

void _rasterWorker(_Start start) {
  final input = ReceivePort();
  final raster = ViewportRaster(
    start.grid,
    start.brush,
    start.size,
    start.color,
    start.seed,
    start.base,
    pigment: start.pigment,
  );
  start.reply.send(input.sendPort);
  input.listen((message) {
    final packet = message as _Packet;
    final watch = Stopwatch()..start();
    // Keep the first impression quick. When the Hybrid preview trails
    // input, batch subsequent work on the isolate for up to one 60 Hz
    // interval. An empty queue still publishes immediately.
    final budget = start.pigment != null && raster.paint.guideIndex > 0
        ? 16000
        : 5000;
    raster.advance(
      packet.points,
      packet.lift,
      () => watch.elapsedMicroseconds >= budget,
    );
    // A second Hybrid contact may already be down while the first is
    // being checkpointed. Return the final *straight* pigment, including
    // untouched background tiles. Transferring the terminal packet on exit
    // avoids copying the completed plane out of this worker.
    final handoff = raster.done && start.pigment != null;
    final _Update update = (
      pigment: handoff
          ? {
              for (var k = 0; k < start.grid.count; k++)
                if (raster.paint.rawPaintTile(k, 0) case final tile?) k: tile,
            }
          : null,
      // A partial first stamp can contain only its upper edge. Swapping
      // the guide for that strip would momentarily erase the contact.
      pixels: raster.paint.guideIndex == 0 && raster.more
          ? const <int, Uint8List>{}
          : raster.dirty(crop: start.crop, relative: start.relative),
      dabs: raster.paint.guideIndex,
      more: raster.more,
      done: raster.done,
    );
    if (handoff) Isolate.exit(start.reply, update);
    start.reply.send(update);
    if (raster.done) input.close();
  });
}

/// One contact owns one worker, one raster packet in flight and at most
/// four current plus four incoming tiles for ordinary paper. The Hybrid
/// pigment grid allows up to 64 each. Exact work never waits on either.
class ViewportInk {
  ViewportInk._(this.grid, this.size, this._repaint);
  final ViewportGrid grid;
  final double size;
  final ui.VoidCallback _repaint;
  final _results = ReceivePort();
  final _points = <RevealPoint>[];
  final _images = <int, ui.Image>{};
  Isolate? _worker;
  SendPort? _requests;
  bool _closed = false,
      _busy = false,
      _more = false,
      _release = false,
      _done = false;
  int _dabs = 0;
  int get completedDabs => _dabs;
  int updates = 0;
  static bool _sync = true;
  // A cancelled launch cannot be killed until the isolate handle arrives.
  // During that interval the next contact uses the ordinary trace.
  static bool _launching = false;

  static ViewportInk? start(
    Sketch doc,
    ui.Rect visible,
    double scale,
    RevealPoint first,
    ui.VoidCallback repaint,
  ) {
    if (_launching ||
        doc.inkMode != InkMode.viewport ||
        !doc.canTraceInk ||
        doc.region != null ||
        doc.guideIndex != 0)
      return null;
    final grid = ViewportGrid.fit(
      visible.intersect(ui.Offset.zero & doc.documentSize),
      scale,
      occupied: doc.tiles.isNotEmpty,
      diameter: doc.contactDiameter,
    );
    if (grid == null || doc.contactDiameter < grid.step * 3) return null;
    final tip = doc.activeBrush!;
    int bytes(LibraryBrush? b) =>
        (b?.shapePixels?.length ?? 0) + (b?.mask?.length ?? 0);
    if (bytes(tip) + bytes(tip.secondary) > 1024 * 1024) return null;
    final session = ViewportInk._(grid, doc.contactDiameter, repaint);
    session._points.add(first);
    session._results.listen(session._receive);
    session._start((
      reply: session._results.sendPort,
      grid: grid,
      brush: tip,
      size: session.size,
      color: doc.color,
      seed: doc.guideSeed,
      base: grid.sampleBase(doc),
      pigment: null,
      crop: null,
      relative: false,
    ));
    return session;
  }

  /// Hybrid has a separate, immutable pigment plane. Never sample paper,
  /// pending guides or the editable geometry drawn above it.
  static ViewportInk world({
    required ViewportGrid grid,
    required LibraryBrush brush,
    required double diameter,
    required int color,
    required int seed,
    required Map<int, Uint32List> pigment,
    required List<RevealPoint> samples,
    WetCrop? crop,
    bool relative = false,
    required ui.VoidCallback repaint,
  }) {
    final session = ViewportInk._(grid, diameter, repaint).._crop = crop;
    // Send the first packet as soon as the worker is ready. Do not wait
    // for another stylus event or a display frame to start real pickup.
    session._worldSamples = samples;
    session._appendWorld(samples);
    session._results.listen(session._receive);
    session._start((
      reply: session._results.sendPort,
      grid: grid,
      brush: brush,
      size: diameter,
      color: color,
      seed: seed,
      base: null,
      pigment: pigment,
      crop: crop,
      relative: relative,
    ));
    return session;
  }

  // Read directly from the editor's contact log. No second input queue,
  // discarded samples, or repeated prefix replay when a stamp takes time.
  int _cursor = 0;
  List<RevealPoint>? _worldSamples;
  bool _worldLifted = false;
  Map<int, Uint32List>? _pigment;
  bool get hasPigment => _pigment != null;

  /// The adaptive journal owns the finished pigment. Keep only display
  /// textures until the committed picture replaces them.
  void releasePigment() {
    _pigment = null;
  }

  bool get closed => _closed;

  // Never resample or infer pigment from a white-composited screen image.
  Map<int, Uint32List>? pigmentFor(ViewportGrid next) =>
      next.origin == grid.origin &&
          next.step == grid.step &&
          next.width == grid.width &&
          next.height == grid.height
      ? _pigment
      : null;

  bool caughtUp(int samples) =>
      !_closed && !_busy && !_more && _cursor == samples;

  void _appendWorld(List<RevealPoint> samples) {
    final end = math.min(samples.length, _cursor + 24);
    if (end > _cursor) _points.addAll(samples.getRange(_cursor, end));
    _cursor = end;
  }

  // Keep one packet in flight. Never make completion of a worker
  // slice wait for the next paint callback or another pointer event.
  void advanceWorld({bool lifted = false}) {
    _worldLifted |= lifted;
    final samples = _worldSamples;
    if (_closed || _busy || _done || _requests == null || samples == null)
      return;
    if (!_release && !_more && _points.isEmpty) {
      _appendWorld(samples);
      _release = _worldLifted && _cursor == samples.length;
    }
    request();
  }

  WetCrop? _crop;
  bool paintWorld(ui.Canvas canvas) {
    if (_closed || _images.isEmpty) return false;
    final crop = _crop;
    if (crop != null) {
      canvas
        ..save()
        ..clipRect(crop.inner, doAntiAlias: false);
      if (!crop.relative)
        canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.srcOver);
      canvas.drawImage(
        _images[0]!,
        ui.Offset(crop.left.toDouble(), crop.top.toDouble()),
        ui.Paint()
          ..isAntiAlias = false
          ..filterQuality = ui.FilterQuality.low,
      );
      canvas.restore();
      return true;
    }
    _drawTiles(
      canvas,
      ui.Paint()
        ..isAntiAlias = false
        ..filterQuality = ui.FilterQuality.none,
    );
    return true;
  }

  Future<void> _start(_Start request) async {
    if (request.pigment == null) _launching = true;
    try {
      final worker = await Isolate.spawn(
        _rasterWorker,
        request,
        onError: _results.sendPort,
        errorsAreFatal: true,
        debugName: 'Viewport ink',
      );
      if (_closed) {
        worker.kill(priority: Isolate.immediate);
      } else {
        _worker = worker;
      }
    } catch (_) {
      // Keep the pen guide when the platform can't launch a worker.
      _failed();
    } finally {
      if (request.pigment == null) _launching = false;
    }
  }

  void add(RevealPoint point) {
    if (_closed) return;
    // The exact queue owns input. Retire a preview that can't keep up.
    if (_points.length >= 128) {
      dispose();
      return;
    }
    _points.add(point);
  }

  void lift(RevealPoint? endpoint) {
    if (endpoint != null) add(endpoint);
    _release = true;
    request();
  }

  void request() {
    if (_closed || _done || _busy || _requests == null) return;
    if (!_more && !_release && _points.isEmpty) return;
    _busy = true;
    if (_more) {
      _requests!.send((points: const <RevealPoint>[], lift: false));
    } else {
      _requests!.send((points: _points, lift: _release));
      _points.clear();
    }
  }

  Future<ui.Image> _decode(Uint8List pixels) {
    final width = _crop?.width ?? Sketch.tileSize,
        height = _crop?.height ?? Sketch.tileSize;
    if (_sync) {
      try {
        return Future.value(
          ui.decodeImageFromPixelsSync(
            pixels,
            width,
            height,
            ui.PixelFormat.bgra8888,
          ),
        );
      } catch (_) {
        _sync = false;
      }
    }
    final complete = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      ui.PixelFormat.bgra8888,
      complete.complete,
    );
    return complete.future;
  }

  Future<void> _receive(dynamic event) async {
    if (_closed) return;
    if (event is SendPort) {
      _requests = event;
      request();
      return;
    }
    if (event is! _Update) {
      _failed();
      return;
    }
    final incoming = <int, ui.Image>{};
    try {
      // Some engines need asynchronous decoding. Waiting on one tile at
      // a time there delays even a short wash by several frames. Keep at
      // most eight 128-square uploads in flight (512 KiB of BGRA input).
      // Wait for all of them, even on error, before swapping or disposing.
      Future<void> upload(MapEntry<int, Uint8List> item) async {
        incoming[item.key] = await _decode(item.value);
      }

      final batch = <Future<void>>[];
      for (final item in event.pixels.entries) {
        if (item.value.isEmpty) continue;
        if (_worldSamples != null && !_sync) {
          batch.add(upload(item));
          if (batch.length < 8) continue;
          await Future.wait(batch);
          batch.clear();
        } else {
          incoming[item.key] = await _decode(item.value);
        }
        if (_closed) return;
      }
      if (batch.isNotEmpty) await Future.wait(batch);
      if (_closed) return;
      // Swap a coherent batch. Old tiles stay visible throughout upload.
      for (final key in event.pixels.keys) {
        _images.remove(key)?.dispose();
      }
      _images.addAll(incoming);
      incoming.clear();
      _more = event.more;
      _done = event.done;
      _dabs = event.dabs;
      updates++;
      _busy = false;
      if (_done) {
        _results.close();
        _pigment = event.pigment;
        _worldSamples = null;
      } else if (_worldSamples != null) {
        advanceWorld();
      }
      _repaint();
    } catch (_) {
      _failed();
    } finally {
      for (final image in incoming.values) {
        image.dispose();
      }
    }
  }

  bool paint(ui.Canvas canvas, Sketch doc) {
    if (_closed ||
        !doc.wetStroke ||
        !doc.canTraceInk ||
        size != doc.contactDiameter)
      return false;
    request();
    if (_images.isEmpty || (doc.guideIndex > 0 && doc.guideIndex >= _dabs))
      return false;
    // Exact ink takes over. Never apply Add or Screen to the same light twice.
    final remaining = _dabs == 0 ? 1.0 : 1 - doc.guideIndex / _dabs;
    final tint = ui.Paint()
      ..filterQuality = ui.FilterQuality.low
      ..color = const ui.Color(0xffffffff)
          .withValues(alpha: math.min(.88, remaining * 2));
    canvas.save();
    canvas.translate(grid.origin.dx, grid.origin.dy);
    _drawTiles(canvas, tint);
    canvas.restore();
    return true;
  }

  /// Origin already translated by the host (camera relative for large worlds).
  void _drawTiles(ui.Canvas canvas, ui.Paint tint) {
    canvas.save();
    canvas.scale(grid.step.toDouble());
    canvas.clipRect(
      ui.Rect.fromLTWH(0, 0, grid.width.toDouble(), grid.height.toDouble()),
    );
    for (final e in _images.entries) {
      final x = (e.key % grid.columns) * Sketch.tileSize;
      final y = (e.key ~/ grid.columns) * Sketch.tileSize;
      canvas.drawImage(e.value, ui.Offset(x.toDouble(), y.toDouble()), tint);
    }
    canvas.restore();
  }

  void _failed() {
    if (_closed) return;
    final world = _worldSamples != null;
    dispose();
    if (world) _repaint();
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _results.close();
    _requests = null;
    _worldSamples = null;
    _pigment = null;
    _worker?.kill(priority: Isolate.immediate);
    _worker = null;
    _points.clear();
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }
}
