import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'editor_chrome.dart';
import 'gallery_resample.dart';
import 'layer_thumbnail.dart';
import 'sketch.dart';
import 'tip_icon.dart';

Future<LayerBlendMode?> chooseLayerBlend(
  BuildContext context,
  Sketch doc,
  int index,
  LayerThumbnailCache thumbnails,
  LayerBlendMode mode,
  double opacity,
) => Navigator.push(
  context,
  PageRouteBuilder<LayerBlendMode>(
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (_, _, _) => _BlendCanvas(doc, index, thumbnails, mode, opacity),
  ),
);

class _BlendCanvas extends StatefulWidget {
  const _BlendCanvas(this.doc, this.index, this.thumbnails, this.initial, this.opacity);
  final Sketch doc;
  final int index;
  final LayerThumbnailCache thumbnails;
  final LayerBlendMode initial;
  final double opacity;
  @override
  State<_BlendCanvas> createState() => _BlendCanvasState();
}

BlendMode _blend(LayerBlendMode mode) => switch (mode) {
  LayerBlendMode.normal => BlendMode.srcOver,
  LayerBlendMode.add => BlendMode.plus,
  _ => BlendMode.values.byName(mode.name),
};

typedef _Plane = (ui.Image, BlendMode?);

class _BlendCanvasState extends State<_BlendCanvas> {
  late LayerBlendMode current = widget.initial;
  final planes = <_Plane>[];
  late final pages = PageController(initialPage: current.index, viewportFraction: .2);
  bool ready = false;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    prepare();
  }

  // Flatten the fixed backdrop once. Retain the adjusted layer and anything
  // above it separately so the GPU can change the blend without tile reads.
  Future<void> prepare() async {
    final doc = widget.doc, index = widget.index;
    final layers = [
      for (var i = index; i < doc.layerCount; i++)
        if (i == index || doc.isLayerVisible(i)) i,
    ];
    final pixels = math.max(1, 1 + layers.length + doc.previewMediaAbove.length);
    final scale = math.min(
      1.0,
      math.min(
        1024 / math.max(doc.width, doc.height),
        math.sqrt(4000000 / (pixels * doc.width * doc.height)),
      ),
    );
    final w = math.max(1, (doc.width * scale).round()), h = math.max(1, (doc.height * scale).round());
    final clock = Stopwatch()..start();
    Future<void> add(BlendMode? mode, int Function(int, int) sample) async {
      if (!mounted) return;
      final data = Uint8List(w * h * 4);
      var p = 0;
      for (var y = 0; y < h; y++) {
        final sy = ((y + .5) * doc.height / h).floor();
        for (var x = 0; x < w; x++) {
          final c = sample(((x + .5) * doc.width / w).floor(), sy);
          data[p++] = c >> 16;
          data[p++] = c >> 8;
          data[p++] = c;
          data[p++] = c >>> 24;
        }
        if (clock.elapsedMilliseconds >= 6) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted) return;
          clock.reset();
        }
      }
      final image = await decodePreviewPixels(data, w, h);
      if (!mounted) {
        image.dispose();
        return;
      }
      planes.add((image, mode));
    }

    try {
      await add(BlendMode.srcOver, (x, y) => doc.compositePixel(x, y, endLayer: index));
      for (var i = index; i < doc.layerCount && mounted; i++) {
        if (doc.isLayerVisible(i)) {
          final opacity = i == index
              ? widget.opacity * doc.groupOpacity(i)
              : doc.effectiveLayerOpacity(i);
          final appearance = (i, opacity, LayerBlendMode.normal);
          await add(
            i == index ? null : _blend(doc.layerBlendMode(i)),
            (x, y) => doc.compositePixel(
              x,
              y,
              includeBackground: false,
              firstLayer: i,
              endLayer: i + 1,
              appearance: appearance,
            ),
          );
        }
        final media = doc.previewMediaAbove[doc.layerId(i)];
        if (media != null) await add(BlendMode.srcOver, media);
      }
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    pages.dispose();
    for (final plane in planes) {
      plane.$1.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    return Scaffold(
      backgroundColor: canvasDesk,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: failed
                    ? const Text('Preview unavailable')
                    : !ready
                    ? const Text("Preparing preview…")
                    : InteractiveViewer(
                        maxScale: 8,
                        child: Center(
                          child: RotatedBox(
                            quarterTurns: doc.galleryRotationQuarterTurns,
                            child: AspectRatio(
                              aspectRatio: doc.width / doc.height,
                              child: CustomPaint(
                                key: const ValueKey('blend-canvas'),
                                painter: _Composite(planes, current),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: ChromeIsland(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Cancel blend',
                            onPressed: () => Navigator.pop(context),
                            icon: const TipIcon(Icons.close),
                          ),
                          Expanded(
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  current.label,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Apply blend',
                            onPressed: () => Navigator.pop(context, current),
                            icon: const TipIcon(Icons.check, color: canvasAccent),
                          ),
                        ],
                      ),
                      const Divider(height: 1),
                      SizedBox(
                        height: 86,
                        child: PageView.builder(
                          key: const ValueKey('blend-list'),
                          controller: pages,
                          dragStartBehavior: DragStartBehavior.down,
                          physics: const ClampingScrollPhysics(),
                          itemCount: LayerBlendMode.values.length,
                          onPageChanged: (i) => setState(() => current = LayerBlendMode.values[i]),
                          itemBuilder: (_, i) {
                            final value = LayerBlendMode.values[i];
                            final selected = value == current;
                            return Semantics(
                              selected: selected,
                              button: true,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => pages.jumpToPage(i),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
                                  child: Column(
                                    children: [
                                      Container(
                                        height: 52,
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            width: 2,
                                            color: selected ? canvasAccent : Colors.transparent,
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(7),
                                          child: LayerPreviewBackdrop(
                                            background: widget.thumbnails.options.value.background,
                                            canvasColor: Color(doc.effectiveBackground),
                                            child: CustomPaint(
                                              key: ValueKey('blend-preview-${value.name}'),
                                              size: const Size(74, 42),
                                              painter: _BlendSample(
                                                value,
                                                widget.thumbnails.options.value.artworkOnly,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            value.label,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: selected ? canvasAccent : Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Composite extends CustomPainter {
  const _Composite(this.planes, this.mode);
  final List<_Plane> planes;
  final LayerBlendMode mode;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.saveLayer(bounds, Paint());
    for (final (image, blend) in planes) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        bounds,
        Paint()
          ..blendMode = blend ?? _blend(mode)
          ..filterQuality = FilterQuality.none,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Composite old) => old.mode != mode || old.planes != planes;
}

/// A consistent sunset and a contrasting disc show how each blend treats
/// shadows, highlights and colours, even on an empty or single-colour layer.
/// All four draws are local to the swatch and never sample document tiles.
class _BlendSample extends CustomPainter {
  const _BlendSample(this.mode, this.artworkOnly);
  final LayerBlendMode mode;
  final bool artworkOnly;

  static const _sky = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xff6647ac), Color(0xffff8090), Color(0xffffdc8c)],
    stops: [0, .48, .72],
  );
  static const _disc = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xfffff8ba), Color(0xff63e0e0), Color(0xff3764c7)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 44, size.height / 30);
    if (artworkOnly) {
      canvas.translate(-3.4, -2.3);
      canvas.scale(1.155);
    }
    const rect = Rect.fromLTWH(1, 1, 42, 28);
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..shader = _sky.createShader(rect));
    canvas.drawPath(
      Path()
        ..moveTo(0, 18)
        ..lineTo(11, 9)
        ..lineTo(24, 21)
        ..lineTo(37, 14)
        ..lineTo(44, 16)
        ..lineTo(44, 30)
        ..lineTo(0, 30)
        ..close(),
      Paint()..color = const Color(0xff964173),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 24)
        ..lineTo(14, 21)
        ..lineTo(23, 24)
        ..lineTo(44, 12)
        ..lineTo(44, 30)
        ..lineTo(0, 30)
        ..close(),
      Paint()..color = const Color(0xff242049),
    );
    canvas.restore();
    const sun = Rect.fromLTWH(11, 4, 22, 22);
    canvas.drawOval(
      sun,
      Paint()
        ..shader = _disc.createShader(sun)
        ..blendMode = switch (mode) {
          LayerBlendMode.normal => BlendMode.srcOver,
          LayerBlendMode.add => BlendMode.plus,
          _ => BlendMode.values.byName(mode.name),
        },
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BlendSample old) => old.mode != mode || old.artworkOnly != artworkOnly;
}
