import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'brush_catalog.dart';
import 'gallery_resample.dart';
import 'sketch.dart';

/// One isolated stamp shows the current tip at its on-screen diameter.
class TipAdjustmentStamp extends StatefulWidget {
  TipAdjustmentStamp({
    super.key,
    required this.value,
    required Sketch doc,
    required double canvasScale,
    required this.angle,
  }) : diameter = doc.diameterAtScale(canvasScale) * canvasScale,
       tool = doc.tool,
       brush = doc.activeBrush,
       nib = doc.nib,
       pixel = doc.activePixelTip,
       opacity = doc.tipOpacity,
       color = doc.color,
       sampleSize = doc.activePixelTip == null
           ? 48.0
           : doc.diameterAtScale(canvasScale);
  final double diameter, opacity, sampleSize, angle;
  final String value;
  final DrawingTool tool;
  final LibraryBrush? brush;
  final InkNib nib;
  final PixelTip? pixel;
  final int color;

  @override
  State<TipAdjustmentStamp> createState() => _TipAdjustmentStampState();
}

class _TipAdjustmentStampState extends State<TipAdjustmentStamp> {
  static const edge = 64;
  ui.Image? image;
  var pending = false, drawing = false;

  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didUpdateWidget(TipAdjustmentStamp old) {
    super.didUpdateWidget(old);
    if (widget.tool != old.tool ||
        widget.brush != old.brush ||
        widget.nib != old.nib ||
        widget.opacity != old.opacity ||
        widget.color != old.color ||
        widget.pixel != old.pixel ||
        widget.sampleSize != old.sampleSize)
      schedule();
  }

  void schedule() {
    pending = true;
    if (drawing) return;
    drawing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      pending = false;
      final erase = widget.tool == DrawingTool.eraser;
      final sample = Sketch(width: edge, height: edge)
        ..tool = widget.tool == DrawingTool.smudge
            ? DrawingTool.pen
            : widget.tool
        ..pixelTip = widget.pixel
        ..libraryBrush = erase ? null : widget.brush
        ..eraserBrush = erase ? widget.brush : null
        ..nib = widget.nib
        ..color = widget.color
        ..size = widget.sampleSize;
      // The selected library brush already supplies its actual opacity.
      if (sample.activeBrush == null) sample.tipOpacity = widget.opacity;
      if (erase) {
        sample.addImportedTiles(0, {
          0: Uint32List(Sketch.tilePixels)
            ..fillRange(0, Sketch.tilePixels, 0xffffffff),
        });
      }
      sample.start(const Offset(edge / 2, edge / 2), 1, 0, 0);
      sample.finish();
      final tile = sample.compositeTile(0);
      final bytes = Uint8List(edge * edge * 4);
      for (var y = 0; y < edge; y++) {
        for (var x = 0; x < edge; x++) {
          final c = tile?[y * Sketch.tileSize + x] ?? 0, i = (y * edge + x) * 4;
          bytes[i] = erase ? 255 : c >>> 16;
          bytes[i + 1] = erase ? 255 : c >>> 8;
          bytes[i + 2] = erase ? 255 : c;
          bytes[i + 3] = erase ? 255 - (c >>> 24) : c >>> 24;
        }
      }
      try {
        final next = await decodePreviewPixels(bytes, edge, edge);
        if (!mounted || pending) {
          next.dispose();
          return;
        }
        final old = image;
        setState(() => image = next);
        old?.dispose();
      } finally {
        drawing = false;
        if (mounted && pending) schedule();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = Color(0xff000000 | (~widget.color & 0x00ffffff));
    final shadow = ink.computeLuminance() > .179 ? Colors.black : Colors.white;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _StampPainter(
            image,
            widget.diameter * edge / widget.sampleSize,
            widget.pixel != null,
            widget.angle,
          ),
          child: Center(
            child: Transform.translate(
              offset: Offset(0, MediaQuery.textScalerOf(context).scale(19)),
              child: Text(
                widget.value,
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 14,
                  fontVariations: const [ui.FontVariation('wght', 700)],
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                  color: ink,
                  shadows: [Shadow(color: shadow, blurRadius: 2)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StampPainter extends CustomPainter {
  const _StampPainter(this.image, this.extent, this.pixel, this.angle);
  final ui.Image? image;
  final double extent, angle;
  final bool pixel;
  @override
  void paint(Canvas canvas, Size size) {
    final stamp = image;
    if (stamp == null) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(angle);
    canvas.drawImageRect(
      stamp,
      Rect.fromLTWH(0, 0, stamp.width.toDouble(), stamp.height.toDouble()),
      Rect.fromCenter(center: Offset.zero, width: extent, height: extent),
      Paint()..filterQuality = pixel ? FilterQuality.none : FilterQuality.low,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampPainter old) =>
      image != old.image ||
      extent != old.extent ||
      pixel != old.pixel ||
      angle != old.angle;
}
