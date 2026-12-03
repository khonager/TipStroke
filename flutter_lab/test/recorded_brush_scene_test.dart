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
      expect(data.lengthInBytes, 256 * 336 * 4);
      for (var band = 0; band < 8; band++) {
        var ink = 0;
        for (var i = 256 * 32 * band; i < 256 * 32 * (band + 1); i++) {
          if (data.getUint8(4 * i) > 0) ink++;
        }
        expect(ink, greaterThan(100), reason: 'Missing ink in band $band');
      }
      for (int y = 256; y < 336; y += 16) {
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
    },
  );
}
