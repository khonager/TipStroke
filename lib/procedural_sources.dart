// Original mathematical masks for references whose pixels were not exported.
// No preview pixels or bundled images are used. Generate once per source off UI.
import 'dart:math' as m;
import 'dart:typed_data';

import 'brush_source.dart';

String? sourceFamily(String id, bool grain) {
  final key = id.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(key);
  if (grain) {
    if (has('blank')) return null;
    if (has('cloud')) return 'mist';
    if (has('fine-hair')) return 'strands';
    if (has('canvas|cotton|oil-board')) return 'weave';
    if (has('dots')) return 'dots';
    if (has('flake')) return 'snow';
    if (has('leather|clay|beach')) return 'pebble';
    if (has('refract|aggate')) return 'ripples';
    if (has('charcoal|grunge|spray|earth')) return 'tooth';
    if (has('summer')) return 'straw';
    if (has('paper|wash|cardboard|bark|crayon')) return 'fibres';
  } else {
    if (has('cloud')) return 'cloud';
    if (has(r'(^|[-_ ])(fat|spray|aerosol|nozzle)([-_ .]|$)')) return 'spray';
    if (has('splash|flicks')) return 'drops';
    if (has('orbs|bokeh')) return 'lens';
    if (has('acrylic|flat-brush|charcoal-block')) return 'bristle';
    if (has('grass|summer')) return 'blades';
    if (has('leaf|bush')) return 'foliage';
    if (has('garden|flower')) return 'petals';
    if (has('disco|hessian')) return 'lattice';
    if (has('brick|earth')) return 'chalk';
    if (has('water|blotch|seashell')) return 'wash';
    if (has('glow|luminous')) return 'glow';
    if (has('soft')) return 'air';
    if (has('spike|flare')) return 'star';
    if (has('flowing|scribble')) return 'filaments';
    if (has('ink2|oval')) return 'nib';
  }
  return null;
}

double _smooth(double t) {
  t = t.clamp(0, 1);
  return t * t * (3 - 2 * t);
}

// Periodic value noise, so paper repeats without a tile edge.
class _Field {
  _Field(m.Random random)
    : values = List.generate(128 * 128, (_) => random.nextDouble());
  final List<double> values;
  double at(int x, int y, int n) => values[(y % n) * 128 + x % n];
  double noise(double u, double v, int n) {
    final x = u * n, y = v * n, a = x.floor(), b = y.floor();
    final tx = _smooth(x - a), ty = _smooth(y - b);
    return (1 - ty) * (at(a, b, n) * (1 - tx) + at(a + 1, b, n) * tx) +
        ty * (at(a, b + 1, n) * (1 - tx) + at(a + 1, b + 1, n) * tx);
  }
}

BrushSource proceduralSource(String id, String family) {
  const side = 128;
  final seed = id.toLowerCase().codeUnits.fold<int>(
    17,
    (v, c) => (v * 31 + c) & 0x7fffffff,
  );
  final random = m.Random(seed);
  final field = _Field(random);
  final dots = <({double x, double y, double radius})>[];
  if (family == 'drops' || family == 'cloud' || family == 'snow') {
    for (int i = 0; i < (family == 'cloud' ? 32 : 96); i++) {
      final theta = random.nextDouble() * 2 * m.pi;
      final r = m.sqrt(random.nextDouble()) * (family == 'cloud' ? .65 : 1);
      final s = random.nextDouble();
      dots.add((
        x: r * m.cos(theta),
        y: r * m.sin(theta),
        radius: family == 'cloud' ? .12 + .32 * s : .009 + .115 * s * s * s,
      ));
    }
  }
  double mask(double u, double v) {
    final x = 2 * u - 1,
        y = 2 * v - 1,
        r = m.sqrt(x * x + y * y),
        a = m.atan2(y, x);
    final edge = _smooth((1 - r) * 6);
    final n = field.noise(u, v, 5),
        fine = field.noise(u, v, 36),
        dust = field.noise(u, v, 128);
    final f = .4 * n + .3 * field.noise(u, v, 12) + .18 * fine + .12 * dust;
    double stripe(double z, double width) =>
        _smooth((width - ((z + .5) % 1 - .5).abs()) * 14);
    switch (family) {
      case 'cloud':
        // Warp lobe boundaries at several scales; preserve translucent gaps.
        final xx = x + .38 * (f - .5),
            yy = y + .32 * (field.noise(u + .32, v, 9) - .5);
        double peak = 0;
        for (final d in dots) {
          final dx = xx - d.x, dy = yy - d.y;
          peak = m.max(peak, 1 - (dx * dx + dy * dy) / (d.radius * d.radius));
        }
        // Keep most of the volume translucent when overlapping lobes.
        // Only peaks in the turbulence field catch bright highlights.
        final density = _smooth(2.8 * f - 1.02);
        return edge *
            (_smooth(peak) * (.028 + .92 * density + .16 * _smooth(1 - r * 2)) +
                .065 * _smooth((1 - r) * 2) * f);
      case 'spray':
        // A dense cone of atomized paint. The diffuse film falls off faster
        // than the individual droplets, leaving isolated particles at the rim.
        final radius = r + .07 * (n - .5);
        final film = _smooth((.87 - radius) * 1.50);
        final probability = .55 * _smooth((1 - radius) * 1.45);
        final droplet = _smooth((probability - dust) * 28);
        return edge * (film * (.57 + .12 * fine) + droplet * .31);
      case 'snow':
      case 'drops':
        double peak = 0;
        for (final d in dots) {
          final dx = x - d.x, dy = y - d.y;
          peak = m.max(peak, 1 - (dx * dx + dy * dy) / (d.radius * d.radius));
        }
        return _smooth(peak * 3) * (family == 'snow' ? 1 : edge);
      case 'straw':
        return .15 + .85 * _smooth(1.8 * field.noise(u, .1 * v, 40) - .4);
      case 'foliage':
        final vein = y + .17 * m.sin(x * 4);
        return _smooth((1 - x * x - 6 * vein * vein + .28 * (n - .5)) * 8) *
            (.48 + .52 * f) *
            (.45 + .55 * _smooth(vein.abs() * 22));
      case 'mist':
        return .56 + .42 * _smooth(1.8 * f - .29);
      case 'strands':
        return stripe(v * 13 + .24 * m.sin(u * 6.283), .13) * (.4 + .6 * f);
      case 'filaments':
        return edge * stripe(9 * y + .42 * m.sin(x * 3 + n), .11);
      case 'weave':
        return .16 +
            .32 * stripe(u * 23, .32) +
            .26 * stripe(v * 26, .31) +
            .24 * dust;
      case 'dots':
        return stripe(u * 10, .32) * stripe(v * 10, .32);
      case 'pebble':
        return .1 + .9 * _smooth((field.noise(u, v, 17) - .2) * 2);
      case 'ripples':
        return .12 + .88 * stripe(3 * u + 6 * f, .26);
      case 'tooth':
        return _smooth((dust * .55 + fine * .35 + n * .1 - .33) * 3);
      case 'fibres':
        return .12 +
            .8 * _smooth(f + .52 * (dust - .5) + .17 * m.sin(v * 163.36));
      case 'glow':
        // Compact emitter with a broader, faint penumbra. Color comes
        // from the selected pigment and the stamp compositing mode.
        return edge * (.90 * m.exp(-38 * r * r) + .10 * m.exp(-4 * r * r));
      case 'air':
        return edge * m.exp(-5 * r * r);
      case 'lens':
        return _smooth((.82 - r) * 35) * (.22 + .77 * _smooth((r - .63) * 6));
      case 'bristle':
        return _smooth((.85 - x.abs() - .3 * f) * 13) *
            _smooth((.83 - y.abs()) * 10) *
            (.06 + .94 * field.noise(u, .03 * v, 96));
      case 'blades':
        return edge *
            stripe(5 * x + 2 * y * y + n, .25 * (1 - y)) *
            _smooth(1 - y);
      case 'petals':
        final petals = 3 + seed % 7;
        return _smooth(
              (.54 + .33 * m.cos(petals * a) - r + .13 * (f - .5)) * 17,
            ) *
            (.5 + .5 * n);
      case 'lattice':
        return edge * m.max(stripe(7 * x + .15 * n, .13), stripe(7 * y, .14));
      case 'chalk':
        return edge *
            _smooth((.41 - y.abs() + .25 * (n - .5)) * 8) *
            (.16 + .84 * dust);
      case 'wash':
        return _smooth((.72 + .53 * (f - .5) - r) * 11) *
            (.13 + .35 * f + .47 * r);
      case 'star':
        return edge *
            (m.exp(-12 * r * r) +
                m.exp(-26 * r * (m.sin(2 * a)).abs()) * (1 - r));
      case 'nib':
        return _smooth((1 - x * x - 4 * y * y) * 12);
      default:
        throw ArgumentError(family);
    }
  }

  final data = Uint8List(side * side);
  for (int i = 0; i < data.length; i++) {
    data[i] = (255 * mask((i % side + .5) / side, (i ~/ side + .5) / side))
        .round()
        .clamp(0, 255);
  }
  // Source names seed different turbulence fields. Keep a bright seed
  // from filling the whole stroke after several overlapping dabs.
  if (family == 'cloud') {
    final mean = data.reduce((a, b) => a + b) / data.length;
    const ceiling = 255 * .18;
    if (mean > ceiling) {
      for (int i = 0; i < data.length; i++) {
        data[i] = (data[i] * ceiling / mean).round();
      }
    }
  }
  return (coverage: data, width: side, height: side);
}
