import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'brush_performance.dart';
import 'sketch.dart';

enum LabMode {
  original('Original'),
  coverage('CPU coverage'),
  shader('Shader');

  const LabMode(this.label);
  final String label;
}

typedef LabPoint = ({
  ui.Offset p,
  double pressure,
  double tilt,
  double angle,
  bool start,
  bool end,
});
typedef _Dab = (ui.Offset, double, double);

const labWidth = 384, labHeight = 240;

List<LabPoint> labCurve({bool sweep = false}) => List.generate(48, (i) {
  final t = i / 47;
  return (
    p: ui.Offset(
      sweep ? 192 - 172 * math.cos(6 * math.pi * t) : 28 + 328 * t,
      sweep ? 40 + 160 * t : 120 - 69 * math.sin(2 * math.pi * t),
    ),
    pressure: .2 + .8 * math.sin(math.pi * t),
    tilt: t * .98,
    angle: .4,
    start: i == 0,
    end: i == 47,
  );
});

// A transparent single-pigment target. No document tiles or undo history are
// shared with the editor. Each run starts with identical input and empty paper.
class LabPad {
  LabPad(BrushProbe tip, this.mode, double size, this.color)
    : doc = Sketch(width: labWidth, height: labHeight)
        ..tool = tip.brush == null && tip.nib == null
            ? DrawingTool.pencil
            : DrawingTool.pen
        ..nib = tip.nib ?? InkNib.pressure
        ..pixelTip = tip.pixel
        ..libraryBrush = tip.brush
        ..color = color
        ..size = size {
    if (mode != LabMode.original) {
      if (tip.id != 'jetpack-soft-v1')
        throw ArgumentError('Expected factory Jetpack Soft');
      doc.labSoftDab = (p, r, a) => _pending.add((p, r, a));
    }
  }
  final Sketch doc;
  final LabMode mode;
  final int color;
  final _pending = <_Dab>[];
  late final _alpha = Uint8List(labWidth * labHeight);
  late final _horizontal = Float64List(labWidth);
  ui.Offset? _last;
  ui.Image? _previous;
  ui.FragmentProgram? _program;
  Future<void> prepare() async {
    if (mode == LabMode.shader) {
      _program = await ui.FragmentProgram.fromAsset('shaders/soft_lab.frag');
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder);
      _previous = await _image(recorder);
    }
  }

  void dispose() => _previous?.dispose();
  Future<void> paint(Iterable<LabPoint> points) async {
    for (final s in points) {
      doc.strokeSpeed = s.start ? 0 : (s.p - _last!).distance * 120;
      _last = s.p;
      if (s.start) {
        doc.start(s.p, s.pressure, s.tilt, s.angle);
      } else {
        doc.extend(s.p, s.pressure, s.tilt, s.angle);
      }
      if (s.end) doc.finish();
    }
    if (mode == LabMode.shader) {
      for (var i = 0; i < _pending.length; i += 16) {
        await _batch(i);
      }
    } else {
      for (final d in _pending) {
        _deposit(d);
      }
    }
    _pending.clear();
  }

  // Factor the Gaussian into two axes. Keep per-dab byte rounding so
  // low-flow passes accumulate exactly as on the tiled canvas.
  void _deposit(_Dab dab) {
    final (p, r, flow) = dab;
    const tail = .006737946999085467;
    if (flow * 255 < .5) return;
    final limit = math.min(
      1.0,
      -math.log(tail + .5 * (1 - tail) / (255 * flow)) / 5,
    );
    final reach = r * math.sqrt(limit);
    final left = math.max(0, (p.dx - reach).floor()),
        right = math.min(labWidth, (p.dx + reach).ceil());
    for (int x = left; x < right; x++) {
      final u = (x + .5 - p.dx) / r;
      _horizontal[x] = math.exp(-5 * u * u);
    }
    final bottom = math.min(labHeight, (p.dy + reach).ceil());
    for (int y = math.max(0, (p.dy - reach).floor()); y < bottom; y++) {
      final v = (y + .5 - p.dy) / r;
      if (v * v > limit) continue;
      final f = math.exp(-5 * v * v);
      final extent = r * math.sqrt(limit - v * v);
      final end = math.min(right, (p.dx + extent).ceil());
      for (int x = math.max(left, (p.dx - extent).floor()); x < end; x++) {
        final index = y * labWidth + x;
        var a = flow * (_horizontal[x] * f - tail) / (1 - tail);
        if (reach > r - .5) {
          final u = (x + .5 - p.dx) / r;
          a *= ((1 - math.sqrt(u * u + v * v)) * r + .5).clamp(0, 1);
        }
        _alpha[index] = (255 * (a + _alpha[index] / 255 * (1 - a))).round();
      }
    }
  }

  Future<ui.Image> _image(ui.PictureRecorder recorder) async {
    final pic = recorder.endRecording();
    try {
      return await pic.toImage(labWidth, labHeight);
    } finally {
      pic.dispose();
    }
  }

  Future<void> _batch(int first) async {
    final shader = _program!.fragmentShader();
    try {
      var slot = 0;
      shader.setFloat(slot++, labWidth.toDouble());
      shader.setFloat(slot++, labHeight.toDouble());
      for (final shift in [16, 8, 0]) {
        shader.setFloat(slot++, ((color >> shift) & 255) / 255);
      }
      ui.Rect? bounds;
      for (int i = first; i < first + 16; i++) {
        final (p, r, a) = i < _pending.length
            ? _pending[i]
            : (ui.Offset.zero, 1.0, 0.0);
        if (a > 0) {
          final box = ui.Rect.fromCircle(center: p, radius: r + 1);
          bounds = bounds?.expandToInclude(box) ?? box;
        }
        for (final value in [p.dx, p.dy, r, a]) {
          shader.setFloat(slot++, value);
        }
      }
      shader.setImageSampler(0, _previous!);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImage(_previous!, ui.Offset.zero, ui.Paint());
      canvas.drawRect(
        bounds ?? ui.Rect.zero,
        ui.Paint()
          ..isAntiAlias = false
          ..shader = shader
          ..blendMode = ui.BlendMode.src,
      );
      final next = await _image(recorder);
      _previous!.dispose();
      _previous = next;
    } finally {
      shader.dispose();
    }
  }

  Future<ui.Image> snapshot() async {
    if (mode == LabMode.shader) return _previous!.clone();
    final bytes = Uint8List(labWidth * labHeight * 4);
    for (int y = 0; y < labHeight; y++) {
      for (int x = 0; x < labWidth; x++) {
        final i = y * labWidth + x;
        final pixel = mode == LabMode.original ? doc.read(x, y) : color;
        final a = mode == LabMode.original ? pixel >>> 24 : _alpha[i];
        if (a == 0) continue;
        bytes[4 * i] = (a * ((pixel >> 16) & 255) / 255).round();
        bytes[4 * i + 1] = (a * ((pixel >> 8) & 255) / 255).round();
        bytes[4 * i + 2] = (a * (pixel & 255) / 255).round();
        bytes[4 * i + 3] = a;
      }
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: labWidth,
      height: labHeight,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    try {
      final codec = await descriptor.instantiateCodec();
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
      buffer.dispose();
    }
  }
}
