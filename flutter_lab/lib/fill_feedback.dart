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
  Map<int, ui.Path>? preparationMask;
  double _radius = 0;

  void begin(
    Sketch doc,
    ui.Offset point,
    int ink,
    Map<int, ui.Image> images,
    Map<int, int> versions, {
    bool reducedMotion = false,
    double Function(int)? tileOpacity,
  }) {
    clear();
    preparing = true;
    _origin = point;
    _ink = ui.Color(ink);
    captureBackdrop(doc, images, versions, tileOpacity: tileOpacity);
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
      if (!_unreadyTiles.contains(entry.key))
        _before[entry.key] = (
          image: entry.value.clone(),
          opacity: tileOpacity?.call(entry.key) ?? 1,
        );
    }
  }

  void finish(Sketch doc, bool changed, int durationMs) {
    final origin = _origin;
    if (!changed ||
        durationMs <= 0 ||
        origin == null ||
        _originalRevisions.length != doc.revisions.length) {
      clear();
      return;
    }
    preparationMask = null;
    preparing = false;
    for (int i = 0; i < doc.revisions.length; i++) {
      if (_unreadyTiles.contains(i) ||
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
    animation.duration = Duration(milliseconds: durationMs);
    animation.forward(from: 0);
  }

  ui.Rect? get revealedCircle {
    final origin = _origin;
    if (preparing || origin == null || _changes.isEmpty) return null;
    return ui.Rect.fromCircle(
      center: origin,
      radius: _radius * animation.value,
    );
  }

  /// Edited tiles immediately switch to the current document so undo, redo
  /// and drawing remain live for the duration of the animation.
  bool affects(int index, int revision) => revision == _changes[index];
  ({ui.Image image, double opacity})? beforeTile(int index) => _before[index];

  void drawPreparation(ui.Canvas canvas, double scale) {
    if (preparing && _origin != null) {
      if (preparationMask case final mask? when mask.isNotEmpty) {
        final paint = ui.Paint()..isAntiAlias = false;
        for (final entry in mask.entries) {
          canvas.drawPath(
            entry.value,
            paint..color = _ink.withAlpha(entry.key),
          );
        }
        return;
      }
      canvas.drawCircle(
        _origin!,
        (3 + 9 * animation.value) / scale,
        ui.Paint()..color = _ink.withAlpha(60),
      );
    }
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
    preparationMask = null;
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
