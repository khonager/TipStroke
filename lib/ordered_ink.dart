part of 'sketch.dart';

// An exact transaction for a complete, already lifted pen contact. The UI owns
// the original start(), history and FIFO for the entire job. No editable
// document, layer, gesture, callback or disk handle crosses this boundary.
typedef _InkWork = ({
  bool batchMasks,
  int planLimit,
  int? queuedUs,
  int width,
  int height,
  int seed,
  int color,
  double size,
  double scale,
  bool screenSize,
  LibraryBrush brush,
  List<RevealPoint> points,
});
typedef _InkTile = (Uint32List, PaintCoverage?);
typedef _InkPacket = Map<int, _InkTile>;
typedef _InkDone = ({int batches, List<int>? marks, List<int> removed, int rasterUs, int plannedUs});

// Run only stamp geometry to lease a small sparse working set. The renderer
// calls this after its usual tilt, scatter, rotation and canvas clipping.
// A plan is never a clipping mask. An unexpected read cancels the result.
class _InkFootprint {
  _InkFootprint(this.limit);
  static const defaultLimit = 96; // up to 6 MiB of ARGB per tile set
  static const experimentalLimit = 320; // up to 20 MiB per tile set
  final int limit;
  final keys = <int>{};
  void include(int left, int top, int right, int bottom) {
    const side = Sketch.tileSize;
    for (var y = top ~/ side; y <= (bottom - 1) ~/ side; y++) {
      for (var x = left ~/ side; x <= (right - 1) ~/ side; x++) {
        if (keys.add(y * Sketch._stride + x) && keys.length > limit) {
          throw const FormatException('Use streaming ink');
        }
      }
    }
  }
}

class _LeasedInk extends MapBase<int, Uint32List> {
  _LeasedInk(this.keysGranted, this.data, this.masks);
  int? batches;
  final List<_MaskBlock> masks;
  final Set<int> keysGranted;
  final Map<int, Uint32List> data;
  void check(Object? key) {
    if (!keysGranted.contains(key))
      throw const FormatException('Unleased tile');
  }

  @override
  Uint32List? operator [](Object? key) {
    check(key);
    return data[key];
  }

  @override
  void operator []=(int key, Uint32List value) {
    check(key);
    data[key] = value;
  }

  @override
  Uint32List? remove(Object? key) {
    check(key);
    return data.remove(key);
  }

  @override
  Iterable<int> get keys => data.keys;
  @override
  void clear() => data.clear();
}

Sketch _orderedDraw(_InkWork work, {_InkFootprint? probe, _LeasedInk? base}) {
  final paper = Sketch(width: work.width, height: work.height)
    ..inkMode = InkMode.baseline
    ..tool = DrawingTool.pen
    ..libraryBrush = work.brush
    ..color = work.color
    ..size = work.size
    .._inkFootprint = probe;
  paper.tips.useScreenSize = work.screenSize;
  if (base != null) {
    if (showInkExperiments && work.batchMasks) base.batches = 0;
    final layer = paper._layers.first;
    layer.cels[layer.frameId] = base;
    // Four aligned 64x64 secondary blocks per granted 128x128 tile.
    paper._maskFits = base.keysGranted.length * 4 <= _MaskPath.blockLimit;
  }
  final first = work.points.first;
  paper.strokeSpeed = first.speed;
  paper.start(
    first.point,
    first.pressure,
    first.tilt,
    first.direction,
    canvasScale: work.scale,
    colorSeed: work.seed,
  );
  for (final p in work.points.skip(1)) {
    paper.strokeSpeed = p.speed;
    paper.extend(p.point, p.pressure, p.tilt, p.direction);
  }
  paper._finishPendingMark();
  return paper;
}

// Only one request in flight. Reuse tiles from the previous result when the
// UI still owns that exact immutable version. The previous undo chain stays
// on the UI isolate, including mixed paint metadata attached by Expando.
void _orderedMain(SendPort output) async {
  final inbox = ReceivePort();
  output.send(inbox.sendPort);
  final cache = <int, Uint32List>{};
  // Scratch belongs to this burst only. Never share a journal, points
  // or pigment between contacts. Stopping the worker releases the pool.
  final masks = <_MaskBlock>[];
  late _InkWork work;
  late _InkFootprint probe;
  late int planned;
  List<int>? stamps;
  await for (final msg in inbox) {
    try {
      if (msg is _InkWork) {
        work = msg;
        stamps = work.queuedUs == null ? null : [work.queuedUs!, Timeline.now];
        final timer = Stopwatch()..start();
        probe = _InkFootprint(work.planLimit);
        _orderedDraw(work, probe: probe);
        planned = timer.elapsedMicroseconds;
        cache.removeWhere((k, _) => !probe.keys.contains(k));
        output.send(probe.keys);
      } else if (msg is _InkPacket) {
        for (final e in msg.entries) {
          cache[e.key] = e.value.$1;
          e.value.$2?.attach(e.value.$1);
        }
      } else {
        for (final key in msg as List<int>) {
          cache.remove(key);
        }
        stamps?.add(Timeline.now);
        final elapsed = Stopwatch()..start();
        final lease = _LeasedInk(probe.keys, cache, masks);
        final paper = _orderedDraw(work, base: lease);
        final blocks = paper._maskPath?._tiles.values;
        final changed = paper._before!.keys.toList();
        paper.finish();
        if (blocks != null) masks.addAll(blocks);
        assert(masks.length <= _MaskPath.blockLimit);
        final raster = elapsed.elapsedMicroseconds;
        stamps?.add(Timeline.now);
        final removed = <int>[];
        var packet = <int, _InkTile>{};
        for (final key in changed) {
          final tile = cache[key];
          if (tile == null) {
            removed.add(key);
            continue;
          }
          packet[key] = (tile, PaintCoverage.lookup(tile));
          if (packet.length == 4) {
            output.send(packet);
            packet = {};
          }
        }
        if (packet.isNotEmpty) output.send(packet);
        stamps?.add(Timeline.now);
        output.send((batches: lease.batches ?? 0, marks: stamps, removed: removed, rasterUs: raster, plannedUs: planned));
      }
    } catch (_) {
      // Return the unchanged contact to the ordinary cooperative scheduler.
      output.send(false);
      inbox.close();
      return;
    }
  }
}

/// Serial exact backup for Viewport's bounded queue. Reused only within a
/// contiguous burst. The document is never modified by a partial reply.
class OrderedInk {
  Isolate? _isolate;
  ReceivePort? _replies;
  SendPort? _requests;
  Timer? _timeout;
  void Function(bool)? _complete;
  bool get busy => _complete != null;
  final _cached = <int, Uint32List>{};
  final _base = <int, Uint32List?>{};
  final _delta = <int, Uint32List?>{};
  bool Function()? _validate;
  bool _valid() => _validate?.call() ?? false;
  Sketch? _owner;
  Sketch get _paper => _owner!;
  _InkWork? _request;
  _InkWork get _work => _request!;
  int completed = 0, fallbacks = 0, rasterUs = 0, planUs = 0, turnaroundUs = 0;
  int sent = 0, reused = 0, received = 0, peakTiles = 0, applyUs = 0;
  // Scratch experiment only. Normal editor retains the 96-tile lease.
  int experimentalLeaseCap = _InkFootprint.defaultLimit;
  int expandedLeases = 0, deniedExpandedLeases = 0, peakPlanned = 0;

  // Extra space is bounded by the existing device layer estimate and spare
  // history allowance, including redo and alternate branches. Charge five
  // ARGB-sized units per extra tile for isolate copies, writable paint,
  // returned tiles and scratch. Mixed-paint metadata is excluded below.
  int _expandedLimit(Sketch doc) {
    final baseline = _InkFootprint.defaultLimit;
    final allowance = doc.layerMemoryAllowance;
    if (!showInkExperiments || experimentalLeaseCap <= baseline ||
        allowance == null || doc._receivedMemoryPressure ||
        doc.activeBrush?.evenPaint == true) return baseline;
    const tileBytes = Sketch.tilePixels * 4;
    const charge = 5 * tileBytes;
    final historyRoom = math.max(0, doc.undoBudgetTiles - doc.historyWeight);
    final extra = math.min(allowance, historyRoom * tileBytes) ~/ charge;
    return math.min(experimentalLeaseCap.clamp(baseline, _InkFootprint.experimentalLimit), baseline + extra);
  }
  // Attached only to the disposable eight-contact benchmark.
  void Function(int, int, int, int)? onContactTiming;
  void Function(String, int)? onPacketTiming;
  void Function(List<int>)? onTimeline;
  // Per scratch transaction only, never a preference or an isolate global.
  void Function(int)? onMaskTrial;
  final _elapsed = Stopwatch();

  // Check before reserving frame turns, then validate again at lift.
  bool canPrepare(Sketch doc) {
    final brush = doc.activeBrush;
    if (busy ||
        brush == null ||
        !doc.canTraceInk ||
        !doc._canCaptureStroke ||
        doc._dabPixelSize != 1 ||
        doc._slice != null ||
        doc._before?.isEmpty != true ||
        doc._stampIndex != 0 ||
        doc.inkMode != InkMode.viewport ||
        doc.aids.hasRuler ||
        doc.videoEdit != null ||
        doc._receivedMemoryPressure ||
        brush.plume != null ||
        brush.glassStroke ||
        doc.labSoftDab != null ||
        !(doc.hasPendingStamps || doc.awaitingBearing))
      return false;
    int bytes(LibraryBrush? tip) =>
        (tip?.mask?.length ?? 0) + (tip?.shapePixels?.length ?? 0);
    if (bytes(brush) + bytes(brush.secondary) > 2 * 1024 * 1024) return false;
    final layer = doc._layers[doc._active];
    if (layer.tiles is CelTiles) return false;
    return true;
  }

  bool submit(Sketch doc, List<RevealPoint> points, void Function(bool) done) {
    if (points.isEmpty || points.length > 1025 ||
        doc._last != points.first.point || !canPrepare(doc)) return false;
    final brush = doc.activeBrush!;
    final layer = doc._layers[doc._active];
    final original = doc._before, token = doc.undoToken, frame = layer.frameId;
    final contact = doc.contactId,
        revision = doc.artworkRevision,
        generation = doc.generation;
    final diameter = doc.contactDiameter, opacity = doc.tipOpacity;
    _owner = doc;
    _request = (
      batchMasks: showInkExperiments && onTimeline != null && onMaskTrial != null,
      // Geometry-only planning may explore the larger bounded set. Do not
      // scan the document memory allowance for ordinary <=96-tile jobs.
      planLimit: showInkExperiments
          ? experimentalLeaseCap.clamp(_InkFootprint.defaultLimit, _InkFootprint.experimentalLimit)
          : _InkFootprint.defaultLimit,
      queuedUs: onTimeline == null ? null : Timeline.now,
      width: doc.width,
      height: doc.height,
      seed: doc.guideSeed,
      color: doc.color,
      size: doc.size,
      scale: doc._strokeScale,
      screenSize: doc.tips.useScreenSize,
      brush: brush,
      points: points,
    );
    _validate = () =>
        !doc._receivedMemoryPressure &&
        doc.contactId == contact &&
        identical(doc._before, original) &&
        doc._before!.isEmpty &&
        doc.artworkRevision == revision &&
        doc.generation == generation &&
        identical(doc.undoToken, token) &&
        identical(doc._layers[doc._active], layer) &&
        layer.frameId == frame &&
        doc.canTraceInk &&
        doc._canCaptureStroke &&
        identical(doc.activeBrush, brush) &&
        doc.contactDiameter == diameter &&
        doc.size == _work.size &&
        doc.color == _work.color &&
        doc.tipOpacity == opacity &&
        doc.tips.useScreenSize == _work.screenSize;
    _elapsed
      ..reset()
      ..start();
    _complete = done;
    _timeout = Timer(const Duration(seconds: 15), _failure);
    if (_requests == null) {
      // The contact may already have requested this port.
      prepareWorker();
    } else {
      try {
        _requests!.send(_work);
      } catch (_) {
        Timer.run(_failure);
      }
    }
    return true;
  }

  // No document or pixel data is sent until submit validates a contact.
  // stop() invalidates a late handshake just as it does an active job.
  void prepareWorker() {
    if (_replies != null) return;
    final replies = _replies = ReceivePort();
    replies.listen((msg) {
      if (!identical(_replies, replies)) return;
      if (!busy && msg is SendPort && _requests == null) {
        _requests = msg;
        return;
      }
      _receive(msg);
    });
    _spawn(replies);
  }

  Future<void> _spawn(ReceivePort replies) async {
    try {
      final worker = await Isolate.spawn(
        _orderedMain,
        replies.sendPort,
        onError: replies.sendPort,
        onExit: replies.sendPort,
        debugName: 'Ordered ink',
      );
      if (!identical(_replies, replies)) {
        worker.kill(priority: Isolate.immediate);
      } else {
        _isolate = worker;
      }
    } catch (_) {
      if (identical(_replies, replies)) _failure();
    }
  }

  void _receive(Object? msg) {
    if (!busy || !_valid()) {
      _failure();
      return;
    }
    if (msg is SendPort) {
      _requests = msg;
      try {
        msg.send(_work);
      } catch (_) {
        _failure();
      }
    } else if (msg is Set<int>) {
      _lease(msg);
    } else if (msg is _InkPacket) {
      final timer = onPacketTiming;
      final begin = timer == null ? 0 : _elapsed.elapsedMicroseconds;
      for (final e in msg.entries) {
        if (!_base.containsKey(e.key)) {
          _failure();
          return;
        }
        _delta[e.key] = e.value.$1;
        e.value.$2?.attach(e.value.$1);
        received++;
      }
      timer?.call('receivePacket', _elapsed.elapsedMicroseconds - begin);
    } else if (msg is _InkDone) {
      for (final k in msg.removed) {
        if (!_base.containsKey(k)) {
          _failure();
          return;
        }
        _delta[k] = null;
      }
      final layer = _paper._layers[_paper._active];
      if (_base.entries.any((e) => !identical(layer.tiles[e.key], e.value))) {
        _failure();
        return;
      }
      msg.marks?.add(Timeline.now);
      final start = _elapsed.elapsedMicroseconds;
      _cached.clear();
      for (final key in _base.keys) {
        final tile = _delta.containsKey(key) ? _delta[key] : _base[key];
        if (tile != null) _cached[key] = tile;
      }
      // Reconstruct editable channels with the same short-move rejection
      // as extend(). Preserve the UI's original gesture, seed and undo token.
      final doc = _paper;
      for (final point in _work.points.skip(1)) {
        doc.recordRenderedPoint(point);
      }
      doc._pendingStamp = false;
      doc._stampContinuation = null;
      doc._evenPaint = null;
      doc._swapTiles(layer, _delta);
      doc._before!.addAll(_delta);
      rasterUs += msg.rasterUs;
      planUs += msg.plannedUs;
      completed++;
      _elapsed.stop();
      turnaroundUs += _elapsed.elapsedMicroseconds;
      applyUs += _elapsed.elapsedMicroseconds - start;
      if (msg.marks case final marks?) {
        marks.add(Timeline.now);
        onTimeline?.call(marks);
      }
      onMaskTrial?.call(msg.batches);
      onContactTiming?.call(msg.plannedUs, msg.rasterUs,
          _elapsed.elapsedMicroseconds - start, _elapsed.elapsedMicroseconds);
      final fn = _complete!;
      _reset();
      fn(true);
    } else {
      _failure();
    }
  }

  Future<void> _lease(Set<int> keys) async {
    final reply = _replies;
    final empty = <int>[];
    final tiles = _paper._layers[_paper._active].tiles;
    if (keys.length > peakPlanned) peakPlanned = keys.length;
    if (keys.length > _InkFootprint.defaultLimit) {
      // Check before transferring any preimages. Existing coverage metadata
      // can carry larger buffers than ordinary ARGB; keep its old fallback.
      final timer = onPacketTiming;
      final start = timer == null ? 0 : _elapsed.elapsedMicroseconds;
      bool allowed = false;
      try {
        allowed = keys.length <= _expandedLimit(_paper) &&
            !keys.any((k) {
              final tile = tiles[k];
              return tile != null && PaintCoverage.lookup(tile) != null;
            });
      } catch (_) {
        // An unavailable memory estimate cannot authorize expanded work.
      }
      timer?.call('leaseBudget', _elapsed.elapsedMicroseconds - start);
      if (!allowed) {
        deniedExpandedLeases++;
        _failure();
        return;
      }
      expandedLeases++;
    }
    if (keys.length > peakTiles) peakTiles = keys.length;
    void send(Map<int, _InkTile> tiles) {
      final timer = onPacketTiming;
      final begin = timer == null ? 0 : _elapsed.elapsedMicroseconds;
      _requests!.send(tiles);
      timer?.call('sendPacket', _elapsed.elapsedMicroseconds - begin);
    }
    var packet = <int, _InkTile>{};
    try {
      for (final k in keys) {
        final tile = _base[k] = tiles[k];
        if (tile == null) {
          empty.add(k);
        } else if (identical(tile, _cached[k])) {
          reused++;
        } else {
          packet[k] = (tile, PaintCoverage.lookup(tile));
          sent++;
          if (packet.length == 4) {
            send(packet);
            packet = {};
            await Future<void>.delayed(Duration.zero);
            if (!identical(_replies, reply) || !busy) return;
            if (!_valid()) {
              _failure();
              return;
            }
          }
        }
      }
      if (packet.isNotEmpty) send(packet);
      _requests!.send(empty);
    } catch (_) {
      if (identical(_replies, reply)) _failure();
    }
  }

  void _reset() {
    _timeout?.cancel();
    _timeout = null;
    _complete = null;
    _validate = null;
    _owner = null;
    _request = null;
    _base.clear();
    _delta.clear();
  }

  void _failure() {
    final fn = _complete;
    if (fn != null) fallbacks++;
    stop();
    fn?.call(false);
  }

  void stop() {
    _reset();
    _cached.clear();
    _replies?.close();
    _replies = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _requests = null;
  }
}
