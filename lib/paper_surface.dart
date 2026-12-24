import 'dart:typed_data';

/// Names are stored in the optional paperSurface manifest field.
/// Zero opacity represents transparent paper, including in older files.
enum PaperSurface {
  solid('Solid color'),
  smooth('Smooth paper'),
  rough('Rough paper'),
  linen('Linen canvas');

  const PaperSurface(this.label);
  final String label;
  static PaperSurface parse(Object? name) =>
      values.where((s) => s.name == name).firstOrNull ?? solid;

  static const side = 128;
  static final _tiles = <PaperSurface, Int8List>{};
  Int8List get grain => _tiles.putIfAbsent(this, _generate);

  // Periodic integer noise, anchored to document pixels. Wrap neighbors
  // before smoothing so the edges have the same statistics as the interior.
  Int8List _generate() {
    var seed = 93847;
    final noise = Int8List(side * side);
    for (int i = 0; i < noise.length; i++) {
      seed = (1664525 * seed + 1013904223) & 0xffffffff;
      noise[i] = (seed >>> 24) - 128;
    }
    int at(int x, int y) => noise[(y & 127) * side + (x & 127)];
    final tile = Int8List(noise.length);
    const thread = [-17, -4, 7, 3, -5, 1, 6, -3];
    for (int y = 0; y < side; y++) {
      for (int x = 0; x < side; x++) {
        final n = at(x, y);
        final tooth = n + at(x - 1, y) + at(x, y - 1) + at(x - 1, y - 1);
        tile[y * side + x] = switch (this) {
          solid => 0,
          smooth => -3 + (tooth + n) ~/ 55,
          rough => -6 + tooth ~/ 21 + (at(x + 1, y) - at(x - 2, y - 2)) ~/ 24,
          linen =>
            -6 +
                thread[x & 7] +
                thread[y & 7] +
                n ~/ 21 +
                at(x, 0) ~/ 38 +
                at(0, y) ~/ 38,
        };
      }
    }
    return tile;
  }

  int pixel(int tint, int x, int y) {
    if (this == solid || tint >>> 24 == 0) return tint;
    final delta = grain[(y & 127) * side + (x & 127)];
    int channel(int shift) => (((tint >>> shift) & 255) + delta).clamp(0, 255);
    return (tint & 0xff000000) |
        channel(16) << 16 |
        channel(8) << 8 |
        channel(0);
  }
}
