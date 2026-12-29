import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const red = 0xffec3636, blue = 0xff1144ff;
  const source = Offset(32.5, 64.5), dest = Offset(158.5, 64.5);
  Sketch seed() => Sketch(width: 256, height: 128)
    ..addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)
        ..[64 * 128 + 32] = red
        ..[64 * 128 + 34] = blue,
    })
    ..tool = DrawingTool.cloneStamp
    ..size = 1;
  bool tap(Sketch doc, Offset at) {
    doc.start(at, 1, 0, 0);
    return doc.finish();
  }

  test('pick, align, reset and stamp repeatedly with undo and redo', () {
    final doc = seed();
    final count = doc.undoCount;
    expect(tap(doc, source), isFalse);
    expect(doc.undoCount, count);
    expect(tap(doc, dest), isTrue);
    expect(doc.read(158, 64), red);
    expect(tap(doc, dest + const Offset(2, 0)), isTrue);
    expect(doc.read(160, 64), blue);
    doc.undo();
    expect(doc.read(160, 64), 0);
    doc.redo();
    expect(doc.read(160, 64), blue);
    doc.cloneStamp.setAligned(false);
    for (final x in [171, 181]) {
      expect(tap(doc, Offset(x + .5, 64.5)), isTrue);
      expect(doc.read(x, 64), red);
    }
    doc.cloneStamp.setPicking();
    tap(doc, source + const Offset(2, 0));
    tap(doc, dest);
    expect(doc.read(158, 64), blue);
  });

  test('overlapping strokes sample original sparse pixels, preserve opacity and cancel cleanly', () {
    final doc = seed()
      ..size = 3
      ..tipOpacity = .5;
    doc.cloneStamp.sampleVisible(false);
    tap(doc, source);
    final point = source + const Offset(5, 0);
    doc.start(point, 1, 0, 0);
    doc.extend(point + const Offset(20, 0), 1, 0, 0);
    expect(doc.read(37, 64) >>> 24, inInclusiveRange(127, 128));
    expect(doc.read(42, 64), 0);
    doc.cancel();
    expect(doc.read(37, 64), 0);
    doc.region = PixelSelection.rectangle(const Rect.fromLTWH(156, 63, 4, 4));
    doc.start(dest, 1, 0, 0);
    doc.extend(dest + const Offset(6, 0), 1, 0, 0);
    expect(doc.finish(), isTrue);
    expect(doc.read(158, 64) >>> 24, inInclusiveRange(127, 128));
    expect(doc.read(160, 64), 0);
  });

  test(
    'sample other visible layers into blank paint without modifying the source',
    () {
      final doc = seed()..addLayer();
      doc.cloneStamp.sampleVisible(false);
      tap(doc, source);
      expect(tap(doc, dest), isFalse);
      doc.cloneStamp.sampleVisible(true);
      expect(tap(doc, dest), isTrue);
      expect(doc.layerPixel(1, 158, 64), red);
      expect(doc.layerPixel(0, 158, 64), 0);
      doc.undo();
      doc.setLayerLocked(1, true);
      expect(tap(doc, dest), isFalse);
      doc.setLayerLocked(1, false);
      doc.setLayerVisible(0, false);
      expect(doc.clonePixel(32, 64), isNot(red));
    },
  );

  test(
    'photo retouch preserves the original and saves the cloned pixels',
    () async {
      final dir = Directory.systemTemp.createTempSync('stamp');
      addTearDown(() => dir.deleteSync(recursive: true));
      final image = img.Image(width: 256, height: 128, numChannels: 4)
        ..clear(img.ColorRgba8(0, 0, 255, 255));
      image.setPixelRgba(32, 64, 255, 0, 0, 255);
      final doc = await photoDrawingBytes(img.encodePng(image), 'Stamp');
      doc.selectLayer(0);
      doc.tool = DrawingTool.cloneStamp;
      final original = doc.layerPhoto(0)!.original;
      tap(doc, source);
      expect(tap(doc, dest), isTrue);
      expect(doc.read(158, 64), 0xffff0000);
      expect(doc.layerPhoto(0)!.original, original);
      final store = SketchStore(File('${dir.path}/sketch'));
      await store.save(doc);
      final reopened = Sketch();
      expect(await store.open(reopened), isTrue);
      expect(reopened.layerPixel(0, 158, 64), 0xffff0000);
      doc.undo();
      expect(doc.read(158, 64), 0xff0000ff);
    },
  );

  testWidgets(
    'clone toolbar targets paper, opens source preview, changes samples, returns to drawing',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(seed());
      final doc = view.paper.widget.doc as Sketch;
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      await t.tap(find.text('Clone Stamp'));
      await t.pumpAndSettle();
      expect(doc.tool, DrawingTool.cloneStamp);
      await t.tap(find.byTooltip('Show source preview'));
      await t.pumpAndSettle();
      await t.tap(find.text('Current layer'));
      expect(doc.cloneStamp.allVisible, isFalse);
      await t.tapAt(view.screen(32.5, 64.5));
      await t.pumpAndSettle();
      expect(doc.cloneStamp.picking, isFalse);
      await t.tapAt(view.screen(158.5, 64.5));
      await t.pumpAndSettle();
      expect(doc.read(158, 64), red);
      await t.tap(find.text('Aligned'));
      await t.pumpAndSettle();
      expect(doc.cloneStamp.aligned, isFalse);
      await t.tap(find.byTooltip('Hide source preview'));
      await t.pumpAndSettle();
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(doc.tool, isNot(DrawingTool.cloneStamp));
      await view.close();
    },
  );
}
