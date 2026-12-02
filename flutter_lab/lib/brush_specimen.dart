import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'gallery_resample.dart';
import 'sketch.dart';

const _sampleWidth = 216, _sampleHeight = 60;

Future<Uint8List> renderBrushSample(LibraryBrush brush) =>
    compute(_sampleBrushPixels, brush.package());

Uint8List _sampleBrushPixels(Map<String, dynamic> preset) {
  final brush = LibraryBrush.fromPackage(preset);
  const width = _sampleWidth, height = _sampleHeight;
  final doc = Sketch(width: width, height: height)
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..color = 0xfff0eeea
    ..size = (brush.size * .72).clamp(2, 34);
  Offset sample(double t) =>
      Offset(17 + 182 * t, 30 + 7 * math.sin(t * math.pi * 2));
  doc.start(sample(0), .20, 0, 0);
  for (var index = 1; index <= 18; index++) {
    final t = index / 18;
    final pressure = .20 + .80 * math.sin(t * math.pi);
    doc.extend(sample(t), pressure, brush.pencil ? 1.2 * t : 0, 0);
  }
  doc.finish();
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

/// Render a pressure and tilt ramp with the same paint engine as the canvas.
class BrushSpecimen extends StatefulWidget {
  const BrushSpecimen({
    super.key,
    required this.brush,
    required this.revision,
    this.sample,
    this.height = 68,
  });
  final LibraryBrush brush;
  final int revision;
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
        oldWidget.revision != widget.revision) {
      _schedule();
    }
  }

  void _schedule() {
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
      final bytes = await (widget.sample ?? renderBrushSample)(brush);
      if (!mounted || pending || bytes.isEmpty) return;
      final preview = await decodePreviewPixels(
        bytes,
        _sampleWidth,
        _sampleHeight,
      );
      if (!mounted || pending) {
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
  Widget build(BuildContext context) => Semantics(
    label: widget.brush.pencil
        ? 'Pressure and tilt preview'
        : 'Pressure preview',
    image: true,
    child: SizedBox(
      height: widget.height,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xff29282e),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Center(
          child: RawImage(image: image, fit: BoxFit.contain),
        ),
      ),
    ),
  );
}
