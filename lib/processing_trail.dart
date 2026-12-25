import 'app_accents.dart' show AppAccents;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/scheduler.dart';

import 'ink_mode.dart';
import 'sketch.dart';
import 'stamp_guide.dart';
import 'viewport_ink.dart';

/// Subsequent pen contacts can be sampled while earlier lifted ink is draining.
/// Retain document coordinates, never project pixels or history.
class FollowingStroke {
  FollowingStroke(this.scale, RevealPoint first) : samples = [first];

  final double scale;
  final List<RevealPoint> samples;
  bool lifted = false;
  RevealPoint? endpoint;
}

/// Let the compositor present the last completed ink and a thin guide to the
/// remaining input before spending another frame's budget on rasterization.
class ProcessingTrail {
  ProcessingTrail(this.repaint, {this.budgetMicros = 8000});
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
  // Leave space below the 128-sample raster bound for the lift endpoint.
  static const followingLimit = 120;
  bool get canQueueContact =>
      following.length < 4 && followingSamples < followingLimit;

  void paintFollowing(Canvas canvas, Sketch doc, double scale) {
    if (following.isEmpty || !doc.canTraceInk) return;
    bool painted = false;
    for (final stroke in following) {
      painted |= _paintTrace(
        canvas,
        doc,
        stroke.samples.first.point,
        scale,
        stroke.samples,
        doc.diameterAtScale(stroke.scale),
      );
    }
    if (painted) followingFrames++;
  }

  void previewViewport(
    Sketch doc,
    Rect visible,
    double density,
    RevealPoint first,
  ) {
    _owner = doc;
    _contact = doc.contactId;
    _viewport = ViewportInk.start(doc, visible, density, first, repaint);
    workerStep = _viewport?.grid.step;
    workerWidth = _viewport?.grid.width;
    workerHeight = _viewport?.grid.height;
    workerDabs = workerUpdates = 0;
  }

  final _watch = Stopwatch();
  final _waiting = <RevealPoint>[];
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
    _schedule();
  }

  // Reuse the initial sample only as a continuation marker. It must
  // never be submitted as a second extend or change the captured path.
  void contact(
    Sketch doc,
    RevealPoint sample,
    void Function(bool Function()) stamp,
  ) {
    assert(!pending);
    // An oriented tap receives its bearing at lift without a second input.
    if (!_current(doc) || _viewport == null || !doc.awaitingBearing) clear();
    final budget = _inputBudget(doc);
    _watch.start();
    stamp(() => _watch.elapsedMicroseconds >= budget);
    _watch.stop();
    if (!doc.hasPendingStamps) {
      _watch.reset();
      return;
    }
    _owner = doc;
    _contact = doc.contactId;
    _yielded = true;
    _waiting.add(sample);
    _schedule();
  }

  void add(Sketch doc, RevealPoint sample) {
    if (!_current(doc)) clear();
    _viewport?.add(sample);
    _contact = doc.contactId;
    _owner = doc;
    final budget = _inputBudget(doc);
    if (_waiting.isEmpty && _watch.elapsedMicroseconds < budget) {
      if (!_apply(doc, sample, budget)) _waiting.add(sample);
    } else {
      // Short input bursts can arrive in a single platform packet. Preserve
      // every point, with backpressure at a fixed upper bound.
      // Frame first accepts a longer packet before forcing work on input.
      // The extra queue is bounded, temporary and contains no pixel data.
      final limit = doc.activeBrush?.usesStamps != true
          ? 4
          : doc.inkMode == InkMode.frame || doc.inkMode == InkMode.viewport
          ? 128
          : 32;
      if (_waiting.length >= limit) _apply(doc, _waiting.removeAt(0), null);
      _waiting.add(sample);
      if (doc.sliceLargeStamps && doc.activeBrush?.usesStamps == true) {
        _yielded = true;
      }
    }
    _schedule();
  }

  bool _apply(Sketch doc, RevealPoint sample, int? budget) {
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
    if (_scheduled) return;
    _scheduled = true;
    final revision = _revision;
    final scheduler = SchedulerBinding.instance;
    scheduler.ensureVisualUpdate();
    Stopwatch? frame;
    if (releasing &&
        _owner?.inkMode == InkMode.viewport &&
        budgetMicros > 0 &&
        following.isEmpty) {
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
    scheduler.addPostFrameCallback((_) {
      if (_revision != revision) return;
      _spare?.cancel();
      _spare = null;
      _scheduled = false;
      _watch.reset();
      if (_waiting.isEmpty) return;
      final doc = _owner!;
      if (!_current(doc) || !doc.wetStroke) {
        following.clear();
        clear();
        return;
      }
      final budget = _budget;
      _drain(doc, budget);
      if (_revision != revision ||
          frame == null ||
          !pending ||
          !releasing ||
          following.isNotEmpty ||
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
            following.isNotEmpty ||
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
    _watch.reset();
    do {
      if (!_apply(doc, _waiting.first, budget)) break;
      _waiting.removeAt(0);
    } while (_waiting.isNotEmpty && _watch.elapsedMicroseconds < budget);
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
      for (final sample in _waiting) {
        _apply(doc, sample, null);
      }
    }
    final commit = doc != null && _current(doc) && doc.wetStroke
        ? _commit
        : null;
    final frame = keepFrame && doc != null && _current(doc) ? _submitted : null;
    if (frame != null) _submitted = null;
    final revision = doc?.artworkRevision;
    clear();
    commit?.call();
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

  void clear() {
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

  void paint(Canvas canvas, double scale) {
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
    _paintPending(canvas, scale);
  }

  void _paintPending(Canvas canvas, double scale) {
    final doc = _owner;
    if (_waiting.isEmpty || doc == null || !_current(doc) || !doc.wetStroke)
      return;
    final start = doc.wetEndpoint;
    if (start == null) return;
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
            _waiting,
          )) {
        maskFrames++;
        return;
      }
      if (_paintTrace(
        canvas,
        doc,
        start,
        scale,
        _waiting,
        doc.contactDiameter,
      )) {
        traceFrames++;
        return;
      }
    }
    final path = Path()..moveTo(start.dx, start.dy);
    for (final s in _waiting) {
      path.lineTo(s.point.dx, s.point.dy);
    }
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 / scale
      ..color = const Color(0x88131926);
    canvas.drawPath(path, pen);
    pen
      ..strokeWidth = 1.4 / scale
      ..color = AppAccents.processingTrail;
    canvas.drawPath(path, pen);
    if (_waiting.length == 1 && start == _waiting.first.point) {
      canvas.drawCircle(start, 3 / scale, pen);
    }
  }

  // One translucent path per paint, bounded by the pending input queue.
  // No mask decoding, tile writes, saveLayer or persistent preview surface.
  bool _paintTrace(
    Canvas canvas,
    Sketch doc,
    Offset start,
    double scale,
    List<RevealPoint> samples,
    double diameter,
  ) {
    final brush = doc.activeBrush!;
    final ink = Color(doc.color);
    final alpha = ink.a * brush.opacityAt(samples.last.pressure) * brush.flow;
    if (alpha <= 0 || !scale.isFinite || scale <= 0) return false;
    // Compress very large widths on screen so the proxy never obscures
    // the entire drawing. Final paint always uses the actual diameter.
    double radius(double pressure) {
      final width = diameter * brush.widthAt(pressure) * scale;
      return (width / (1 + width / 96)) / (2 * scale);
    }

    final path = Path();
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
    canvas.save();
    if (doc.region case final region?) canvas.clipPath(region.path);
    canvas.drawPath(path, Paint()..color = ink.withValues(alpha: .55 * alpha));
    canvas.restore();
    return true;
  }
}
