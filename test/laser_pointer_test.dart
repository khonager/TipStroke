import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/laser_pointer.dart';

void main() {
  testWidgets(
    'a fading trail has uniform coverage across samples and no lift dot',
    (t) async {
      final laser = LaserPointer(t);
      addTearDown(laser.dispose);
      laser.start(const Offset(10, 20));
      for (double x = 20; x <= 100; x += 10) {
        laser.move(Offset(x, 20));
      }
      laser.release();
      laser.start(const Offset(10, 40));
      laser.move(const Offset(100, 40));
      laser.release();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final recorder = PictureRecorder();
      LaserPainter(laser).paint(Canvas(recorder), const Size(120, 60));
      final picture = recorder.endRecording();
      final bytes = (await t.runAsync(() async {
        final image = await picture.toImage(120, 60);
        final data = await image.toByteData();
        image.dispose();
        return data;
      }))!;
      picture.dispose();
      int alpha(int x, int y) => bytes.getUint8(4 * (y * 120 + x) + 3);
      expect(alpha(15, 20), inInclusiveRange(148, 158));
      for (int x = 12; x < 100; x++) {
        expect(alpha(x, 20), alpha(15, 20), reason: 'x=$x');
      }
      expect(alpha(100, 22), 0);
      expect(alpha(55, 30), 0);
      await t.pump(LaserPointer.lifetime);
    },
  );
}
