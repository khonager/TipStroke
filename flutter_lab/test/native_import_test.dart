import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fixture = Platform.environment['TIPSTROKE_FLUTTER_FIXTURE_DIR'];
  test(
    'native saved project becomes an independent editable document',
    () async {
      final directory = Directory(fixture!);
      final manifest = File('${directory.path}/manifest.json');
      final before = await manifest.readAsBytes();
      final copy = await importNativeDrawing(directory);
      final sketch = copy.sketch;
      expect(copy.name, 'Native ink');
      expect([sketch.width, sketch.height, sketch.activeLayer], [270, 180, 1]);
      expect([sketch.layerName(0), sketch.layerName(1)], ['Guide', 'Wet ink']);
      expect(sketch.isLayerVisible(0), false);
      expect(sketch.layerOpacity(1), .5);
      expect(sketch.layerBlendMode(1), LayerBlendMode.multiply);
      expect(sketch.read(265, 12), 0x80ff0000);
      sketch.selectLayer(0);
      expect(sketch.read(130, 135), 0xff00ff00);
      expect(sketch.undoCount, 0);
      sketch.selectLayer(2);
      final photo = sketch.layerPhoto(2)!;
      expect(sketch.read(2, 3), 0);
      expect(sketch.read(4, 4), 0xff0000ff);
      expect(await sketch.placePhoto(2, photo.positioned(36, 16, 1, 0)), true);
      expect(sketch.read(22, 3), 0);
      expect(sketch.read(24, 4), 0xff0000ff);
      expect(sketch.read(4, 4), 0);
      final transformed = Sketch()..load(sketch.encode());
      expect(transformed.layerPhoto(2)!.original, photo.original);
      expect(transformed.layerPhoto(2)!.x, 36);
      sketch.selectLayer(0);
      sketch.renameLayer(0, 'Edited copy');
      final reopened = Sketch()..load(sketch.encode());
      expect(reopened.layerName(0), 'Edited copy');
      expect(reopened.read(130, 135), 0xff00ff00);
      expect(await manifest.readAsBytes(), before);
      await File('${fixture}_edited.tipstroke').writeAsBytes(
        encodeNativePackage((
          drawing: sketch.snapshotForDisk(),
          name: 'Flutter revised',
        )),
      );
    },
    skip: fixture == null
        ? 'Set TIPSTROKE_FLUTTER_FIXTURE_DIR to run with the Android writer.'
        : false,
  );
  test(
    'unsupported native layers cannot silently disappear during import',
    () async {
      final directory = await Directory.systemTemp.createTemp('native-import');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/manifest.json');
      final layer = <String, Object?>{
        'id': 'paint',
        'name': 'Paint',
        'kind': 'raster',
      };
      final data = <String, Object?>{
        'schemaVersion': 12,
        'id': 'example',
        'name': 'Ink',
        'widthPx': 256,
        'heightPx': 256,
        'selectedLayerId': 'paint',
        'layers': [layer],
      };
      for (final change in [
        {'kind': 'image'},
        {'colorizeMask': {}},
        {'clipSourceId': 'mask'},
        {'iosLocked': true},
        {'blendMode': 'UNKNOWN'},
      ]) {
        data['layers'] = [
          {...layer, ...change},
        ];
        await file.writeAsString(jsonEncode(data));
        await expectLater(
          importNativeDrawing(directory),
          throwsFormatException,
        );
      }
      data['layers'] = [layer];
      data['animation'] = {};
      await file.writeAsString(jsonEncode(data));
      await expectLater(importNativeDrawing(directory), throwsFormatException);
      expect(nativeDrawingIdFromRoute('/native-copy/../../another'), isNull);
    },
  );
}
