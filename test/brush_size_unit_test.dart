import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_adjustments.dart';

void main() {
  test('screen width resolves once on contact and survives preferences', () {
    final s = Sketch(width: 128, height: 80)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 10;
    s.tips.useScreenSize = true;
    final restored = TipAdjustments()..restore(s.tips.toJson());
    expect(restored.useScreenSize, isTrue);
    s.start(const Offset(20, 40), 1, 0, 0, canvasScale: .5);
    s.size = 3;
    s.tips.useScreenSize = false;
    s.extend(const Offset(80, 40), 1, 0, 0);
    s.finish();
    expect(s.read(70, 32), isNot(0));
    s.start(const Offset(105, 40), 1, 0, 0, canvasScale: .5);
    s.finish();
    expect(s.read(105, 32), 0);
    s.tips.useScreenSize = true;
    s.tool = DrawingTool.smudge;
    expect(s.diameterAtScale(.5), 3);
  });
}
