import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> checkCameraSequence(
  WidgetTester t,
  Finder canvas,
  Offset Function(Offset) world,
  double Function() scale,
  Future<void> Function() capture,
) async {
  final cursor = t.getCenter(canvas) + const Offset(23, -19);
  final local = cursor - t.getTopLeft(canvas);
  final start = world(local);
  final initial = scale();
  Future<void> wheel(LogicalKeyboardKey key, double dy) async {
    await t.sendKeyDownEvent(key);
    try {
      await t.sendEventToBinding(
        PointerScrollEvent(position: cursor, scrollDelta: Offset(0, dy)),
      );
      await t.pump();
    } finally {
      await t.sendKeyUpEvent(key);
    }
  }

  await wheel(LogicalKeyboardKey.controlLeft, -48);
  expect(scale(), closeTo(initial * math.exp(.12), .00001));
  expect((world(local) - start).distance, lessThan(.001));
  await wheel(LogicalKeyboardKey.shiftLeft, 24);
  expect((world(local - const Offset(24, 0)) - start).distance, lessThan(.001));
  await capture();
  await wheel(LogicalKeyboardKey.shiftLeft, -24);
  await wheel(LogicalKeyboardKey.metaLeft, 48);
  expect(scale(), closeTo(initial, .00001));
  expect((world(local) - start).distance, lessThan(.001));
}
