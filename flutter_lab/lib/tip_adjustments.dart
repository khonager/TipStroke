/// Quick controls for the built-in tools. Library tips carry their own settings.
class TipAdjustments {
  final sizes = <String, double>{};
  final opacities = <String, double>{};

  Map<String, Object> toJson() => {'sizes': sizes, 'opacities': opacities};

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

    read('sizes', sizes, 1, 65536);
    read('opacities', opacities, .05, 1);
  }
}
