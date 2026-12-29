part of 'sketch.dart';

/// An editor-only cutout. The actual cel stays untouched until Apply, so
/// saving, cancelling and retaking never capture a partially moved drawing.
class MotionSelection {
  MotionSelection._(this.doc, this.layer, this.frame, this.region, this.pixels)
    : size = doc.documentSize,
      originals = {
        for (final key in pixels.picked.keys)
          key: CelTiles.identityOf(layer.existingTiles, key),
      };

  final Sketch doc;
  final _Layer layer;
  final String frame;
  final PixelSelection region;
  final _SelectionPixels pixels;
  final Size size;
  final Map<int, Object?> originals;
  Image? _image;

  bool get current {
    final cel = layer.cels[frame];
    return cel != null &&
        doc._layers[doc.activeLayer] == layer &&
        doc.selectedLayerCount == 1 &&
        doc.documentSize == size &&
        doc._layers.contains(layer) &&
        !layer.locked &&
        !layer.alphaLocked &&
        layer.shown &&
        layer.backgroundTiles == null &&
        layer.photo == null &&
        originals.entries.every(
          (e) => identical(CelTiles.identityOf(cel, e.key), e.value),
        );
  }

  void _invalidate() {
    for (final key in pixels.picked.keys) {
      doc._touch(key, appearanceOnly: true);
    }
  }

  void dispose() {
    _image?.dispose();
    _image = null;
    _invalidate();
  }

  void _prepare(VoidCallback? onReady) {
    final area = region.bounds;
    final scale = math.min(1.0, 768 / math.max(area.width, area.height));
    final w = (area.width * scale).ceil(), h = (area.height * scale).ceil();
    final bytes = Uint8List(w * h * 4);
    const side = Sketch.tileSize;
    for (var y = 0; y < h; y++) {
      final sy = (area.top + (y + .5) * area.height / h).floor();
      for (var x = 0; x < w; x++) {
        final sx = (area.left + (x + .5) * area.width / w).floor();
        final tile = pixels.picked[sy ~/ side * Sketch._stride + sx ~/ side];
        if (tile == null) continue;
        final color = tile[sy % side * side + sx % side];
        final i = (y * w + x) * 4, a = color >>> 24;
        bytes[i] = (((color >> 16) & 255) * a + 127) ~/ 255;
        bytes[i + 1] = (((color >> 8) & 255) * a + 127) ~/ 255;
        bytes[i + 2] = ((color & 255) * a + 127) ~/ 255;
        bytes[i + 3] = a;
      }
    }
    decodeImageFromPixels(bytes, w, h, PixelFormat.rgba8888, (image) {
      if (doc.guides.subject != this) {
        image.dispose();
        return;
      }
      _image = image;
      _invalidate();
      doc.guides._refresh();
      onReady?.call();
    });
  }

  // Starting inside the object keeps the grab point under the pen. A path
  // drawn elsewhere instead places the object's center on that path.
  int sampleTime(GuideTake take, int time, List<int> times) {
    // Fit a freehand move to both endpoint poses. Reference video must keep
    // absolute synchronization with the footage instead.
    if (doc.videoEdit != null || times.length < 2) return time;
    final span = times.last - times.first;
    return take.at +
        (time - times.first).clamp(0, span) * (take.length - 1) ~/ span;
  }

  Offset _offset(GuideTake take, int time) {
    final first = take.samples.first.point;
    final anchor = region.contains(first.dx.floor(), first.dy.floor())
        ? first
        : region.bounds.center;
    final delta = (take.position(time) ?? anchor) - anchor;
    return Offset(delta.dx.roundToDouble(), delta.dy.roundToDouble());
  }

  void _paint(Canvas canvas, GuideTake? take, int time) {
    final image = _image;
    if (image == null) return;
    final delta = take == null ? Offset.zero : _offset(take, time);
    final pose = doc.guides.gesture?.pose;
    canvas.save();
    if (pose != null) {
      final center = pose.center + pose.offset;
      canvas.translate(center.dx, center.dy);
      canvas.rotate(pose.degrees * math.pi / 180);
      canvas.scale(pose.scaleX, pose.scaleY);
      canvas.translate(-pose.center.dx, -pose.center.dy);
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      region.bounds.shift(delta),
      Paint()..color = Color(0xffffffff).withValues(alpha: layer.strength),
    );
    canvas.restore();
  }

  // Translate sparse rows directly, without resampling the previous drawing.
  Map<int, Uint32List> _translate(Offset delta) {
    final out = <int, Uint32List>{};
    const side = Sketch.tileSize;
    for (final e in pixels.picked.entries) {
      final ox = e.key % Sketch._stride * side + delta.dx.toInt();
      final oy = e.key ~/ Sketch._stride * side + delta.dy.toInt();
      final left = math.max(0, -ox), right = math.min(side, doc.width - ox);
      for (var y = math.max(0, -oy); y < math.min(side, doc.height - oy); y++) {
        final dy = oy + y;
        for (var x = left; x < right; x++) {
          final color = e.value[y * side + x];
          if (color == 0) continue;
          final dx = ox + x;
          final key = dy ~/ side * Sketch._stride + dx ~/ side;
          (out[key] ??= Uint32List(
            Sketch.tilePixels,
          ))[dy % side * side + dx % side] = color;
        }
      }
    }
    return out;
  }

  Future<bool> apply(GuideTake take, int rate) async {
    bool valid() =>
        doc.guides.subject == this &&
        current &&
        doc.guides.takes.contains(take) &&
        doc.layerCount < Sketch.maxLayers;
    if (!valid()) return false;
    final revision = doc.artworkRevision;
    final times = doc.guideDrawingTimes(take, rate);
    if (times.isEmpty || times.length > 10000) return false;
    final cels = <int, Map<int, Uint32List>>{};
    final budget = AnimationCelBudget();
    final clock = Stopwatch()..start();
    Offset? prior;
    var bytes = 0;
    for (final time in times) {
      final delta = _offset(take, sampleTime(take, time, times));
      if (prior == delta) {
        cels[time] = CelTiles.snapshotOf(cels.values.last);
      } else {
        final cel = await budget.retain(_translate(delta));
        bytes += cel is CelTiles
            ? cel.retainedData.fold<int>(0, (n, data) => n + data.lengthInBytes)
            : cel.length * Sketch.tilePixels * 4;
        if (bytes > 96 * 1024 * 1024) return false;
        cels[time] = cel;
      }
      prior = delta;
      if (clock.elapsedMilliseconds >= 6) {
        await Future<void>.delayed(Duration.zero);
        clock.reset();
      }
      if (doc.guides.subject != this || revision != doc.artworkRevision)
        return false;
    }
    if (!valid() || cels.values.every((cel) => cel.isEmpty)) return false;
    return doc._makeGuideFrames(take, rate, subject: this, motion: cels);
  }
}

extension MotionSelectionCapture on Sketch {
  bool get canAnimateSelection =>
      canTransformSelection() &&
      !hasFloatingMove &&
      selectedLayerCount == 1 &&
      layerCount < Sketch.maxLayers &&
      _layers[_active].backgroundTiles == null &&
      _layers[_active].clipSourceId == null &&
      _layers[_active].filter == null &&
      _layers[_active].colorize == null;

  bool captureMotionSelection({VoidCallback? onReady}) {
    if (!canAnimateSelection) return false;
    final layer = _layers[_active];
    final pixels = _partitionSelection(layer, copy: true, remove: true);
    if (pixels.picked.isEmpty) return false;
    guides.clearSubject();
    final subject = MotionSelection._(
      this,
      layer,
      frameId(selectedFrame),
      region!,
      pixels,
    );
    guides.subject = subject;
    subject._prepare(onReady);
    return true;
  }
}
