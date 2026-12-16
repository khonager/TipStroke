import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'dart:typed_data';
import 'package:ink_lab/photo_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'reopened frame poses share mask descriptors and can clear an inherited crop',
    () {
      final base = PhotoLayer.fromMetadata({
        'imageBytes': 1,
        'width': 4096,
        'height': 4096,
        'x': 0,
        'y': 0,
        'scale': 1,
        'angle': 0,
        'stretchX': 1,
        'stretchY': 1,
        'filtered': true,
        'coverageOnly': true,
        'crop': [0, 0, 1, 0, 1, 1, 0, 1],
        'masks': [
          for (int i = 0; i < 256; i++) [i % 16, i ~/ 16, 1],
        ],
      }, Uint8List(257));
      final poses = PhotoFrameSources(base, {
        'photoPoses': {
          for (int i = 0; i < 100; i++)
            '$i': {'x': i, 'crop': null, 'coverageOnly': null},
          'bad': {'scale': 0},
          'legacy': {'width': 1, 'height': 1},
        },
      }, {});
      for (int i = 0; i < 100; i++) {
        final pose = poses.forFrame('$i');
        expect(pose.original, same(base.original));
        expect(pose.masks, same(base.masks));
        expect(pose.x, i.toDouble());
        expect(pose.crop, isNull);
        expect(pose.coverageOnly, isFalse);
      }
      expect(poses.forFrame('missing'), same(base));
      expect(() => poses.forFrame('bad'), throwsFormatException);
      expect(() => poses.forFrame('legacy'), throwsFormatException);
    },
  );

  test(
    'a still photo layer displays the first GIF frame and keeps all source bytes',
    () async {
      img.Image frame(int r, int b) =>
          img.Image(width: 4, height: 4, numChannels: 4)
            ..clear(img.ColorRgba8(r, 0, b, 255));
      final gif = img.GifEncoder()
        ..addFrame(frame(255, 0))
        ..addFrame(frame(0, 255));
      final bytes = gif.finish()!;
      final p = PhotoLayer.fromMetadata({
        'imageBytes': bytes.length,
        'width': 4,
        'height': 4,
        'x': 2,
        'y': 2,
        'scale': 1,
        'angle': 0,
        'stretchX': 1,
        'stretchY': 1,
        'filtered': false,
        'masks': [],
      }, bytes);
      final doc = Sketch(width: 8, height: 8);
      await doc.placePhoto(0, p);
      expect(doc.read(1, 1), 0xffff0000);
      expect(doc.snapshotForDisk().layers.single.photoBytes, bytes);

      final moving = doc.placePhoto(0, p.positioned(6, 6, 1, 0));
      doc.setLayerLocked(0, true);
      final history = doc.undoCount;
      expect(await moving, isFalse);
      expect(doc.layerPhoto(0), same(p));
      expect(doc.undoCount, history);
      doc.setLayerLocked(0, false);
      final resizing = doc.placePhoto(0, p.positioned(2, 2, 2, 0));
      doc.setTimelineBackground(0, true);
      expect(await resizing, isFalse);
      expect(doc.layerPhoto(0), same(p));
      expect(doc.read(1, 1), 0xffff0000);
    },
  );
  test(
    'canvas selection crops a rotated flipped photo and remains editable after reopen',
    () async {
      final bytes = img.encodePng(
        img.Image(width: 6, height: 4, numChannels: 4)
          ..clear(img.ColorRgba8(12, 92, 180, 255)),
      );
      final photo = PhotoLayer.fromMetadata({
        'imageBytes': bytes.length,
        'width': 6,
        'height': 4,
        'x': 12,
        'y': 12,
        'scale': 2,
        'angle': 90,
        'stretchX': -1,
        'stretchY': 1,
        'filtered': false,
        'masks': [],
      }, bytes);
      final doc = Sketch(width: 24, height: 24);
      await doc.placePhoto(0, photo, importing: true);
      final ink = doc.read(10, 10);
      expect(ink >>> 24, 255);
      expect(doc.read(13, 10), ink);
      doc.selection = const Rect.fromLTRB(9, 8, 12, 13);
      expect(await doc.cropPhotoToSelection(), isTrue);
      expect(doc.region, isNull);
      expect(doc.undoCount, 1);
      expect(doc.layerPhoto(0)!.original, same(photo.original));
      expect(doc.read(10, 10), ink);
      expect(doc.read(13, 10), 0);
      final copy = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(copy.layerPhoto(0)!.crop, doc.layerPhoto(0)!.crop);
      expect(copy.read(10, 10), ink);
      expect(copy.read(13, 10), 0);
      doc.undo();
      expect(doc.read(13, 10), ink);
      expect(doc.layerPhoto(0)!.crop, isNull);
      doc.redo();
      expect(doc.read(13, 10), 0);
    },
  );
  test(
    'editable source and mask survive transform, undo, save, reopen and source deletion',
    () async {
      final dir = await Directory.systemTemp.createTemp('photo-fixture');
      addTearDown(() => dir.delete(recursive: true));
      final native = await Directory('${dir.path}/native').create();
      final assets = await Directory('${native.path}/assets').create();
      final masks = await Directory(
        '${native.path}/layers/img/mask',
      ).create(recursive: true);
      final image = img.Image(width: 32, height: 32, numChannels: 4)
        ..clear(img.ColorRgba8(0, 0, 255, 255));
      final mask = img.Image(width: 256, height: 256, numChannels: 4)
        ..setPixelRgba(2, 3, 0, 0, 0, 255);
      final source = img.encodePng(image);
      await File('${assets.path}/img.source').writeAsBytes(source);
      await File('${masks.path}/0_0.png').writeAsBytes(img.encodePng(mask));
      await File('${native.path}/manifest.json').writeAsString(
        jsonEncode({
          'schemaVersion': 12,
          'widthPx': 64,
          'heightPx': 64,
          'name': 'Photo drawing',
          'selectedLayerId': 'img',
          'backgroundColor': 0xff123456,
          'backgroundOpacity': .5,
          'layers': [
            {
              'id': 'img',
              'kind': 'image',
              'name': 'Photo',
              'originalWidthPx': 32,
              'originalHeightPx': 32,
              'centerX': 16,
              'centerY': 16,
              'scale': 1,
              'filtered': false,
            },
          ],
        }),
      );
      final sketch = (await importNativeDrawing(native)).sketch;
      final photo = sketch.layerPhoto(0)!;
      expect(photo.original.sublist(0, photo.encodedLength), source);
      expect(sketch.read(2, 3), 0);
      expect(sketch.read(5, 5), 0xff0000ff);
      await native.delete(recursive: true);
      final warping = PhotoLayer.fromMetadata({
        ...photo.metadata,
        'warp': [
          for (var y = 0; y <= 16; y++)
            for (var x = 0; x <= 16; x++) ...[x / 16 + .125, y / 16],
        ],
        'crop': [0.0, 0.0, .75, 0.0, .75, 1.0, 0.0, 1.0],
      }, photo.original);
      final warped = Sketch(width: 64, height: 64);
      await warped.placePhoto(0, warping, importing: true);
      expect(warped.read(2, 3), 0);
      expect(warped.read(6, 3), 0);
      expect(warped.read(12, 8), 0xff0000ff);
      expect(warped.read(29, 8), 0);
      final coverage = PhotoLayer.fromMetadata({
        ...warping.metadata,
        'coverageOnly': true,
      }, warping.original);
      await warped.placePhoto(0, coverage);
      expect(warped.compositePixel(12, 8, includeBackground: false), 0);
      final erasure = await photo.editedMask([
        PhotoMaskStroke([const Offset(12, 12)], 8, false),
      ]);
      final maskDoc = Sketch(width: 64, height: 64);
      await maskDoc.placePhoto(0, erasure, importing: true);
      expect(maskDoc.read(12, 12), 0);
      expect(maskDoc.read(22, 22), 0xff0000ff);
      final restored = await erasure.editedMask([
        PhotoMaskStroke([const Offset(12, 12)], 8, true),
      ]);
      await maskDoc.placePhoto(0, restored);
      expect(maskDoc.read(12, 12), 0xff0000ff);
      final store = SketchStore(File('${dir.path}/doc'));
      await store.save(sketch);
      final other = Sketch();
      await store.open(other);
      expect(other.layerPhoto(0)!.original, photo.original);
      expect(
        await other.placePhoto(
          0,
          other.layerPhoto(0)!.positioned(36, 16, 1, 0),
        ),
        true,
      );
      expect(other.read(2, 3), 0);
      expect(other.read(5, 5), 0);
      expect(other.read(25, 5), 0xff0000ff);
      expect(other.read(22, 3), 0);
      other.undo();
      expect(other.read(5, 5), 0xff0000ff);
      other.redo();
      expect(other.layerPhoto(0)!.x, 36);
      final flattened = Sketch()..load(other.encode());
      expect(flattened.layerPhoto(0)!.original, photo.original);
      final exported = File('${dir.path}/revised.tipstroke');
      await exported.writeAsBytes(
        encodeNativePackage((
          drawing: other.snapshotForDisk(),
          name: 'Revised copy',
        )),
      );
      final imported = (await openNativePackage(exported)).single;
      expect(imported.name, 'Revised copy');
      expect(imported.sketch.layerPhoto(0)!.original, photo.original);
      expect(imported.sketch.layerPhoto(0)!.x, 36);
      expect(imported.sketch.read(22, 3), 0);
      expect(imported.sketch.read(25, 5), 0xff0000ff);
    },
  );
}
