import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import '../tool/recorded_brush_scene.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'recorded stylus scene reopens with paint throughout the brush sheet',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'recorded-brush-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final data = ByteData.sublistView(await recordedBrushScene(directory));
      expect(data.lengthInBytes, 256 * 416 * 4);
      for (var band = 0; band < 8; band++) {
        var ink = 0;
        for (var i = 256 * 32 * band; i < 256 * 32 * (band + 1); i++) {
          if (data.getUint8(4 * i) > 0) ink++;
        }
        expect(ink, greaterThan(100), reason: 'Missing ink in band $band');
      }
      for (int y = 256; y < 384; y += 16) {
        final painted = [
          for (int i = 256 * y; i < 256 * (y + 16); i++)
            if (data.getUint8(4 * i) > 0) i,
        ];
        expect(
          painted.length,
          greaterThan(60),
          reason: 'Missing custom tip at row $y',
        );
      }
      var mixed = 0;
      for (var y = 384; y < 416; y++) {
        for (var x = 0; x < 256; x++) {
          final tileOffset = (y - 384) * 128 + x % 128;
          final original =
              0xff000000 |
              ((tileOffset * 0x7f4a7c15 + x ~/ 128 * 31) & 0xffffff);
          final pixel = data.getUint32(4 * (256 * y + x));
          if (x == 0) expect(pixel, original);
          if (y >= 391 && y <= 409 && pixel != original) {
            expect(pixel >>> 24, 255);
            mixed++;
          }
        }
      }
      expect(mixed, greaterThan(100), reason: 'Missing opaque smudge');
    },
  );
}
