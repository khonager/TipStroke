import 'dart:math' as math;
import 'dart:ui';
import 'warp_mesh.dart';
export 'warp_mesh.dart';

enum SelectionShape {
  rectangle('Rectangle'),
  freehand('Freehand'),
  ellipse('Ellipse'),
  polygon('Polygon'),
  wand('Magic wand');

  const SelectionShape(this.label);
  final String label;
}

enum SelectionOperation {
  replace('Replace'),
  add('Add'),
  subtract('Subtract'),
  intersect('Intersect');

  const SelectionOperation(this.label);
  final String label;
}

class PixelSelection {
  // Preserve disconnected areas and holes under a move or deformation.
  static PixelSelection coverage(List<Rect> rectangles) => _CoverageSelection([
    for (final r in rectangles)
      [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft],
  ]);
  PixelSelection.rectangle(Rect bounds) : this._(bounds, null);
  PixelSelection._(
    this.bounds,
    this.vertices, {
    this.first,
    this.second,
    this.operation,
  });
  final PixelSelection? first, second;
  final SelectionOperation? operation;
  static final _paths = Expando<Path>();

  final Rect bounds;
  final List<Offset>? vertices;
  final _rows = <int, List<double>>{};

  static PixelSelection? polygon(List<Offset> points, Rect canvas) {
    if (points.length < 3) return null;
    var area = 0.0;
    for (int i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    // Self-intersecting contours can still contain pixels, so check bounds separately.
    final bounds = extent(points).intersect(canvas);
    if (bounds.isEmpty || (points.length == 3 && area.abs() < .01)) return null;
    return PixelSelection._(
      Rect.fromLTRB(
        bounds.left.floorToDouble(),
        bounds.top.floorToDouble(),
        bounds.right.ceilToDouble(),
        bounds.bottom.ceilToDouble(),
      ),
      List.unmodifiable(points),
    );
  }

  static PixelSelection ellipse(Rect bounds, {Rect? canvas}) {
    final points = List.generate(128, (i) {
      final angle = 2 * math.pi * i / 128;
      return bounds.center +
          Offset(
            bounds.width * math.cos(angle) / 2,
            bounds.height * math.sin(angle) / 2,
          );
    });
    return canvas == null
        ? PixelSelection._(bounds, points)
        : polygon(points, canvas) ?? PixelSelection.rectangle(Rect.zero);
  }

  static PathOperation _pathOperation(SelectionOperation operation) =>
      switch (operation) {
        SelectionOperation.add => PathOperation.union,
        SelectionOperation.subtract => PathOperation.difference,
        SelectionOperation.intersect => PathOperation.intersect,
        SelectionOperation.replace => throw StateError(
          'A replacement uses its own path',
        ),
      };

  PixelSelection combined(PixelSelection other, SelectionOperation op) {
    if (op == SelectionOperation.replace) return other;
    final combinedPath = Path.combine(_pathOperation(op), path, other.path);
    final b = combinedPath.getBounds();
    final result = PixelSelection._(
      Rect.fromLTRB(
        b.left.floorToDouble(),
        b.top.floorToDouble(),
        b.right.ceilToDouble(),
        b.bottom.ceilToDouble(),
      ),
      null,
      first: this,
      second: other,
      operation: op,
    );
    _paths[result] = combinedPath;
    return result;
  }

  PixelSelection transformed(PixelTransform t, Rect canvas) {
    if (operation case final op?) {
      return first!
          .transformed(t, canvas)
          .combined(second!.transformed(t, canvas), op);
    }
    if (t.translationOnly && vertices == null) {
      return PixelSelection.rectangle(bounds.shift(t.offset).intersect(canvas));
    }
    final transformed =
        polygon(t.contour(outline), canvas) ??
        PixelSelection.rectangle(Rect.zero);
    // Geometry clipped on creation cannot reappear when an area moves back onto the canvas.
    final rawBounds = vertices == null ? bounds : extent(vertices!);
    if (rawBounds.intersect(bounds) != rawBounds) {
      final originalClip = PixelSelection.rectangle(
        bounds,
      ).transformed(t, canvas);
      return transformed.combined(originalClip, SelectionOperation.intersect);
    }
    return transformed;
  }

  static Rect extent(List<Offset> points) {
    var x = points.first.dx, y = points.first.dy, r = x, b = y;
    for (final p in points.skip(1)) {
      x = math.min(x, p.dx);
      y = math.min(y, p.dy);
      r = math.max(r, p.dx);
      b = math.max(b, p.dy);
    }
    return Rect.fromLTRB(x, y, r, b);
  }

  List<Offset> get outline =>
      vertices ??
      [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft];
  Path get path => _paths[this] ??= _makePath();
  Path _makePath() {
    if (operation case final op?) {
      return Path.combine(_pathOperation(op), first!.path, second!.path);
    }
    final shape = Path()..fillType = PathFillType.evenOdd;
    if (bounds.isEmpty) return shape;
    shape.addPolygon(outline, true);
    if (vertices == null) return shape;
    return Path.combine(
      PathOperation.intersect,
      shape,
      Path()..addRect(bounds),
    );
  }

  bool contains(int x, int y) {
    if (x < bounds.left ||
        x >= bounds.right ||
        y < bounds.top ||
        y >= bounds.bottom)
      return false;
    if (operation case final op?) {
      return switch (op) {
        SelectionOperation.add =>
          first!.contains(x, y) || second!.contains(x, y),
        SelectionOperation.subtract =>
          first!.contains(x, y) && !second!.contains(x, y),
        SelectionOperation.intersect =>
          first!.contains(x, y) && second!.contains(x, y),
        SelectionOperation.replace => second!.contains(x, y),
      };
    }
    final points = vertices;
    if (points == null) return true;
    final edges = polygonCrossings(y);
    final at = x + .5;
    for (int i = 0; i + 1 < edges.length; i += 2) {
      if (at < edges[i]) break;
      if (at < edges[i + 1]) return true;
    }
    return false;
  }

  // Paired left/right intersections at pixel centers for a polygon row.
  List<double> polygonCrossings(int y) => _rows.putIfAbsent(y, () {
      final points = vertices!;
      final crossings = <double>[], at = y + .5;
      for (int i = 0; i < points.length; i++) {
        final a = points[i], b = points[(i + 1) % points.length];
        if ((a.dy > at) != (b.dy > at))
          crossings.add(a.dx + (at - a.dy) * (b.dx - a.dx) / (b.dy - a.dy));
      }
      return crossings..sort();
    });
}

class PixelTransform {
  PixelTransform({
    required this.center,
    this.offset = Offset.zero,
    this.scale = 1,
    this.scaleX = 1,
    this.scaleY = 1,
    this.turns = 0,
    this.degrees = 0,
    this.flipX = false,
    this.flipY = false,
    this.mesh,
    this.sourceBounds,
    this.bilinear = false,
  }) : cs = math.cos((degrees + turns * 45) * math.pi / 180),
       sn = math.sin((degrees + turns * 45) * math.pi / 180);
  final Offset center, offset;
  final double scale, scaleX, scaleY, degrees, cs, sn;
  final int turns;
  final bool flipX, flipY, bilinear;
  final WarpMesh? mesh;
  final Rect? sourceBounds;
  double get _sx => scale * scaleX * (flipX ? -1 : 1);
  double get _sy => scale * scaleY * (flipY ? -1 : 1);
  bool get valid =>
      scale.isFinite &&
      scale > 0 &&
      scaleX.isFinite &&
      scaleX > 0 &&
      scaleY.isFinite &&
      scaleY > 0 &&
      _sx.isFinite &&
      _sy.isFinite &&
      center.dx.isFinite &&
      center.dy.isFinite &&
      offset.dx.isFinite &&
      offset.dy.isFinite &&
      degrees.isFinite &&
      (mesh == null || (sourceBounds != null && !sourceBounds!.isEmpty));
  bool get translationOnly =>
      mesh == null && (degrees + turns * 45) % 360 == 0 && _sx == 1 && _sy == 1;
  Offset _unit(Offset p) => Offset(
    (p.dx - sourceBounds!.left) / sourceBounds!.width,
    (p.dy - sourceBounds!.top) / sourceBounds!.height,
  );
  Offset _document(Offset uv) =>
      sourceBounds!.topLeft +
      Offset(uv.dx * sourceBounds!.width, uv.dy * sourceBounds!.height);
  Offset forward(Offset p) {
    if (mesh != null) p = _document(mesh!.map(_unit(p)));
    final x = (p.dx - center.dx) * _sx, y = (p.dy - center.dy) * _sy;
    return center + offset + Offset(x * cs - y * sn, x * sn + y * cs);
  }

  Offset inverseAffine(Offset p) {
    final d = p - center - offset;
    return center +
        Offset((d.dx * cs + d.dy * sn) / _sx, (-d.dx * sn + d.dy * cs) / _sy);
  }

  Offset? sourceAt(Offset p) {
    final pre = inverseAffine(p);
    if (mesh == null) return pre;
    final uv = mesh!.inverse(_unit(pre));
    return uv == null ? null : _document(uv);
  }

  /// An affine point always has an inverse. Warped points outside the mesh use
  /// [sourceAt] when the caller needs to handle the empty area.
  Offset inverse(Offset p) =>
      sourceAt(p) ?? (throw RangeError('Point lies outside the mesh'));

  /// Each mapped edge is linear within a source triangle. Split exactly where an
  /// edge crosses the mesh's vertical, horizontal or diagonal boundaries.
  List<Offset> contour(List<Offset> points) {
    if (mesh == null) return points.map(forward).toList();
    final result = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final a = points[i],
          b = points[(i + 1) % points.length],
          start = _unit(a),
          d = _unit(b) - start;
      final cuts = <double>{0};
      void crossings(double v, double delta, int limit) {
        if (delta.abs() < 1e-10) return;
        for (var line = 0; line <= limit; line++) {
          final t = (line / WarpMesh.cells - v) / delta;
          if (t > 0 && t < 1) cuts.add(t);
        }
      }

      crossings(start.dx, d.dx, WarpMesh.cells);
      crossings(start.dy, d.dy, WarpMesh.cells);
      crossings(start.dx + start.dy, d.dx + d.dy, WarpMesh.cells * 2);
      for (final t in cuts.toList()..sort()) {
        result.add(forward(a + (b - a) * t));
      }
    }
    final simplified = <Offset>[];
    for (var i = 0; i < result.length; i++) {
      final a = result[i] - result[(i + result.length - 1) % result.length],
          b = result[(i + 1) % result.length] - result[i];
      if ((a.dx * b.dy - a.dy * b.dx).abs() > 1e-7) simplified.add(result[i]);
    }
    return simplified.length >= 3 ? simplified : result;
  }

  Rect footprint(Rect area) {
    final perimeter = contour([
      area.topLeft,
      area.topRight,
      area.bottomRight,
      area.bottomLeft,
    ]);
    if (mesh != null) {
      final lo = _unit(area.topLeft) * WarpMesh.cells.toDouble(),
          hi = _unit(area.bottomRight) * WarpMesh.cells.toDouble();
      for (
        var row = math.max(0, lo.dy.ceil());
        row <= math.min(WarpMesh.cells, hi.dy.floor());
        row++
      ) {
        for (
          var col = math.max(0, lo.dx.ceil());
          col <= math.min(WarpMesh.cells, hi.dx.floor());
          col++
        ) {
          perimeter.add(
            forward(
              _document(Offset(col / WarpMesh.cells, row / WarpMesh.cells)),
            ),
          );
        }
      }
    }
    return PixelSelection.extent(perimeter);
  }
}

class _CoverageSelection extends PixelSelection {
  _CoverageSelection(this.contours, {Rect? clip})
    : super._(PixelSelection.extent(contours.expand((points) => points).toList())
          .intersect(clip ?? Rect.largest), null);

  final List<List<Offset>> contours;

  // Index by scanline once. Painting tests membership for each pixel, so a
  // Path.contains call per pixel would repeatedly traverse the entire layer.
  late final _edges = _buildEdges();
  Map<int, List<double>>? _buildEdges() {
    final rows = <int, List<double>>{};
    int count = 0;
    for (final points in contours) {
      var a = points.last;
      for (final b in points) {
        final start = math.max(bounds.top, math.min(a.dy, b.dy));
        final end = math.min(bounds.bottom, math.max(a.dy, b.dy));
        for (int y = (start - .5).ceil(); y + .5 < end; y++) {
          // A large warp can expand many tiny contours across the canvas.
          if (++count > 1000000) return null;
          (rows[y] ??= []).add(a.dx + (y + .5 - a.dy) * (b.dx - a.dx) / (b.dy - a.dy));
        }
        a = b;
      }
    }
    for (final row in rows.values) {
      row.sort();
    }
    return rows;
  }

  @override
  Path _makePath() {
    final outline = Path()..fillType = PathFillType.evenOdd;
    for (final points in contours) {
      outline.addPolygon(points, true);
    }
    if (bounds == outline.getBounds()) return outline;
    return Path.combine(PathOperation.intersect, outline, Path()..addRect(bounds));
  }

  @override
  bool contains(int x, int y) {
    if (!bounds.contains(Offset(x + .5, y + .5))) return false;
    final rows = _edges;
    if (rows == null) return path.contains(Offset(x + .5, y + .5));
    final row = rows[y];
    if (row == null) return false;
    int lo = 0, hi = row.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (row[mid] <= x + .5) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo.isOdd;
  }

  @override
  PixelSelection transformed(PixelTransform t, Rect canvas) {
    final moved = _CoverageSelection([
      for (final points in contours) t.contour(points),
    ], clip: canvas);
    if (contours.every((points) {
      final extent = PixelSelection.extent(points);
      return bounds.intersect(extent) == extent;
    })) return moved;
    return moved.combined(
      PixelSelection.rectangle(bounds).transformed(t, canvas),
      SelectionOperation.intersect,
    );
  }
}
