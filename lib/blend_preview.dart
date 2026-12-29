import 'paper_preview.dart';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show VoidCallback;

import 'gallery_resample.dart' show PreviewWork;
import 'sketch.dart';
import 'tile_overview.dart';

typedef BlendVisibility = void Function(BlendPreview? preview, bool adjusting);

/// The wheel owns these display-only textures for exactly one draft. No
/// selected mode is baked into a texture, so completion can never reinstall
/// an old choice after the finger reverses or another drag starts.
class BlendPreview {
  BlendPreview(this.doc, this.layer, this.opacity, this.initial, this.redraw);

  final Sketch doc;
  final int layer;
  final double opacity;
  final VoidCallback redraw;
  final LayerBlendMode initial;
  late LayerBlendMode mode = initial;

  final _work = PreviewWork();
  final _planes =
      <({int layer, ui.Image image, double opacity, LayerBlendMode mode})>[];
  ui.Rect _bounds = ui.Rect.zero;
  bool _cached = false;
  bool _ready = false;

  void select(LayerBlendMode value) {
    if (mode == value) return;
    mode = value;
    if (!_cached) doc.previewLayerAppearance(layer, opacity, mode);
    if (!_cached || _ready) redraw();
  }

  // A single tile is cheap to render exactly. Live video, onion skinning
  // and temporary poses must continue to follow the editor's compositor.
  void prepare(ui.Rect visible, int step) {
    if (!doc.canCacheBlendPreview || visible.isEmpty) return;
    final region = visible.intersect(ui.Offset.zero & doc.documentSize);
    if (region.isEmpty) return;
    _cached = true;
    unawaited(_build(region, step));
  }

  Future<ui.Image> _decode(Uint8List bytes, int width, int height) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.bgra8888,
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

  Future<void> _build(ui.Rect region, int step) async {
    const edge = Sketch.tileSize;
    final x0 = (region.left / edge).floor(), y0 = (region.top / edge).floor();
    final cols = (region.right / edge).ceil() - x0;
    final rows = (region.bottom / edge).ceil() - y0;
    _bounds = ui.Rect.fromLTWH(
      (x0 * edge).toDouble(),
      (y0 * edge).toDouble(),
      (cols * edge).toDouble(),
      (rows * edge).toDouble(),
    );
    final layers = [
      for (var i = 0; i < doc.layerCount; i++)
        if (doc.isLayerShown(i) && doc.layerPhoto(i)?.coverageOnly != true) i,
    ];
    // Cap all retained textures together at 16 MiB. Use the canvas's box
    // filter so a fine mark doesn't disappear between sample coordinates.
    bool tooLarge(int side) =>
        cols * rows * layers.length * side * side > 4194304 ||
        cols * side > 4096 ||
        rows * side > 4096;
    while (tooLarge(edge ~/ step)) {
      if (step == edge) return discardCache();
      step *= 2;
    }
    final side = edge ~/ step, width = cols * side, height = rows * side;
    // Queue uploads without waiting for each decode to finish before
    // sampling the next layer. The memory bound includes all queued images.
    final uploads = <Future<void>>[];
    Future<void> upload(int i, Uint8List plane) async {
      try {
        final image = await _decode(plane, width, height);
        if (_work.cancelled) {
          image.dispose();
          return;
        }
        _planes.add((
          layer: i,
          image: image,
          opacity: i == layer
              ? opacity * doc.groupOpacity(i)
              : doc.effectiveLayerOpacity(i),
          mode: doc.layerBlendMode(i),
        ));
      } catch (_) {
        if (!_work.cancelled) discardCache();
      }
    }

    final clock = Stopwatch()..start();
    try {
      for (final i in layers) {
        Uint8List? plane;
        for (var y = 0; y < rows; y++) {
          for (var x = 0; x < cols; x++) {
            if (clock.elapsedMicroseconds > 2000) {
              if (!await _work.pause()) return;
              clock.reset();
            }
            final tile = doc.blendSourceTile(
              i,
              (y + y0) * doc.columns + x + x0,
            );
            if (tile == null) continue;
            plane ??= Uint8List(width * height * 4);
            final bytes = tileBgra(tile, edge, step);
            for (var row = 0; row < side; row++) {
              final start = ((y * side + row) * width + x * side) * 4;
              plane.setRange(start, start + side * 4, bytes, row * side * 4);
            }
          }
        }
        if (plane != null) uploads.add(upload(i, plane));
      }
      await Future.wait(uploads);
      if (_work.cancelled) return;
      _planes.sort((a, b) => a.layer.compareTo(b.layer));
      _ready = true;
    } catch (_) {
      if (!_work.cancelled) discardCache();
      return;
    }
    if (mode != initial) redraw();
  }

  // Resizing can expose a region outside the captured tiles. Keep the draft
  // live through the regular compositor if the cache is no longer usable.
  void discardCache() {
    if (!_cached) return;
    dispose();
    _cached = false;
    if (mode != initial) doc.previewLayerAppearance(layer, opacity, mode);
    redraw();
  }

  bool paint(ui.Canvas canvas) {
    if (!_ready || _work.cancelled || mode == initial) return false;
    // Isolate transparent paper from the desk and from any previous frame.
    canvas.saveLayer(_bounds, ui.Paint()..blendMode = ui.BlendMode.src);
    paintPaper(canvas, _bounds, doc.displaySurface, ui.Color(doc.displayBackground));
    final paint = ui.Paint()
      ..isAntiAlias = false
      ..filterQuality =
          _planes.isNotEmpty && _planes.first.image.width < _bounds.width
          ? ui.FilterQuality.low
          : ui.FilterQuality.none;
    for (final plane in _planes) {
      final blend = plane.layer == layer ? mode : plane.mode;
      paint
        ..color = const ui.Color(0xffffffff).withValues(alpha: plane.opacity)
        ..blendMode = switch (blend) {
          LayerBlendMode.normal => ui.BlendMode.srcOver,
          LayerBlendMode.add => ui.BlendMode.plus,
          _ => ui.BlendMode.values.byName(blend.name),
        };
      final image = plane.image;
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        _bounds,
        paint,
      );
    }
    canvas.restore();
    return true;
  }

  void dispose() {
    _work.cancel();
    for (final plane in _planes) {
      plane.image.dispose();
    }
    _planes.clear();
  }
}
