import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/tip_adjustments.dart';

import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const red = 0xffff0000, blue = 0xff0000ff;
  const point = Offset(128, 64);
  Sketch paint(DrawingTool tool, {int right = blue}) {
    Uint32List solid(int c) =>
        Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, c);
    return Sketch(width: 256, height: 128)
      ..addImportedTiles(0, {0: solid(red), 1: solid(right)})
      ..tool = tool
      ..size = 60;
  }

  for (final tool in [DrawingTool.blur, DrawingTool.pixelate]) {
    test('$tool strength varies the spatial reach as well as the mix', () {
      final doc = paint(tool);
      int sample(double strength, int x) {
        doc.tipOpacity = strength;
        doc.start(point, 1, 0, 0);
        final result = doc.read(x, 64);
        expect(doc.finish(), strength != 0);
        if (strength != 0) doc.undo();
        expect(doc.read(x, 64), blue);
        return (result >> 16) & 255;
      }

      expect(sample(0, 128), 0);
      expect(sample(.01, 128), inInclusiveRange(1, 3));
      expect(sample(.5, 128), inInclusiveRange(10, 80));
      expect(sample(.5, 141), 0);
      expect(sample(1, 141), greaterThan(20));
      if (tool == DrawingTool.pixelate) {
        expect(sample(1, 128), sample(1, 141));
      }
    });

    test(
      '$tool reaches beyond the old cap and large averages do not overflow',
      () {
        final doc = Sketch(width: 640, height: 384);
        final checks = Uint32List.fromList(
          List.generate(
            Sketch.tilePixels,
            (i) => i.isEven ? 0xffffffff : 0xff000000,
          ),
        );
        doc.addImportedTiles(0, {
          for (var i = 0; i < doc.tileCount; i++) i: checks,
        });
        doc.tool = tool;
        doc.changeTipSize(512);
        const center = Offset(320, 192);
        doc.start(center, 1, 0, 0);
        expect(doc.read(32, 192), 0xffffffff);
        for (final x in [106, 255, 256, 320, 500]) {
          final c = doc.read(x, 192);
          expect(c >>> 24, 255);
          expect(c & 255, inInclusiveRange(126, 129));
          expect(c >> 16 & 255, c & 255);
        }
        doc.extend(center + const Offset(40, 0), 1, 0, 0);
        expect(doc.finish(), isTrue);
        doc.undo();
        expect(doc.read(500, 192), 0xffffffff);
      },
    );

    test(
      '$tool photo strength matches paint without changing image alpha',
      () async {
        final src = img.Image(width: 256, height: 128, numChannels: 4)
          ..clear(img.ColorRgba8(0, 0, 255, 255));
        img.fillRect(
          src,
          x1: 0,
          y1: 0,
          x2: 127,
          y2: 127,
          color: img.ColorRgba8(255, 0, 0, 255),
        );
        final photo = await photoDrawingBytes(img.encodePng(src), 'Strength');
        photo.selectLayer(0);
        photo.tool = tool;
        photo.size = 60;
        final original = photo.layerPhoto(0)!.original;
        for (final strength in [0.0, .01, .5, 1.0]) {
          final ink = paint(tool);
          for (final doc in [ink, photo]) {
            doc.tipOpacity = strength;
            doc.start(point, 1, 0, 0);
            expect(doc.finish(), strength != 0);
          }
          expect(photo.read(128, 64), ink.read(128, 64));
          expect(photo.read(141, 64), ink.read(141, 64));
          expect(photo.layerPhoto(0)!.original, same(original));
          if (strength != 0) photo.undo();
          expect(photo.read(128, 64), blue);
        }
      },
    );

    test(
      '$tool samples across tiles, respects selection and applies once per stroke',
      () {
        final doc = paint(tool);
        doc.region = PixelSelection.rectangle(
          const Rect.fromLTWH(100, 30, 50, 40),
        );
        doc.start(point, 1, 0, 0);
        final mixed = doc.read(128, 64);
        expect(mixed, isNot(blue));
        expect(mixed >>> 24, 255);
        expect(doc.read(127, 64) == mixed, tool == DrawingTool.pixelate);
        expect(doc.read(128, 73), blue);
        expect(doc.read(70, 64), red);
        doc.extend(point + const Offset(5, 0), 1, 0, 0);
        expect(doc.read(128, 64), mixed);
        doc.cancel();
        expect(doc.read(128, 64), blue);
        doc.tipOpacity = .5;
        doc.start(point, 1, 0, 0);
        expect(doc.finish(), isTrue);
        expect(doc.read(128, 64) & 255, greaterThan(mixed & 255));
        expect(doc.read(128, 64), isNot(blue));
        doc.undo();
        expect(doc.read(128, 64), blue);
      },
    );

    test('$tool averages premultiplied channels at transparent edges', () {
      final doc = paint(tool, right: 0);
      doc.start(point, 1, 0, 0);
      expect(doc.finish(), isTrue);
      expect(doc.read(128, 64) >>> 24, inInclusiveRange(1, 254));
      expect(doc.read(128, 64) & 0xffffff, 0xff0000);
    });

    test(
      '$tool preserves the original image, undo, save, reopen and reset',
      () async {
        final dir = Directory.systemTemp.createTempSync('retouch-filter');
        addTearDown(() => dir.deleteSync(recursive: true));
        final src = img.Image(width: 256, height: 128, numChannels: 4)
          ..clear(img.ColorRgba8(0, 0, 255, 255));
        img.fillRect(
          src,
          x1: 0,
          y1: 0,
          x2: 127,
          y2: 127,
          color: img.ColorRgba8(255, 0, 0, 255),
        );
        final doc = await photoDrawingBytes(img.encodePng(src), 'Test');
        doc.selectLayer(0);
        doc.tool = tool;
        doc.size = 60;
        final original = doc.layerPhoto(0)!.original;
        doc.setLayerLocked(0, true);
        doc.start(point, 1, 0, 0);
        expect(doc.finish(), isFalse);
        doc.setLayerLocked(0, false);
        doc.start(point, 1, 0, 0);
        doc.extend(point + const Offset(0, 24), 1, 0, 0);
        expect(doc.finish(), isTrue);
        final changed = doc.read(128, 64);
        expect(changed, isNot(blue));
        expect(doc.layerPhoto(0)!.original, same(original));
        expect(doc.layerPhoto(0)!.retouch, isNotEmpty);
        doc.undo();
        expect(doc.read(128, 64), blue);
        doc.redo();
        final store = SketchStore(File('${dir.path}/save'));
        await store.save(doc);
        final reopened = Sketch();
        expect(await store.open(reopened), isTrue);
        reopened.selectLayer(0);
        expect(reopened.read(128, 64), changed);
        expect(await reopened.resetPhotoRetouch(0), isTrue);
        expect(reopened.read(128, 64), blue);
      },
    );
  }

  testWidgets('Tools exposes independent Blur and Pixelate controls', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(paint(DrawingTool.pen));
    final tools = find.byKey(const ValueKey('dock-tools'));
    final doc = view.paper.widget.doc as Sketch;
    Future<void> choose(String label) async {
      await t.tap(tools);
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    await choose('Blur');
    expect(doc.tool, DrawingTool.blur);
    await t.longPress(tools);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tip-Strength')), findsOneWidget);
    final size = t.getRect(find.byKey(const ValueKey('tip-Size')));
    final strength = t.getRect(find.byKey(const ValueKey('tip-Strength')));
    await t.tapAt(
      size.width > size.height
          ? size.centerRight - const Offset(2, 0)
          : size.topCenter + const Offset(0, 2),
    );
    await t.pump();
    expect(doc.size, 4096);
    await t.tapAt(
      strength.width > strength.height
          ? strength.centerLeft + const Offset(2, 0)
          : strength.bottomCenter - const Offset(0, 2),
    );
    await t.pump();
    expect(doc.tipOpacity, 0);
    final saved = TipAdjustments()..restore(doc.tips.toJson());
    expect(saved.opacities['blur'], 0);
    doc.changeTipSize(40);
    doc.tipOpacity = .4;
    await choose('Pixelate');
    expect(doc.tool, DrawingTool.pixelate);
    expect(doc.tipOpacity, 1);
    await t.tapAt(view.screen(128, 64));
    await t.pumpAndSettle();
    expect(doc.read(128, 64), isNot(blue));
    await choose('Blur');
    expect(doc.size, 40);
    expect(doc.tipOpacity, .4);
    await view.close();
  });
}
