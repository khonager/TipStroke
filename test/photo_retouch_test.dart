import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final push in [false, true]) {
    test(
      '${push ? "Color push" : "Smudge"} keeps the photo editable and recoverable',
      () async {
        final dir = Directory.systemTemp.createTempSync('retouch');
        addTearDown(() => dir.deleteSync(recursive: true));
        final src = img.Image(width: 256, height: 128, numChannels: 4)
          ..clear(img.ColorRgba8(30, 60, 220, 255));
        img.fillRect(
          src,
          x1: 0,
          y1: 0,
          x2: 127,
          y2: 127,
          color: img.ColorRgba8(255, 60, 10, 255),
        );
        final png = img.encodePng(src);
        final doc = await photoDrawingBytes(png, 'Sea');
        doc.selectLayer(0);
        if (push) doc.addFrame(duplicate: true);
        doc.tool = DrawingTool.smudge;
        doc.size = 32;
        final photo = doc.layerPhoto(0)!;
        final before = doc.read(129, 64);
        bool stroke() {
          if (push) {
            expect(doc.beginColorPush(const Offset(120, 64)), true);
            doc.updateColorPush(
              const Offset(132, 64),
              diameter: 32,
              strength: 1,
            );
          } else {
            doc.start(const Offset(118, 64), 1, 0, 0);
            doc.extend(const Offset(137, 64), 1, 0, 0);
          }
          return doc.finish();
        }

        doc.setLayerLocked(0, true);
        if (push) {
          expect(doc.beginColorPush(const Offset(120, 64)), false);
        } else {
          expect(stroke(), false);
        }
        doc.setLayerLocked(0, false);
        expect(stroke(), true);
        final changed = doc.read(129, 64);
        expect(changed, isNot(before));
        expect(doc.layerPhoto(0)!.original, same(photo.original));
        expect(doc.layerPhoto(0)!.retouch, isNotEmpty);
        doc.undo();
        expect(doc.layerPhoto(0)!.retouch, isEmpty);
        expect(doc.read(129, 64), before);
        doc.redo();
        final store = SketchStore(File('${dir.path}/save'));
        await store.save(doc);
        final loaded = Sketch();
        expect(await store.open(loaded), true);
        expect(loaded.layerPhoto(0)!.retouch, isNotEmpty);
        final archive = File('${dir.path}/pack.tipstroke');
        await archive.writeAsBytes(
          encodeNativePackages([
            (drawing: loaded.snapshotForDisk(), name: 'Sea'),
          ]),
        );
        final reopened = (await openNativePackage(archive)).single.sketch;
        reopened.selectLayer(0);
        if (push) {
          reopened.selectFrame(0);
          expect(reopened.layerPhoto(0)!.retouch, isEmpty);
          expect(reopened.read(129, 64), before);
          reopened.selectFrame(1);
        }
        expect(reopened.layerPhoto(0)!.retouch, isNotEmpty);
        expect(reopened.read(129, 64), changed);
        final moved = reopened.layerPhoto(0)!.positioned(144, 64, 1, 0);
        expect(await reopened.placePhoto(0, moved), true);
        expect(reopened.read(145, 64), changed);
        expect(await reopened.placePhoto(0, moved.withRetouch(const {})), true);
        expect(reopened.read(145, 64), before);
        expect(reopened.layerPhoto(0)!.original, orderedEquals(png));
        reopened.undo();
        expect(reopened.read(145, 64), changed);
      },
    );
  }
}
