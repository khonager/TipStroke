import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'app_accents.dart' show AppAccents;
import 'path_brush.dart';
import 'sketch.dart';
import 'vector_art.dart';
import 'vector_objects.dart';
import 'vector_source.dart';

/// Additional geometry controls inside the existing selection bar.
enum PathDetail {
  nodes('Points'),
  line('Line'),
  rectangle('Rectangle'),
  ellipse('Ellipse');

  const PathDetail(this.label);
  final String label;
}

/// Document-space counterpart of an in-flight paint stroke. Uses the same
/// pointer admission, pan/zoom, smoothing, stylus shortcuts and hold-to-snap
/// as ink. The overlay never enters the compositor or an exported frame.
class PathInput extends ChangeNotifier {
  PathBrush? _brush;
  VectorMark? _snapped;
  Offset? _down, _latest;
  VectorSource? _source;
  VectorMark? _mark;
  int? _index, _node;
  bool _editing = false;

  final _publishing = <AddPath>{};
  bool get active => _down != null;
  bool get drawing => _brush?.kind == PathBrushKind.pen;
  MovePathNode? _moving;
  void published(PathCommand path) {
    if (identical(_moving, path)) {
      _moving = null;
      notifyListeners();
    } else if (path is AddPath && _publishing.remove(path)) {
      notifyListeners();
    }
  }

  void reset() {
    _publishing.clear();
    _moving = null;
    _source = null;
    _mark = null;
    _index = null;
    cancel();
  }

  void cancel() {
    if (!active) return;
    _brush = null;
    _down = _latest = null;
    _snapped = null;
    _editing = false;
    _node = null;
    notifyListeners();
  }

  void begin(Sketch doc, Offset at, double scale, PathBrushKind? kind) {
    cancel();
    _down = _latest = at;
    final source = doc.vectorSource(doc.activeLayer)!;
    if (!identical(source, _source)) {
      _mark = null;
      _index = null;
      _source = source;
    }
    if (kind != null) {
      _source = null;
      _mark = null;
      _index = null;
      _brush = PathBrush(
        kind: kind,
        start: at,
        color: Color(doc.color)
            .withAlpha((doc.tipOpacity * 255).round().clamp(0, 255)),
        width: doc.diameterAtScale(scale),
      );
    } else {
      _editing = true;
      double nearest = 15 / scale;
      if (_mark case final mark?) {
        for (final (index, p) in mark.points.indexed) {
          final d = (p - at).distance;
          if (d <= nearest) {
            _node = index;
            nearest = d;
          }
        }
      }
      if (_node == null) {
        _index = hitPath(source, at, tolerance: 5 / scale);
        _mark = _index == null ? null : source.mark(_index!);
      }
    }
    notifyListeners();
  }

  void snapped(Iterable<Offset> points) {
    if (!drawing) return;
    final path = VectorMark(stroke: _brush!.color, width: _brush!.width);
    for (final at in points) {
      if (path.points.isEmpty) {
        path.moveTo(at.dx, at.dy);
      } else {
        path.lineTo(at.dx, at.dy);
      }
    }
    _snapped = path;
    notifyListeners();
  }

  void update(Offset at) {
    if (!active || _latest == at) return;
    _latest = at;
    if (_snapped == null) _brush?.add(at);
    notifyListeners();
  }

  PathCommand? release(Sketch doc, Offset at) {
    try {
      if (!active ||
          !identical(_source, doc.vectorSource(doc.activeLayer)) && _editing)
        return null;
      update(at);
      if (_editing) {
        if (_index == null || _down == at) return null;
        return _moving = MovePathNode(_source!, _index!, _node, at - _down!);
      }
      final brush = _brush!;
      if (brush.kind == PathBrushKind.eraser) {
        return ErasePaths(brush.points, brush.width / 2, doc.region);
      }
      if (brush.color.a == 0) return null;
      final mark = _snapped ?? brush.finish();
      if (mark == null) return null;
      final command = AddPath(mark);
      _publishing.add(command);
      return command;
    } finally {
      cancel();
    }
  }

  void followEdit(VectorSource source, MovePathNode command) {
    if (_index == command.index && source.length > command.index) {
      _source = source;
      _mark = source.mark(command.index);
      notifyListeners();
    }
  }

  void paint(Canvas c, double scale, VectorSource source, bool handles) {
    for (final pending in _publishing) {
      pending.mark.paint(c);
    }
    if (_snapped case final mark?) {
      mark.paint(c);
    } else {
      _brush?.paint(c);
    }
    if (!handles || !identical(_source, source) || _mark == null) return;
    final mark = _mark!.copy();
    final pending = _moving;
    final waiting = pending != null &&
        identical(source, pending.source) &&
        pending.index == _index;
    if (_editing || waiting) {
      final delta = _editing ? _latest! - _down! : pending!.delta;
      final node = _editing ? _node : pending!.point;
      for (int i = 0; i < mark.points.length; i++) {
        if (node == null || i == node) mark.points[i] += delta;
      }
    }
    final pen = Paint()
      ..color = AppAccents.canvasAccent
      ..strokeWidth = 1.5 / scale
      ..style = PaintingStyle.stroke;
    c.drawPath(mark.path, pen);
    pen.style = PaintingStyle.fill;
    final rim = Paint()..color = const Color(0xff202125);
    // Merge coincident display handles at this zoom only.
    final shown = <(int, int)>{};
    for (final p in mark.points) {
      if (!shown.add(((p.dx * scale / 6).round(), (p.dy * scale / 6).round())))
        continue;
      c.drawCircle(p, 5 / scale, rim);
      c.drawCircle(p, 3.5 / scale, pen);
    }
  }
}

class PathInputPainter extends CustomPainter {
  PathInputPainter(
    this.input,
    this.source,
    this.origin,
    this.scale,
    this.rotation,
    this.handles,
  ) : super(repaint: input);
  final PathInput input;
  final VectorSource source;
  final Offset origin;
  final double scale, rotation;
  final bool handles;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(rotation);
    canvas.scale(scale);
    canvas.clipRect(Offset.zero & source.size);
    input.paint(canvas, scale, source, handles);
    canvas.restore();
  }

  @override
  bool shouldRepaint(PathInputPainter old) =>
      input != old.input ||
      source != old.source ||
      origin != old.origin ||
      rotation != old.rotation ||
      scale != old.scale ||
      handles != old.handles;
}
