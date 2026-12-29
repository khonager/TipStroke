import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:xml/xml_events.dart';

import 'sketch.dart' show Sketch;
import 'vector_art.dart';

/// An immutable, canvas-space SVG layer. History keeps this value, storage
/// keeps its path data, and the compositor gets disposable native-size tiles.
/// No ui.Path, Picture or Image is retained across a save or isolate boundary.
final class VectorSource {
  VectorSource._(this.metadata, this._art, this._coverage, this.bounds);

  static const maxLength = 4000000;
  final String metadata;
  final VectorFrame _art;
  final List<Rect> _coverage;
  final Rect bounds;
  Size get size => _art.size;

  VectorFrame frame() => _art.copy();
  void paint(Canvas canvas) => _art.paint(canvas);

  factory VectorSource.importSvg(String svg, Size canvas) {
    _canvas(canvas);
    return VectorSource.fromFrame(_parse(svg, fit: canvas));
  }

  factory VectorSource.fromFrame(VectorFrame frame) {
    _canvas(frame.size);
    // VectorMark.svg writes opaque hex. Never silently discard an alpha
    // channel or write a source too complex for the reader to reopen.
    if (frame.marks.length > 2000 ||
        frame.marks.fold<int>(0, (n, m) => n + m.points.length) > 100000) {
      throw const FormatException('Too many SVG objects or points.');
    }
    for (final m in frame.marks) {
      if ((m.fill?.a ?? 1) != 1 || (m.stroke?.a ?? 1) != 1) {
        throw const FormatException('Use solid SVG colors and layer opacity.');
      }
    }
    // Parse the saved representation before publishing any proof. This also
    // gives the layer its own frame, independent of subsequent editor changes.
    final source = frame.svg();
    return _decode(source);
  }

  static VectorSource? read(Object? metadata) {
    if (metadata == null) return null;
    if (metadata is! String) throw const FormatException('Invalid SVG layer.');
    return _decode(metadata);
  }

  static VectorSource _decode(String source) {
    final art = _parse(source);
    _canvas(art.size);
    if (art.marks.isEmpty ||
        art.marks.length > 2000 ||
        !_canonical(art, source)) {
      throw const FormatException('Invalid or empty SVG layer.');
    }
    final coverage = <Rect>[];
    Rect? bounds;
    for (final m in art.marks) {
      if (m.fill == null && (m.stroke == null || m.width == 0)) continue;
      // The convex hull of the control points contains the entire curve.
      // This also works when loading metadata off the UI isolate.
      var box = Rect.fromPoints(m.points.first, m.points.first);
      for (final p in m.points) {
        box = box.expandToInclude(Rect.fromPoints(p, p));
      }
      if (m.stroke != null) box = box.inflate(m.width / 2);
      if (box.isEmpty) continue;
      coverage.add(box.inflate(1));
      bounds = bounds?.expandToInclude(box) ?? box;
    }
    if (bounds == null) throw const FormatException('No visible SVG shapes.');
    return VectorSource._(source, art, coverage, bounds);
  }

  // path_parsing accumulates the fractional digits by multiplication. That
  // can round the last bit differently than Dart's double.toString inverse.
  // Only for our own M/L/C/Z representation, recover the exact coordinates
  // after the normal parser has validated the commands, counts and limits.
  static bool _canonical(VectorFrame art, String source) {
    if (art.svg() == source) return true;
    final paths = RegExp(r'<path d="([^"]+)"').allMatches(source).iterator;
    final number = RegExp(r'-?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?');
    for (final m in art.marks) {
      if (!paths.moveNext()) return false;
      final digits = number.allMatches(paths.current[1]!).iterator;
      double next() {
        if (!digits.moveNext())
          throw const FormatException('Missing SVG point.');
        return double.parse(digits.current[0]!);
      }

      for (var i = 0; i < m.points.length; i++) {
        final p = Offset(next(), next());
        if (!p.isFinite || p.distance > 1e7) return false;
        m.points[i] = p;
      }
    }
    return art.svg() == source;
  }

  static void _canvas(Size size) {
    if (!size.isFinite ||
        size.isEmpty ||
        size.longestSide > Sketch.maxDimension ||
        size.width != size.width.round() ||
        size.height != size.height.round()) {
      throw const FormatException('Invalid SVG canvas size.');
    }
  }

  static VectorFrame _parse(String svg, {Size? fit}) {
    if (svg.length > maxLength || svg.contains('<!')) {
      throw const FormatException('Use a simple SVG without embedded content.');
    }
    try {
      if (fit != null) _checkImport(svg);
      return VectorFrame.parse(svg, fit: fit);
    } on FormatException {
      rethrow;
    } on Exception {
      throw const FormatException('Could not read SVG geometry.');
    } on StateError {
      throw const FormatException('Invalid SVG path.');
    } on RangeError {
      throw const FormatException('Invalid SVG path.');
    }
  }

  // VectorFrame.parse owns the shape, path and paint grammar. Reject options
  // it would otherwise ignore instead of importing visibly different artwork.
  static void _checkImport(String svg) {
    final parents = <String>[];
    for (final e in parseEvents(svg)) {
      if (e is XmlEndElementEvent) parents.removeLast();
      if (e is XmlProcessingEvent) {
        throw const FormatException('Remove SVG processing instructions.');
      }
      if (e is! XmlStartElementEvent) continue;
      if (parents.length > 32 ||
          (parents.isNotEmpty &&
              (e.name == 'svg' ||
                  (parents.last != 'svg' && parents.last != 'g'))) ||
          e.name == 'script' ||
          e.name == 'style') {
        throw const FormatException('Use a single, static SVG.');
      }
      if (!e.isSelfClosing) parents.add(e.name);
      for (final a in e.attributes) {
        final key = a.name;
        if (key == 'id' ||
            key == 'xmlns' ||
            key.startsWith('xmlns:') ||
            key.startsWith('aria-') ||
            key.startsWith('data-'))
          continue;
        final supported = switch (key) {
          'stroke' || 'fill' || 'stroke-width' => true,
          'fill-rule' =>
            a.value == 'nonzero' ||
                (a.value == 'evenodd' && e.name != 'g' && e.name != 'svg'),
          'stroke-linecap' || 'stroke-linejoin' => a.value == 'round',
          'preserveAspectRatio' =>
            a.value == 'xMidYMid meet' || a.value == 'xMidYMid',
          'viewBox' => e.name == 'svg',
          'width' || 'height' => e.name == 'svg' || e.name == 'rect',
          'rx' || 'ry' => e.name == 'rect' || e.name == 'ellipse',
          'x' || 'y' => e.name == 'rect',
          'r' => e.name == 'circle',
          'cx' || 'cy' => e.name == 'ellipse' || e.name == 'circle',
          'x1' || 'x2' || 'y1' || 'y2' => e.name == 'line',
          'd' => e.name == 'path',
          'points' => e.name == 'polyline' || e.name == 'polygon',
          _ => false,
        };
        if (!supported)
          throw FormatException('Unsupported SVG attribute: $key.');
      }
    }
  }

  /// Apply a similarity transform to every point, including cubic handles.
  /// Keep off-page geometry so that moving a layer back reveals the source.
  VectorSource transformed(
    Offset Function(Offset) point,
    double strokeScale,
    Size canvas,
  ) {
    if (!strokeScale.isFinite || strokeScale <= 0) {
      throw const FormatException('Invalid SVG scale.');
    }
    final next = frame();
    for (final mark in next.marks) {
      for (var i = 0; i < mark.points.length; i++) {
        mark.points[i] = point(mark.points[i]);
      }
      mark.width *= strokeScale;
    }
    return VectorSource.fromFrame(VectorFrame(canvas, next.marks));
  }

  /// Row-major tile keys relative to the current canvas, like LetterProof.
  /// Record the paths once and replay into bounded images with an AA gutter.
  /// A sparse layer pays for occupied tiles only, even on an 8K canvas.
  Future<Map<int, Uint32List>> rasterize({required int maxTiles}) async {
    const side = Sketch.tileSize, band = side * 4, span = side * 8;
    final width = size.width.toInt(), height = size.height.toInt();
    final columns = (width + side - 1) ~/ side;
    final clipped = bounds.inflate(1).intersect(Offset.zero & size);
    final tiles = <int, Uint32List>{};
    if (clipped.isEmpty) return tiles;
    final recorder = PictureRecorder();
    paint(Canvas(recorder));
    final paths = recorder.endRecording();
    try {
      for (var y = clipped.top.floor(); y < clipped.bottom; y += band) {
        final bottom = math.min(y + band, clipped.bottom.ceil());
        for (var x = clipped.left.floor(); x < clipped.right; x += span) {
          final right = math.min(x + span, clipped.right.ceil());
          final block = Rect.fromLTRB(
            x.toDouble(),
            y.toDouble(),
            right.toDouble(),
            bottom.toDouble(),
          );
          if (!_coverage.any(block.overlaps)) continue;
          final x0 = math.max(0, x - 2), y0 = math.max(0, y - 2);
          final w = math.min(width, right + 2) - x0;
          final h = math.min(height, bottom + 2) - y0;
          final part = PictureRecorder();
          Canvas(part)
            ..translate(-x0.toDouble(), -y0.toDouble())
            ..drawPicture(paths);
          final picture = part.endRecording();
          final ByteData? raw;
          try {
            final image = await picture.toImage(w, h);
            try {
              raw = await image.toByteData(
                format: ImageByteFormat.rawStraightRgba,
              );
            } finally {
              image.dispose();
            }
          } finally {
            picture.dispose();
          }
          if (raw == null) throw const FormatException('Could not render SVG.');
          for (var py = y; py < bottom; py++) {
            final row = py ~/ side * columns;
            var offset = ((py - y0) * w + x - x0) * 4;
            for (var px = x; px < right; px++, offset += 4) {
              final rgba = raw.getUint32(offset);
              if ((rgba & 255) == 0) continue;
              final key = row + px ~/ side;
              var tile = tiles[key];
              if (tile == null) {
                if (tiles.length >= maxTiles) {
                  throw const FormatException(
                    'Not enough layer memory for this SVG.',
                  );
                }
                tiles[key] = tile = Uint32List(Sketch.tilePixels);
              }
              tile[py % side * side + px % side] = (rgba >>> 8) | (rgba << 24);
            }
          }
        }
      }
    } finally {
      paths.dispose();
    }
    return tiles;
  }
}
