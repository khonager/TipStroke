/// The mapping is independent of the sampled image. Stamp is retained for
/// packages that use a separate origin at each individual impression.
enum TexturePosition {
  canvas('Canvas', 'CANVAS'),
  start('Stroke start', 'START'),
  path('Follow path', 'PATH'),
  stamp('Each stamp', 'STAMP');

  const TexturePosition(this.label, this.code);
  final String label, code;
  static TexturePosition read(Object? code) =>
      values.where((v) => v.code == code).firstOrNull ?? canvas;
}

enum MixInput { pressure, speed, travel }

/// Two endpoints, limited to scalar sliders. Endpoints are applied through
/// the same bounded setters used by direct manipulation.
class SliderLink {
  SliderLink(this.name, this.start, this.end, this.amount);
  final String name;
  final Map<String, double> start, end;
  double amount;
  Map<String, dynamic> get fields => {
    'name': name,
    'start': start,
    'end': end,
    'amount': amount,
  };
  static SliderLink? read(Object? value) {
    if (value is! Map) return null;
    final a = value['start'],
        b = value['end'],
        t = value['amount'],
        name = value['name'];
    if (a is! Map ||
        b is! Map ||
        a.isEmpty ||
        a.length > 64 ||
        t is! num ||
        !t.isFinite ||
        name is! String ||
        name.length > 40)
      return null;
    final start = <String, double>{}, end = <String, double>{};
    for (final key in a.keys) {
      final lo = a[key], hi = b[key];
      if (key is! String ||
          key.length > 64 ||
          lo is! num ||
          hi is! num ||
          !lo.isFinite ||
          !hi.isFinite ||
          lo.abs() > 65536 ||
          hi.abs() > 65536)
        return null;
      start[key] = lo.toDouble();
      end[key] = hi.toDouble();
    }
    return SliderLink(name, start, end, t.toDouble().clamp(0, 1));
  }
}

class TipStudioSettings {
  // Preserve the usual source-over behaviour for existing tips.
  bool buildUp = true;
  Set<String>? pins;
  SliderLink? link;
  int accent = 0xffffd590;
  double mix = 0;
  MixInput input = MixInput.pressure;

  Map<String, dynamic> get fields => {
    if (!buildUp) 'buildUp': false,
    if (pins != null) 'pins': pins!.toList(),
    if (link != null) 'link': link!.fields,
    if (accent != 0xffffd590) 'accent': accent,
    if (mix != 0) 'mix': mix,
    if (input != MixInput.pressure) 'input': input.name,
  };
  TipStudioSettings.read(Object? data) {
    if (data is! Map) return;
    buildUp = data['buildUp'] != false;
    if (data['pins'] case final List values) {
      pins = values
          .whereType<String>()
          .where((s) => s.length <= 64)
          .take(64)
          .toSet();
    }
    link = SliderLink.read(data['link']);
    if (data['accent'] case final int value) accent = value & 0xffffffff;
    if (data['mix'] case final num value when value.isFinite)
      mix = value.toDouble().clamp(0, 1);
    input =
        MixInput.values.where((v) => v.name == data['input']).firstOrNull ??
        MixInput.pressure;
  }
}
