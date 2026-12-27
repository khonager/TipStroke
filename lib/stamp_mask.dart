part of 'sketch.dart';

// A single secondary impression. Legacy pairs derive their noise index from
// primary travel. Independent pairs use their own sequence and path positions.
class _StampMask {
  _StampMask(
    this.tip,
    double scale,
    double pressure,
    double tilt,
    double speed,
    double bearing,
    double travel,
    int seed, {
    int? sequence,
    Offset displacement = Offset.zero,
    double? continuousBearing,
    double release = 0,
  }) {
    final motion = tip.dynamics!;
    box = tip.shape == 'IMAGE' || tip.shape == 'SQUARE';
    hardness = tip.edgeHardness;
    image = tip.shape == 'IMAGE' && tip.smoothShape ? tip.shapePixels : null;
    final size = tip.size * scale;
    final index =
        sequence ?? (travel / math.max(1, size * tip.spacing)).floor();
    strength = tip.opacityAt(pressure) * (sequence == null ? tip.flow : 1.0);
    final n = motion.impressions(73871 + index * 8, seed);
    for (int i = 0; i < n; i++) {
      final d = motion.dab(
        73871 + index * 8 + i,
        size,
        travel,
        bearing,
        0xff000000,
        speed: speed,
        strokeSeed: seed,
        mask: true,
        continuousBearing: continuousBearing,
        release: release,
        pressure: pressure,
        tilt: tilt,
      );
      final angle = tip.angle + d.angle;
      final r = math.max(
        .75,
        size *
            d.size *
            tip.widthAt(pressure) *
            tip.widthAtSpeed(speed, size) *
            (1 + tip.tiltSize * (tilt / 1.2).clamp(0, 1)) /
            2,
      );
      final extent =
          (tip.shape == 'SQUARE' || tip.shape == 'IMAGE' ? math.sqrt2 : 1) * r;
      radiusX = math.max(radiusX, d.offset.dx.abs() + extent);
      radiusY = math.max(radiusY, d.offset.dy.abs() + extent);
      marks.add((
        d.offset,
        math.cos(angle) / r,
        math.sin(angle) / r,
        d.opacity,
        r,
        extent,
        motion.reflection(73871 + index * 8 + i, seed),
      ));
    }
    treatment = _GrainTreatment.forTip(
      tip,
      size,
      bearing,
      travel,
      seed,
      index,
      displacement,
    );
    grain = treatment?.tile ?? tip.stampGrain;
    final tile = grain;
    fixed = treatment == null && tip.grainOnCanvas && tile?.unitGrid == true
        ? tile
        : null;
    solidRound = (fixed != null || tile == null) &&
        tip.shape == 'ROUND' && hardness == 1;
  }

  late final StampGrainTile? fixed;
  late final bool solidRound;
  late final _GrainTreatment? treatment;
  final LibraryBrush tip;
  late final StampGrainTile? grain;
  late final double strength, hardness;
  late final bool box;
  late final Uint8List? image;
  double radiusX = 0, radiusY = 0;
  final marks = <(Offset, double, double, double, double, double, int)>[];
  double sample(double x, double y, double px, double py) {
    // The secondary mask is sampled in document coordinates. A fixed
    // nearest grid is identical for every impression at this location.
    final grid = fixed;
    double weight = 1;
    if (grid != null) {
      final wrap = grid.width - 1;
      weight = grid.samples[(py.floor() & wrap) * grid.width + (px.floor() & wrap)] / 255;
      if (weight == 0) return 0;
    }
    double total = 0;
    for (int i = 0; i < marks.length; i++) {
      final (offset, c, s, opacity, r, extent, reflection) = marks[i];
      final dx = x - offset.dx, dy = y - offset.dy;
      if (dx.abs() > extent || dy.abs() > extent) continue;
      final u = dx * c + dy * s, v = (dy * c - dx * s) / tip.aspect;
      if (solidRound) {
        if (math.sqrt(u * u + v * v) <= 1) {
          total += (1 - total) * (opacity * weight);
        }
        continue;
      }
      final dist = box
          ? math.max(u.abs(), v.abs())
          : math.sqrt(u * u + (tip.shape == 'OVAL' ? 4 : 1) * v * v);
      if (dist > 1) continue;
      final sx = reflection.isOdd ? -u : u, sy = reflection >= 2 ? -v : v;
      final data = image;
      var a =
          (data == null
              ? tip.shapeAt(sx, sy)
              : smoothImageAt(data, tip.shapeWidth, tip.shapeHeight, sx, sy)) *
          opacity;
      if (a == 0) continue;
      if (dist > hardness) a *= math.pow((1 - dist) / (1 - hardness), 2);
      if (treatment != null) {
        final roll = treatment!.roll;
        a = treatment!.apply(
          a,
          dx + offset.dx * roll,
          dy + offset.dy * roll,
          px,
          py,
        );
      } else if (grid != null) {
        a *= weight;
      } else if (grain != null)
        a *= tip.grainOnCanvas
            ? grain!.sample(px, py)
            : grain!.sample(dx + r, dy + r);
      total += (1 - total) * a;
    }
    return total;
  }
}

// Keep old packages on their original filtered tile path. Resolve all phase,
// rotation and tonal controls once per impression, outside the pixel loop.
class _GrainTreatment {
  static _GrainTreatment? forTip(
    LibraryBrush b,
    double diameter,
    double angle,
    double travel,
    int seed,
    int index,
    Offset displacement,
  ) {
    final d = b.dynamics;
    if (d == null ||
        !b.usesStamps ||
        b.grainType == 'NONE' ||
        b.grainDepth == 0)
      return null;
    if (!d.vectorGrain &&
        b.grainMode == 1 &&
        !StampDynamics.grainInputs.any((k) => d.value(k) != 0))
      return null;
    return _GrainTreatment(
      b,
      d,
      diameter,
      angle,
      travel,
      seed,
      index,
      displacement,
    );
  }

  _GrainTreatment(
    LibraryBrush b,
    StampDynamics d,
    double diameter,
    double angle,
    double travel,
    int seed,
    int index,
    Offset displacement,
  ) : tile = b.grainTile(true)!,
      mode = b.grainMode,
      canvas = b.grainOnCanvas {
    final turn = angle * d.value('grainTurn');
    final scale =
        1 / (1 + d.value('grainZoom') * ((diameter / 64).clamp(.05, 32) - 1));
    c = math.cos(turn) * scale;
    s = math.sin(turn) * scale;
    final offset = b.grainScale * d.value('grainOffset');
    final movement = 1 - d.value('grainSlip');
    roll = d.vectorGrain && !canvas ? movement : 0;
    // At full roll the local displacement cancels the moving dab center.
    // Old packages retain their one-dimensional distance phase.
    ox =
        offset * StampDynamics.noise(seed, 53) +
        (canvas
            ? 0
            : d.vectorGrain
            ? (displacement.dx * c + displacement.dy * s) * roll
            : travel * scale * movement);
    oy =
        offset * StampDynamics.noise(seed, 54) +
        (displacement.dy * c - displacement.dx * s) * roll;
    contrast = math.pow(4, d.value('grainContrast')).toDouble();
    bias = .5 * (1 - contrast) + d.value('grainBrightness');
    final depthFloor = math.min(b.grainDepth, d.value('grainFloor'));
    depth =
        b.grainDepth -
        (b.grainDepth - depthFloor) *
            d.value('grainVariation') *
            StampDynamics.noise(index, 55);
  }
  final StampGrainTile tile;
  final bool canvas;
  final int mode;
  late final double c, s, ox, oy, contrast, bias, depth, roll;
  double apply(double shape, double x, double y, double px, double py) {
    if (shape == 0) return 0;
    final v = canvas
        ? tile.sample(px + ox, py + oy)
        : tile.sample(ox + x * c + y * s, oy + y * c - x * s);
    return combine(shape, v);
  }

  @pragma('vm:prefer-inline')
  double combine(double shape, double v) {
    final g = Sketch._unit(v * contrast + bias);
    final mixed = mode == 1 ? shape * g : mixMask(shape, g, mode);
    return shape + depth * (mixed - shape);
  }
}

// Unrotated grain is separable. Reuse exact texel indices and
// fractions along each axis without storing a resampled image.
class _GrainGrid {
  static const limit = 4096;
  final _left = Uint32List(limit);
  final _right = Uint32List(limit);
  final _weight = Float64List(limit);

  int _top = 0, _bottom = 0;
  double _t = 0;

  // A suspended impression can be entered many times. Retain only the
  // scalar inputs that determine horizontal coordinates, never source bytes.
  (int, int, int, double, bool, bool, double, double, double)? _columns;

  void prepare(_GrainTreatment grain, int left, int right, double cx) {
    final tile = grain.tile, w = tile.width;
    final columns = (left, right, w, tile.period, tile.smooth, grain.canvas,
        grain.ox, grain.canvas ? 0.0 : grain.c, grain.canvas ? 0.0 : cx);
    if (_columns == columns) return;
    _columns = columns;

    for (int x = left; x < right; x++) {
      final px = grain.canvas
          ? x + grain.ox
          : grain.ox + (x + .5 - cx) * grain.c;
      final column = px / tile.period * w;
      if (!tile.smooth) {
        _left[x - left] = column.floor() % w;
        continue;
      }
      final u = column - .5;
      final i = u.floor(), a = i % w;
      _left[x - left] = a;
      _right[x - left] = a + 1 == w ? 0 : a + 1;
      _weight[x - left] = u - i;
    }
  }

  void row(_GrainTreatment grain, int y, double dy) {
    final tile = grain.tile;
    final py = grain.canvas ? y + grain.oy : grain.oy + dy * grain.c;
    final row = py / tile.period * tile.height;
    if (!tile.smooth) {
      _top = (row.floor() % tile.height) * tile.width;
      return;
    }
    final v = row - .5;
    final j = v.floor(), b = j % tile.height;
    _top = b * tile.width;
    _bottom = b + 1 == tile.height ? 0 : _top + tile.width;
    _t = v - j;
  }

  @pragma('vm:prefer-inline')
  double sample(int x, Uint8List p, bool smooth) {
    if (!smooth) return p[_top + _left[x]] / 255;
    final l = _left[x], r = _right[x], t = _weight[x];
    final a = p[_top + l] * (1 - t) + p[_top + r] * t;
    final b = p[_bottom + l] * (1 - t) + p[_bottom + r] * t;
    return (a * (1 - _t) + b * _t) / 255;
  }
}

typedef _MaskMark = ({Offset center, _StampMask dab});

// Advance in arc length, independently of primary scatter, repeats and input
// segmentation. A primary impression only samples mask marks already laid down.
// Retain a bounded moving window. Never allocate a second document or layer.
class _MaskPath {
  _MaskPath(LibraryBrush primary, this.diameter, this.pixelSize, this.seed,
      this.trackBounds, this._spares)
    : _prefix = primary.combineMode == 20 ? [] : null,
      tip = primary.secondary!,
      base = primary.size;
  final LibraryBrush tip;
  final double base, pixelSize;
  late final bool maximum = tip.maxTransfer || !tip.studio.buildUp;
  final int seed;
  double diameter;
  int sequence = 0;
  double next = 0, peakPressure = 0;
  double _interval(double pressure, double speed) => math.max(
    1 / pixelSize,
    step * tip.dynamics!.interval(seed ^ 73871, sequence - 1, pressure, speed),
  );
  double get step =>
      math.max(1.0, diameter * tip.size / base * tip.spacing.clamp(.02, 2.0)) /
      pixelSize;
  void resize(double value) {
    final prior = step;
    diameter = value;
    next *= step / prior;
  }

  late Offset _origin;
  double? _bearing;

  void begin(
    Offset p,
    double pressure,
    double tilt,
    double speed,
    double bearing,
  ) {
    _origin = p;
    _emit(p, pressure, tilt, speed, bearing, 0);
    next = _interval(pressure, speed);
  }

  void advance(
    Offset from,
    Offset delta,
    double length,
    double limit,
    double p0,
    double p1,
    double t0,
    double t1,
    double speed,
    double travelled,
  ) {
    while (next <= limit) {
      final t = next / length;
      _emit(
        from + delta * t,
        lerpDouble(p0, p1, t)!,
        lerpDouble(t0, t1, t)!,
        speed,
        delta.direction,
        (travelled + next) * pixelSize,
      );
      next += math.max(_interval(lerpDouble(p0, p1, t)!, speed), length / 8192);
    }
  }

  void finishSegment(double distance) {
    next -= distance;
  }

  // 64 x 64 alpha tiles, including at most 24 KiB of deferred bits.
  // Total pixel storage stays below 1 MiB. Rasterize only where
  // the primary samples. A short stamp journal handles first visits to a tile.
  static const blockLimit = 48;
  final bool trackBounds;
  final List<_MaskBlock>? _spares;
  final _tiles = <int, _MaskBlock>{};
  // Union over the whole contact, including marks that have fallen out of
  // the 16-entry journal. A previously covered pixel must remain reachable.
  int left = 1 << 30, top = 1 << 30, right = -(1 << 30), bottom = -(1 << 30);
  final _history = <_MaskMark>[];

  // Hard Mix maps a fully covered primary to one for any secondary.
  // Keep a bounded set of visit times instead of sampling invisible ink.
  // Later visits may hit a thin rim. They need the exact byte produced
  // after EACH earlier visit, including gaps and the 16-mark cutoff.
  final List<_MaskMark>? _prefix;

  // Only primary visits need bits. A denser secondary can cross several
  // generations between visits. Retain the true endpoints so resolving
  // the rim still rounds coverage at each visit and uses its 16-mark tail.
  // Keep the original synchronous prefix and a bounded worker journal.
  static const _workerLimit = 96;
  late final _endpoints = <int>[];
  int _visit = 0;

  bool prepareVisit() {
    if (_prefix == null || sequence == 0) return false;
    if (_spares == null) {
      if (sequence > 32) return false;
      _visit = 1 << (sequence - 1);
      return true;
    }
    if (sequence > _workerLimit) return false;
    if (_endpoints.isEmpty || _endpoints.last != sequence) {
      if (_endpoints.length == 32) return false;
      _endpoints.add(sequence);
    }
    _visit = 1 << (_endpoints.length - 1);
    return true;
  }

  // Reuse only a proof about the same immutable image bytes. The user
  // can replace a mask or edit its tonal settings between row slices.
  // The worker also owns any procedural grain for its entire contact.
  Uint8List? _checkedImage;
  double _contrast = 0, _bias = 0;
  bool _neutral = false;
  bool neutralGrain(_GrainTreatment t, LibraryBrush brush) {
    final samples = t.tile.samples;
    if (t.mode != 1 || t.tile.smooth || !(t.bias > 0) ||
        samples.length > 65536) return false;
    if (identical(samples, _checkedImage) &&
        t.contrast == _contrast && t.bias == _bias) return _neutral;
    if (_spares == null && !identical(samples, brush.mask)) return false;
    _checkedImage = samples;
    _contrast = t.contrast;
    _bias = t.bias;
    return _neutral = samples.every(
      (v) => v / 255 * t.contrast + t.bias >= 1,
    );
  }

  // A fully opaque run still visits exactly the same blocks, including
  // FIFO eviction and the occasional previously materialized pixel.
  void opaqueRun(int x, int end, int y, Offset origin) {
    final visit = _visit;
    while (x < end) {
      final block = blockAt(x, y);
      final tags = block.deferred ??= Uint32List(128);
      final generations = block.generations;
      final limit = math.min(end, x + 64 - (x & 63));
      var i = (y & 63) * 64 + (x & 63);
      for (; x < limit; x++, i++) {
        final previous = generations[i], word = i >> 5, bit = 1 << (i & 31);
        if (previous == 0) {
          tags[word] |= bit;
          generations[i] = visit;
        } else if ((tags[word] & bit) != 0) {
          generations[i] = previous | visit;
        } else if (previous != sequence && block.alpha[i] != 255) {
          _update(block, i, x, y, origin);
        }
      }
    }
  }

  // Batch only a whole word whose 32 positions are already deferred.
  // Resolving a bit materializes a positive generation. It can never
  // rejoin this word before block reset. FIFO block visitation is unchanged.
  int trialRun(int x, int end, int y, Offset origin) {
    int count = 0;
    final visit = _visit;
    while (x < end) {
      final block = blockAt(x, y);
      final tags = block.deferred ??= Uint32List(128);
      final generations = block.generations;
      final limit = math.min(end, x + 64 - (x & 63));
      var i = (y & 63) * 64 + (x & 63);
      for (; x < limit; x++, i++) {
        // A fully deferred word cannot acquire new deferred pixels before
        // reset. Each resolve permanently clears its bit for this block.
        if ((i & 31) == 0 && limit - x >= 32 &&
            tags[i >> 5] == 0xffffffff) {
          (block.sharedVisits ??= Uint32List(128))[i >> 5] |= visit;
          count++;
          x += 31;
          i += 31;
          continue;
        }
        final previous = generations[i], word = i >> 5, bit = 1 << (i & 31);
        if (previous == 0) {
          tags[word] |= bit;
          generations[i] = visit;
        } else if ((tags[word] & bit) != 0) {
          generations[i] = previous | visit;
        } else if (previous != sequence && block.alpha[i] != 255) {
          _update(block, i, x, y, origin);
        }
      }
    }
    return count;
  }

  @pragma('vm:prefer-inline')
  bool deferOpaque(int x, int y) {
    // Visit the same blocks in the same order, even across FIFO eviction.
    final block = blockAt(x, y);
    final i = (y & 63) * 64 + (x & 63);
    final tags = block.deferred ??= Uint32List(128);
    final word = i >> 5, bit = 1 << (i & 31);
    if ((tags[word] & bit) == 0) {
      if (block.generations[i] != 0) return false;
      tags[word] |= bit;
    }
    // Until the first real read, reuse the otherwise empty generation.
    block.generations[i] |= _visit;
    return true;
  }

  void _emit(
    Offset p,
    double pressure,
    double tilt,
    double speed,
    double bearing,
    double travel,
  ) {
    peakPressure = math.max(peakPressure, pressure);
    _bearing = tip.dynamics!.unwrap(bearing, _bearing);
    final m = _StampMask(
      tip,
      diameter / base,
      pressure,
      tilt,
      speed,
      bearing,
      travel,
      seed,
      sequence: sequence++,
      continuousBearing: _bearing,
      displacement: (p - _origin) * pixelSize,
      release: (peakPressure - pressure).clamp(0.0, 1.0),
    );
    if (trackBounds) {
      // Same conservative radius test as sample(), with a one-pixel margin.
      left = math.min(left, (p.dx - m.radiusX / pixelSize - 1).floor());
      top = math.min(top, (p.dy - m.radiusY / pixelSize - 1).floor());
      right = math.max(right, (p.dx + m.radiusX / pixelSize + 1).ceil());
      bottom = math.max(bottom, (p.dy + m.radiusY / pixelSize + 1).ceil());
    }
    if (_history.length == 16) _history.removeAt(0);
    _history.add((center: p, dab: m));
    if (sequence <= (_spares == null ? 32 : _workerLimit)) {
      _prefix?.add(_history.last);
    }
  }

  _MaskBlock? _last;
  int _key = -1;
  double sample(
    int x,
    int y,
    int copy,
    BrushAids aids,
    Size size,
    Offset origin,
  ) {
    if (copy != 0) {
      final p = aids.copyPoint(
        Offset(x + .5, y + .5),
        aids.mirrorCopies - copy,
        size,
      );
      x = p.dx.floor();
      y = p.dy.floor();
    }
    final block = blockAt(x, y);
    final offset = (y & 63) * 64 + (x & 63);
    // Saturated alpha is invariant under both maximum and accumulation.
    if (block.alpha[offset] == 255) return 1;
    final tags = block.deferred;
    if (tags != null && (tags[offset >> 5] & (1 << (offset & 31))) != 0) {
      _resolve(block, offset, x, y, origin);
    }
    if (block.generations[offset] != sequence) {
      _update(block, offset, x, y, origin);
    }
    return block.alpha[offset] / 255;
  }

  @pragma('vm:prefer-inline')
  _MaskBlock blockAt(int x, int y) {
    final key = ((y >> 6) << 32) ^ (x >> 6).toUnsigned(32);
    if (_last == null || key != _key) _enter(key);
    return _last!;
  }

  void _enter(int key) {
    _key = key;
    var tile = _tiles[key];
    if (tile == null) {
      if (_tiles.length >= blockLimit) {
        // Preserve FIFO eviction and clear both fields before the new
        // coordinates can observe coverage from the old block.
        tile = _tiles.remove(_tiles.keys.first)!;
        tile.reset();
      } else if (_spares case final spare? when spare.isNotEmpty) {
        tile = spare.removeLast()..reset();
      } else {
        tile = _MaskBlock();
      }
      _tiles[key] = tile;
    }
    _last = tile;
  }

  void _resolve(_MaskBlock block, int i, int x, int y, Offset origin) {
    var previous = 0, coverage = 0, pending = block.generations[i];
    if (showInkExperiments) pending |= block.sharedVisits?[i >> 5] ?? 0;
    while (pending != 0 && coverage != 255) {
      final bit = (pending & -pending).bitLength;
      final end = _spares == null ? bit : _endpoints[bit - 1];
      coverage = _accumulate(
        _prefix!, math.max(previous, end - 16), end, coverage, x, y, origin,
      );
      previous = end;
      pending &= pending - 1;
    }
    block.deferred![i >> 5] &= ~(1 << (i & 31));
    block.generations[i] = previous;
    block.alpha[i] = coverage;
  }

  void _update(_MaskBlock block, int offset, int x, int y, Offset origin) {
    final start = math.max(0, block.generations[offset] + _history.length - sequence);
    block.alpha[offset] = _accumulate(
      _history, start, _history.length, block.alpha[offset], x, y, origin,
    );
    block.generations[offset] = sequence;
  }

  @pragma('vm:prefer-inline')
  int _accumulate(List<_MaskMark> history,
      int start, int end, int coverage, int x, int y, Offset origin) {
    double alpha = coverage / 255;
    for (int i = start; alpha < 1 && i < end; i++) {
      final mark = history[i];
      final dx = (x + .5 - mark.center.dx) * pixelSize;
      final dy = (y + .5 - mark.center.dy) * pixelSize;
      if (dx.abs() > mark.dab.radiusX || dy.abs() > mark.dab.radiusY)
        continue;
      final a =
          mark.dab.sample(
            dx,
            dy,
            x * pixelSize + origin.dx,
            y * pixelSize + origin.dy,
          ) *
          mark.dab.strength;
      alpha = maximum ? math.max(alpha, a) : alpha + (1 - alpha) * a;
    }
    return (alpha * 255).round().clamp(0, 255);
  }
}

class _MaskBlock {
  void reset() {
    generations.fillRange(0, 4096, 0);
    alpha.fillRange(0, 4096, 0);
    sharedVisits?.fillRange(0, 128, 0);
    deferred?.fillRange(0, 128, 0);
  }

  Uint32List? sharedVisits;
  Uint32List? deferred;
  final alpha = Uint8List(4096);
  final generations = Uint32List(4096);
}
