import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/world/world_book.dart';

void main() {
  test('compact contacts keep native detail until 75% and replay their saved pitch', () {
    const area = Rect.fromLTWH(0, 0, 256, 256);
    for (final density in [1.0, .99, .9, .75, .74, .5, .75, 1.0]) {
      final w = AdaptiveWindow.fit(area, density, 64);
      expect(w.pitch, density >= .75 ? 1 : 2);
      expect(AdaptiveWindow.read(w.data).data, w.data);
    }
    expect(AdaptiveWindow.read([2.0, -1, -1, 3, 3]).pitch, 2);
    expect(AdaptiveWindow.fit(area, 1.98, 16).pitch, 1);
    expect(AdaptiveWindow.fit(area, .99, 129).pitch, 2);
    expect(AdaptiveWindow.fit(area, .99, 65536).grid.count, lessThanOrEqualTo(64));
    expect(AdaptiveWindow.fit(const Rect.fromLTWH(-512,-512,1024,1024), .99, 16).pitch, 2);
  });
}
