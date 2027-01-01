import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'display_rotation.dart';
import 'editor_chrome.dart' show canvasDesk;
import 'gallery_resample.dart';
import 'sketch.dart';

/// One isolated dab or motion sample at the current on-screen diameter.
class TipAdjustmentStamp extends StatefulWidget {
  TipAdjustmentStamp({
    super.key,
    required this.doc,
    Offset? center,
    required this.canvasScale,
    required Size viewport,
    required this.angle,
  }) : center = center ?? doc.documentSize.center(Offset.zero),
       _request = _requestFor(doc, canvasScale, viewport, angle);
  final Sketch doc;
  final Offset center;
  final double canvasScale, angle;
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
  double smudgeStrength,
  bool push,
  int color,
});

_StampRequest _requestFor(
  Sketch doc,
  double canvasScale,
  Size viewport,
  double angle,
) {
  final motion = doc.tool.retouches;
  final diameter = doc.tool == DrawingTool.smudge
      ? doc.size.clamp(2.0, 192.0)
      : doc.diameterAtScale(canvasScale);
  final brush = doc.activeBrush;
  final erasing = doc.tool == DrawingTool.eraser;
  final scatter = brush?.dynamics?.value('scatter') ?? 0;
  final square =
      brush?.shape == 'SQUARE' ||
      brush?.shape == 'IMAGE' ||
      (brush?.inkRounding ?? 1) < 1;
  // Angled square nibs reach farther than a round tip of the same diameter.
  // Include the source of a short rightward drag, even when zoomed in.
  final reach = doc.tool.filtersPixels
      ? diameter / 2 + math.min(diameter / 2 + 2, 255)
      : motion
      ? diameter * .75 + 3
      : diameter * ((square ? math.sqrt1_2 : .5) + scatter) + 2;
  final cos = math.cos(angle).abs(), sin = math.sin(angle).abs();
  final halfWidth = motion
      ? reach
      : math.min(
          reach,
          (viewport.width * cos + viewport.height * sin) / (2 * canvasScale) +
              1,
        );
  final halfHeight = motion
      ? reach
      : math.min(
          reach,
          (viewport.height * cos + viewport.width * sin) / (2 * canvasScale) +
              1,
        );
  // Clip before painting and limit the work even when zoomed far out.
  final maxSide = erasing || doc.tool.filtersPixels ? 384 : 1536;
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
    color: erasing || motion ? 0xffffffff : doc.color,
    smudgeStrength: doc.smudgeStrength,
    push: doc.colorPushTip,
  );
}

typedef _StampInput = ({
  _StampRequest request,
  Offset origin,
  Map<int, Uint32List>? paint,
  bool alphaLocked,
});

Uint8List _rasterize(_StampInput input) {
  final request = input.request;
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
    :smudgeStrength,
    :push,
    :color,
  ) = request;
  final erase = tool == DrawingTool.eraser;
  final sample =
      Sketch.forTipPreview(
          width: width,
          height: height,
          documentPixelsPerSample: step,
          documentOrigin: erase || tool.filtersPixels ? input.origin : null,
        )
        ..tool = tool
        ..colorPushTip = push
        ..smudgeStrength = smudgeStrength
        ..pixelTip = brush == null ? pixel : null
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
  final end = Offset(width / 2, height / 2);
  if (input.paint case final paint?) {
    sample.addImportedTiles(0, paint);
    if (input.alphaLocked) sample.setAlphaLocked(0, true);
    if (tool.filtersPixels) {
      sample.start(end, 1, 0, 0);
    } else if (push) {
      sample.beginColorPush(end - Offset(diameter * .25, 0));
      sample.updateColorPush(end, diameter: diameter, strength: opacity);
    } else {
      final distance = math.max(1.0, (diameter * .16).floorToDouble());
      sample.start(end - Offset(distance, 0), 1, 0, 0);
      sample.extend(end, 1, 0, 0);
    }
  } else {
    sample.start(end, 1, 0, 0);
  }
  sample.finish();

  const tileEdge = Sketch.tileSize;
  final bytes = Uint8List(width * height * 4);
  for (var index = 0; index < sample.tileCount; index++) {
    final tile = input.paint == null
        ? sample.compositeTile(index)
        : sample.rawPaintTile(index, 0);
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
        final rgb = erase ? color : c;
        bytes[target++] = rgb >>> 16;
        bytes[target++] = rgb >>> 8;
        bytes[target++] = rgb;
        bytes[target++] = erase ? 255 - (c >>> 24) : c >>> 24;
      }
    }
  }
  return bytes;
}

// Copy only the active tip footprint. Neither the live sketch nor its
// history crosses the isolate boundary.
Future<Map<int, Uint32List>> _pickup(
  Sketch doc,
  Offset origin,
  _StampRequest request,
  bool Function() cancelled,
) async {
  final tiles = <int, Uint32List>{};
  final watch = Stopwatch()..start();
  const edge = Sketch.tileSize;
  final columns = (request.width + edge - 1) ~/ edge;
  final layer = doc.activeLayer;
  for (var y = 0; y < request.height; y++) {
    for (var x = 0; x < request.width; x++) {
      final c = doc.layerPixel(
        layer,
        origin.dx.toInt() + x * request.step + request.step ~/ 2,
        origin.dy.toInt() + y * request.step + request.step ~/ 2,
      );
      if (c == 0) continue;
      final index = y ~/ edge * columns + x ~/ edge;
      (tiles[index] ??= Uint32List(
        Sketch.tilePixels,
      ))[(y % edge) * edge + x % edge] = c;
    }
    if (watch.elapsedMicroseconds >= 1500) {
      await Future<void>.delayed(Duration.zero);
      if (cancelled()) break;
      watch.reset();
    }
  }
  return tiles;
}

// Recompose changed pixels with the real lower and upper layers.
Future<void> _revealUnderInk(
  Sketch doc,
  Offset center,
  _StampRequest request,
  Uint8List rgba,
  bool Function() cancelled,
) async {
  final watch = Stopwatch()..start();
  final width = request.width, height = request.height;
  final motion = request.tool.retouches;
  final layer = doc.activeLayer;
  final blocked =
      doc.isLayerLocked(layer) ||
      !doc.isLayerShown(layer) ||
      (doc.layerPhoto(layer) != null && !request.tool.filtersPixels);
  for (var y = 0; y < height; y++) {
    final sy = (center.dy + (y + .5 - height / 2) * request.step).floor();
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final mask = rgba[i + 3];
      if (!motion && mask == 0) continue;
      final sx = (center.dx + (x + .5 - width / 2) * request.step).floor();
      if (sx < 0 || sy < 0 || sx >= doc.width || sy >= doc.height) {
        rgba[i + 3] = 0;
        continue;
      }
      final int pixel;
      if (motion) {
        final next =
            (mask << 24) | (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
        if (blocked ||
            !doc.selectionContains(sx, sy) ||
            doc.layerPixel(layer, sx, sy) == next) {
          rgba[i + 3] = 0;
          continue;
        }
        pixel = doc.compositePixel(sx, sy, previewActivePixel: next);
      } else {
        pixel = doc.compositePixel(sx, sy, previewErase: mask / 255);
      }
      final result = Sketch.blend(canvasDesk.toARGB32(), pixel, 1);
      rgba[i] = result >>> 16;
      rgba[i + 1] = result >>> 8;
      rgba[i + 2] = result;
      rgba[i + 3] = 255;
    }
    if (watch.elapsedMicroseconds >= 1500) {
      await Future<void>.delayed(Duration.zero);
      if (cancelled()) return;
      watch.reset();
    }
  }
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
    if (widget._request != old._request ||
        widget.doc != old.doc ||
        ((widget._request.tool == DrawingTool.eraser ||
                widget._request.tool.retouches) &&
            widget.center != old.center)) {
      schedule();
    }
  }

  void schedule() {
    pending = true;
    if (drawing) return;
    drawing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      pending = false;
      final request = widget._request;
      final doc = widget.doc, center = widget.center;
      try {
        final motion = request.tool.retouches;
        final origin =
            Offset(center.dx.roundToDouble(), center.dy.roundToDouble()) -
            Offset(request.width / 2, request.height / 2) *
                request.step.toDouble();
        final paint = motion
            ? await _pickup(doc, origin, request, () => !mounted)
            : null;
        if (!mounted) return;
        final bytes = await compute(_rasterize, (
          request: request,
          origin: origin,
          paint: paint,
          alphaLocked:
              doc.isAlphaLocked(doc.activeLayer) ||
              doc.layerPhoto(doc.activeLayer) != null,
        ));
        if (!mounted) return;
        if (request.tool == DrawingTool.eraser || motion) {
          await _revealUnderInk(doc, center, request, bytes, () => !mounted);
          if (!mounted) return;
        }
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
                  widget._request.tool == DrawingTool.eraser ||
                          widget._request.tool.retouches
                      ? widget._request.diameter * widget.canvasScale / 2
                      : null,
                  current.pixel ||
                          scale * View.of(context).devicePixelRatio >= 1
                      ? FilterQuality.none
                      : FilterQuality.medium,
                ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _StampPainter extends CustomPainter {
  const _StampPainter(
    this.image,
    this.scale,
    this.angle,
    this.tipRadius,
    this.filter,
  );
  final ui.Image image;
  final double scale, angle;
  final FilterQuality filter;
  final double? tipRadius;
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
    if (tipRadius case final radius?) {
      final rim = Paint()..style = PaintingStyle.stroke;
      canvas.drawCircle(
        Offset.zero,
        radius,
        rim
          ..strokeWidth = 2.5
          ..color = const Color(0x99151515),
      );
      canvas.drawCircle(
        Offset.zero,
        radius,
        rim
          ..strokeWidth = 1
          ..color = const Color(0xfffafafa),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampPainter old) =>
      image != old.image ||
      scale != old.scale ||
      angle != old.angle ||
      tipRadius != old.tipRadius ||
      filter != old.filter;
}

/// Center the actual imprint and show its size and opacity above it.
class TipAdjustmentPreview extends StatelessWidget {
  const TipAdjustmentPreview({
    super.key,
    required this.doc,
    required this.center,
    required this.canvasScale,
    required this.viewport,
    required this.angle,
    this.geometry = false,
    this.screenLocked = false,
    this.readout,
  });
  final Sketch doc;
  final Offset center;
  final double canvasScale, angle;
  final Size viewport;
  final bool geometry, screenLocked;
  final String? readout;
  @override
  Widget build(BuildContext context) {
    final radius = doc.diameterAtScale(canvasScale) * canvasScale / 2;
    final height = EditorDisplay.turnsOf(context).isOdd
        ? viewport.width
        : viewport.height;
    final unit = doc.supportsScreenSize && doc.tips.useScreenSize
        ? (Theme.of(context).platform == TargetPlatform.iOS ? 'pt' : 'dp')
        : 'px';
    final Widget sample = geometry || doc.onPathLayer
        ? CustomPaint(
            painter: _PathDiameter(
              radius,
              Color(doc.color).withAlpha((doc.tipOpacity * 255).round()),
              doc.tool == DrawingTool.eraser,
            ),
          )
        : TipAdjustmentStamp(
            doc: doc,
            center: center,
            canvasScale: canvasScale,
            viewport: viewport,
            angle: angle,
          );
    final magnify =
        radius < 2 &&
        (screenLocked || (doc.supportsScreenSize && doc.tips.useScreenSize));
    final description =
        readout ??
        (doc.onPathLayer && doc.tool == DrawingTool.eraser
            ? '${doc.size.round()} $unit'
            : '${doc.size.round()} $unit  ·  ${(doc.tipOpacity * 100).round()}%');
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (magnify) Transform.scale(scale: 8, child: sample) else sample,
          Center(
            child: UprightControl(
              rotateLayout: true,
              child: Transform.translate(
                offset: Offset(
                  0,
                  -(radius + 27)
                      .clamp(35.0, math.max(35.0, height * .31 - 42))
                      .toDouble(),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xd9222228),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Text(
                      magnify ? '$description · 8× preview' : description,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A path pen has a uniform circular width, regardless of the raster brush.
final class _PathDiameter extends CustomPainter {
  const _PathDiameter(this.radius, this.color, this.eraser);
  final double radius;
  final Color color;
  final bool eraser;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = eraser ? const Color(0x50000000) : color,
    );
    if (eraser) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0
          ..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(_PathDiameter old) =>
      old.radius != radius || old.color != color || old.eraser != eraser;
}
