import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/fine_slider.dart';

Widget host(StatefulWidgetBuilder builder) => MaterialApp(
  home: Material(
    child: Center(
      child: SizedBox(width: 300, child: StatefulBuilder(builder: builder)),
    ),
  ),
);

void main() {
  testWidgets(
    'pulling away and coming back keep a continuous value through release',
    (t) async {
      double value = .5;
      final ends = <double>[];
      await t.pumpWidget(
        host(
          (_, update) => FineSlider(
            value: value,
            onChanged: (v) => update(() => value = v),
            onChangeEnd: ends.add,
          ),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.byType(Slider)));
      await g.moveBy(const Offset(32, 0));
      await t.pump();
      final coarse = value;
      expect(coarse, greaterThan(.57));
      await g.moveBy(const Offset(0, -160));
      expect(value, coarse);
      await g.moveBy(const Offset(60, 0));
      await t.pump();
      expect(value - coarse, closeTo(.024, .004));
      final fine = value;
      await g.moveBy(const Offset(0, 160));
      expect(value, fine);
      await g.moveBy(const Offset(30, 0));
      await t.pump();
      expect(value - fine, closeTo(.12, .02));
      await g.up();
      expect(ends, [value]);
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'small steps accumulate in RTL and a new tap works after release',
    (t) async {
      double value = 0;
      double? end;
      await t.pumpWidget(
        host(
          (_, update) => Directionality(
            textDirection: TextDirection.rtl,
            child: FineSlider(
              min: -10,
              max: 10,
              divisions: 20,
              value: value,
              onChanged: (v) => update(() => value = v),
              onChangeEnd: (v) => end = v,
            ),
          ),
        ),
      );
      final center = t.getCenter(find.byType(Slider));
      final g = await t.startGesture(center);
      await g.moveBy(const Offset(0, 160));
      for (var i = 0; i < 12; i++) {
        await g.moveBy(const Offset(10, 0));
        await t.pump();
      }
      await g.up();
      expect(value, -1);
      expect(end, value);
      await t.tapAt(center - const Offset(100, 0));
      expect(value, greaterThan(6));
      await t.pumpAndSettle();
    },
  );

  for (final side in [-1, 1]) {
    testWidgets('pull away on range handle $side only moves that end', (
      t,
    ) async {
      var values = const RangeValues(.25, .75);
      RangeValues? end;
      await t.pumpWidget(
        host(
          (_, update) => FineSlider.range(
            values: values,
            onChanged: (v) => update(() => values = v),
            onChangeEnd: (v) => end = v,
          ),
        ),
      );
      final g = await t.startGesture(
        t.getCenter(find.byType(RangeSlider)) + Offset(63.0 * side, 0),
      );
      await g.moveBy(Offset(24.0 * side, 0));
      await t.pump();
      final before = values;
      await g.moveBy(const Offset(0, -160));
      await g.moveBy(Offset(-60.0 * side, 0));
      await t.pump();
      await g.up();
      expect(values.start - before.start, closeTo(side < 0 ? .024 : 0, .005));
      expect(values.end - before.end, closeTo(side > 0 ? -.024 : 0, .005));
      expect(end, values);
      await t.pumpAndSettle();
    });
  }
}
