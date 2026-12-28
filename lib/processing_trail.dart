import 'app_accents.dart' show AppAccents;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/scheduler.dart';

import 'ink_mode.dart';
import 'ink_metrics.dart'
    show EarlyWorkerTestSketch, PreviousViewportTestSketch;
import 'ink_sample_queue.dart';
import 'sketch.dart';
import 'stamp_guide.dart';
import 'viewport_ink.dart';

/// Subsequent pen contacts can be sampled while earlier lifted ink is draining.
/// Retain document coordinates, never project pixels or history.
class FollowingStroke {
  FollowingStroke(this.scale, RevealPoint first) {
    samples.add(first);
  }

  final double scale;
  final samples = InkSampleQueue(spill: true);
  bool lifted = false;
  RevealPoint? endpoint;
}

/// Let the compositor present the last completed ink and a thin guide to the
/// remaining input before spending another frame's budget on rasterization.
class ProcessingTrail {
  ProcessingTrail(
    this.repaint, {
    this.budgetMicros = 8000,
    this.onPageError,
    this.onStall,
  });
  final VoidCallback? onPageError;
  final void Function(String, int)? onStall;
  final VoidCallback repaint;
  final int budgetMicros;
  StampGuide? _stampGuide;
  ViewportInk? _viewport;
  int viewportFrames = 0, maskFrames = 0, traceFrames = 0, handoffFrames = 0;
  int? workerStep, workerWidth, workerHeight;
  int workerDabs = 0, workerUpdates = 0;
  bool get workerRequested => workerStep != null;
  int followingFrames = 0;
  final following = <FollowingStroke>[];
  int get followingSamples =>
      following.fold<int>(0, (n, s) => n + s.samples.length);
  int get queueLength => _waiting.length + followingSamples;
  FollowingStroke? get capturing =>
      following.isEmpty || following.last.lifted ? null : following.last;
  // Admission is bounded separately from an already accepted contact. A
  // long contact can spill old blocks without ever running the brush on down.
  static const maxFollowers = 128, maxQueuedPoints = 8192;
  bool get canQueueContact =>
      following.length < maxFollowers && followingSamples < maxQueuedPoints;
  void discardFollowing() {
    for (final stroke in following) {
      stroke.samples.clear();
    }
    following.clear();
  }

  void paintFollowing(Canvas canvas, Sketch doc, double scale) {
    if (following.isEmpty || !doc.canTraceInk) return;
    canvas.save();
    _clipFeedback(canvas, doc);
    final queued = Path();
    double? alpha;
    // Bound temporary guide geometry, independently of full-resolution work.
    for (final stroke in following.skip(
      following.length > 16 ? following.length - 16 : 0,
    )) {
      final samples = stroke.samples.preview(128);
      if (samples.isEmpty) continue;
      alpha =
          _appendTrace(
            queued,
            doc,
            samples.first.point,
            scale,
            samples,
            doc.diameterAtScale(stroke.scale),
            maxWidth: 12,
          ) ??
          alpha;
    }
    // One fill, even at crossings. A backlog must not accumulate a solid
    // band of provisional pigment over already completed artwork.
    if (alpha != null) {
      canvas.drawPath(
        queued,
        Paint()..color = Color(doc.color).withValues(alpha: .55 * alpha),
      );
      followingFrames++;
    }
    canvas.restore();
  }

  static void _clipFeedback(Canvas canvas, Sketch doc) {
    canvas.clipRect(Offset.zero & doc.documentSize);
    if (doc.region case final region?) canvas.clipPath(region.path);
  }

  void previewViewport(
    Sketch doc,
    Rect visible,
    double density,
    RevealPoint first,
  ) {
    _owner = doc;
    _contact = doc.contactId;
    if (_paused) return;
    _viewport = ViewportInk.start(doc, visible, density, first, repaint);
    workerStep = _viewport?.grid.step;
    workerWidth = _viewport?.grid.width;
    workerHeight = _viewport?.grid.height;
    workerDabs = workerUpdates = 0;
  }

  final ordered = OrderedInk();
  RevealPoint? _queuedStart;
  int _contactTurns = 0;
  bool _marker = false;
  final _watch = Stopwatch();
  InkSampleQueue _waiting = InkSampleQueue();
  Timer? _background;
  bool _paused = false;
  int queuePeak = 0, rasterTurns = 0, peakTurnUs = 0;
  int capacityHits = 0, incompatibleHits = 0, followingPeak = 0;
  void noteQueued() {
    if (following.length > followingPeak) followingPeak = following.length;
    final count = queueLength;
    if (count > queuePeak) queuePeak = count;
  }

  void suspend(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    noteInteraction();
    _background?.cancel();
    _background = null;
    _revision++;
    _scheduled = false;
    if (pending) _schedule();
  }

  // Swap a whole gesture into the scheduler. Never feed thousands of
  // points back through an input handler or allocate a second large list.
  void adopt(Sketch doc, FollowingStroke stroke) {
    final samples = stroke.samples;
    if (samples.length <= 128) {
      for (final p in samples.resident.skip(1)) {
        _viewport?.add(p);
      }
    } else {
      _viewport?.dispose();
      _viewport = null;
    }
    _promoted = stroke.lifted;
    _bufferGuide = doc.inkMode != InkMode.viewport;
    if (stroke.lifted) {
      _queuedStart = samples.first;
      _marker = doc.hasPendingStamps;
    }
    if (!doc.hasPendingStamps) samples.removeFirst();
    _waiting.clear();
    _waiting = samples;
    _owner = doc;
    _contact = doc.contactId;
    if (pending) {
      _yielded = true;
      _schedule();
    }
  }

  int _revision = 0;
  int spareSlices = 0, spareMicros = 0, peakSpareMicros = 0;
  int? _previousFrame;
  Timer? _spare;

  // A new gesture owns the interval. A queued callback for a prior contact
  // must not use the time reserved for input, even if it is only panning.
  void noteInteraction() {
    _spare?.cancel();
    _spare = null;
    _previousFrame = null;
  }

  bool _scheduled = false;
  Sketch? _owner;
  int? _contact;
  bool _current(Sketch doc) => _owner == doc && doc.contactId == _contact;
  VoidCallback? _commit;
  bool get releasing => _commit != null;
  // A screen-sized brush can cross the guide threshold as the user zooms.
  // Once accepted, keep command and paging fences until this contact ends.
  bool _bufferGuide = false;
  bool get buffersGuide => _bufferGuide;
  bool get pending => _waiting.isNotEmpty;
  bool get backlogged => _waiting.length >= 16;
  bool _yielded = false;
  bool get sliced => _yielded && pending;
  int get _budget {
    final hz =
        SchedulerBinding
            .instance
            .platformDispatcher
            .implicitView
            ?.display
            .refreshRate ??
        60;
    return hz > 60
        ? (500000 / hz).round().clamp(0, budgetMicros)
        : budgetMicros;
  }

  // Reserve most of the first interval for submitting the trace. After
  // that, every mode gets the same refresh-aware exact raster budget.
  int _inputBudget(Sketch doc) {
    if (doc.tool != DrawingTool.pen ||
        doc.activeBrush?.usesStamps != true ||
        doc.activeBrush?.dynamics == null)
      return _budget;
    return switch (doc.inkMode) {
      InkMode.frame || InkMode.viewport => 0,
      InkMode.preview || InkMode.stamps => _budget ~/ 4,
      _ => _budget,
    };
  }

  // The caller has already ended input. The final point is still part of the
  // same undo transaction. An intervening edit can force a synchronous drain.
  void release(VoidCallback commit, {RevealPoint? endpoint}) {
    assert(pending && !releasing);
    if (endpoint != null) {
      // doc.strokeSpeed can still belong to an earlier slice.
      _waiting.add((
        point: endpoint.point,
        pressure: endpoint.pressure,
        tilt: endpoint.tilt,
        direction: endpoint.direction,
        speed: _waiting.last.speed,
        micros: endpoint.micros,
      ));
    }
    _viewport?.lift(endpoint == null ? null : _waiting.last);
    _commit = commit;
    if (!_promoted || !_offload()) _schedule();
  }

  // Use an intact contact only. Once any portion has been rasterized the
  // ordinary cursor owns that gesture through to the end. In particular
  // no work started before lift is restarted on a blank canvas.
  bool _promoted = false;
  bool _offload() {
    final first = _queuedStart, doc = _owner;
    _queuedStart = null;
    if (first != null &&
        doc != null &&
        doc.inkMode == InkMode.viewport &&
        !_paused &&
        doc.contactDiameter >= 96 &&
        _waiting.length <= 1024 &&
        _waiting.length > (_marker ? 1 : 0)) {
      final points = [first, ..._waiting.resident.skip(_marker ? 1 : 0)];
      if (ordered.submit(doc, points, (accepted) {
        if (!_current(doc) || !doc.wetStroke) {
          discardFollowing();
          clear();
        } else if (accepted) {
          _waiting.clear();
          finish(keepFrame: true);
        } else {
          _schedule();
        }
      })) {
        _revision++;
        _scheduled = false;
        noteQueued();
        repaint();
        return true;
      }
    }
    return false;
  }

  // Reuse the initial sample only as a continuation marker. It must
  // never be submitted as a second extend or change the captured path.
  void contact(
    Sketch doc,
    RevealPoint sample,
    void Function(bool Function()) stamp,
  ) {
    assert(!pending);
    _contactTurns = 0;
    // An oriented tap receives its bearing at lift without a second input.
    if (!_current(doc) || _viewport == null || !doc.awaitingBearing) {
      clear(keepWorker: !ordered.busy);
    }
    final budget = _inputBudget(doc);
    _watch.start();
    doc.withInputGuide(() => stamp(() => _watch.elapsedMicroseconds >= budget));
    _watch.stop();
    _bufferGuide = doc.inkMode != InkMode.viewport && doc.guideFirst;
    if (doc.inkMode == InkMode.viewport &&
        doc.wetStroke &&
        (doc.hasPendingStamps || doc.awaitingBearing)) {
      _queuedStart = sample;
      _marker = doc.hasPendingStamps;
    }
    if (!doc.hasPendingStamps) {
      _watch.reset();
      return;
    }
    _owner = doc;
    _contact = doc.contactId;
    _yielded = true;
    _waiting = InkSampleQueue(spill: doc.inkMode == InkMode.viewport);
    _waiting.add(sample);
    _schedule();
  }

  /// True when adding the input actually touched the raster. A queued
  /// guide point alone can invalidate the pointer overlay independently.
  bool add(Sketch doc, RevealPoint sample) {
    var painted = false;
    if (!_current(doc)) clear();
    if (_waiting.isEmpty &&
        doc.inkMode == InkMode.viewport &&
        doc.activeBrush?.usesStamps == true) {
      _waiting = InkSampleQueue(spill: true);
    }
    _viewport?.add(sample);
    _contact = doc.contactId;
    _owner = doc;
    if (doc.inkMode != InkMode.viewport && doc.guideFirst) _bufferGuide = true;
    final guide =
        _bufferGuide || (doc.inkMode == InkMode.viewport && doc.guideFirst);
    final budget = guide ? 0 : _inputBudget(doc);
    if (_waiting.isEmpty && _watch.elapsedMicroseconds < budget) {
      painted = true;
      if (!_apply(doc, sample, budget)) _waiting.add(sample);
    } else {
      // Viewport can page older input without executing raster work here.
      // Keep enough headroom for a burst of high-rate pen events, within
      // the existing bounded queue. Never drop a sample at the high water mark.
      final limit = guide
          ? maxQueuedPoints
          : doc.activeBrush?.usesStamps != true
          ? 4
          : doc.inkMode == InkMode.frame || doc.inkMode == InkMode.viewport
          ? 128
          : 32;
      if (!_waiting.spill && _waiting.length >= limit) {
        painted = true;
        _apply(doc, _waiting.removeFirst(), null);
      }
      _waiting.add(sample);
      if (guide ||
          (doc.sliceLargeStamps && doc.activeBrush?.usesStamps == true)) {
        _yielded = true;
      }
    }
    _schedule();
    return painted;
  }

  bool _apply(Sketch doc, RevealPoint sample, int? budget) {
    _queuedStart = null;
    _watch.start();
    bool spent() => _watch.elapsedMicroseconds >= budget!;
    final deadline = budget == null ? null : spent;
    doc.strokeSpeed = sample.speed;
    if (doc.hasPendingStamps) {
      doc.resumeStamps(deadline);
    } else {
      doc.extend(
        sample.point,
        sample.pressure,
        sample.tilt,
        sample.direction,
        deadline: deadline,
      );
    }
    _watch.stop();
    if (doc.hasPendingStamps) _yielded = true;
    return !doc.hasPendingStamps;
  }

  // The ordinary budget occupies up to half of one refresh interval.
  static int spareBudget(int budget, int elapsed) {
    final available = (budget * 3 ~/ 2 - elapsed).clamp(0, budget ~/ 2);
    return available < 1000 ? 0 : available;
  }

  void _schedule() {
    noteQueued();
    if (_scheduled || ordered.busy) return;
    _scheduled = true;
    final revision = _revision;
    if (_paused) {
      // Vsync may be stopped. Finish lifted work cooperatively while the OS
      // still grants execution. Invalidate any stale frame on mode changes.
      if (releasing) {
        _background = Timer(const Duration(milliseconds: 2), () {
          if (revision != _revision) return;
          _background = null;
          _scheduled = false;
          final doc = _owner;
          if (doc == null || !_current(doc) || !doc.wetStroke || !pending)
            return;
          _drain(doc, 4000);
        });
      } else {
        _scheduled = false;
      }
      return;
    }
    final scheduler = SchedulerBinding.instance;
    scheduler.ensureVisualUpdate();
    Stopwatch? frame;
    if (releasing &&
        (_owner?.inkMode == InkMode.viewport ||
            (_bufferGuide && _owner?.sliceLargeStamps == true)) &&
        budgetMicros > 0 &&
        capturing == null) {
      scheduler.scheduleFrameCallback((stamp) {
        if (revision != _revision) return;
        final previous = _previousFrame;
        _previousFrame = stamp.inMicroseconds;
        // Recover only after consecutive on-time frames. The interval starts
        // before build and paint, not at the end of the regular raster slice.
        if (previous != null &&
            stamp.inMicroseconds - previous <= 2.6 * _budget) {
          frame = Stopwatch()..start();
        }
      });
    }
    final waited = onStall == null ? null : (Stopwatch()..start());
    scheduler.addPostFrameCallback((_) {
      if (_revision != revision) return;
      if (waited != null && waited.elapsedMilliseconds >= 250) {
        onStall!('frame wait', waited.elapsedMilliseconds);
      }
      _spare?.cancel();
      _spare = null;
      _scheduled = false;
      _watch.reset();
      if (_waiting.isEmpty) return;
      final doc = _owner!;
      if (!_current(doc) || !doc.wetStroke) {
        discardFollowing();
        clear();
        return;
      }
      final budget = _budget;
      _drain(doc, budget);
      if (_revision != revision ||
          frame == null ||
          !pending ||
          !releasing ||
          capturing != null ||
          _previousFrame == null)
        return;
      // One bounded extra turn after yielding to the event queue. Do not
      // extend the first frame, active pen work or a late frame. Leave
      // at least a quarter of the nominal refresh interval for other work.
      if (spareBudget(budget, frame!.elapsedMicroseconds) == 0) return;
      _spare = Timer(Duration.zero, () {
        _spare = null;
        if (revision != _revision ||
            !releasing ||
            !_current(doc) ||
            !doc.wetStroke ||
            !pending ||
            capturing != null ||
            scheduler.schedulerPhase != SchedulerPhase.idle)
          return;
        final start = frame!.elapsedMicroseconds;
        final extra = spareBudget(budget, start);
        if (extra == 0) return;
        _drain(doc, extra);
        final cost = frame!.elapsedMicroseconds - start;
        spareSlices++;
        spareMicros += cost;
        if (cost > peakSpareMicros) peakSpareMicros = cost;
      });
    });
  }

  void _drain(Sketch doc, int budget) {
    // Keep short Viewport gestures intact while their preview runs. Once
    // the local cursor starts, never submit the same contact to the isolate.
    if (_queuedStart != null &&
        !_paused &&
        _viewport != null &&
        doc is! PreviousViewportTestSketch &&
        doc.contactDiameter >= 96 &&
        _waiting.length <= 1024 &&
        ordered.canPrepare(doc)) {
      if (!releasing && _contactTurns < 8) {
        if (doc is EarlyWorkerTestSketch) doc.turns++;
        if (++_contactTurns == 2) ordered.prepareWorker();
        _schedule();
        return;
      }
      if (releasing && _offload()) return;
    }
    if (releasing && following.isNotEmpty) {
      if (_offload()) return;
      if (following.first.lifted) {
        doc.catchUpInk(() => _drainLocal(doc, budget));
        return;
      }
    }
    _drainLocal(doc, budget);
  }

  void _drainLocal(Sketch doc, int budget) {
    _queuedStart = null;
    _watch.reset();
    rasterTurns++;
    do {
      if (!_waiting.ready) {
        if (_waiting.failed) {
          // Never publish a truncated stroke or apply later paint to it.
          discardFollowing();
          clear();
          doc.cancel();
          onPageError?.call();
          repaint();
          return;
        }
        break;
      }
      if (!_apply(doc, _waiting.first, budget)) break;
      _waiting.removeFirst();
    } while (_waiting.isNotEmpty && _watch.elapsedMicroseconds < budget);
    final elapsed = _watch.elapsedMicroseconds;
    if (elapsed > peakTurnUs) peakTurnUs = elapsed;
    if (elapsed >= 250000) onStall?.call('raster', elapsed ~/ 1000);
    if (!pending) _stampGuide?.clear();
    if (!pending && releasing) {
      finish(keepFrame: true);
    } else {
      repaint();
      _schedule();
    }
  }

  void finish({bool keepFrame = false}) {
    final doc = _owner;
    if (doc != null && _current(doc) && doc.wetStroke) {
      for (final sample in _waiting.resident) {
        _apply(doc, sample, null);
      }
    }
    final commit = doc != null && _current(doc) && doc.wetStroke
        ? _commit
        : null;
    final frame = keepFrame && doc != null && _current(doc) ? _submitted : null;
    if (frame != null) _submitted = null;
    final revision = doc?.artworkRevision;
    clear(keepWorker: following.isNotEmpty);
    if (commit != null) {
      final timer = onStall == null ? null : (Stopwatch()..start());
      commit();
      if (timer != null && timer.elapsedMilliseconds >= 250) {
        onStall!('commit and handoff', timer.elapsedMilliseconds);
      }
    }
    if (frame != null &&
        doc != null &&
        !doc.wetStroke &&
        (commit == null || doc.artworkRevision != revision)) {
      _submitted = frame;
      _settling = (
        contact: doc.contactId,
        revision: doc.artworkRevision,
        layer: doc.activeLayer,
        frame: doc.selectedFrame,
      );
    } else {
      frame?.dispose();
    }
  }

  void clear({bool keepWorker = false}) {
    if (!keepWorker || ordered.busy) ordered.stop();
    _queuedStart = null;
    _promoted = false;
    _bufferGuide = false;
    _background?.cancel();
    _background = null;
    noteInteraction();
    _discardPicture();
    if (_viewport case final worker?) {
      workerDabs = worker.completedDabs;
      workerUpdates = worker.updates;
      worker.dispose();
    }
    _viewport = null;
    _stampGuide?.clear();
    _revision++;
    _commit = null;
    _yielded = false;
    _contact = null;
    _owner = null;
    _waiting.clear();
    // A promoted contact or Viewport may have enabled paging. A later
    // synchronous tool must not inherit it when reusing this scheduler.
    if (_waiting.spill) _waiting = InkSampleQueue();
    _watch.reset();
    _scheduled = false;
  }

  // A Skia upload can complete one or two frames after the transaction.
  // Retain one display list, clipped to still-missing textures. Never wait
  // on this during undo, save, input or a command that forces completion.
  Picture? _submitted;
  bool get awaitingUpload =>
      _submitted != null && _settling == null && !pending;
  ({int contact, int revision, int layer, int frame})? _settling;
  int _age = 0;
  Path? _missing;

  void _discardPicture() {
    _submitted?.dispose();
    _submitted = null;
    _settling = null;
    _missing = null;
    _age = 0;
  }

  void afterTilePaint(Sketch doc, Set<int> uploads) {
    if (_submitted == null || pending) return;
    final finished = _settling;
    final valid = finished == null
        ? _current(doc) && doc.wetStroke
        : !doc.wetStroke &&
              doc.contactId == finished.contact &&
              doc.artworkRevision == finished.revision &&
              doc.activeLayer == finished.layer &&
              doc.selectedFrame == finished.frame;
    if (!valid ||
        uploads.isEmpty ||
        ++_age > 2 ||
        doc.inkMode != InkMode.viewport) {
      _discardPicture();
      return;
    }
    const edge = Sketch.tileSize * 1.0;
    final path = Path();
    for (final i in uploads.take(256)) {
      path.addRect(
        Rect.fromLTWH(
          i % doc.columns * edge,
          i ~/ doc.columns * edge,
          edge,
          edge,
        ),
      );
    }
    _missing = path;
  }

  void paint(Canvas canvas, double scale, {bool includeGuide = true}) {
    if (!pending && _submitted != null && _missing != null) {
      canvas.save();
      canvas.clipPath(_missing!, doAntiAlias: false);
      canvas.drawPicture(_submitted!);
      handoffFrames++;
      canvas.restore();
      return;
    }
    final doc = _owner;
    if (doc != null &&
        pending &&
        _current(doc) &&
        doc.canTraceInk &&
        doc.inkMode == InkMode.viewport) {
      _discardPicture();
      final recorder = PictureRecorder();
      _paintPending(Canvas(recorder, canvas.getLocalClipBounds()), scale);
      final picture = recorder.endRecording();
      canvas.drawPicture(picture);
      _submitted = picture;
      return;
    }
    if (includeGuide || doc?.canTraceInk == true) _paintPending(canvas, scale);
  }

  // The pointer is in document coordinates. It may lead the stabilized
  // sample, but it must never enter the brush, recording or history.
  bool paintGuide(Canvas canvas, Sketch doc, double scale, Offset? pointer) {
    if ((!pending && following.isEmpty) ||
        !_current(doc) ||
        !doc.wetStroke ||
        doc.canTraceInk)
      return false;
    canvas.save();
    _clipFeedback(canvas, doc);
    var painted = false;
    try {
      if (pending && doc.wetEndpoint != null) {
        final samples = _waiting.preview(128);
        if (samples.isNotEmpty) {
          _drawGuide(
            canvas,
            scale,
            _waiting.length > samples.length
                ? samples.first.point
                : doc.wetEndpoint!,
            samples,
            following.isEmpty && !releasing ? pointer : null,
          );
          painted = true;
        }
      }
      for (final stroke in following.skip(
        following.length > 16 ? following.length - 16 : 0,
      )) {
        final samples = stroke.samples.preview(128);
        if (samples.isEmpty) continue;
        _drawGuide(
          canvas,
          scale,
          samples.first.point,
          samples,
          identical(stroke, capturing) ? pointer : null,
        );
        painted = true;
      }
      return painted;
    } finally {
      canvas.restore();
    }
  }

  void _paintPending(Canvas canvas, double scale) {
    final doc = _owner;
    if (_waiting.isEmpty || doc == null || !_current(doc) || !doc.wetStroke)
      return;
    var start = doc.wetEndpoint;
    if (start == null) return;
    final samples = _waiting.preview(128);
    if (samples.isEmpty) return;
    if (_waiting.length > samples.length) start = samples.first.point;
    canvas.save();
    _clipFeedback(canvas, doc);
    try {
      if (doc.canTraceInk) {
        if (_viewport?.paint(canvas, doc) == true) {
          viewportFrames++;
          return;
        }
        if (doc.inkMode == InkMode.stamps &&
            (_stampGuide ??= StampGuide()).paint(
              canvas,
              doc,
              start,
              scale,
              samples,
            )) {
          maskFrames++;
          return;
        }
        final trace = Path();
        final alpha = _appendTrace(
          trace,
          doc,
          start,
          scale,
          samples,
          doc.contactDiameter,
          maxWidth: following.isEmpty && !ordered.busy ? 96 : 12,
        );
        if (alpha != null) {
          canvas.drawPath(
            trace,
            Paint()..color = Color(doc.color).withValues(alpha: .55 * alpha),
          );
          traceFrames++;
          return;
        }
      }
      _drawGuide(canvas, scale, start, samples, null);
    } finally {
      canvas.restore();
    }
  }

  static void _drawGuide(
    Canvas canvas,
    double scale,
    Offset start,
    List<RevealPoint> samples,
    Offset? pointer,
  ) {
    final path = Path()..moveTo(start.dx, start.dy);
    for (final s in samples) {
      path.lineTo(s.point.dx, s.point.dy);
    }
    if (pointer != null && pointer != samples.last.point) {
      path.lineTo(pointer.dx, pointer.dy);
    }
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 / scale
      ..color = AppAccents.processingTrail;
    canvas.drawPath(path, pen);
    if (samples.length == 1 &&
        start == samples.first.point &&
        (pointer == null || pointer == start)) {
      canvas.drawCircle(start, 3 / scale, pen);
    }
  }

  // One translucent path per paint, bounded by the pending input queue.
  // No mask decoding, tile writes, saveLayer or persistent preview surface.
  double? _appendTrace(
    Path path,
    Sketch doc,
    Offset start,
    double scale,
    List<RevealPoint> samples,
    double diameter, {
    required double maxWidth,
  }) {
    final brush = doc.activeBrush!;
    final ink = Color(doc.color);
    final alpha = ink.a * brush.opacityAt(samples.last.pressure) * brush.flow;
    if (alpha <= 0 || !scale.isFinite || scale <= 0) return null;
    // Compress very large widths on screen so the proxy never obscures
    // the entire drawing. Final paint always uses the actual diameter.
    double radius(double pressure) {
      final width = diameter * brush.widthAt(pressure) * scale;
      return (width / (1 + width / maxWidth)) / (2 * scale);
    }

    var previous = start, r = radius(samples.first.pressure);
    path.addOval(Rect.fromCircle(center: start, radius: r));
    for (final sample in samples) {
      final point = sample.point;
      final next = radius(sample.pressure);
      final delta = point - previous;
      final length = delta.distance;
      if (length > 0) {
        final normal = Offset(-delta.dy, delta.dx) / length;
        final a = normal * r, b = normal * next;
        path.addPolygon([
          previous + a,
          previous - a,
          point - b,
          point + b,
        ], true);
        path.addOval(Rect.fromCircle(center: point, radius: next));
      }
      previous = point;
      r = next;
    }
    return alpha;
  }
}
