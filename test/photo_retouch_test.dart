import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<Sketch> photoWithEdge() async {
    final src = img.Image(width: 640, height: 384, numChannels: 4)
      ..clear(img.ColorRgba8(30, 60, 220, 255));
    img.fillRect(
      src,
      x1: 0,
      y1: 0,
      x2: 255,
      y2: 383,
      color: img.ColorRgba8(255, 60, 10, 255),
    );
    final doc = await photoDrawingBytes(img.encodePng(src), 'Edge');
    doc.selectLayer(0);
    doc.tool = DrawingTool.smudge;
    doc.size = 32;
    return doc;
  }

  void smudge(Sketch doc, double y) {
    doc.start(Offset(244, y), 1, 0, 0);
    doc.extend(Offset(265, y), 1, 0, 0);
    expect(doc.finish(), isTrue);
  }

  test('reset reuses original tile buffers across overlapping strokes and keeps other edits', () async {
    final doc = await photoWithEdge();
    final initial = [
      for (var i = 0; i < doc.tileCount; i++) doc.rawPaintTile(i, 0),
    ];
    expect(await doc.resetPhotoRetouch(0), isFalse);
    smudge(doc, 64);
    doc.setLayerOpacity(0, .6);
    smudge(doc, 320);
    smudge(doc, 64);
    final edited = doc.rawPaintTile(2, 0);
    expect(edited, isNot(same(initial[2])));
    doc.setLayerLocked(0, true);
    expect(await doc.resetPhotoRetouch(0), isFalse);
    doc.setLayerLocked(0, false);
    final count = doc.undoCount;
    final untouched = doc.revisions.last;
    expect(await doc.resetPhotoRetouch(0), isTrue);
    expect(doc.undoCount, count + 1);
    expect(doc.revisions.last, untouched);
    for (var i = 0; i < initial.length; i++) {
      expect(doc.rawPaintTile(i, 0), same(initial[i]));
    }
    expect(doc.layerOpacity(0), .6);
    expect(
      doc.snapshotForDisk().layers.first.metadata,
      isNot(contains('photoRetouches')),
    );
    doc.undo();
    expect(doc.rawPaintTile(2, 0), same(edited));
    expect(doc.layerPhoto(0)!.retouch, isNotEmpty);
    doc.redo();
    expect(doc.rawPaintTile(2, 0), same(initial[2]));
    expect(doc.layerPhoto(0)!.retouch, isEmpty);
  });

  test('partial history restores distant patches without replacing untouched tiles', () async {
    final doc = await photoWithEdge();
    final original = doc.read(257, 64);
    smudge(doc, 64);
    doc.resetHistory();
    smudge(doc, 320);
    final untouched = doc.rawPaintTile(4, 0);
    expect(doc.read(257, 64), isNot(original));
    expect(doc.read(257, 320), isNot(original));
    expect(await doc.resetPhotoRetouch(0), isTrue);
    expect(doc.rawPaintTile(4, 0), same(untouched));
    expect(doc.read(257, 64), original);
    expect(doc.read(257, 320), original);
    doc.undo();
    expect(doc.read(257, 64), isNot(original));
    expect(doc.read(257, 320), isNot(original));
  });

  test('sparse reset matches a full render at fractional placement and reduced scale', () async {
    final doc = await photoWithEdge();
    smudge(doc, 64);
    smudge(doc, 320);
    final moved = doc.layerPhoto(0)!.positioned(300.25, 195.75, .75, 0);
    expect(await doc.placePhoto(0, moved), isTrue);
    final untouched = doc.rawPaintTile(4, 0);
    expect(untouched, isNotNull);
    final expected = await moved
        .withRetouch(const {})
        .render(doc.width, doc.height, Sketch.tileSize);
    expect(await doc.resetPhotoRetouch(0), isTrue);
    expect(doc.rawPaintTile(4, 0), same(untouched));
    for (var i = 0; i < doc.tileCount; i++) {
      expect(doc.rawPaintTile(i, 0), expected[i]);
    }
  });

  test('reset on a duplicate frame leaves its sibling intact and respects a changed pose', () async {
    final doc = await photoWithEdge();
    smudge(doc, 64);
    final changed = doc.read(257, 64);
    doc.addFrame(duplicate: true);
    expect(await doc.resetPhotoRetouch(0), isTrue);
    expect(doc.read(257, 64), isNot(changed));
    doc.selectFrame(0);
    expect(doc.read(257, 64), changed);
    final rotated = doc.layerPhoto(0)!.positioned(320, 192, 1.25, 17);
    expect(await doc.placePhoto(0, rotated), isTrue);
    final expected = await rotated
        .withRetouch(const {})
        .render(doc.width, doc.height, Sketch.tileSize);
    expect(await doc.resetPhotoRetouch(0), isTrue);
    expect(doc.layerPhoto(0)!.angle, 17);
    for (var i = 0; i < doc.tileCount; i++) {
      expect(doc.rawPaintTile(i, 0), expected[i]);
    }
  });

  test(
    'switching frames while reading original pixels cancels reset',
    () async {
      final doc = await photoWithEdge();
      doc.addFrame(duplicate: true);
      smudge(doc, 64);
      doc.resetHistory();
      final reset = doc.resetPhotoRetouch(0);
      doc.selectFrame(0);
      expect(await reset, isFalse);
      expect(doc.layerPhoto(0)!.retouch, isEmpty);
      doc.selectFrame(1);
      expect(doc.layerPhoto(0)!.retouch, isNotEmpty);
    },
  );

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
        expect(await reopened.resetPhotoRetouch(0), true);
        expect(reopened.read(145, 64), before);
        expect(reopened.layerPhoto(0)!.original, orderedEquals(png));
        reopened.undo();
        expect(reopened.read(145, 64), changed);
      },
    );
  }
}
