import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/world/world_index.dart';

void main() {
  test(
    'order is authored, independent of spatial position, ID and overlap',
    () {
      final index = WorldIndex();
      const left = Rect.fromLTWH(-230, -90, 245, 80);
      const right = Rect.fromLTWH(12, -60, 200, 35);
      const giant = Rect.fromLTRB(-1e100, -1e100, 1e100, 1e100);
      const crossing = Rect.fromLTWH(12, -52, 3, 20);
      index
        ..add(32, right)
        ..add(3, giant)
        ..add(-7, left)
        ..add(0, right);
      expect(index.query(crossing), [32, 3, -7, 0]);
      expect(index.query(const Rect.fromLTWH(15, -55, 1, 1)), [32, 3, 0]);
      expect(index.query(const Rect.fromLTWH(-10, -40, 2, 2)), [3, -7]);
      expect(index.query(giant), [32, 3, -7, 0]);
      expect(index.length, 4);
      index
        ..remove(3)
        ..remove(3)
        ..add(3, giant);
      expect(index.query(crossing), [32, -7, 0, 3]);
      expect(index.query(giant), [32, -7, 0, 3]);
      index
        ..remove(3)
        ..remove(0)
        ..remove(-7)
        ..remove(32);
      expect(index.length, 0);
      expect(index.query(crossing), isEmpty);
      index.add(32, right);
      expect(index.query(right), [32]);
    },
  );

  test('empty queries, touching edges and invalid additions cannot corrupt the index', () {
    final index = WorldIndex();
    const footprint = Rect.fromLTRB(-8, -8, 8, 8);
    const invalid = Rect.fromLTRB(-8, double.nan, 8, 9);
    index.add(41, footprint);
    expect(index.query(Rect.zero), isEmpty);
    expect(index.query(const Rect.fromLTRB(8, -8, 10, 9)), isEmpty);
    expect(index.query(const Rect.fromLTRB(7.9999, -8, 10, 9)), [41]);
    expect(() => index.add(41, footprint), throwsArgumentError);
    expect(() => index.add(42, Rect.zero), throwsArgumentError);
    expect(() => index.add(42, invalid), throwsArgumentError);
    expect(
      () => index.add(42, const Rect.fromLTRB(0, 0, double.infinity, 1)),
      throwsArgumentError,
    );
    expect(() => index.query(invalid), throwsArgumentError);
    expect(index.length, 1);
    expect(index.query(footprint), [41]);
  });

  test('sparse signed coordinates and extreme finite extents allocate no world cells', () {
    final index = WorldIndex();
    const all = Rect.fromLTRB(-1.7e308, -1.7e308, 1.7e308, 1.7e308);
    const near = Rect.fromLTWH(-7, 9, 30, 80);
    const huge = Rect.fromLTRB(-1e308, -1e308, 1e308, 1e308);
    const far = Rect.fromLTWH(-1e15, 1e15, 2, 7);
    const farther = Rect.fromLTRB(1.2e308, 1.3e308, 1.22e308, 1.38e308);
    index
      ..add(9, near)
      ..add(2, huge)
      ..add(44, far)
      ..add(19, farther);
    expect(index.query(far), [2, 44]);
    expect(index.query(near), [9, 2]);
    expect(index.query(farther), [19]);
    expect(index.query(all), [9, 2, 44, 19]);
    expect(index.lastQueryVisits, 1);
    index.remove(2);
    expect(index.query(huge), [9, 44]);
  });

  test('seeded insert, undo and redo match a linear painter including broad strokes', () {
    final random = Random(271828);
    final reference = <int, Rect>{};
    final index = WorldIndex();
    Rect sample() {
      final w = random.nextInt(25) == 0
          ? 1e12
          : random.nextDouble() * 1500 + .1;
      final h = random.nextInt(20) == 0
          ? 1e12
          : random.nextDouble() * 1200 + .1;
      return Rect.fromCenter(
        center: Offset(
          random.nextDouble() * 32000 - 16000,
          random.nextDouble() * 32000 - 16000,
        ),
        width: w,
        height: h,
      );
    }

    void check(Rect area) {
      final expected = [
        for (final entry in reference.entries)
          if (entry.value.overlaps(area)) entry.key,
      ];
      expect(index.query(area), expected);
      expect(index.length, reference.length);
    }

    for (var i = 0; i < 5000; i++) {
      final id = random.nextInt(1300) - 650;
      if (reference.containsKey(id)) {
        reference.remove(id);
        index.remove(id);
      } else {
        final box = sample();
        reference[id] = box;
        index.add(id, box);
      }
      if (i % 11 == 0) check(sample());
    }
    check(const Rect.fromLTRB(-1e20, -1e20, 1e20, 1e20));
  });

  test('32K ordered footprints prune empty space and keep local search bounded through undo', () {
    final index = WorldIndex();
    const n = 32768;
    Rect mark(int i) => Rect.fromLTWH((i - n / 2) * 1e8, -2.5, 5, 5);
    for (var i = 0; i < n; i++) {
      index.add(i, mark(i));
    }
    for (var i = n - 1; i >= n - 512; i--) {
      index.remove(i);
    }
    expect(index.query(mark(n - 1)), isEmpty);
    expect(index.lastQueryVisits, 1);
    for (var i = n - 512; i < n; i++) {
      index.add(i, mark(i));
    }
    var worst = 0;
    for (var i = 0; i < n; i += 401) {
      expect(index.query(mark(i)), [i]);
      worst = max(worst, index.lastQueryVisits);
      expect(index.query(mark(i).shift(const Offset(5e7, 0))), isEmpty);
      worst = max(worst, index.lastQueryVisits);
    }
    expect(
      worst,
      lessThan(100),
      reason: 'a local query must prune distant subtrees',
    );
    expect(index.length, n);
  });

  test('coincident commands do not create a recursive linked list', () {
    final index = WorldIndex();
    const box = Rect.fromLTWH(0, 0, 1, 1);
    for (var i = 0; i < 8192; i++) {
      index.add(i, box);
    }
    for (var i = 0; i < 8192; i += 2) {
      index.remove(i);
    }
    expect(index.query(const Rect.fromLTWH(.3, .3, .2, .2)), [
      for (var i = 1; i < 8192; i += 2) i,
    ]);
  });
}
