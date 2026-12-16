/// Quick controls for the built-in tools. Library tips carry their own settings.
class TipAdjustments {
  bool useScreenSize = false;
  final sizes = <String, double>{};
  final opacities = <String, double>{};

  final _marks = <String, List<double>>{};

  List<double> marks(String key) => _marks[key] ?? const [];

  void toggle(String key, double value) {
    final values = _marks.putIfAbsent(key, () => []);
    if (!values.remove(value)) {
      if (values.length == 8) values.removeAt(0);
      values.add(value);
    }
    if (values.isEmpty) _marks.remove(key);
  }

  Map<String, Object> toJson() => {
    'sizes': Map.of(sizes),
    'opacities': Map.of(opacities),
    'screenSize': useScreenSize,
    if (_marks.isNotEmpty)
      'marks': {for (final e in _marks.entries) e.key: List.of(e.value)},
  };

  void restore(Map<String, dynamic> saved) {
    void read(String key, Map<String, double> target, double min, double max) {
      if (saved[key] case final Map<String, dynamic> values) {
        for (final entry in values.entries) {
          final value = entry.value;
          if (value is num && value.isFinite && value >= min && value <= max) {
            target[entry.key] = value.toDouble();
          }
        }
      }
    }

    _marks.clear();
    if (saved['marks'] case final Map<String, dynamic> savedMarks) {
      for (final entry in savedMarks.entries.take(2048)) {
        if (entry.value is! List) continue;
        final opacity = entry.key.startsWith('opacity:');
        for (final v in (entry.value as List).take(8)) {
          if (v is num &&
              v.isFinite &&
              v >= (opacity ? .05 : 1) &&
              v <= (opacity ? 1 : 65536) &&
              !marks(entry.key).contains(v)) {
            toggle(entry.key, v.toDouble());
          }
        }
      }
    }
    useScreenSize = saved['screenSize'] == true;
    read('sizes', sizes, 1, 65536);
    read('opacities', opacities, .05, 1);
  }
}
