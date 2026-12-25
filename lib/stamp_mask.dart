part of 'sketch.dart';

// Sample the second stamp in document units at each primary impression.
// The primary owns color, path and clipping. Spacing advances the independent
// noise sequence by distance so changing input sample rate does not reseed it.
class _StampMask {
  _StampMask(
    this.tip,
    double scale,
    double pressure,
    double tilt,
    double speed,
    double bearing,
    double travel,
    int seed,
  ) {
    final motion = tip.dynamics!;
    final size = tip.size * scale;
    final index = (travel / math.max(1, size * tip.spacing)).floor();
    strength = tip.opacityAt(pressure) * tip.flow;
    for (int i = 0; i < motion.value('count').round(); i++) {
      final d = motion.dab(
        73871 + index * 8 + i,
        size,
        travel,
        bearing,
        0xff000000,
        speed:speed,
        strokeSeed: seed,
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
      marks.add((
        d.offset,
        math.cos(angle) / r,
        math.sin(angle) / r,
        d.opacity,
        r,
      ));
    }
    treatment = _GrainTreatment.forTip(tip, size, bearing, travel, seed, index);
    grain = treatment?.tile ?? tip.stampGrain;
  }
  late final _GrainTreatment? treatment;
  final LibraryBrush tip;
  late final StampGrainTile? grain;
  late final double strength;
  final marks = <(Offset, double, double, double, double)>[];
  double sample(double x, double y, double px, double py) {
    double total = 0;
    for (final (offset, c, s, opacity, r) in marks) {
      final dx = x - offset.dx, dy = y - offset.dy;
      final u = dx * c + dy * s, v = (dy * c - dx * s) / tip.aspect;
      final dist = tip.shape == 'IMAGE' || tip.shape == 'SQUARE'
          ? math.max(u.abs(), v.abs())
          : math.sqrt(u * u + (tip.shape == 'OVAL' ? 4 : 1) * v * v);
      if (dist > 1) continue;
      var a = tip.shapeAt(u, v) * opacity;
      if (dist > tip.edgeHardness)
        a *= math.pow((1 - dist) / (1 - tip.edgeHardness), 2);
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
