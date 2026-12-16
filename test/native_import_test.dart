import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/layer_filters.dart' show FilterData;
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
      expect(sketch.selectedFrame, 1);
      expect(sketch.frameExposure(1), 3);
      expect(sketch.fps, 18);
      sketch.selectFrame(0);
      expect(sketch.read(10, 9), 0xffff00ff);
      expect(sketch.read(265, 12), 0);
      sketch.selectFrame(1);
      sketch.selectLayer(0);
      expect(sketch.read(130, 135), 0xff00ff00);
      expect(sketch.undoCount, 0);
      sketch.selectLayer(2);
      final photo = sketch.layerPhoto(2)!;
      expect(sketch.read(2, 3), 0);
      expect(sketch.read(4, 4), 0xff0000ff);
      final historyDir = await Directory.systemTemp.createTemp('edited-native-replay-');
      addTearDown(() => historyDir.delete(recursive: true));
      final history = ProgressRecording(historyDir);
      await history.open(sketch);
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
      final unshared = Sketch()..restoreFromDisk(sketch.snapshotForDisk());
      expect(unshared.layerPhoto(2)!.x, 36);
      unshared.setTimelineBackground(2, false);
      expect(unshared.layerPhoto(2)!.x, 26);
      unshared.selectFrame(0);
      expect(unshared.layerPhoto(2)!.x, 12);
      history.capture(sketch);
      await history.drained;
      expect(history.count, 2);
      sketch.progressDirectory = historyDir;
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
  final returnedPackage = Platform.environment['TIPSTROKE_NATIVE_RETURN_PACKAGE'];
  test('Flutter reads its recording after Android imports and re-exports the project', () async {
    final directory = await Directory.systemTemp.createTemp('native-return-');
    addTearDown(() => directory.delete(recursive: true));
    await visitNativePackage(File(returnedPackage!), (_, name, doc, _) async {
      expect(name, 'Flutter revised');
      await persistImportedMedia(doc, directory);
      final history = ProgressRecording(doc.progressDirectory!);
      await history.openForReplay();
      expect(history.count, 2);
      final before = await history.frame(0)..selectLayer(2);
      final after = await history.frame(1)..selectLayer(2);
      expect(before.read(4, 4), 0xff0000ff);
      expect(after.read(4, 4), 0);
      expect(after.read(24, 4), 0xff0000ff);
    });
  }, skip: returnedPackage == null ? 'Requires the Android exchange writer.' : false);
  test(
    'native layer IDs, permission flags and editable filter settings survive exchange',
    () async {
      final directory = await Directory.systemTemp.createTemp('native-flags');
      addTearDown(() => directory.delete(recursive: true));
      final manifest = File('${directory.path}/manifest.json');
      final sidecar = File('${directory.path}/ios-layer-settings.json');
      await manifest.writeAsString(
        jsonEncode({
          'schemaVersion': 14,
          'name': 'Layer properties',
          'widthPx': 32,
          'heightPx': 16,
          'galleryRotationQuarterTurns': 1,
          'selectedLayerId': 'effect',
          'layers': [
            {
              'id': 'ink',
              'name': 'Original',
              'kind': 'raster',
              'iosReference': true,
            },
            {
              'id': 'effect',
              'name': 'Blur result',
              'kind': 'raster',
              'filterSourceId': 'ink',
              'filter': const FilterSettings(radius: 3).metadata,
              'clipSourceId': 'ink',
            },
          ],
        }),
      );
      await sidecar.writeAsString(
        '{"effect":{"iosLocked":true,"iosAlphaLocked":true}}',
      );
      final original = await manifest.readAsBytes(),
          flags = await sidecar.readAsBytes();
      final imported = (await importNativeDrawing(directory)).sketch;
      final exported = File('${directory.path}/copy.tipstroke');
      await exported.writeAsBytes(
        encodeNativePackage((
          name: 'Copy',
          drawing: imported.snapshotForDisk(),
        )),
      );
      final reopened = (await openNativePackage(exported)).single.sketch;
      final archive = ZipDecoder().decodeBytes(await exported.readAsBytes());
      final thumbnail = img.decodePng(
        archive.files
            .singleWhere((f) => f.name.endsWith('/thumbnail.png'))
            .content,
      )!;
      expect([thumbnail.width, thumbnail.height], [16, 32]);
      final local = File('${directory.path}/sketch');
      await SketchStore(local).save(imported);
      final persisted = Sketch();
      await SketchStore(local).open(persisted);
      await saveGalleryThumbnail(persisted, local);
      final galleryThumbnail = img.decodePng(
        await File('${directory.path}/thumbnail.png').readAsBytes(),
      )!;
      expect([galleryThumbnail.width, galleryThumbnail.height], [16, 32]);
      for (final doc in [imported, reopened, persisted]) {
        expect(doc.galleryRotationQuarterTurns, 1);
        expect(doc.layerId(0), 'ink');
        expect(doc.layerId(1), 'effect');
        expect(doc.isReferenceLayer(0), true);
        expect(doc.isLayerLocked(1), true);
        expect(doc.isAlphaLocked(1), true);
        expect(doc.layerFilter(1)?.radius, 3);
        final meta = doc.snapshotForDisk().layers[1].metadata;
        expect(meta['filterSourceId'], 'ink');
        expect(meta['clipSourceId'], 'ink');
      }
      expect(await manifest.readAsBytes(), original);
      expect(await sidecar.readAsBytes(), flags);
    },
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
        {'iosLocked': 'invalid'},
        {'iosAlphaLocked': 'invalid'},
        {'filter': {}},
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
