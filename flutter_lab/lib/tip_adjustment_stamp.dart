import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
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
    required this.canvasScale,
    required Size viewport,
    required this.angle,
  }) : _request = _requestFor(doc, canvasScale, viewport, angle);
  final double canvasScale, angle;
  final String value;
  final _StampRequest _request;

  @override
  State<TipAdjustmentStamp> createState() => _TipAdjustmentStampState();
}

typedef _StampRequest = ({
  int width,
  int height,
  int step,
  double diameter,
  DrawingTool tool,
  LibraryBrush? brush,
  InkNib nib,
  PixelTip? pixel,
  double opacity,
  int color,
});

_StampRequest _requestFor(
  Sketch doc,
  double canvasScale,
  Size viewport,
  double angle,
) {
  final diameter = doc.diameterAtScale(canvasScale);
  final brush = doc.activeBrush;
  final scatter = brush?.dynamics?.value('scatter') ?? 0;
  final square =
      brush?.shape == 'SQUARE' ||
      brush?.shape == 'IMAGE' ||
      (brush?.inkRounding ?? 1) < 1;
  // Angled square nibs reach farther than a round tip of the same diameter.
  final reach = diameter * ((square ? math.sqrt1_2 : .5) + scatter) + 2;
  final cos = math.cos(angle).abs(), sin = math.sin(angle).abs();
  final halfWidth = math.min(
    reach,
    (viewport.width * cos + viewport.height * sin) / (2 * canvasScale) + 1,
  );
  final halfHeight = math.min(
    reach,
    (viewport.height * cos + viewport.width * sin) / (2 * canvasScale) + 1,
  );
  // Clip before painting and limit the work even when zoomed far out.
  const maxSide = 1536;
  final step = math.max(
    1,
    (2 * math.max(halfWidth, halfHeight) / maxSide).ceil(),
  );
  int edge(double half) => 2 * math.max(1, (half / step).ceil());
  return (
    width: edge(halfWidth),
    height: edge(halfHeight),
    step: step,
    diameter: diameter,
    tool: doc.tool,
    brush: brush,
    nib: doc.nib,
    pixel: doc.activePixelTip,
    opacity: doc.tipOpacity,
    color: doc.color,
  );
}

Uint8List _rasterize(_StampRequest request) {
  final (
    :width,
    :height,
    :step,
    :diameter,
    :tool,
    :brush,
    :nib,
    :pixel,
    :opacity,
    :color,
  ) = request;
  final erase = tool == DrawingTool.eraser;
  final sample =
      Sketch.forTipPreview(
          width: width,
          height: height,
          documentPixelsPerSample: step,
        )
        ..tool = tool == DrawingTool.smudge ? DrawingTool.pen : tool
        ..pixelTip = pixel
        ..libraryBrush = erase ? null : brush
        ..eraserBrush = erase ? brush : null
        ..nib = nib
        ..color = color
        ..size = diameter;
  if (brush == null) sample.tipOpacity = opacity;
  if (erase) {
    final paper = Uint32List(Sketch.tilePixels)
      ..fillRange(0, Sketch.tilePixels, 0xffffffff);
    sample.addImportedTiles(0, {
      for (var index = 0; index < sample.tileCount; index++) index: paper,
    });
  }
  sample.start(Offset(width / 2, height / 2), 1, 0, 0);
  sample.finish();

  const tileEdge = Sketch.tileSize;
  final bytes = Uint8List(width * height * 4);
  for (var index = 0; index < sample.tileCount; index++) {
    final tile = sample.compositeTile(index);
    if (tile == null && !erase) continue;
    final left = index % sample.columns * tileEdge;
    final top = index ~/ sample.columns * tileEdge;
    final right = math.min(left + tileEdge, width);
    final bottom = math.min(top + tileEdge, height);
    for (var y = top; y < bottom; y++) {
      var source = (y - top) * tileEdge;
      var target = (y * width + left) * 4;
      for (var x = left; x < right; x++) {
        final c = tile?[source++] ?? 0;
        bytes[target++] = erase ? 255 : c >>> 16;
        bytes[target++] = erase ? 255 : c >>> 8;
        bytes[target++] = erase ? 255 : c;
        bytes[target++] = erase ? 255 - (c >>> 24) : c >>> 24;
      }
    }
  }
  return bytes;
}

class _TipAdjustmentStampState extends State<TipAdjustmentStamp> {
  ({ui.Image image, int step, bool pixel})? stamp;
  var pending = false, drawing = false;

  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didUpdateWidget(TipAdjustmentStamp old) {
    super.didUpdateWidget(old);
    if (widget._request != old._request) schedule();
  }

  void schedule() {
    pending = true;
    if (drawing) return;
    drawing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      pending = false;
      final request = widget._request;
      try {
        final bytes = await compute(_rasterize, request);
        if (!mounted) return;
        final next = await decodePreviewPixels(
          bytes,
          request.width,
          request.height,
        );
        if (!mounted) {
          next.dispose();
          return;
        }
        final old = stamp;
        setState(
          () => stamp = (
            image: next,
            step: request.step,
            pixel: request.pixel != null,
          ),
        );
        old?.image.dispose();
      } finally {
        drawing = false;
        if (mounted && pending) schedule();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    stamp?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = Color(0xff000000 | (~widget._request.color & 0x00ffffff));
    final shadow = ink.computeLuminance() > .179 ? Colors.black : Colors.white;
    final current = stamp;
    final scale = widget.canvasScale * (current?.step ?? 1);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: current == null
              ? null
              : _StampPainter(
                  current.image,
                  scale,
                  widget.angle,
                  current.pixel ||
                          scale * View.of(context).devicePixelRatio >= 1
                      ? FilterQuality.none
                      : FilterQuality.medium,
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
  const _StampPainter(this.image, this.scale, this.angle, this.filter);
  final ui.Image image;
  final double scale, angle;
  final FilterQuality filter;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(angle);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(
        center: Offset.zero,
        width: image.width * scale,
        height: image.height * scale,
      ),
      Paint()..filterQuality = filter,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampPainter old) =>
      image != old.image ||
      scale != old.scale ||
      angle != old.angle ||
      filter != old.filter;
}
