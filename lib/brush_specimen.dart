import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'tip_icon.dart';

import 'package:image/image.dart' as img;

import 'brush_catalog.dart';
import 'gallery_resample.dart';
import 'sketch.dart';
import 'pixel_tip_preview.dart';
import 'stroke_filter.dart';
import 'stamp_dynamics.dart';
import 'tile_overview.dart';

const defaultSpecimenColor = 0xfff0eeea;
const _sampleWidth = 216, _sampleHeight = 60;

Future<Uint8List> renderBrushSample(
  LibraryBrush brush, {
  int color = defaultSpecimenColor,
}) => compute(_sampleBrushPixels, (brush.package(), color));

Uint8List _sampleBrushPixels((Map<String, dynamic>, int) input) {
  final brush = LibraryBrush.fromPackage(input.$1);
  const width = _sampleWidth, height = _sampleHeight;
  final doc = Sketch(width: width, height: height)
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..color = input.$2
    ..size = (brush.size * .72).clamp(2, 34);
  if (brush.stampPreview) {
    final diameter = 10.0 + 44 * (brush.previewSize ?? 1.0);
    if (brush.shape == 'IMAGE' && brush.shapePixels != null) {
      // A shape specimen is independent of scatter, grain, taper and pigment.
      // Sample the same normalized mask as the canvas over a bounded area.
      final rgba = Uint8List(width * height * 4);
      final radius = diameter / 2;
      final color = input.$2;
      final side = radius.ceil();
      for (int y = -side; y < side; y++) {
        for (int x = -side; x < side; x++) {
          var alpha = 0.0;
          for (int j = 0; j < 4; j++) {
            for (int i = 0; i < 4; i++) {
              alpha += brush.shapeAt(
                (x + (i + .5) / 4) / radius,
                (y + (j + .5) / 4) / radius,
              );
            }
          }
          if (alpha <= 0) continue;
          final offset = ((height ~/ 2 + y) * width + width ~/ 2 + x) * 4;
          rgba[offset] = color >>> 16;
          rgba[offset + 1] = color >>> 8;
          rgba[offset + 2] = color;
          rgba[offset + 3] = ((color >>> 24) * alpha / 16).round();
        }
      }
      return rgba;
    }
    for (final b in [brush, ?brush.secondary]) {
      if (b.dynamics != null) b.dynamics = StampDynamics({});
    }
    doc.size = diameter;
    doc.start(const Offset(width / 2, height / 2), 1, 0, 0, colorSeed: 17);
    doc.finish();
    return _pixels(doc);
  }
  if (brush.previewSize case final scale?) {
    doc.size = 4 + 30 * math.sqrt(scale);
  }
  if (brush.dynamics case final motion?
      when brush.source.containsKey('shapeRef')) {
    // Leave room for sideways motion in the 60 px specimen.
    doc.size = math.min(doc.size, 42 / (1 + motion.value('lateralJitter')));
  }
  if (brush.style == TipStyle.fire) {
    doc.size = math.min(doc.size, 36 / brush.plume!.length);
  }
  Offset sample(double t) => brush.style == TipStyle.bubble
      ? Offset(
          108 + 86 * math.cos(2 * math.pi * t),
          30 + 22 * math.sin(2 * math.pi * t) + 5 * math.sin(4 * math.pi * t),
        )
      : Offset(
          17 + (brush.style == TipStyle.fur ? 162 : 182) * t,
          (brush.style == TipStyle.fire ? 44 : 30) +
              7 * math.sin(t * math.pi * 2),
        );
  doc.start(sample(0), .20, 0, 0);
  final steps = brush.style == TipStyle.bubble ? 64 : 18;
  for (var index = 1; index <= steps; index++) {
    final t = index / steps;
    final pressure = .20 + .80 * math.sin(t * math.pi);
    doc.extend(sample(t), pressure, brush.pencil ? 1.2 * t : 0, 0);
  }
  doc.finish();
  return _pixels(doc);
}

Uint8List _pixels(Sketch doc) {
  final width = doc.width, height = doc.height;
  final bytes = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = doc.read(x, y), offset = (y * width + x) * 4;
      bytes[offset] = pixel >>> 16;
      bytes[offset + 1] = pixel >>> 8;
      bytes[offset + 2] = pixel;
      bytes[offset + 3] = pixel >>> 24;
    }
  }
  return bytes;
}

// The five built-in pen samples are immutable. Reopening the picker reuses
// the same encoded samples and Flutter's decoded image cache.
class PenNibSample extends StatelessWidget {
  const PenNibSample(this.nib, {super.key});
  final InkNib nib;
  static final _samples = <InkNib, Future<Uint8List>>{};

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 70,
    height: 24,
    child: FutureBuilder<Uint8List>(
      future: _samples.putIfAbsent(nib, () => compute(_renderNibSample, nib)),
      builder: (_, snapshot) => snapshot.hasData
          ? Image.memory(
              snapshot.data!,
              fit: BoxFit.contain,
              color: Theme.of(context).colorScheme.onSurface,
            )
          : const SizedBox.shrink(),
    ),
  );
}

Uint8List _renderNibSample(InkNib nib) {
  final doc = Sketch(width: _sampleWidth, height: _sampleHeight)
    ..tool = DrawingTool.pen
    ..nib = nib
    ..color = 0xff000000
    ..size = 18;
  for (int i = 0; i <= 36; i++) {
    final t = i / 36, strength = math.sin(math.pi * t);
    final point = Offset(18 + 180 * t, 30 + 9 * math.sin(t * math.pi * 2));
    final pressure = .15 + .85 * strength, tilt = 1.15 * strength;
    if (i == 0) {
      doc.start(point, pressure, tilt, .4);
    } else {
      doc.extend(point, pressure, tilt, .4);
    }
  }
  doc.finish();
  return img.encodePng(
    img.Image.fromBytes(
      width: doc.width,
      height: doc.height,
      bytes: _pixels(doc).buffer,
      numChannels: 4,
    ),
    level: 1,
  );
}

/// Render a pressure and tilt ramp with the same paint engine as the canvas.
class BrushSpecimen extends StatefulWidget {
  const BrushSpecimen({
    super.key,
    required this.brush,
    required this.revision,
    this.sample,
    this.height = 68,
    this.color = defaultSpecimenColor,
  });
  final LibraryBrush brush;
  final int revision;
  final int color;
  final double height;
  final Future<Uint8List> Function(LibraryBrush)? sample;

  @override
  State<BrushSpecimen> createState() => _BrushSpecimenState();
}

class _BrushSpecimenState extends State<BrushSpecimen> {
  ui.Image? image;
  bool pending = false, drawing = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(BrushSpecimen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.brush != widget.brush ||
        oldWidget.revision != widget.revision ||
        oldWidget.color != widget.color ||
        (oldWidget.sample == null) != (widget.sample == null)) {
      _schedule();
    }
  }

  void _schedule() {
    if (widget.brush.pixelMode != null && widget.sample == null) return;
    pending = true;
    if (drawing) return;
    drawing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _draw());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _draw() async {
    if (!mounted) return;
    try {
      pending = false;
      final brush = widget.brush;
      final bytes =
          await (widget.sample?.call(brush) ??
              renderBrushSample(brush, color: widget.color));
      if (!mounted || bytes.isEmpty || (pending && widget.sample == null))
        return;
      final preview = await decodePreviewPixels(
        bytes,
        _sampleWidth,
        _sampleHeight,
      );
      if (!mounted || (pending && widget.sample == null)) {
        preview.dispose();
        return;
      }
      final previous = image;
      setState(() => image = preview);
      previous?.dispose();
    } finally {
      drawing = false;
      if (mounted && pending) _schedule();
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brush = widget.brush;
    if (widget.sample == null && brush.pixelMode != null) {
      return PixelTipPreview(
        PixelTip.forBrush(brush)!,
        settings: (size: brush.size, opacity: brush.opacity),
        color: widget.color,
        height: widget.height,
      );
    }
    return Semantics(
      label: brush.stampPreview
          ? 'Single stamp preview'
          : widget.brush.pencil
          ? 'Pressure and tilt preview'
          : 'Pressure preview',
      image: true,
      child: SpecimenFrame(
        height: widget.height,
        color: widget.color,
        child: Center(
          child: brush.stampPreview && image != null
              ? CustomPaint(
                  size: Size.square(widget.height),
                  painter: _StampPreview(image!),
                )
              : RawImage(image: image, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

// Crop the unused sides of the common specimen buffer in narrow docks.
class _StampPreview extends CustomPainter {
  const _StampPreview(this.image);
  final ui.Image image;
  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    canvas.drawImageRect(
      image,
      Rect.fromCenter(
        center: Offset(image.width / 2, image.height / 2),
        width: _sampleHeight.toDouble(),
        height: _sampleHeight.toDouble(),
      ),
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: side,
        height: side,
      ),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_StampPreview old) => image != old.image;
}

class SpecimenFrame extends StatelessWidget {
  const SpecimenFrame({
    super.key,
    required this.height,
    required this.color,
    required this.child,
  });
  final double height;
  final int color;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Color(color).computeLuminance() < .18
            ? const Color(0xffe6e5e3)
            : const Color(0xff29282e),
        borderRadius: BorderRadius.circular(9),
      ),
      child: child,
    ),
  );
}

typedef _PadPoint = ({
  Offset position,
  double pressure,
  double tilt,
  double angle,
  Duration time,
});

/// The Studio pad keeps its own strokes so adjusting a tip can replay them
/// without adding anything to the user's drawing or its undo history.
class BrushTestPad extends StatefulWidget {
  const BrushTestPad({
    super.key,
    required this.brush,
    required this.revision,
    this.color = defaultSpecimenColor,
  });
  final LibraryBrush brush;
  final int revision;
  final int color;

  @override
  State<BrushTestPad> createState() => _BrushTestPadState();
}

class _BrushTestPadState extends State<BrushTestPad> {
  final strokes = <List<_PadPoint>>[];
  late Sketch doc;
  int width = 0, height = 0;
  final filter = StrokeFilter();
  int? pointer;
  bool sample = true;
  int version = 0;

  @override
  void didUpdateWidget(BrushTestPad old) {
    super.didUpdateWidget(old);
    if (width != 0 &&
        (widget.revision != old.revision ||
            widget.brush != old.brush ||
            widget.color != old.color))
      _replay();
  }

  void _paintPoint(_PadPoint point, {required bool first}) {
    final pointPx = _position(point);
    if (first) {
      filter.start(pointPx, point.time);
      doc.strokeSpeed = 0;
      doc.start(pointPx, point.pressure, point.tilt, point.angle);
    } else {
      final position = filter.sample(
        pointPx,
        point.time,
        milliseconds: widget.brush.stabilizationMs,
      );
      doc.strokeSpeed = filter.speed;
      doc.extend(position, point.pressure, point.tilt, point.angle);
    }
  }

  void _finish(_PadPoint last) {
    if (widget.brush.stabilizationMs > 0) {
      doc.extend(_position(last), last.pressure, last.tilt, last.angle);
    }
    doc.finish();
  }

  Offset _position(_PadPoint point) =>
      Offset(point.position.dx * width, point.position.dy * height);

  void _replay() {
    doc = Sketch(width: width, height: height)
      ..tool = DrawingTool.pen
      ..libraryBrush = widget.brush
      ..size = widget.brush.size
      ..color = widget.color;
    if (sample) {
      // A pressure ramp runs through the actual working tip at the pad scale.
      doc.size = math.min(widget.brush.size, height * .32);
      for (var i = 0; i <= 56; i++) {
        final t = i / 56;
        final at = Offset(
          width * (.1 + .8 * t),
          height *
              ((widget.brush.plume?.fire == true ? .63 : .5) +
                  .13 * math.sin(t * math.pi * 2)),
        );
        if (i == 0) {
          doc.start(at, .1, 0, 0);
        } else {
          doc.extend(
            at,
            .1 + .9 * math.sin(t * math.pi),
            widget.brush.pencil ? 1.2 * t : 0,
            0,
          );
        }
      }
      doc.finish();
    }
    for (final stroke in strokes) {
      for (int i = 0; i < stroke.length; i++) {
        _paintPoint(stroke[i], first: i == 0);
      }
      if (pointer == null || !identical(stroke, strokes.last))
        _finish(stroke.last);
    }
    version++;
  }

  void _point(PointerEvent e, Size surface, {bool start = false}) {
    if (start ? pointer != null : pointer != e.pointer) return;
    if (start) {
      if (sample) {
        sample = false;
        _replay();
      }
      if (strokes.length == 16) {
        strokes.removeAt(0);
        _replay();
      }
      pointer = e.pointer;
      strokes.add([]);
    }
    if (strokes.last.length >= 2048) return;
    final pen =
        e.kind == ui.PointerDeviceKind.stylus ||
        e.kind == ui.PointerDeviceKind.invertedStylus;
    final pressure = pen && e.pressureMax > e.pressureMin
        ? ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
              .clamp(.01, 1.0)
        : 1.0;
    final point = (
      position: Offset(
        e.localPosition.dx / surface.width,
        e.localPosition.dy / surface.height,
      ),
      pressure: pressure,
      tilt: pen ? e.tilt : 0.0,
      angle: pen ? e.orientation : 0.0,
      time: e.timeStamp,
    );
    strokes.last.add(point);
    _paintPoint(point, first: start);
    setState(() => version++);
  }

  void _reset(bool showSample) => setState(() {
    strokes.clear();
    pointer = null;
    sample = showSample;
    _replay();
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final toolbar = bounds.maxHeight > 136;
      final size = Size(bounds.maxWidth, bounds.maxHeight - (toolbar ? 48 : 0));
      if (size.isEmpty) return const SizedBox.shrink();
      final scale = math.min(
        1024 / size.longestSide,
        MediaQuery.devicePixelRatioOf(context),
      );
      final w = math.max(16, (size.width * scale).round());
      final h = math.max(16, (size.height * scale).round());
      if (width != w || height != h) {
        width = w;
        height = h;
        _replay();
      }
      return Column(
        children: [
          Expanded(
            child: Semantics(
              label: 'Tip drawing pad',
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _point(e, size, start: true),
                onPointerMove: (e) => _point(e, size),
                onPointerUp: (e) {
                  if (e.pointer != pointer) return;
                  pointer = null;
                  _finish(strokes.last.last);
                  setState(() => version++);
                },
                onPointerCancel: (e) {
                  if (e.pointer != pointer) return;
                  pointer = null;
                  strokes.removeLast();
                  doc.cancel();
                  setState(() => version++);
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SpecimenFrame(
                    height: size.height,
                    color: widget.color,
                    child: StudioSurface(doc, version),
                  ),
                ),
              ),
            ),
          ),
          if (toolbar)
            SizedBox(
              height: 48,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Undo test stroke',
                    onPressed: strokes.isEmpty || pointer != null
                        ? null
                        : () => setState(() {
                            strokes.removeLast();
                            _replay();
                          }),
                    icon: const TipIcon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: 'Show sample stroke',
                    onPressed: () => _reset(true),
                    icon: const TipIcon(Icons.gesture),
                  ),
                  IconButton(
                    tooltip: 'Clear drawing pad',
                    onPressed: () => _reset(false),
                    icon: const TipIcon(Icons.clear),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// Upload only tiles changed since the last paint. The document is local to
/// Studio and can be replaced while a previous texture is still decoding.
class StudioSurface extends StatefulWidget {
  const StudioSurface(this.doc, this.version, {super.key});
  final Sketch doc;
  final int version;
  @override
  State<StudioSurface> createState() => _StudioSurfaceState();
}

class _StudioSurfaceState extends State<StudioSurface> {
  final images = <int, ui.Image>{};
  final versions = <int, int>{};
  void _clear() {
    for (final image in images.values) {
      image.dispose();
    }
    images.clear();
    versions.clear();
  }

  @override
  void didUpdateWidget(StudioSurface old) {
    super.didUpdateWidget(old);
    if (old.doc != widget.doc) _clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    const edge = Sketch.tileSize;
    for (var i = 0; i < doc.revisions.length; i++) {
      final revision = doc.revisions[i];
      if (revision == (versions[i] ?? 0)) continue;
      versions[i] = revision;
      final tile = doc.compositeTile(i);
      if (tile == null) {
        images.remove(i)?.dispose();
        continue;
      }
      ui.decodeImageFromPixels(
        tileBgra(tile, edge, 1),
        edge,
        edge,
        ui.PixelFormat.bgra8888,
        (image) {
          if (!mounted || doc != widget.doc || versions[i] != revision) {
            image.dispose();
            return;
          }
          setState(() {
            images[i]?.dispose();
            images[i] = image;
          });
        },
      );
    }
    return RepaintBoundary(
      child: CustomPaint(painter: _StudioPaint(doc, images)),
    );
  }
}

class _StudioPaint extends CustomPainter {
  const _StudioPaint(this.doc, this.images);
  final Sketch doc;
  final Map<int, ui.Image> images;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / doc.width, size.height / doc.height);
    final ink = Paint();
    for (final e in images.entries) {
      final x = e.key % doc.columns, y = e.key ~/ doc.columns;
      canvas.drawImage(
        e.value,
        Offset(x.toDouble(), y.toDouble()) * Sketch.tileSize.toDouble(),
        ink,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StudioPaint old) => true;
}
