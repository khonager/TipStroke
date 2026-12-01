import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'quick_shape.dart';
import 'sketch.dart';

/// Owns the samples of one provisional stroke. Its timer never delays wet ink.
class ShapeHold {
  ShapeHold(this.onSnap);
  final void Function(List<RevealPoint>) onSnap;
  final _input = <RevealPoint>[];
  List<RevealPoint> _contact = [];
  QuickShape? fitted;
  Offset? _anchor, _grab, _lastPreview;
  Timer? _timer;
  bool _elastic = false;
  double _scale = 1, _pressure = 0, _tilt = 0;
  int _count = 0, _stride = 1;
  bool get tracking => _input.isNotEmpty;

  void begin(
    RevealPoint sample,
    Offset screen,
    double scale, {
    required bool elastic,
  }) {
    clear();
    _scale = scale;
    _elastic = elastic;
    sampleInput(sample, screen);
  }

  void sampleInput(RevealPoint sample, Offset screen) {
    if (fitted != null) return;
    if (_input.length >= 2048) {
      final retained = [
        for (var i = 0; i < _input.length - 1; i += 2) _input[i],
        _input.last,
      ];
      _input
        ..clear()
        ..addAll(retained);
      _stride *= 2;
    }
    // Always retain the current endpoint when thinning a very long gesture.
    if (_count > 1 && (_count - 1) % _stride != 0) _input.removeLast();
    _input.add(sample);
    _count++;
    _pressure += sample.pressure;
    _tilt += sample.tilt;
    if (_anchor != null && (screen - _anchor!).distance <= 8) return;
    _anchor = screen;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 650), _fit);
  }

  void _fit() {
    final path = [for (final p in _input) p.point];
    if (path.length < 2) return;
    final box = QuickShape.bounds(path);
    if (math.max(box.width, box.height) * _scale < 24) return;
    final fit = _elastic
        ? QuickShape.elastic(path)
        : QuickShape.recognize(path);
    if (fit == null) return;
    fitted = fit;
    _grab = _lastPreview = path.last;
    _contact = _mapContacts(_input, fit, average: fit.closed);
    onSnap(_contact);
  }

  List<RevealPoint> _mapContacts(
    List<RevealPoint> source,
    QuickShape shape, {
    bool average = false,
  }) {
    final middle = source[source.length ~/ 2];
    return List.generate(shape.points.length, (i) {
      final p = source[i * (source.length - 1) ~/ (shape.points.length - 1)];
      return (
        point: shape.points[i],
        pressure: average ? _pressure / _count : p.pressure,
        tilt: average ? _tilt / _count : p.tilt,
        direction: average ? middle.direction : p.direction,
        speed: average ? 0.0 : p.speed,
        micros: p.micros,
      );
    });
  }

  List<RevealPoint>? adjust(Offset pointer) {
    final shape = fitted;
    if (shape == null || pointer == _lastPreview) return null;
    _lastPreview = pointer;
    return _mapContacts(_contact, shape.adjusted(_grab!, pointer));
  }

  bool addArrowhead() {
    final shape = fitted;
    if (shape == null || shape.kind != ShapeKind.line) return false;
    final arrow = shape.adjusted(_grab!, _lastPreview!).withArrowhead();
    _grab = _lastPreview;
    fitted = arrow;
    _contact = _mapContacts(_contact, arrow);
    onSnap(_contact);
    return true;
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    _anchor = _grab = _lastPreview = null;
    _input.clear();
    _contact = [];
    fitted = null;
    _count = 0;
    _stride = 1;
    _pressure = _tilt = 0;
  }
}
