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
  VectorSource._(
    this.metadata,
    this._art,
    this._coverage,
    this.bounds, [
    this._prefix,
  ]);
  final Object _token = Object();
  final Object? _prefix;
  bool isPrefixOf(VectorSource next) => identical(next._prefix, _token);
  Rect get lastCoverage => _coverage.last;

  VectorSource append(VectorMark mark) {
    if (length >= 2000 ||
        _art.marks.fold<int>(
              mark.points.length,
              (n, m) => n + m.points.length,
            ) >
            100000) {
      throw const FormatException('Too many SVG objects or points.');
    }
    // Validate only the new path. Reuse the immutable geometry of every
    // earlier path without holding a reference to the previous source.
    final part = VectorSource.fromFrame(VectorFrame(size, [mark]));
    final xml =
        metadata.substring(0, metadata.length - 6) +
        part._art.content +
        '</svg>';
    if (xml.length > maxLength)
      throw const FormatException('SVG layer is too large.');
    return VectorSource._(
      xml,
      VectorFrame(size, [..._art.marks, ...part._art.marks]),
      [..._coverage, ...part._coverage],
      isEmpty ? part.bounds : bounds.expandToInclude(part.bounds),
      _token,
    );
  }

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
    final art = _parse(svg, fit: canvas);
    if (art.marks.isEmpty)
      throw const FormatException('No visible paths in this SVG.');
    return VectorSource.fromFrame(art);
  }

  factory VectorSource.blank(Size canvas) =>
      VectorSource.fromFrame(VectorFrame(canvas));

  bool get isEmpty => _art.marks.isEmpty;
  int get length => _art.marks.length;
  VectorMark mark(int index) => _art.marks[index].copy();

  factory VectorSource.fromFrame(VectorFrame frame) {
    _canvas(frame.size);
    // Never write a source too complex for the reader to reopen.
    if (frame.marks.length > 2000 ||
        frame.marks.fold<int>(0, (n, m) => n + m.points.length) > 100000) {
      throw const FormatException('Too many SVG objects or points.');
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
    if (art.marks.isEmpty && source == art.svg()) {
      return VectorSource._(source, art, const [], Rect.zero);
    }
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
          'stroke-opacity' || 'fill-opacity' => e.name == 'path',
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
  Future<Map<int, Uint32List>> rasterize({
    required int maxTiles,
    Rect? dirty,
  }) async {
    if (isEmpty) return {};
    const side = Sketch.tileSize, band = side * 4, span = side * 4;
    final width = size.width.toInt(), height = size.height.toInt();
    final columns = (width + side - 1) ~/ side;
    var clipped = bounds.inflate(1).intersect(Offset.zero & size);
    if (dirty != null) {
      // Always regenerate full boundary tiles, including the older paths
      // outside the new stroke. Reuse all tiles outside this rectangle.
      clipped = clipped.intersect(
        Rect.fromLTRB(
          (dirty.left / side).floor() * side.toDouble(),
          (dirty.top / side).floor() * side.toDouble(),
          (dirty.right / side).ceil() * side.toDouble(),
          (dirty.bottom / side).ceil() * side.toDouble(),
        ),
      );
    }
    final tiles = <int, Uint32List>{};
    if (clipped.isEmpty) return tiles;
    final recorder = PictureRecorder();
    paint(Canvas(recorder));
    final paths = recorder.endRecording();
    try {
      // Anchor the projection grid to the page. Changing a Picture's origin
      // or the clipping edges can change antialiasing of older curves.
      final firstRow = clipped.top.floor() ~/ band * band;
      final firstCol = clipped.left.floor() ~/ span * span;
      for (var y = firstRow; y < clipped.bottom; y += band) {
        final bottom = math.min(y + band, height);
        for (var x = firstCol; x < clipped.right; x += span) {
          final right = math.min(x + span, width);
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
          // Publish only the requested whole tiles even though their
          // projection uses a fixed block and its surrounding AA gutter.
          final fromX = math.max(x, clipped.left.floor());
          final toX = math.min(right, clipped.right.ceil());
          final toY = math.min(bottom, clipped.bottom.ceil());
          for (var py = math.max(y, clipped.top.floor()); py < toY; py++) {
            final row = py ~/ side * columns;
            var offset = ((py - y0) * w + fromX - x0) * 4;
            for (var px = fromX; px < toX; px++, offset += 4) {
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
