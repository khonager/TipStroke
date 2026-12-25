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
    double release = 0,
  }) {
    final motion = tip.dynamics!;
    box = tip.shape == 'IMAGE' || tip.shape == 'SQUARE';
    smoothImage = tip.shape == 'IMAGE' && tip.smoothShape
        ? tip.shapePixels
        : null;
    hardness = tip.edgeHardness;
    final size = tip.size * scale;
    final index =
        sequence ?? (travel / math.max(1, size * tip.spacing)).floor();
    strength = tip.opacityAt(pressure) * (sequence == null ? tip.flow : 1.0);
    for (int i = 0; i < motion.value('count').round(); i++) {
      final d = motion.dab(
        73871 + index * 8 + i,
        size,
        travel,
        bearing,
        0xff000000,
        speed: speed,
        strokeSeed: seed,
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
      ));
    }
    treatment = _GrainTreatment.forTip(tip, size, bearing, travel, seed, index);
    grain = treatment?.tile ?? tip.stampGrain;
  }
  late final _GrainTreatment? treatment;
  final LibraryBrush tip;
  late final StampGrainTile? grain;
  late final double strength, hardness;
  late final bool box;
  late final Uint8List? smoothImage;

  // Keep the same bilinear weights and order as shapeAt. On the interior
  // there is no clamping. Skip empty texels before filtering and grain.
  double _shape(double u, double v) {
    final data = smoothImage;
    if (data == null) return tip.shapeAt(u, v);
    final w = tip.shapeWidth, h = tip.shapeHeight;
    final x = (u + 1) * .5 * w - .5, y = (v + 1) * .5 * h - .5;
    final i = x.floor(), j = y.floor();
    if (i < 0 || j < 0 || i + 1 >= w || j + 1 >= h) return tip.shapeAt(u, v);
    final p = j * w + i;
    final a = data[p], b = data[p + 1], c = data[p + w], d = data[p + w + 1];
    if ((a | b | c | d) == 0) return 0;
    final tx = x - i, ty = y - j;
    return ((a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty) /
        255;
  }

  double radiusX = 0, radiusY = 0;
  final marks = <(Offset, double, double, double, double, double)>[];
  double sample(double x, double y, double px, double py) {
    double total = 0;
    for (int i = 0; i < marks.length; i++) {
      final (offset, c, s, opacity, r, extent) = marks[i];
      final dx = x - offset.dx, dy = y - offset.dy;
      if (dx.abs() > extent || dy.abs() > extent) continue;
      final u = dx * c + dy * s, v = (dy * c - dx * s) / tip.aspect;
      final dist = box
          ? math.max(u.abs(), v.abs())
          : math.sqrt(u * u + (tip.shape == 'OVAL' ? 4 : 1) * v * v);
      if (dist > 1) continue;
      var a = _shape(u, v) * opacity;
      if (a == 0) continue;
      if (dist > hardness) a *= math.pow((1 - dist) / (1 - hardness), 2);
      if (treatment != null) {
        a = treatment!.apply(a, dx, dy, px, py);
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
  ) {
    final d = b.dynamics;
    if (d == null ||
        !b.usesStamps ||
        b.grainType == 'NONE' ||
        b.grainDepth == 0)
      return null;
    if (b.grainMode == 1 &&
        !StampDynamics.grainInputs.any((k) => d.value(k) != 0))
      return null;
    return _GrainTreatment(b, d, diameter, angle, travel, seed, index);
  }

  _GrainTreatment(
    LibraryBrush b,
    StampDynamics d,
    double diameter,
    double angle,
    double travel,
    int seed,
    int index,
  ) : tile = b.grainTile(true)!,
      mode = b.grainMode,
      canvas = b.grainOnCanvas {
    final turn = angle * d.value('grainTurn');
    final scale =
        1 / (1 + d.value('grainZoom') * ((diameter / 64).clamp(.05, 32) - 1));
    c = math.cos(turn) * scale;
    s = math.sin(turn) * scale;
    final offset = b.grainScale * d.value('grainOffset');
    ox =
        offset * StampDynamics.noise(seed, 53) +
        (canvas ? 0 : travel * scale * (1 - d.value('grainSlip')));
    oy = offset * StampDynamics.noise(seed, 54);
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
  late final double c, s, ox, oy, contrast, bias, depth;
  double apply(double shape, double x, double y, double px, double py) {
    if (shape == 0) return 0;
    final v = canvas
        ? tile.sample(px + ox, py + oy)
        : tile.sample(ox + x * c + y * s, oy + y * c - x * s);
    final g = (v * contrast + bias).clamp(0.0, 1.0);
    return shape + depth * (mixMask(shape, g, mode) - shape);
  }
}

// Advance in arc length, independently of primary scatter, repeats and input
// segmentation. A primary impression only samples mask marks already laid down.
// Retain a bounded moving window. Never allocate a second document or layer.
class _MaskPath {
  _MaskPath(LibraryBrush primary, this.diameter, this.pixelSize, this.seed)
    : tip = primary.secondary!,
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

  void begin(
    Offset p,
    double pressure,
    double tilt,
    double speed,
    double bearing,
  ) {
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

  // 64 x 64 alpha tiles, limited to 1 MiB. Rasterize on demand only where
  // the primary samples. A short stamp journal handles first visits to a tile.
  final _tiles = <int, _MaskBlock>{};
  final _history = <({Offset center, _StampMask dab})>[];
  void _emit(
    Offset p,
    double pressure,
    double tilt,
    double speed,
    double bearing,
    double travel,
  ) {
    peakPressure = math.max(peakPressure, pressure);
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
      release: (peakPressure - pressure).clamp(0.0, 1.0),
    );
    if (_history.length == 16) _history.removeAt(0);
    _history.add((center: p, dab: m));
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
    final key = ((y >> 6) << 32) ^ (x >> 6).toUnsigned(32);
    if (_last == null || key != _key) {
      _key = key;
      var tile = _tiles[key];
      if (tile == null) {
        if (_tiles.length >= 48) _tiles.remove(_tiles.keys.first);
        tile = _tiles[key] = _MaskBlock();
      }
      _last = tile;
    }
    final block = _last!;
    final offset = (y & 63) * 64 + (x & 63);
    if (block.generations[offset] != sequence) {
      double alpha = block.alpha[offset] / 255;
      final start = math.max(
        0,
        block.generations[offset] + _history.length - sequence,
      );
      for (int i = start; alpha < 1 && i < _history.length; i++) {
        final mark = _history[i];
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
      block.generations[offset] = sequence;
      block.alpha[offset] = (alpha * 255).round().clamp(0, 255);
    }
    return block.alpha[offset] / 255;
  }
}

class _MaskBlock {
  final alpha = Uint8List(4096);
  final generations = Uint32List(4096);
}
