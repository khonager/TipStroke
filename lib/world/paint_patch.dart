import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../brush_catalog.dart';
import '../ink_mode.dart';
import '../sketch.dart';

/// Experimental replay of one complete native-density contact on a single,
/// unlocked paint layer. The caller supplies pre-contact straight ARGB from
/// that layer, including transparent pixels outside earlier artwork.
final class WorldStroke {
  WorldStroke({
    required LibraryBrush brush,
    required List<RevealPoint> samples,
    required this.seed,
    required this.color,
    required this.width,
    double? opacity,
  }) : samples = List.unmodifiable(samples),
       opacity = opacity ?? brush.opacity,
       _recipe = jsonEncode(brush.package()) {
    if (samples.isEmpty ||
        !width.isFinite ||
        width <= 0 ||
        !this.opacity.isFinite ||
        this.opacity < 0 ||
        this.opacity > 1) {
      throw ArgumentError('Invalid world stroke.');
    }
    for (final p in samples) {
      if (!p.point.isFinite ||
          !p.pressure.isFinite ||
          !p.tilt.isFinite ||
          !p.direction.isFinite ||
          !p.speed.isFinite ||
          p.speed < 0) {
        throw ArgumentError('Invalid world sample.');
      }
    }
  }

  final List<RevealPoint> samples;
  final int seed, color;
  final double width, opacity;
  final String _recipe;

  /// Return a detached tip. Neither editing the preset nor painting a patch
  /// may mutate the replay record or another contact.
  LibraryBrush get brush => LibraryBrush.fromPackage(jsonDecode(_recipe));

  static const _side = Sketch.tileSize;
  // Allow one 16 MiB plane each for base, writable ink and compact result.
  // An oversized stroke stays available to a different renderer unchanged.
  static const scratchTiles = 256;

  late final Rect bounds = _footprint(brush);

  Rect _footprint(LibraryBrush tip) {
    final d = tip.dynamics;
    if (tip.style != TipStyle.stamp ||
        !tip.usesStamps ||
        tip.pencil ||
        tip.secondary != null ||
        tip.plume != null ||
        tip.finish != null ||
        tip.evenPaint ||
        d == null) {
      throw UnsupportedError('This brush requires the full document renderer.');
    }
    // Every stamp centre interpolates a pair of samples. Bound the largest
    // possible offset and radius independently of the seed or stamp count.
    // Pressure, taper and size jitter only reduce the size of these stamps.
    final offset =
        width *
        (d.value('scatter') +
            (d.value('lateralJitter') + d.value('linearJitter')) / 2);
    final radius = math.max(
      .75,
      width * (1 + d.value('speedGrowth')) * (1 + tip.tiltSize) / 2,
    );
    final square =
        tip.shape == 'SQUARE' || tip.shape == 'IMAGE' || tip.inkRounding < 1;
    final pad =
        offset +
        radius * (square ? math.sqrt(1 + tip.aspect * tip.aspect) : 1) +
        2;
    var region = Rect.fromPoints(samples.first.point, samples.first.point);
    for (final p in samples.skip(1)) {
      region = region.expandToInclude(Rect.fromPoints(p.point, p.point));
    }
    final r = region.inflate(pad);
    if (!r.isFinite ||
        [r.left, r.top, r.right, r.bottom].any((v) => v.abs() >= 1 << 52)) {
      throw UnsupportedError('World stroke exceeds exact scratch coordinates.');
    }
    // Match the native tile boundaries even for negative world coordinates.
    // The paint reservoir must see all preceding dabs, including blank paper.
    final x = (r.left / _side).floor(), y = (r.top / _side).floor();
    final cols = (r.right / _side).ceil() - x;
    final rows = (r.bottom / _side).ceil() - y;
    return Rect.fromLTWH(
      x * _side.toDouble(),
      y * _side.toDouble(),
      cols * _side.toDouble(),
      rows * _side.toDouble(),
    );
  }

  /// Footprints can span the world. Only the original, contiguous native
  /// scratch API requires all their cells to fit simultaneously.
  bool get fitsPatch =>
      bounds.width <= Sketch.maxDimension &&
      bounds.height <= Sketch.maxDimension &&
      (bounds.width ~/ _side) * (bounds.height ~/ _side) <= scratchTiles;

  void _checkPatch() {
    if (!fitsPatch) {
      throw UnsupportedError('World stroke exceeds the scratch tile budget.');
    }
  }

  /// [base] and the returned changed cells are addressed relative to
  /// [bounds] in row-major order. Sketch owns copy-on-write for this stroke.
  Map<int, Uint32List> nativeTiles(Map<int, Uint32List> base) {
    final doc = _draw(base);
    final out = <int, Uint32List>{};
    for (int i = 0; i < doc.tileCount; i++) {
      final tile = doc.rawPaintTile(i, 0);
      if (!identical(tile, base[i]) && tile != null) out[i] = tile;
    }
    return out;
  }

  Sketch _draw(Map<int, Uint32List> base) {
    _checkPatch();
    final area = bounds;
    final doc =
        Sketch.forTipPreview(
            width: area.width.toInt(),
            height: area.height.toInt(),
            documentPixelsPerSample: 1,
            documentOrigin: area.topLeft,
          )
          ..inkMode = InkMode.baseline
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = width
          ..tipOpacity = opacity
          ..color = color;
    doc.tips.useScreenSize = false;
    doc.addImportedTiles(0, base);
    final p = samples.first;
    doc
      ..strokeSpeed = p.speed
      ..start(
        p.point - area.topLeft,
        p.pressure,
        p.tilt,
        p.direction,
        colorSeed: seed,
      );
    for (final q in samples.skip(1)) {
      doc
        ..strokeSpeed = q.speed
        ..extend(q.point - area.topLeft, q.pressure, q.tilt, q.direction);
    }
    doc.finish();

    return doc;
  }

  /// Run away from pointer handlers. This uses the normal ordered stamp loop
  /// once per stroke. Output chunks must sample the result, not restart the
  /// wet reservoir per chunk. Re-bake later contacts when their backdrop changes.
  WorldPaintPatch bake({required int Function(int x, int y) backdrop}) {
    final area = bounds;
    final ox = area.left.toInt(), oy = area.top.toInt();
    _checkPatch();
    final cols = area.width ~/ _side, rows = area.height ~/ _side;
    final base = <int, Uint32List>{};
    for (int i = 0; i < cols * rows; i++) {
      final x0 = ox + i % cols * _side, y0 = oy + i ~/ cols * _side;
      Uint32List? tile;
      for (int y = 0; y < _side; y++) {
        for (int x = 0; x < _side; x++) {
          final argb = backdrop(x0 + x, y0 + y);
          if (argb != 0) {
            (tile ??= Uint32List(Sketch.tilePixels))[y * _side + x] = argb;
          }
        }
      }
      if (tile != null) base[i] = tile;
    }
    final doc = _draw(base);

    // Sketch replaces painted tiles on write. Compare only those to find
    // the exact extent of this contact and release the scratch document.
    var l = doc.width, t = doc.height, r = 0, b = 0;
    for (int i = 0; i < doc.tileCount; i++) {
      final before = base[i], after = doc.rawPaintTile(i, 0);
      if (identical(before, after)) continue;
      final x0 = i % doc.columns * _side, y0 = i ~/ doc.columns * _side;
      for (int k = 0; k < Sketch.tilePixels; k++) {
        if ((before?[k] ?? 0) == (after?[k] ?? 0)) continue;
        final x = x0 + k % _side, y = y0 + k ~/ _side;
        l = math.min(l, x);
        t = math.min(t, y);
        r = math.max(r, x + 1);
        b = math.max(b, y + 1);
      }
    }
    if (r <= l || b <= t) return WorldPaintPatch._(Rect.zero, Uint32List(0));
    final pixels = Uint32List((r - l) * (b - t));
    for (int y = t; y < b; y++) {
      for (int x = l; x < r;) {
        final i = y ~/ _side * doc.columns + x ~/ _side;
        final tile = doc.rawPaintTile(i, 0);
        final n = math.min(r - x, _side - x % _side);
        if (tile != null) {
          final dest = (y - t) * (r - l) + x - l;
          pixels.setRange(dest, dest + n, tile, y % _side * _side + x % _side);
        }
        x += n;
      }
    }
    return WorldPaintPatch._(
      Rect.fromLTRB(l + area.left, t + area.top, r + area.left, b + area.top),
      pixels,
    );
  }
}

/// Replace the layer inside [bounds] verbatim, including any gaps in the mark.
/// Applying source-over here would mix the backdrop twice.
final class WorldPaintPatch {
  WorldPaintPatch._(this.bounds, this._argb);
  final Rect bounds;
  final Uint32List _argb;
  int get byteLength => _argb.lengthInBytes;

  int pixel(int x, int y) {
    if (x < bounds.left ||
        y < bounds.top ||
        x >= bounds.right ||
        y >= bounds.bottom) {
      return 0;
    }
    return _argb[(y - bounds.top.toInt()) * bounds.width.toInt() +
        x -
        bounds.left.toInt()];
  }
}
