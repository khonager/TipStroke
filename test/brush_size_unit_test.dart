import 'package:flutter/material.dart';
import 'package:ink_lab/tip_adjustment_stamp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/size_lock.dart';
import 'package:ink_lab/tip_adjustments.dart';

void main() {
  testWidgets('tiny screen lock magnifies only the labeled preview', (t) async {
    final s = Sketch(width: 128, height: 128)
      ..tool = DrawingTool.pen
      ..size = 2;
    s.tips.useScreenSize = true;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TipAdjustmentPreview(
            doc: s,
            geometry: true,
            viewport: const Size(400, 300),
            center: Offset.zero,
            canvasScale: 2,
            angle: 0,
          ),
        ),
      ),
    );
    expect(find.textContaining('8× preview'), findsOneWidget);
    expect(s.diameterAtScale(2), 1);
  });
  test('canvas and screen locks preserve the switch diameter', () {
    final s = Sketch(width: 128, height: 128)
      ..tool = DrawingTool.pen
      ..size = 40;
    expect(s.diameterAtScale(2) * 2, 80);
    expect(s.diameterAtScale(4) * 4, 160);
    s.size = convertedSize(s.size, 2, true);
    s.tips.useScreenSize = true;
    expect(s.size, 80);
    expect(s.diameterAtScale(2), 40);
    expect(s.diameterAtScale(4), 20);
    expect(convertedSize(s.size, 4, false), 20);
  });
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
