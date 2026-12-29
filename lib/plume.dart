// Both styles sweep tapered curves. Fur follows the path, flame rises in
// document space. All distances are fractions of the pressure-scaled size.
class Plume {
  Plume(
    this.fire,
    this.length,
    this.density,
    this.bend,
    this.width,
    this.variation, [
    this.tint,
  ]);

  final bool fire;
  double length, density, bend, width, variation;
  int? tint;
  int? glowColor, coreColor, sparkColor;

  Map<String, int> get accents => {
    if (glowColor != null) 'glowColor': glowColor!,
    if (coreColor != null) 'coreColor': coreColor!,
    if (sparkColor != null) 'sparkColor': sparkColor!,
  };

  Map<String, dynamic> get fields => {
    'kind': fire ? 'fire' : 'fur',
    'length': length,
    'density': density,
    'bend': bend,
    'width': width,
    'variation': variation,
    ...accents,
    if (tint != null) 'tint': tint,
  };

  factory Plume.read(dynamic data) {
    if (data is! Map || !['fire', 'fur'].contains(data['kind'])) {
      throw const FormatException('Unknown plume style.');
    }
    double field(String key, [double min = 0, double max = 1]) {
      final v = data[key];
      if (v is! num || !v.isFinite || v < min || v > max) {
        throw FormatException('Invalid plume $key.');
      }
      return v.toDouble();
    }

    final tint = data['tint'];
    if (tint != null &&
        (tint is! int || tint < 0xff000000 || tint > 0xffffffff)) {
      throw const FormatException('Invalid flame color.');
    }
    int? accent(String key) {
      final value = data[key];
      return value is int && value >= 0xff000000 && value <= 0xffffffff
          ? value
          : null;
    }

    return Plume(
        data['kind'] == 'fire',
        field('length', .2, 2),
        field('density'),
        field('bend'),
        field('width'),
        field('variation'),
        tint,
      )
      ..glowColor = accent('glowColor')
      ..coreColor = accent('coreColor')
      ..sparkColor = accent('sparkColor');
  }

  static final furRecipes = {
    'Velvet': Plume(false, .38, .94, .18, .28, .32),
    'Fox': Plume(false, .95, .8, .42, .48, .56),
    'Silk': Plume(false, 1.72, .55, .24, .21, .38),
    'Wool': Plume(false, .68, .78, .96, .75, .48),
  };
  static final fireRecipes = {
    'Bonfire': Plume(true, 1.12, .66, .54, .67, .68, 0xffff5110),
    'Blue gas': Plume(true, .64, .91, .16, .38, .32, 0xff167aff),
    'Wildfire': Plume(true, 1.54, .48, .86, .54, .98, 0xfff52908),
  };
}
