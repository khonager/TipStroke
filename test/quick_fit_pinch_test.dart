import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/quick_fit_pinch.dart';

Duration at(int millis) => Duration(milliseconds: millis);

void main() {
  test('the original timing, contraction and release boundaries', () {
    final pinch = QuickFitPinch();
    pinch.begin(200, at(0));
    pinch.update(136, at(190));
    expect(pinch.finish(at(280)), isTrue);
    expect(pinch.finish(at(280)), isFalse);

    pinch.begin(200, at(0));
    pinch.update(136, at(100));
    expect(pinch.finish(at(191)), isFalse);

    pinch.begin(200, at(0));
    pinch.update(136, at(200));
    expect(pinch.finish(at(281)), isFalse);

    pinch.begin(200, at(0));
    pinch.update(100, at(100));
    pinch.update(108, at(130));
    expect(pinch.finish(at(140)), isFalse);

    pinch.begin(200, at(0));
    pinch.update(100, at(100));
    pinch.cancel();
    expect(pinch.finish(at(110)), isFalse);
  });
}
