import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/quick_fit_pinch.dart';

Duration at(int millis) => Duration(milliseconds: millis);

void main() {
  test('a decisive contraction and prompt lift fit exactly once', () {
    final pinch = QuickFitPinch();
    pinch.begin(200, at(0));
    pinch.update(100, at(160));
    expect(pinch.finish(at(220)), isTrue);
    expect(pinch.finish(at(220)), isFalse);
  });

  test('ordinary zoom, small pinches and pauses keep the manual zoom', () {
    for (final (start, end, move, lift) in [
      (200, 136, 100, 120),
      (200, 101, 100, 120),
      (100, 40, 100, 120),
      (200, 90, 180, 221),
      (200, 90, 100, 161),
    ]) {
      final pinch = QuickFitPinch();
      pinch.begin(start.toDouble(), at(0));
      pinch.update(end.toDouble(), at(move));
      expect(pinch.finish(at(lift)), isFalse);
    }
  });

  test('reversal or cancellation rules out a fit even after continuation', () {
    final pinch = QuickFitPinch();
    pinch.begin(200, at(0));
    pinch.update(100, at(100));
    pinch.update(110, at(130));
    pinch.update(80, at(150));
    expect(pinch.finish(at(160)), isFalse);

    pinch.begin(200, at(0));
    pinch.update(100, at(100));
    pinch.cancel();
    expect(pinch.finish(at(110)), isFalse);
  });
}
