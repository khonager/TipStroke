
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/processing_trail.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  testWidgets(
    'pending ink drains in order, flushes on lift and cancels cleanly',
    (t) async {
      final doc = Sketch(width: 128, height: 128)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 4;
      int repaints = 0;
      final trail = ProcessingTrail(() => repaints++, budgetMicros: 0);
      void move(double x, double y) => trail.add(doc, (
        point: Offset(x, y),
        pressure: 1,
        tilt: 0,
        direction: 0,
        speed: x,
        micros: 0,
      ));
      doc.start(const Offset(20, 20), 1, 0, 0);
      move(40, 20);
      move(40, 60);
      expect(doc.read(40, 20), 0);
      await t.pump();
      expect(repaints, 1);
      expect(doc.read(40, 20), doc.color);
      expect(doc.read(40, 60), 0);
      trail.finish();
      expect(doc.read(40, 60), doc.color);
      expect(doc.read(30, 40), 0);
      doc.finish();
      expect(doc.undoCount, 1);
      doc.start(const Offset(10, 80), 1, 0, 0);
      for (var i = 1; i <= 8; i++) {
        move(10 + 10.0 * i, 80);
      }
      expect(doc.wetEndpoint, const Offset(50, 80));
      trail.clear();
      doc.cancel();
      doc.start(const Offset(12, 110), 1, 0, 0);
      await t.pump();
      expect(doc.wetEndpoint, const Offset(12, 110));
      expect(doc.read(40, 80), 0);
      expect(repaints, 1);
      doc.cancel();
    },
  );
}
