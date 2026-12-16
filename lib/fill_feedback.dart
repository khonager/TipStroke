import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';

import 'sketch.dart';

/// Retains handles to the displayed tiles before a fill, without copying pixels.
/// History, export and later strokes use the fully committed document underneath.
class FillFeedback {
  FillFeedback(TickerProvider vsync)
    : animation = AnimationController(vsync: vsync) {
    animation.addStatusListener((status) {
      if (status == AnimationStatus.completed && !preparing) _discard();
    });
  }

  final AnimationController animation;
  final _before = <int, ({ui.Image image, double opacity})>{};
  final _changes = <int, int>{};
  List<int> _originalRevisions = [];
  Set<int> _unreadyTiles = {};
  ui.Offset? _origin;
  ui.Color _ink = const ui.Color(0);
  bool preparing = false;
  double _bloom = 0;
  bool _reducedMotion = false;
  double _radius = 0;

  void begin(
    Sketch doc,
    ui.Offset point,
    int ink,
    Map<int, ui.Image> images,
    Map<int, int> versions, {
    bool reducedMotion = false,
    bool deferBackdrop = false,
    double Function(int)? tileOpacity,
  }) {
    clear();
    preparing = true;
    _origin = point;
    _ink = ui.Color(ink);
    _reducedMotion = reducedMotion;
    if (!deferBackdrop) {
      captureBackdrop(doc, images, versions, tileOpacity: tileOpacity);
    }
    if (reducedMotion) {
      animation.value = 1;
    } else {
      animation.duration = const Duration(milliseconds: 120);
      animation.forward(from: 0);
    }
  }

  void captureBackdrop(
    Sketch doc,
    Map<int, ui.Image> images,
    Map<int, int> versions, {
    double Function(int)? tileOpacity,
    Set<int>? only,
  }) {
    for (final image in _before.values) {
      image.image.dispose();
    }
    _before.clear();
    _originalRevisions = List.of(doc.revisions);
    _unreadyTiles = {
      for (int i = 0; i < doc.revisions.length; i++)
        if ((versions[i] ?? 0) != doc.revisions[i]) i,
    };
    for (final entry in images.entries) {
      if ((only == null || only.contains(entry.key)) &&
          !_unreadyTiles.contains(entry.key))
        _before[entry.key] = (
          image: entry.value.clone(),
          opacity: tileOpacity?.call(entry.key) ?? 1,
        );
    }
  }

  void finish(Sketch doc, bool changed, int durationMs, {double? reach}) {
    final origin = _origin;
    if (!changed ||
        durationMs <= 0 ||
        origin == null ||
        _originalRevisions.length != doc.revisions.length) {
      clear();
      return;
    }

    preparing = false;
    for (int i = 0; i < doc.revisions.length; i++) {
      if ((_trail != null && !_before.containsKey(i)) ||
          _unreadyTiles.contains(i) ||
          doc.revisions[i] == _originalRevisions[i])
        continue;
      _changes[i] = doc.revisions[i];
      final x = (i % doc.columns) * Sketch.tileSize,
          y = (i ~/ doc.columns) * Sketch.tileSize;
      final dx = math.max(
        (origin.dx - x).abs(),
        (origin.dx - math.min(x + Sketch.tileSize, doc.width)).abs(),
      );
      final dy = math.max(
        (origin.dy - y).abs(),
        (origin.dy - math.min(y + Sketch.tileSize, doc.height)).abs(),
      );
      _radius = math.max(_radius, math.sqrt(dx * dx + dy * dy));
    }
    _before.removeWhere((i, image) {
      if (_changes.containsKey(i)) return false;
      image.image.dispose();
      return true;
    });
    _originalRevisions = [];
    _unreadyTiles = {};
    if (_changes.isEmpty) {
      clear();
      return;
    }
    if (reach != null) _radius = math.min(_radius, reach);
    _bloom = math.min(_bloom, _radius);
    animation.duration = Duration(milliseconds: durationMs);
    animation.forward(from: 0);
  }

  UndoTrail? _trail;
  void endRetraction() {
    if (_trail != null) animation.value = 1;
  }

  void retract(Sketch doc, UndoTrail trail, bool changed) {
    _trail = trail;
    _origin = trail.points.first;
    finish(doc, changed, 145);
  }

  /// Keep the original display pixels along a progressively shorter prefix.
  /// The document has already undone the full edit, including any overlaps.
  ({ui.Path oldInk, ui.Path restored})? undoClip(ui.Rect paper) {
    final trail = _trail;
    if (trail == null || _changes.isEmpty) return null;
    final points = trail.points;
    // Follow distance rather than event count, even across a pause in input.
    var remaining = (1 - animation.value) * trail.length;
    final radius = trail.radius * math.min(1.0, (1 - animation.value) * 6);
    final prefix = ui.Path();
    var start = points.first;
    prefix.addOval(ui.Rect.fromCircle(center: start, radius: radius));
    for (var i = 1; i < points.length && remaining > 0; i++) {
      final delta = points[i] - start;
      final distance = delta.distance;
      if (distance == 0) continue;
      final end = remaining >= distance
          ? points[i]
          : start + delta * (remaining / distance);
      remaining -= distance;
      final normal = ui.Offset(delta.dy, -delta.dx) * (radius / distance);
      prefix.addPolygon([
        start + normal,
        end + normal,
        end - normal,
        start - normal,
      ], true);
      prefix.addOval(ui.Rect.fromCircle(center: end, radius: radius));
      start = end;
    }
    final rest = ui.Path.combine(
      ui.PathOperation.difference,
      ui.Path()..addRect(paper),
      prefix,
    );
    return (oldInk: prefix, restored: rest);
  }

  ui.Rect? get revealedCircle {
    final origin = _origin;
    if (_trail != null || preparing || origin == null || _changes.isEmpty)
      return null;
    // Round off the start and end without changing the midpoint or making
    // long reveals crawl. The preparation bloom comes to rest at handoff.
    final t = animation.value;
    final ramp = math.min(.15, 70 / animation.duration!.inMilliseconds);
    final edge = math.min(t, 1 - t);
    final travel =
        (edge < ramp ? edge * edge / (2 * ramp) : edge - ramp / 2) / (1 - ramp);
    return ui.Rect.fromCircle(
      center: origin,
      radius: _bloom + (_radius - _bloom) * (t < .5 ? travel : 1 - travel),
    );
  }

  /// Edited tiles immediately switch to the current document so undo, redo
  /// and drawing remain live for the duration of the animation.
  bool affects(int index, int revision) => revision == _changes[index];
  ({ui.Image image, double opacity})? beforeTile(int index) => _before[index];

  void drawPreparation(ui.Canvas canvas, double scale) {
    if (!preparing || _origin == null || _reducedMotion) return;
    // Keep the drop local until connectivity is known. Carry the visible
    // radius into the reveal instead of flashing a second scanline preview.
    final t = animation.value;
    _bloom = (3 + 9 * (1 - (1 - t) * (1 - t))) / scale;
    canvas.drawCircle(
      _origin!,
      _bloom,
      ui.Paint()..color = _ink.withAlpha((_ink.a * 68).round()),
    );
  }

  void _discard() {
    for (final image in _before.values) {
      image.image.dispose();
    }
    _before.clear();
    _changes.clear();
    _originalRevisions = [];
    _unreadyTiles = {};
    _origin = null;
    _trail = null;
    _bloom = 0;
    preparing = false;
    _radius = 0;
  }

  void clear() {
    animation.stop();
    _discard();
  }

  void dispose() {
    animation.dispose();
    _discard();
  }
}
