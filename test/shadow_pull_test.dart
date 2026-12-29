import 'dart:ui' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'shadow uses selected alpha, reaches outside selection and previews without saving',
    () {
      final s = Sketch(width: 256, height: 128)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 10
        ..color = 0xffc73731;
      for (final dx in [40.0, 144.0]) {
        s.start(Offset(dx, 33), 1, 0, 0);
        s.finish();
      }
      s.selection = const Rect.fromLTWH(32, 24, 16, 20);
      s.color = 0xff123456;
      final before = s.encode();
      final count = s.undoCount;
      final source = s.captureShadow(.5)!;
      s.previewShadow(source, const Offset(104, 0));
      expect(s.read(144, 33), 0xffc73731);
      s.previewShadow(source, const Offset(120, 0));
      expect(s.read(40, 33), 0xffc73731);
      expect(s.read(160, 33), 0x80123456);
      final waiting = Sketch()..restoreFromDisk(s.snapshotForDisk());
      expect(waiting.read(160, 33), 0);
      expect(s.undoCount, count);
      s.cancel();
      expect(s.encode(), before);
      final retry = s.captureShadow(.5)!;
      s.previewShadow(retry, const Offset(117.5, 0));
      expect(s.finish(), isTrue);
      expect(s.undoCount, count + 1);
      expect(s.read(158, 33), 0x80123456);
      s.undo();
      expect(s.read(158, 33), 0);
      expect(s.read(40, 33), 0xffc73731);
    },
  );
}
