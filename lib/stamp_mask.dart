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
    grain = tip.stampGrain;
  }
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
      if (grain != null)
        a *= tip.grainOnCanvas
            ? grain!.sample(px, py)
            : grain!.sample(dx + r, dy + r);
      total += (1 - total) * a;
    }
    return total;
  }
}
