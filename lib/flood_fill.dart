part of 'sketch.dart';

const maxFillGap = 64;

/// Return true to cross this opening, false to seal it, or null to abort.
typedef ReviewGap = Future<bool?> Function(PreparedFill fill, Rect opening);

bool _matchesFill(int value, int target, int tolerance) {
  if (value == target) return true;
  if (tolerance == 0) return false;
  for (final shift in const [0, 8, 16, 24]) {
    if ((((value >>> shift) & 255) - ((target >>> shift) & 255)).abs() >
        tolerance)
      return false;
  }
  return true;
}

extension FloodFill on Sketch {
  String? get colorDropUnavailableReason {
    final layer = _layers[_active];
    if (layer.photo != null || layer.vectorSource != null ||
        !layer.shown || layer.strength <= 0) {
      return 'Choose a visible paint layer to fill.';
    }
    if (layer.locked) return 'Unlock the layer to fill it.';
    if (hasReferenceLayer)
      return 'Turn off Reference strokes to use ColorDrop.';
    return null;
  }

  /// Estimate the scale of the tapped area from opposing rays. Use the
  /// median span so a ray escaping through the opening, or a tap close to
  /// a wall, doesn't dominate. Thicker strokes allow wider breaks.
  int suggestedFillGap(int x, int y, {int tolerance = 0}) {
    final target = read(x, y);
    bool matches(int value) => _matchesFill(value, target, tolerance);

    final thickness = <int>[];
    int ray(int dx, int dy) {
      var n = 0;
      for (; n < maxFillGap * 4; n++) {
        final px = x + (n + 1) * dx, py = y + (n + 1) * dy;
        if (px < 0 || py < 0 || px >= width || py >= height) break;
        if (matches(read(px, py))) continue;
        for (var i = 1; i <= 16; i++) {
          final sx = px + i * dx, sy = py + i * dy;
          if (sx < 0 || sy < 0 || sx >= width || sy >= height) break;
          if (matches(read(sx, sy))) {
            thickness.add(i);
            break;
          }
        }
        break;
      }
      return n;
    }

    final spans = [
      for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)])
        ray(dx, dy) + ray(-dx, -dy) + 1,
    ]..sort();
    thickness.sort();
    final stroke = thickness.isEmpty ? 1 : thickness[thickness.length ~/ 2];
    final span = (spans[1] + spans[2]) ~/ 2;
    return math
        .max((span * .30).round(), stroke * 6)
        .clamp(1, math.max(1, math.min(maxFillGap, span ~/ 2)));
  }

  /// Speculative preparation reads the current cel without creating one or changing history.
  PreparedFill? prepareFill(
    int x,
    int y,
    int ink, {
    int tolerance = 0,
    int gap = 0,
  }) {
    final layer = _layers[_active];
    if (_before != null ||
        !_hasActiveCel ||
        colorDropUnavailableReason != null ||
        x < 0 ||
        y < 0 ||
        x >= width ||
        y >= height ||
        !selectionContains(x, y))
      return null;
    return PreparedFill._(
      this,
      layer,
      x,
      y,
      ink,
      tolerance,
      gap.clamp(0, maxFillGap),
    );
  }

  EditableFill? beginEditableFill(
    int x,
    int y, {
    int tolerance = 0,
    int gap = 0,
    PreparedFill? prepared,
  }) {
    gap = gap.clamp(0, maxFillGap);
    final first = prepared?.matches(this, color, tolerance, gap) == true
        ? prepared
        : prepareFill(x, y, color, tolerance: tolerance, gap: gap);
    if (first != prepared) prepared?.cancel();
    return first == null ? null : EditableFill._(first, x, y);
  }

  /// Sample a bounded swatch with the actual tip. Keep brush settings,
  /// stroke history and the current tool on the drawing untouched.
  Future<bool> dropTip(
    int x,
    int y, {
    bool erase = false,
    ReviewGap? review,
    LibraryBrush? brush,
    PixelTip? pixel,
    DrawingTool drawingTool = DrawingTool.pen,
    int tolerance = 0,
    int gap = 0,
    void Function(PreparedFill)? onPreparing,
  }) async {
    if (erase && _layers[_active].alphaLocked) return false;
    final ink = erase ? 0 : color;
    final plan = prepareFill(x, y, ink, tolerance: tolerance, gap: gap);
    if (plan == null || (erase && plan.target == 0)) return false;
    onPreparing?.call(plan);
    if (!erase) {
      final mode = pixel ?? PixelTip.forBrush(brush);
      if (mode != null) {
        final opacity = pixel == null ? brush!.opacity : _pixelOpacity;
        final pigment = Sketch.blend(0, ink, opacity);
        plan._texture = (x, y) =>
            mode == PixelTip.dither && (x + y).isOdd ? 0 : pigment;
      } else if (brush != null &&
          brush.grainOnCanvas &&
          brush.grainType == 'IMAGE' &&
          brush.shape == 'ROUND' &&
          brush.edgeHardness == 1 &&
          brush.stampGrain != null) {
        // Manga screens repeat in document pixels. Fitting a swatch would
        // change both the dot pitch and the origin of the pattern.
        final grain = brush.stampGrain!;
        final opacity = brush.opacityAt(1) * brush.flow;
        plan._texture = (x, y) => Sketch.blend(
          0,
          ink,
          opacity * grain.sample(x.toDouble(), y.toDouble()),
        );
        plan._repeatsOnTile = Sketch.tileSize % grain.period == 0;
      } else {
        plan._fitted = _FittedTip(this, drawingTool, brush, ink);
        plan._texture = plan._fitted!.sample;
      }
      if (plan.pending.isEmpty && !plan.cancelled)
        plan.pending.add(y * width + x);
    }
    await plan.prepareDrop(review);
    if (plan._fitted case final tip?
        when !plan.cancelled && !plan._uniformCanvas) {
      if (!tip.hasArea) return false;
      tip.render();
      // Reuse the same boundary and the artist's gap decisions. Only the
      // second scan writes pixels, including antialiased outline coverage.
      plan.visited.clear();
      plan.boundary._expandedEdges.clear();
      plan.pending.add(y * width + x);
      await plan.finishPreparation();
    }
    return plan._commitInk(ink);
  }

  /// Four-connected fill on the active paint layer. Yields periodically so even
  /// a large fill can show progress, and commits the whole operation as one edit.
  Future<bool> fillAt(
    int startX,
    int startY, {
    int tolerance = 0,
    int gap = 0,
    PreparedFill? prepared,
    void Function(PreparedFill)? onPreparing,
  }) async {
    gap = gap.clamp(0, maxFillGap);
    if (prepared != null && !prepared.matches(this, color, tolerance, gap)) {
      prepared.cancel();
      prepared = null;
    }
    var plan =
        prepared ??
        prepareFill(startX, startY, color, tolerance: tolerance, gap: gap);
    if (plan != null) {
      onPreparing?.call(plan);
      await plan.finishPreparation();
      if (!plan.matches(this, color, tolerance, gap)) return false;
      // A tiny move can cross a closed line. Only reuse the hover seed when it
      // actually reaches the released pixel and both seeds have the same color.
      if ((plan.x != startX || plan.y != startY) &&
          !plan.containsSeed(startX, startY)) {
        plan.cancel();
        plan = prepareFill(
          startX,
          startY,
          color,
          tolerance: tolerance,
          gap: gap,
        );
        if (plan == null) return false;
        onPreparing?.call(plan);
        await plan.finishPreparation();
      }
      return plan.commit();
    }
    if (colorDropUnavailableReason != null ||
        startX < 0 ||
        startX >= width ||
        startY < 0 ||
        startY >= height ||
        !selectionContains(startX, startY))
      return false;
    cancel();
    if (!_ensureWritableVideoCel()) return false;
    final target = read(startX, startY);
    if (tolerance == 0 && target == color) return false;
    final boundary = _FillBoundary(
      Map.of(_layers[_active].tiles),
      startX,
      startY,
      width,
      height,
      target,
      color,
      tolerance,
      gap,
      region,
      _layers[_active].linkedColor,
    );
    final visited = <int, Uint8List>{};
    void underpaint(int x, int y, int value) {
      final tile = y ~/ Sketch.tileSize * columns + x ~/ Sketch.tileSize;
      final bit = y % Sketch.tileSize * Sketch.tileSize + x % Sketch.tileSize;
      (visited[tile] ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
          1 << (bit & 7);
      _write(x, y, value);
    }

    bool available(int x, int y) {
      if (x < 0 ||
          x >= width ||
          y < 0 ||
          y >= height ||
          !selectionContains(x, y))
        return false;
      final index = (y ~/ Sketch.tileSize) * columns + x ~/ Sketch.tileSize;
      final bit = (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
      if (((visited[index]?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0)
        return false;
      return boundary.allows(x, y, underpaint);
    }

    final transaction = _before = <int, Uint32List?>{};
    final pending = [startY * width + startX];
    final clock = Stopwatch()..start();
    try {
      while (pending.isNotEmpty) {
        final point = pending.removeLast(), y = point ~/ width;
        int x = point % width;
        if (!available(x, y)) continue;
        while (available(x - 1, y)) {
          x--;
        }
        bool above = false, below = false;
        while (available(x, y)) {
          final index = (y ~/ Sketch.tileSize) * columns + x ~/ Sketch.tileSize;
          final bit =
              (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
          (visited[index] ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
              1 << (bit & 7);
          _write(x, y, color);
          final up = available(x, y - 1), down = available(x, y + 1);
          if (up && !above) pending.add((y - 1) * width + x);
          if (down && !below) pending.add((y + 1) * width + x);
          above = up;
          below = down;
          x++;
        }
        if (clock.elapsedMilliseconds >= 12) {
          await Future<void>.delayed(Duration.zero);
          if (!identical(_before, transaction)) return false;
          clock.reset();
        }
      }
      return finish();
    } catch (_) {
      cancel();
      rethrow;
    }
  }
}

/// A drop owns its original color, location and target. Edits can finish while
/// the region is being prepared. A stale search never writes to the document.
class EditableFill {
  EditableFill._(PreparedFill first, this._x, this._y)
    : _initial = first,
      _plan = first;

  final PreparedFill _initial;
  final int _x, _y;
  PreparedFill? _plan;
  double? revealRadius;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _plan?.cancel();
  }

  bool get _hasTarget {
    final doc = _initial.doc;
    return !_cancelled &&
        doc.generation == _initial.generation &&
        identical(doc._layers[doc._active], _initial.layer) &&
        _initial.layer.frameId == _initial.frame &&
        _initial.layer.alphaLocked == _initial.alphaLocked &&
        identical(doc.region, _initial.selection);
  }

  Future<bool> finish({
    VoidCallback? beforeCommit,
    void Function(Map<int, Path>?)? onProgress,
  }) async {
    final doc = _initial.doc;
    final ink = _initial.ink,
        tolerance = _initial.tolerance,
        gap = _initial.gap;
    try {
      while (_hasTarget) {
        if (doc._before != null || doc.hasFloatingMove) {
          await Future<void>.delayed(const Duration(milliseconds: 16));
          continue;
        }
        bool matches(PreparedFill plan) =>
            _hasTarget && plan.matches(doc, ink, tolerance, gap);
        var plan = _plan;
        if (plan == null || !matches(plan)) {
          plan?.cancel();
          plan = _plan = doc.prepareFill(
            _x,
            _y,
            ink,
            tolerance: tolerance,
            gap: gap,
          );
        }
        if (plan == null) return false;
        final candidate = plan;
        candidate._trackCoverage = onProgress != null;
        await candidate.finishPreparation(
          continueWork: () => matches(candidate),
          onProgress: onProgress,
        );
        if (matches(candidate) && candidate.complete) {
          if ((candidate.x == _x && candidate.y == _y) ||
              candidate.containsSeed(_x, _y)) {
            // The hover seed may differ from the final drop. Include the
            // shift plus the two-pixel soft edge and pixel corner rounding.
            if (candidate._reachSquared > 0) {
              final dx = candidate.x - _x, dy = candidate.y - _y;
              revealRadius =
                  math.sqrt(candidate._reachSquared) +
                  math.sqrt(dx * dx + dy * dy) +
                  5;
            }
            beforeCommit?.call();
            return candidate._commitInk(ink);
          }
        }
        candidate.cancel();
        onProgress?.call(null);
        _plan = null;
      }
      return false;
    } finally {
      _plan?.cancel();
      _plan = null;
    }
  }
}

/// A single mark fitted to the final connected region. The temporary raster
/// stays bounded even when a small tip is dropped on an 8K canvas.
class _FittedTip {
  _FittedTip(this.doc, this.tool, this.brush, this.ink);
  final Sketch doc;
  final DrawingTool tool;
  final LibraryBrush? brush;
  final int ink;
  int left = Sketch.maxDimension,
      top = Sketch.maxDimension,
      right = 0,
      bottom = 0;
  bool get hasArea => right > left && bottom > top;
  Uint32List? pixels;
  late int w, h;
  int? solid;

  void include(int y, int start, int end) {
    left = math.min(left, start);
    right = math.max(right, end);
    top = math.min(top, y);
    bottom = math.max(bottom, y + 1);
  }

  void render() {
    final scale = math.min(1.0, 384 / math.max(right - left, bottom - top));
    w = ((right - left) * scale).round().clamp(16, 384);
    h = ((bottom - top) * scale).round().clamp(16, 384);
    final swatch = Sketch(width: w, height: h)
      ..tool = tool
      ..nib = doc.nib
      ..libraryBrush = brush
      ..tips = doc.tips
      ..color = ink;
    final pencil = tool == DrawingTool.pencil || brush?.pencil == true;
    final pressure = pencil ? .55 : 1.0, tilt = pencil ? 1.1 : 0.0;
    final center = Offset(w / 2, h / 2);
    final longest = math.max(w, h), shortest = math.min(w, h);
    // Size against the narrow axis of a flat nib. Include the corners of
    // the selection so a hard tip leaves no unpainted crescents.
    final aspect = brush?.aspect ?? (doc.nib == InkNib.chisel ? .32 : 1.0);
    final thickness = aspect * (brush?.shape == 'OVAL' ? .5 : 1);
    final line = longest >= 2 * shortest && brush?.shape != 'IMAGE';
    final diameter = line ? shortest.toDouble() : math.sqrt(w * w + h * h);
    // Place the transparent outer halo of a soft tip outside the mask.
    final halo = brush?.soft == true ? 1.35 : 1.0;
    swatch.size = (diameter * halo + 3) / thickness;
    final delta = !line
        ? Offset.zero
        : w > h
        ? Offset(w / 2, 0)
        : Offset(0, h / 2);
    swatch.start(center - delta, pressure, tilt, 0);
    if (line) swatch.extend(center + delta, pressure, tilt, 0);
    swatch.finish();
    final data = pixels = Uint32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        data[y * w + x] = swatch.read(x, y);
      }
    }
    if (data.every((p) => p == data.first)) solid = data.first;
  }

  int sample(int x, int y) {
    // The boundary also probes fringe pixels while measuring.
    if (pixels == null) return ink;
    if (solid != null) return solid!;
    final sx = ((x - left + .5) * w / (right - left) - .5).clamp(0.0, w - 1.0);
    final sy = ((y - top + .5) * h / (bottom - top) - .5).clamp(0.0, h - 1.0);
    final col = sx.floor(), row = sy.floor(), index = row * w + col;
    final data = pixels!;
    if (sx == col && sy == row) return data[index];
    // Interpolate coverage in premultiplied color so magnified grain has
    // neither square steps nor dark fringes at transparent pixels.
    final next = col + 1 < w ? index + 1 : index;
    final below = row + 1 < h ? w : 0;
    return _bilinearInk(
      data[index],
      data[next],
      data[index + below],
      data[next + below],
      sx - col,
      sy - row,
    );
  }
}

/// Copy-on-write scanline fill. Hover and drop advance the same resumable work;
/// the sketch only sees complete, validated tiles when the drop commits.
class PreparedFill {
  PreparedFill._(
    this.doc,
    this.layer,
    this.x,
    this.y,
    this.ink,
    this.tolerance,
    this.gap, {
    this.corners,
  }) : source = Map.of(layer.existingTiles),
       alphaLocked = layer.alphaLocked,
       erasingLockedLayer = layer.alphaLocked && doc.tool == DrawingTool.eraser,
       generation = doc.generation,
       frame = layer.frameId,
       selection = corners == null ? doc.region : null,
       tileRevision = doc._preparedFillRevision ??= Object(),
       width = doc.width,
       height = doc.height,
       target = doc.read(x, y) {
    if (corners != null ||
        (target != ink || tolerance != 0) &&
            !erasingLockedLayer &&
            (!alphaLocked || source.isNotEmpty)) {
      pending.add(y * width + x);
    }
  }
  final Sketch doc;
  final _Layer layer;
  final bool alphaLocked, erasingLockedLayer;
  final int x, y, ink, tolerance, gap, width, height, generation, target;
  final String frame;
  final PixelSelection? selection;
  final Object tileRevision;
  final Map<int, Uint32List> source;
  final _SelectionCorners? corners;
  bool _repeatsOnTile = true;
  _FittedTip? _fitted;
  bool get _measuring => _fitted != null && _fitted!.pixels == null;
  int Function(int, int)? _texture;
  late final boundary = _FillBoundary(
    source,
    x,
    y,
    width,
    height,
    target,
    ink,
    tolerance,
    gap,
    selection,
    layer.linkedColor,
    collectEdges: corners == null && !alphaLocked,
    selecting: corners != null && !corners!.cleanEdges,
    texture: _texture,
  );
  // Accumulate coarse coverage by scanline, once for each reached span.
  // An 8K drawing has the same 256-square upper bound as the native preview.
  late final _cell = (math.max(width, height) + 255) ~/ 256;
  late final _previewWidth = (width + _cell - 1) ~/ _cell;
  late final _previewHeight = (height + _cell - 1) ~/ _cell;
  Uint32List? _coverage;
  int _reachSquared = 0;
  bool _trackCoverage = true;

  void _markSpan(int row, int first, int end) {
    if (end <= first) return;
    if (_repaint != null) {
      for (
        var col = first;
        col < end;
        col = (col ~/ Sketch.tileSize + 1) * Sketch.tileSize
      ) {
        _dirtyPreview.add(_key(col, row));
      }
    }
    if (corners != null) return corners!.add(row, first, end);
    if (_measuring) {
      _fitted!.include(row, first, end);
      return;
    }
    final dx = math.max((first - x).abs(), (end - 1 - x).abs());
    final dy = row - y;
    _reachSquared = math.max(_reachSquared, dx * dx + dy * dy);
    if (!_trackCoverage) return;
    final coverage = _coverage ??= Uint32List(_previewWidth * _previewHeight);
    final offset = row ~/ _cell * _previewWidth;
    for (var x = first; x < end;) {
      final column = x ~/ _cell;
      final next = math.min(end, (column + 1) * _cell);
      coverage[offset + column] += next - x;
      x = next;
    }
  }

  /// Groups scanline runs by their final display alpha. A thin visited strip
  /// contributes only its covered fraction of a cell, including edge cells.
  Map<int, Path> preparationMask() {
    final paths = <int, Path>{};
    if (_uniformCanvas && _after.isNotEmpty) {
      return {
        72: Path()
          ..addRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble())),
      };
    }
    final coverage = _coverage;
    if (coverage == null) return paths;
    for (var y = 0; y < _previewHeight; y++) {
      final row = y * _previewWidth, top = y * _cell;
      final bottom = math.min(height, top + _cell);
      int opacity(int x) {
        final count = coverage[row + x];
        if (count == 0) return 0;
        final area = math.min(width - x * _cell, _cell) * (bottom - top);
        return (count * 72 + area ~/ 2) ~/ area;
      }

      var x = 0;
      while (x < _previewWidth) {
        final first = x, alpha = opacity(x++);
        if (alpha == 0) continue;
        while (x < _previewWidth && opacity(x) == alpha) {
          x++;
        }
        paths
            .putIfAbsent(alpha, Path.new)
            .addRect(
              Rect.fromLTRB(
                (first * _cell).toDouble(),
                top.toDouble(),
                math.min(width, x * _cell).toDouble(),
                bottom.toDouble(),
              ),
            );
      }
    }
    return paths;
  }

  // Whole-layer fills can reuse one immutable buffer per edge shape. Verify
  // every distinct source shape so imported tiles and brush edits stay exact.
  late final bool _uniformCanvas = _isUniformCanvas();

  bool _isUniformCanvas() {
    if (selection != null || alphaLocked || ink == target) return false;
    if (source.isEmpty) return true;
    if (_texture != null || ink == 0) return false;
    const side = Sketch.tileSize;
    if (source.length !=
        ((width + side - 1) ~/ side) * ((height + side - 1) ~/ side))
      return false;
    final shapes = <(int, int), Uint32List>{};
    for (var y = 0; y < height; y += side) {
      for (var x = 0; x < width; x += side) {
        final tile = source[_key(x, y)];
        if (tile == null) return false;
        final w = math.min(side, width - x), h = math.min(side, height - y);
        final previous = shapes[(w, h)];
        if (previous != null) {
          if (!identical(previous, tile)) return false;
          continue;
        }
        for (var row = 0; row < side; row++) {
          for (var col = 0; col < side; col++) {
            if (layer.paintPixel(tile[row * side + col]) !=
                (row < h && col < w ? target : 0))
              return false;
          }
        }
        shapes[(w, h)] = tile;
      }
    }
    return true;
  }

  Future<void> _prepareUniformCanvas() async {
    final fitted = _fitted;
    if (fitted != null) {
      fitted.include(0, 0, width);
      fitted.include(height - 1, 0, width);
      fitted.render();
    }
    final clock = Stopwatch()..start();
    final texture = _texture;
    final shapes = <(int, int), Uint32List>{};
    const edge = Sketch.tileSize;
    for (var y = 0; y < height; y += edge) {
      final h = math.min(edge, height - y);
      for (var x = 0; x < width; x += edge) {
        final w = math.min(edge, width - x);
        final unique =
            !_repeatsOnTile || (fitted != null && fitted.solid == null);
        Uint32List paintTile() {
          final tile = Uint32List(Sketch.tilePixels);
          for (var row = 0; row < h; row++) {
            if (texture == null) {
              tile.fillRange(row * edge, row * edge + w, ink);
            } else {
              for (var col = 0; col < w; col++) {
                tile[row * edge + col] = texture(x + col, y + row);
              }
            }
          }
          if (texture != null && !tile.any((p) => p != 0)) return Uint32List(0);
          return tile.asUnmodifiableView();
        }

        final output = unique
            ? paintTile()
            : shapes.putIfAbsent((w, h), paintTile);
        if (output.isNotEmpty) _after[_key(x, y)] = output;
        if (unique && clock.elapsedMilliseconds >= 4) {
          await Future<void>.delayed(Duration.zero);
          if (cancelled) return;
          clock.reset();
        }
      }
    }
    pending.clear();
  }

  final _after = <int, Uint32List>{};
  final visited = <int, Uint8List>{};
  final pending = <int>[];
  bool _cancelled = false;
  Future<void>? _warming;
  Iterator<void>? _cleanup;
  bool get complete => pending.isEmpty && _cleanup == null;
  bool get cancelled => _cancelled;

  // Expose prepared pixels to the editor compositor only. The cel, undo
  // history and export remain unchanged until the last decision.
  VoidCallback? _repaint;
  final _dirtyPreview = <int>{};
  final _shownPreview = <int>{};
  final _previewClock = Stopwatch();

  void previewWhileReviewing(VoidCallback repaint) {
    _repaint = repaint;
    _previewClock.start();
  }

  Uint32List? _previewTile(int key) {
    if (!_measuring) return _after[key];
    // The fitted brush needs the final region before it can be sized.
    // Show its pigment over the connected pixels during measurement.
    final bits = visited[key];
    if (bits == null) return null;
    final original = source[key];
    final result = original == null
        ? Uint32List(Sketch.tilePixels)
        : Uint32List.fromList(original);
    for (var i = 0; i < bits.length; i++) {
      var byte = bits[i];
      while (byte != 0) {
        final bit = i * 8 + byte.bitLength - 1;
        final color = Sketch.blend(result[bit], ink, 1);
        result[bit] = alphaLocked
            ? Sketch._preserveAlpha(result[bit], color)
            : color;
        byte ^= 1 << (bit % 8);
      }
    }
    return result;
  }

  void _publishPreview() {
    if (_repaint == null ||
        _dirtyPreview.isEmpty ||
        cancelled ||
        doc.generation != generation)
      return;
    doc._fillPreview = this;
    for (final key in _dirtyPreview) {
      doc._touch(key, fillPreview: true);
    }
    _shownPreview.addAll(_dirtyPreview);
    _dirtyPreview.clear();
    _previewClock.reset();
    _repaint!();
  }

  void endPreview() {
    _repaint = null;
    if (!identical(doc._fillPreview, this)) return;
    doc._fillPreview = null;
    if (doc.generation == generation) {
      for (final key in _shownPreview) {
        doc._touch(key, fillPreview: true);
      }
    }
    _shownPreview.clear();
  }

  void cancel() {
    endPreview();
    _cancelled = true;
    _cleanup = null;
    pending.clear();
    _after.clear();
    _coverage = null;
    visited.clear();
    boundary._questions.clear();
    boundary.closed.clear();
    boundary._grain.clear();
    boundary._expandedEdges.clear();
    boundary._repairSeeds.clear();
    source.clear();
  }

  bool matches(Sketch current, int color, int margin, [int gapSize = 0]) {
    if (_cancelled ||
        !identical(current, doc) ||
        doc.generation != generation ||
        doc._before != null ||
        !identical(layer, doc._layers[doc._active]) ||
        !doc._hasActiveCel ||
        layer.frameId != frame ||
        !identical(selection, doc.region) ||
        doc.colorDropUnavailableReason != null ||
        layer.alphaLocked != alphaLocked ||
        (alphaLocked && doc.tool == DrawingTool.eraser) != erasingLockedLayer ||
        color != ink ||
        tolerance != margin ||
        gap != gapSize ||
        !identical(tileRevision, doc._preparedFillRevision)) {
      return false;
    }
    return true;
  }

  int _key(int x, int y) =>
      (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
  int _bit(int x, int y) =>
      y % Sketch.tileSize * Sketch.tileSize + x % Sketch.tileSize;

  bool containsSeed(int px, int py) {
    if (px < 0 || py < 0 || px >= width || py >= height) return false;
    if (_uniformCanvas && _after.isNotEmpty) return true;
    final key = _key(px, py), bit = _bit(px, py);
    return layer.paintPixel(source[key]?[bit] ?? 0) == target &&
        ((visited[key]?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0;
  }

  bool _available(int px, int py) {
    if (px < 0 ||
        py < 0 ||
        px >= width ||
        py >= height ||
        (selection != null && !selection!.contains(px, py)))
      return false;
    final key = _key(px, py), bit = _bit(px, py);
    if (((visited[key]?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0) return false;
    return boundary.allows(px, py, _underpaint);
  }

  void _underpaint(int x, int y, int value) {
    // Reuse the fill's antialias classification for the automatic wand.
    // Include each fringe pixel once without growing the flood through it.
    if (corners case final outline?) {
      if (reached(x, y)) return;
      final bit = _bit(x, y);
      (visited[_key(x, y)] ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
          1 << (bit & 7);
      outline.add(y, x, x + 1);
      return;
    }
    _setPixel(_key(x, y), _bit(x, y), value);
  }

  void _setPixel(int key, int bit, int value) {
    if (_measuring || corners != null) return;
    final tile = source[key];
    final old = tile?[bit] ?? 0;
    if (alphaLocked) value = Sketch._preserveAlpha(old, value);
    if (old != value) {
      if (_repaint != null) _dirtyPreview.add(key);
      (_after[key] ??= tile == null
              ? Uint32List(Sketch.tilePixels)
              : Uint32List.fromList(tile))[bit] =
          value;
    }
  }

  // Scan aligned runs in batches. A mixed run must take the pixel path so
  // antialiased edges, narrow gaps and disconnected runs still get examined.
  static const _run = 32;
  bool get _batch => _canBatch && (_texture == null || _measuring);
  late final bool _canBatch =
      selection == null &&
      !alphaLocked &&
      layer.linkedColor == null &&
      target != ink;

  // Returns true for entirely open, false for already visited or off paper,
  // and null if we need the ordinary boundary checks.
  bool? _openRun(int px, int py) {
    if (py < 0 || py >= height) return false;
    final key = _key(px, py), bit = _bit(px, py);
    final start = bit >> 3;
    final bits = visited[key];
    if (bits != null) {
      final sum =
          bits[start] + bits[start + 1] + bits[start + 2] + bits[start + 3];
      if (sum == 4 * 255) return false;
      if (sum != 0) return null;
    }
    final tile = source[key];
    if (tile == null) {
      if (target != 0) return null;
    } else {
      for (var i = bit; i < bit + _run; i++) {
        if (tile[i] != target) return null;
      }
    }
    if (gap != 0) {
      if (boundary._seedInGap) return null;
      final mask = boundary._gapMask(
        px ~/ Sketch.tileSize,
        py ~/ Sketch.tileSize,
      );
      if (mask != null &&
          (mask[start] | mask[start + 1] | mask[start + 2] | mask[start + 3]) !=
              0) {
        return null;
      }
    }
    return true;
  }

  void _writeRun(int px, int py) {
    final key = _key(px, py), bit = _bit(px, py);
    final bits = visited[key] ??= Uint8List(Sketch.tilePixels ~/ 8);
    final start = bit >> 3;
    bits[start] = bits[start + 1] = bits[start + 2] = bits[start + 3] = 255;
    if (_measuring || corners != null) return;
    final tile = source[key];
    final output = _after[key] ??= tile == null
        ? Uint32List(Sketch.tilePixels)
        : Uint32List.fromList(tile);
    output.fillRange(bit, bit + _run, ink);
  }

  void _line() {
    final point = pending.removeLast(), row = point ~/ width;
    var col = point % width;
    if (!_available(col, row)) return;
    int remaining = 512;
    while (_available(col - 1, row)) {
      final step =
          _batch &&
              col >= _run &&
              col % _run == 0 &&
              remaining >= _run &&
              _openRun(col - _run, row) == true
          ? _run
          : 1;
      col -= step;
      remaining -= step;
      if (remaining == 0) {
        pending.add(row * width + col);
        return;
      }
    }
    final first = col;
    remaining = 512;
    bool above = false, below = false;
    while (_available(col, row)) {
      if (_batch &&
          col % _run == 0 &&
          col + _run <= width &&
          remaining >= _run &&
          _openRun(col, row) == true) {
        final up = _openRun(col, row - 1), down = _openRun(col, row + 1);
        if (up != null && down != null) {
          _writeRun(col, row);
          if (up && !above) pending.add((row - 1) * width + col);
          if (down && !below) pending.add((row + 1) * width + col);
          above = up;
          below = down;
          col += _run;
          remaining -= _run;
          continue;
        }
      }
      if (remaining-- == 0) {
        pending.add(row * width + col);
        break;
      }
      final key = _key(col, row), bit = _bit(col, row);
      (visited[key] ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
          (1 << (bit & 7));
      final texture = _texture;
      _setPixel(
        key,
        bit,
        texture == null
            ? ink
            : Sketch.blend(source[key]?[bit] ?? 0, texture(col, row), 1),
      );
      final up = _available(col, row - 1), down = _available(col, row + 1);
      if (up && !above) pending.add((row - 1) * width + col);
      if (down && !below) pending.add((row + 1) * width + col);
      above = up;
      below = down;
      col++;
    }
    // Only the two ends of a span have diagonal neighbors that weren't
    // already checked directly above or below another pixel in this span.
    for (final end in [first - 1, col]) {
      if (end < 0 || end >= width) continue;
      for (final dy in const [-1, 1]) {
        final py = row + dy;
        if (py < 0 || py >= height || selection?.contains(end, py) == false) {
          continue;
        }
        final inside = end == col ? col - 1 : first;
        if (boundary._blockedCorner(inside, row, end, py)) continue;
        boundary.allows(end, py, _underpaint, diagonal: true);
      }
    }
    _markSpan(row, first, col);
  }

  bool reached(int x, int y) {
    final bit = _bit(x, y);
    return ((visited[_key(x, y)]?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0;
  }

  bool _resolvingGaps = false;

  /// Document-space vector of the proposed cut, centered in the review rect.
  Offset? _reviewBridge;
  Offset? get reviewBridge => _reviewBridge;

  Future<void> prepareDrop(ReviewGap? review) =>
      finishPreparation(review: review);

  /// A wide closing also covers crescents along continuous curves. A
  /// candidate is a barrier only when it leads to another unvisited region.
  Future<void> _resolveGaps(
    ReviewGap? review,
    bool Function()? continueWork,
    void Function(Map<int, Path>?)? onProgress,
  ) async {
    final candidates = boundary._questions;
    final handled = <int>{};
    _resolvingGaps = true;
    bool active() => !cancelled && (continueWork?.call() ?? true);
    Future<void> resume() => _advance(
      hover: false,
      continueWork: continueWork,
      onProgress: onProgress,
    );
    final slice = Stopwatch()..start();
    while (candidates.isNotEmpty && active()) {
      // Many tiny pockets should yield just like one large component.
      if (slice.elapsedMicroseconds >= 3500) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) return;
        slice.reset();
      }
      final seed = candidates.first;
      candidates.remove(seed);
      if (!handled.add(seed)) continue;
      final queue = [seed];
      final entrances = <int>[];
      var left = seed % width, right = left, top = seed ~/ width, bottom = top;
      var beyond = false;
      for (var i = 0; i < queue.length; i++) {
        if (i > 0 && i % 2048 == 0) {
          await Future<void>.delayed(Duration.zero);
          if (!active()) return;
        }
        final p = queue[i], x = p % width, y = p ~/ width;
        left = math.min(left, x);
        right = math.max(right, x);
        top = math.min(top, y);
        bottom = math.max(bottom, y);
        for (final n in [
          if (x > 0) p - 1,
          if (x + 1 < width) p + 1,
          if (y > 0) p - width,
          if (y + 1 < height) p + width,
          // An eight-connected stroke blocks four-connected paint.
          if (x > 0 && y > 0) p - width - 1,
          if (x + 1 < width && y > 0) p - width + 1,
          if (x > 0 && y + 1 < height) p + width - 1,
          if (x + 1 < width && y + 1 < height) p + width + 1,
        ]) {
          final nx = n % width, ny = n ~/ width;
          if (handled.contains(n) || selection?.contains(nx, ny) == false)
            continue;
          final value = source[_key(nx, ny)]?[_bit(nx, ny)] ?? 0;
          if (!boundary._matches(layer.paintPixel(value))) continue;
          if (boundary._isGap(nx, ny)) {
            if (boundary._isGrain(nx, ny)) continue;
            handled.add(n);
            candidates.remove(n);
            queue.add(n);
          } else if (nx == x || ny == y) {
            if (reached(nx, ny)) {
              if (entrances.isEmpty || entrances.last != p) entrances.add(p);
            } else {
              beyond = true;
            }
          }
        }
      }
      void open(Iterable<int> pixels) {
        for (final p in pixels) {
          boundary._open(p % width, p ~/ width);
        }
      }

      if (!beyond) {
        open(queue);
        pending.addAll(entrances);
        continue;
      }
      if (pending.isNotEmpty) await resume();
      if (!active()) return;
      final bridge = _bridge(queue, entrances, left, top, right, bottom);
      if (bridge != null) {
        // Fill up to the narrow cut before asking. Accepting it needs no
        // second pass, crossing it resumes from the cut itself.
        open(queue);
        handled.addAll(bridge);
        for (final p in bridge) {
          boundary._seal(p % width, p ~/ width);
        }
        pending.addAll(entrances);
        await resume();
        if (!active()) return;
      }
      if (review == null) continue;
      final cut = bridge ?? queue;
      Offset center(int p) => Offset(p % width + .5, p ~/ width + .5);
      var opening = Rect.fromLTRB(
        left.toDouble(),
        top.toDouble(),
        right + 1.0,
        bottom + 1.0,
      );
      if (bridge != null) {
        opening = Rect.fromPoints(
          center(bridge.first),
          center(bridge.last),
        ).inflate(.5);
      }
      _reviewBridge = bridge != null && bridge.length > 1
          ? center(bridge.last) - center(bridge.first)
          : _cutDirection(cut, opening);
      _publishPreview();
      final decision = await review(this, opening);
      _reviewBridge = null;
      if (decision == null || !matches(doc, ink, tolerance, gap)) {
        cancel();
        return;
      }
      if (decision) {
        open(cut);
        pending.addAll(bridge ?? entrances);
        await resume();
      }
    }
    _resolvingGaps = false;
    boundary._resolved = true;
    if (pending.isEmpty && !_measuring && boundary._repairSeeds.isNotEmpty) {
      _cleanup = _repairCorners().iterator;
    }
    if (!complete && active()) await resume();
  }

  /// Bound speculative time and storage. Preserve progress when either limit is
  /// reached, then finish the same scan after release.
  Future<void> warm() => _warming ??= _advance(hover: true);
  Future<void> finishPreparation({
    ReviewGap? review,
    bool Function()? continueWork,
    void Function(Map<int, Path>?)? onProgress,
  }) async {
    if (_warming != null) await _warming;
    if (!complete)
      await _advance(
        hover: false,
        continueWork: continueWork,
        onProgress: onProgress,
      );
    if (complete &&
        !cancelled &&
        boundary._questions.isNotEmpty &&
        !boundary._resolved) {
      await _resolveGaps(review, continueWork, onProgress);
    }
  }

  Future<void> _advance({
    required bool hover,
    bool Function()? continueWork,
    void Function(Map<int, Path>?)? onProgress,
  }) async {
    if (_uniformCanvas) {
      if (!hover && !_cancelled && (continueWork?.call() ?? true))
        await _prepareUniformCanvas();
      return;
    }
    final feedbackClock = Stopwatch()..start();
    int cpuMicros = 0;
    while (!complete && !_cancelled && (continueWork?.call() ?? true)) {
      final slice = Stopwatch()..start();
      do {
        if (pending.isNotEmpty) {
          _line();
          if (pending.isEmpty &&
              !_measuring &&
              !_resolvingGaps &&
              boundary._questions.isEmpty &&
              boundary._repairSeeds.isNotEmpty) {
            _cleanup = _repairCorners().iterator;
          }
        } else if (!_cleanup!.moveNext()) {
          _cleanup = null;
        }
        if (hover &&
            ((_coverage?.lengthInBytes ?? 0) +
                    _after.length * Sketch.tilePixels * 4 +
                    (visited.length +
                            boundary.closedTileCount +
                            boundary._expandedEdges.length +
                            boundary._repairSeeds.length) *
                        (Sketch.tilePixels ~/ 8)) >=
                8 * 1024 * 1024)
          return;
      } while (!complete && slice.elapsedMicroseconds < 3500);
      cpuMicros += slice.elapsedMicroseconds;
      if (hover && cpuMicros >= 150000) return;
      if (!complete) {
        if (_repaint != null &&
            (_shownPreview.isEmpty ||
                _previewClock.elapsedMilliseconds >= 32)) {
          _publishPreview();
        }
        if (onProgress != null && feedbackClock.elapsedMilliseconds >= 80) {
          onProgress(preparationMask());
          feedbackClock.reset();
        }
        await Future<void>.delayed(Duration.zero);
      }
    }
  }

  // Check only the reached fringe. A taper can leave a small island of
  // partial coverage or a thin dead end mistaken for a gap. Never use a
  // repaired pixel as a flood seed or cross into an open region.
  Iterable<void> _repairCorners() sync* {
    const side = Sketch.tileSize;
    final pocket = <int>{};
    final queue = <int>[];
    int alpha(int px, int py) {
      final key = _key(px, py);
      return ((_after[key] ?? source[key])?[_bit(px, py)] ?? 0) >>> 24;
    }

    void probe(int px, int py) {
      if (px <= 0 ||
          py <= 0 ||
          px >= width - 1 ||
          py >= height - 1 ||
          alpha(px, py) == 255)
        return;
      pocket.clear();
      queue
        ..clear()
        ..add(py * width + px);
      var blanks = 0;
      for (var i = 0; i < queue.length; i++) {
        final point = queue[i], cx = point % width, cy = point ~/ width;
        final a = alpha(cx, cy);
        if (a == 255 || !pocket.add(point)) continue;
        if (boundary._isGrain(cx, cy) ||
            pocket.length > 48 ||
            cx == 0 ||
            cy == 0 ||
            cx == width - 1 ||
            cy == height - 1 ||
            selection?.contains(cx, cy) == false)
          return;
        // Outside a gap mask only a pinhole qualifies, never a second room.
        if (a == 0 && (gap == 0 || !boundary._isGap(cx, cy)) && ++blanks > 1)
          return;
        queue
          ..add(point - 1)
          ..add(point + 1)
          ..add(point - width)
          ..add(point + width);
      }
      for (final point in pocket) {
        final cx = point % width, cy = point ~/ width;
        final key = _key(cx, cy), bit = _bit(cx, cy);
        _setPixel(
          key,
          bit,
          Sketch.blend(
            _texture?.call(cx, cy) ?? ink,
            source[key]?[bit] ?? 0,
            1,
          ),
        );
        _markSpan(cy, cx, cx + 1);
      }
    }

    var count = 0;
    for (final entry in boundary._repairSeeds.entries) {
      final left = entry.key % Sketch._stride * side;
      final top = entry.key ~/ Sketch._stride * side;
      for (var i = 0; i < entry.value.length; i++) {
        var bits = entry.value[i];
        while (bits != 0) {
          final bit = i * 8 + bits.bitLength - 1;
          bits ^= 1 << (bit % 8);
          final px = left + bit % side, py = top + bit ~/ side;
          if (alpha(px, py) < 255) {
            probe(px, py);
          } else {
            probe(px - 1, py);
            probe(px + 1, py);
            probe(px, py - 1);
            probe(px, py + 1);
          }
          if (++count % 64 == 0) yield null;
        }
      }
      yield null;
    }
  }

  bool commit() => _commitInk(doc.color);

  bool _commitInk(int color) {
    endPreview();
    if (!complete || !matches(doc, color, tolerance, gap) || _after.isEmpty)
      return false;
    final before = {for (final key in _after.keys) key: source[key]};
    for (final entry in _after.entries) {
      layer.tiles[entry.key] = entry.value;
      doc._touch(entry.key);
    }
    if (_uniformCanvas) {
      final weight =
          _after.values.toSet().length +
          source.values.toSet().length +
          Sketch._sharedCelHistoryWeight([_after]);
      doc._rememberTileChanges(layer, before, weight);
      return true;
    }
    doc._before = before;
    return doc.finish();
  }
}

/// Match the original ink. A bounded morphological closing of the contour
/// supplies temporary barriers for narrow breaks without changing any line art.
class _FillBoundary {
  _FillBoundary(
    this.source,
    this.seedX,
    this.seedY,
    this.width,
    this.height,
    this.target,
    this.ink,
    this.tolerance,
    this.gap,
    this.selection,
    this.linkedColor, {
    this.collectEdges = false,
    this.selecting = false,
    this.texture,
  });
  final _questions = <int>{};
  bool _resolved = false;
  final bool collectEdges, selecting;
  final int Function(int, int)? texture;
  final int? linkedColor;
  final PixelSelection? selection;
  // One extra bit per pixel only on tiles touched by the soft fringe or a
  // closed gap. Leave translucent fills and constrained layers unchanged.
  final _repairSeeds = <int, Uint8List>{};
  late final _repair =
      target >>> 24 == 0 &&
      ink >>> 24 == 255 &&
      linkedColor == null &&
      collectEdges;

  void _markEdge(int key, int bit) {
    if (!_repair) return;
    final bits = _repairSeeds.putIfAbsent(
      key,
      () => Uint8List(Sketch.tilePixels ~/ 8),
    );
    bits[bit >> 3] |= 1 << (bit & 7);
  }

  final _expandedEdges = <int, Uint8List>{};
  final Map<int, Uint32List> source;
  final int seedX, seedY, width, height, target, ink, tolerance, gap;
  late final bool _seedInGap = _isGap(seedX, seedY);
  final closed = <int, Uint8List?>{};
  int closedTileCount = 0;

  bool _matches(int value) => _matchesFill(value, target, tolerance);

  bool allows(
    int x,
    int y,
    void Function(int, int, int) underpaint, {
    bool diagonal = false,
  }) {
    const side = Sketch.tileSize;
    final tx = x ~/ side, ty = y ~/ side, key = ty * Sketch._stride + tx;
    final bit = y % side * side + x % side;
    final value = linkedPaintPixel(source[key]?[bit] ?? 0, linkedColor);
    if (!_matches(value)) {
      if (selecting) return false;
      final replacement = _replaceEdge(x, y, value);
      if (replacement != null) {
        underpaint(x, y, replacement);
        final bits = _expandedEdges.putIfAbsent(
          key,
          () => Uint8List(Sketch.tilePixels ~/ 8),
        );
        if ((bits[bit >> 3] & (1 << (bit & 7))) == 0) {
          bits[bit >> 3] |= 1 << (bit & 7);
          _markEdge(key, bit);
          _softNeighbors(x, y, underpaint);
        }
      }
      return false;
    }
    // A deliberately tapped narrow channel remains paintable, even when it
    // would act as a closed break when filling from outside.
    if (diagonal) return false;
    if (gap == 0 || _isGap(x, y) == _seedInGap) return true;
    if (!_seedInGap) {
      if (!_resolved && !_isGrain(x, y)) _questions.add(y * width + x);
      _markEdge(key, bit);
    }
    return false;
  }

  // Never reach past a one-pixel diagonal of solid line art.
  bool _blockedCorner(int x, int y, int sx, int sy) {
    if (target >>> 24 != 0 || sx == x || sy == y) return false;
    bool solid(int px, int py) {
      const side = Sketch.tileSize;
      final key = py ~/ side * Sketch._stride + px ~/ side;
      return (source[key]?[py % side * side + px % side] ?? 0) >>> 24 == 255;
    }

    return solid(x, sy) && solid(sx, y);
  }

  // A soft edge may be two pixels wide. This pass only replaces classified
  // edge colors. It never adds neighboring regions to the flood frontier.
  void _softNeighbors(int x, int y, void Function(int, int, int) write) {
    for (var sy = math.max(0, y - 1); sy <= math.min(height - 1, y + 1); sy++) {
      for (
        var sx = math.max(0, x - 1);
        sx <= math.min(width - 1, x + 1);
        sx++
      ) {
        if ((x == sx && y == sy) ||
            _blockedCorner(x, y, sx, sy) ||
            (selection != null && !selection!.contains(sx, sy)))
          continue;
        final key =
            sy ~/ Sketch.tileSize * Sketch._stride + sx ~/ Sketch.tileSize;
        final bit =
            sy % Sketch.tileSize * Sketch.tileSize + sx % Sketch.tileSize;
        final pixel = linkedPaintPixel(source[key]?[bit] ?? 0, linkedColor);
        if (_matches(pixel)) continue;
        final replacement = _replaceEdge(sx, sy, pixel);
        if (replacement != null) {
          _markEdge(key, bit);
          write(sx, sy, replacement);
        }
      }
    }
  }

  // Edge pixels mix the old region color with the outline. Recover the
  // region's share in premultiplied RGBA so a second fill replaces that
  // share, including its alpha, without recoloring the solid outline.
  static List<double> _premultiplied(int c) {
    final a = (c >>> 24).toDouble();
    return [
      for (final shift in const [16, 8, 0]) ((c >>> shift) & 255) * a / 255,
      a,
    ];
  }

  late final _original = _premultiplied(target),
      _incoming = _premultiplied(ink);

  int? _replaceEdge(int x, int y, int pixel) {
    if (target >>> 24 == 0) {
      final alpha = pixel >>> 24;
      return alpha == 0 || alpha == 255
          ? null
          : Sketch.blend(texture?.call(x, y) ?? ink, pixel, 1);
    }
    final edge = _premultiplied(pixel);
    double contrast(List<double> other) {
      var difference = 0.0;
      for (var c = 0; c < 4; c++) {
        difference = math.max(difference, (other[c] - _original[c]).abs());
      }
      return difference;
    }

    var strongest = contrast(edge), region = 0.0;
    if (strongest == 255) return null;
    final examined = <int>{pixel, target};
    for (var sy = math.max(0, y - 2); sy <= math.min(height - 1, y + 2); sy++) {
      for (
        var sx = math.max(0, x - 2);
        sx <= math.min(width - 1, x + 2);
        sx++
      ) {
        final key =
            sy ~/ Sketch.tileSize * Sketch._stride + sx ~/ Sketch.tileSize;
        final offset =
            sy % Sketch.tileSize * Sketch.tileSize + sx % Sketch.tileSize;
        final neighbor = linkedPaintPixel(
          source[key]?[offset] ?? 0,
          linkedColor,
        );
        if (!examined.add(neighbor)) continue;
        final boundary = _premultiplied(neighbor),
            distance = contrast(boundary);
        if (distance <= strongest) continue;
        double dot = 0, length = 0;
        for (var c = 0; c < 4; c++) {
          final delta = boundary[c] - _original[c];
          dot += (edge[c] - _original[c]) * delta;
          length += delta * delta;
        }
        final coverage = (dot / length).clamp(0.0, 1.0);
        if (coverage >= 1) continue;
        var fits = true;
        for (var c = 0; c < 4; c++) {
          final predicted =
              _original[c] + coverage * (boundary[c] - _original[c]);
          if ((edge[c] - predicted).abs() > 16) {
            fits = false;
            break;
          }
        }
        if (fits) {
          strongest = distance;
          region = 1 - coverage;
        }
      }
    }
    if (region == 0) return null;
    final incoming = texture == null
        ? _incoming
        : _premultiplied(Sketch.blend(target, texture!(x, y), 1));
    double replaced(int c) => edge[c] + region * (incoming[c] - _original[c]);
    final alpha = replaced(3).round().clamp(0, 255);
    if (alpha == 0) return 0;
    int channel(int c) => (replaced(c) * 255 / alpha).round().clamp(0, 255);
    return alpha << 24 | channel(0) << 16 | channel(1) << 8 | channel(2);
  }

  void _seal(int x, int y) {
    const side = Sketch.tileSize;
    final key = y ~/ side * Sketch._stride + x ~/ side;
    _gapMask(x ~/ side, y ~/ side);
    final bit = y % side * side + x % side;
    (closed[key] ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
        1 << (bit & 7);
  }

  void _open(int x, int y) {
    const side = Sketch.tileSize;
    final bit = y % side * side + x % side;
    _gapMask(x ~/ side, y ~/ side)![bit >> 3] &= ~(1 << (bit & 7));
  }

  // These barriers join repeated texture marks for connectivity only.
  // Never send them through the question queue or change the source ink.
  final _grain = <int, Uint8List>{};
  bool _isGrain(int x, int y) {
    if (_grain.isEmpty) return false;
    const side = Sketch.tileSize;
    final bit = y % side * side + x % side;
    final bits = _grain[y ~/ side * Sketch._stride + x ~/ side];
    return bits != null && bits[bit >> 3] & (1 << (bit & 7)) != 0;
  }

  bool _isGap(int x, int y) {
    const side = Sketch.tileSize;
    final tx = x ~/ side, ty = y ~/ side, bit = y % side * side + x % side;
    final mask = _gapMask(tx, ty);
    return ((mask?[bit >> 3] ?? 0) & (1 << (bit & 7))) != 0;
  }

  Uint8List? _gapMask(int tx, int ty) =>
      closed.putIfAbsent(ty * Sketch._stride + tx, () => _closeTile(tx, ty));

  Uint8List? _closeTile(int tx, int ty) {
    const side = Sketch.tileSize;
    // Include a halo so boundaries connect across sparse tile seams. Empty
    // neighborhoods have no contours to close.
    final halo = gap + 1 + _FillGrain.margin;
    final extent = side + 2 * halo;
    final left = tx * side - halo, top = ty * side - halo;
    Uint8List? input;
    for (int sy = math.max(0, ty - 1); sy <= ty + 1; sy++) {
      for (int sx = math.max(0, tx - 1); sx <= tx + 1; sx++) {
        final tile = source[sy * Sketch._stride + sx];
        if (tile == null) continue;
        final ox = sx * side, oy = sy * side;
        final x0 = math.max(left, ox),
            x1 = math.min(math.min(left + extent, ox + side), width);
        final y0 = math.max(top, oy),
            y1 = math.min(math.min(top + extent, oy + side), height);
        if (input == null) {
          input = Uint8List(extent * extent);
          // Transparent pixels can be barriers on painted layers. Pixels
          // outside the document never form a continuation of an outline.
          if (!_matches(0)) {
            final start = math.max(0, -left),
                end = math.min(extent, width - left);
            for (
              int row = math.max(0, -top);
              row < math.min(extent, height - top);
              row++
            ) {
              input.fillRange(row * extent + start, row * extent + end, 1);
            }
          }
        }
        for (int y = y0; y < y1; y++) {
          var src = (y - oy) * side + x0 - ox,
              dst = (y - top) * extent + x0 - left;
          for (int x = x0; x < x1; x++) {
            input[dst++] = _matches(linkedPaintPixel(tile[src++], linkedColor))
                ? 0
                : 1;
          }
        }
      }
    }
    if (input == null) return null;
    final tileKey = ty * Sketch._stride + tx;
    final grain = _FillGrain(input, extent).join(halo);
    Uint8List? mask;
    if (grain != null) {
      _grain[tileKey] = grain;
      mask = Uint8List.fromList(grain);
    }
    // At the default 1 px setting the square closing has a direct test:
    // all four 2×2 windows containing this pixel must touch a barrier.
    // Also close diagonal breaks with a continuation on either side.
    if (gap == 1) {
      final a = extent - 1, b = extent + 1;
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final i = (y + halo) * extent + x + halo;
          if (input[i] != 0) continue;
          final nw = input[i - b],
              ne = input[i - a],
              sw = input[i + a],
              se = input[i + b];
          final diagonal =
              (nw & se & (input[i - 2 * b] | input[i + 2 * b])) |
              (ne & sw & (input[i - 2 * a] | input[i + 2 * a]));
          if (diagonal == 0) {
            final up = input[i - extent],
                down = input[i + extent],
                left = input[i - 1],
                right = input[i + 1];
            if (((nw | up | left) &
                    (ne | up | right) &
                    (sw | down | left) &
                    (se | down | right)) ==
                0)
              continue;
          }
          final bit = y * side + x;
          (mask ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
              1 << (bit & 7);
        }
      }
      if (mask != null) closedTileCount++;
      return mask;
    }
    void mark(int x, int y) {
      x -= halo;
      y -= halo;
      if (x < 0 || y < 0 || x >= side || y >= side) return;
      final bit = y * side + x;
      (mask ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |= 1 << (bit & 7);
    }

    // Visit each diagonal once, including the halo. A continuation on
    // either side must also face the break. Otherwise a wide scan can
    // cut across the inside of a bend or the two sides of a corner.
    final pixels = input;
    for (final dx in [-1, 1]) {
      final step = extent + dx;
      for (var line = 0; line < 2 * extent - 1; line++) {
        var x = line < extent ? line : (dx > 0 ? 0 : extent - 1);
        var y = line < extent ? 0 : line - extent + 1;
        var last = -1, continued = false;
        for (; x >= 0 && x < extent && y < extent; x += dx, y++) {
          final i = y * extent + x;
          if (pixels[i] == 0) continue;
          if (last >= 0 &&
              y - last > 1 &&
              y - last <= gap + 1 &&
              ((pixels[i - dx] == 0 && pixels[i - extent] == 0) ||
                  (pixels[i - (y - last) * step + dx] == 0 &&
                      pixels[i - (y - last) * step + extent] == 0)) &&
              (continued ||
                  (x + dx >= 0 &&
                      x + dx < extent &&
                      y + 1 < extent &&
                      pixels[i + step] != 0))) {
            for (var d = 1; d < y - last; d++) {
              mark(x - dx * d, y - d);
            }
          }
          continued = last >= 0 && last == y - 1;
          last = y;
        }
      }
    }

    // Thin sloping strokes can end on different rows AND diagonals.
    // Join facing endpoints only. Bound the work on noisy, stippled tiles.
    final tips = <({int x, int y, int dx, int dy})>[];
    for (var y = 1; y < extent - 1; y++) {
      for (var x = 1; x < extent - 1; x++) {
        final i = y * extent + x;
        if (pixels[i] == 0) continue;
        var count = 0, dx = 0, dy = 0;
        for (var v = -1; v <= 1; v++) {
          for (var u = -1; u <= 1; u++) {
            if ((u != 0 || v != 0) && pixels[i + v * extent + u] != 0) {
              count++;
              dx -= u;
              dy -= v;
            }
          }
        }
        if (count != 1) continue;
        for (var k = tips.length - 1; k >= 0 && k >= tips.length - 64; k--) {
          final a = tips[k];
          final w = x - a.x, h = y - a.y;
          if (h > gap + 1) break;
          final n = math.max(w.abs(), h);
          if (n < 2 || n > gap + 1 || w == 0 || h == 0 || w.abs() == h)
            continue;
          if ((w * a.dy - h * a.dx).abs() > w * a.dx + h * a.dy ||
              (w * dy - h * dx).abs() > -w * dx - h * dy)
            continue;
          for (var d = 1; d < n; d++) {
            mark(a.x + (w * d / n).round(), a.y + (h * d / n).round());
          }
        }
        tips.add((x: x, y: y, dx: dx, dy: dy));
      }
    }
    // Sliding binary windows keep each pass linear, independent of gap size.
    final scratch = Uint8List(input.length);
    void pass(
      Uint8List from,
      Uint8List to, {
      required bool horizontal,
      required bool expand,
    }) {
      final stride = horizontal ? 1 : extent;
      for (int line = 0; line < extent; line++) {
        var index = horizontal ? line * extent : line;
        if (!expand) index += (extent - 1) * stride;
        final step = expand ? stride : -stride;
        var count = 0;
        for (int n = 0; n < extent; n++, index += step) {
          count += from[index];
          if (n > gap) count -= from[index - (gap + 1) * step];
          to[index] = (expand ? count != 0 : count == gap + 1) ? 1 : 0;
        }
      }
    }

    pass(input, scratch, horizontal: true, expand: true);
    pass(scratch, input, horizontal: false, expand: true);
    pass(input, scratch, horizontal: true, expand: false);
    pass(scratch, input, horizontal: false, expand: false);
    final tile = source[ty * Sketch._stride + tx];
    for (int y = 0; y < side; y++) {
      for (int x = 0; x < side; x++) {
        final bit = y * side + x;
        if (input[(y + halo) * extent + x + halo] == 0 ||
            !_matches(linkedPaintPixel(tile?[bit] ?? 0, linkedColor)))
          continue;
        (mask ??= Uint8List(Sketch.tilePixels ~/ 8))[bit >> 3] |=
            1 << (bit & 7);
      }
    }
    if (mask != null) closedTileCount++;
    return mask;
  }
}
