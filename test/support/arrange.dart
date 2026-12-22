import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> dragRow(WidgetTester t, int from, int to, {Offset pastCenter = Offset.zero}) async {
  Offset handle(int index) => t.getCenter(find.byKey(ValueKey('drag-$index')));
  final start = handle(from), target = handle(to) + pastCenter;
  final gesture = await t.startGesture(start);
  for (int step = 1; step <= 12; step++) {
    await gesture.moveTo(Offset.lerp(start, target, step / 12)!);
    await t.pump(const Duration(milliseconds: 24));
  }
  await gesture.up();
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.pump();
}
