import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/photo_layer.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'iOS photo mask overrides and explicit empty masks survive save, reopen, movement and native re-export',
    () async {
      final tmp = await Directory.systemTemp.createTemp(
        'tipstroke-mask-frames',
      );
      addTearDown(() => tmp.delete(recursive: true));
      Future<void> put(String path, List<int> data) async {
        final f = File('${tmp.path}/native/$path');
        await f.parent.create(recursive: true);
        await f.writeAsBytes(data);
      }

      const pose = {'centerX': 8, 'centerY': 8, 'scale': 1, 'filtered': false};
      await put(
        'manifest.json',
        utf8.encode(
          jsonEncode({
            'schemaVersion': 14,
            'widthPx': 32,
            'heightPx': 32,
            'name': 'Frame masks',
            'layers': [
              {
                'id': 'picture',
                'name': 'Blue',
                'kind': 'image',
                'originalWidthPx': 16,
                'originalHeightPx': 16,
                ...pose,
              },
            ],
            'animation': {
              'fps': 12,
              'frames': [
                for (final id in ['a', 'b', 'c']) {'id': id, 'exposure': 1},
              ],
              'selectedIndex': 0,
              'imageCels': [
                {
                  'layerId': 'picture',
                  'frames': [
                    for (final id in ['a', 'b', 'c']) {'frameId': id, ...pose},
                  ],
                },
              ],
            },
          }),
        ),
      );
      final blue = img.Image(width: 16, height: 16, numChannels: 4)
        ..clear(img.ColorRgba8(0, 0, 255, 255));
      await put('assets/picture.source', img.encodePng(blue));
      for (final (x, path) in [
        (3, 'layers/picture/mask'),
        (6, 'ios-photo-masks/picture/b'),
      ]) {
        final tile = img.Image(width: 256, height: 256, numChannels: 4)
          ..setPixelRgba(x, 5, 0, 0, 0, 255);
        await put('$path/0_0.png', img.encodePng(tile));
      }
      await put(
        'ios-photo-masks/frames.json',
        utf8.encode('{"frames":["a","b","c"]}'),
      );
      final doc = (await importNativeDrawing(
        Directory('${tmp.path}/native'),
      )).sketch;
      Future<void> verify(Sketch d) async {
        for (final (i, erased) in [(0, 3), (1, 6), (2, -1)]) {
          d.selectFrame(i);
          expect(d.read(3, 5), erased == 3 ? 0 : 0xff0000ff);
          expect(d.read(6, 5), erased == 6 ? 0 : 0xff0000ff);
          final pose = d.layerPhoto(0)!;
          // Re-rendering checks editable source masks independently of saved raster pixels.
          await d.placePhoto(0, pose.positioned(10, 8, 1, 0));
          expect(d.read(5, 5), erased == 3 ? 0 : 0xff0000ff);
          expect(d.read(8, 5), erased == 6 ? 0 : 0xff0000ff);
          d.undo();
        }
      }

      await verify(doc);
      doc.selectFrame(1);
      final store = SketchStore(File('${tmp.path}/sketch'));
      await store.save(doc);
      final reopened = Sketch();
      expect(await store.open(reopened), isTrue);
      await verify(reopened);
      reopened.selectFrame(1);
      final archive = File('${tmp.path}/again.tipstroke');
      await archive.writeAsBytes(
        encodeNativePackages([
          (drawing: reopened.snapshotForDisk(), name: 'Again'),
        ]),
      );
      final imported = (await openNativePackage(archive)).single.sketch;
      await verify(imported);
      imported.selectFrame(1);
      final changed = await imported.layerPhoto(0)!.editedMask([
        PhotoMaskStroke([const Offset(12, 12)], 4, false),
      ]);
      await imported.placePhoto(0, changed);
      imported.selectFrame(0);
      expect(imported.read(12, 12), 0xff0000ff);
    },
  );
}
