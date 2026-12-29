import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/photo_layer.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'half-size paint resamples transparent colors, odd edges and offscreen cels',
    () async {
      final s = Sketch(width: 259, height: 67);
      final tile = Uint32List(Sketch.tilePixels)
        ..[0] = 0xff00ff00
        ..[1] = 0x00ff0000;
      final edge = Uint32List(Sketch.tilePixels)
        ..[66 * Sketch.tileSize + 2] = 0xff123456;
      s.addImportedTiles(0, {0: tile, 2: edge});
      s.addFrame();
      s.addImportedTiles(0, {
        1: Uint32List(Sketch.tilePixels)
          ..fillRange(0, Sketch.tilePixels, 0xffffcc22),
      });
      s.selection = const Rect.fromLTWH(1, 1, 16, 16);
      expect(await s.reduceResolution(2), isTrue);
      expect(
        (s.width, s.height, s.frameCount, s.selectedFrame),
        (130, 34, 2, 1),
      );
      expect(s.read(64, 0), 0xffffcc22);
      expect(s.read(63, 0), 0);
      expect(s.region, isNull);
      expect((s.undoCount, s.redoCount), (0, 0));
      s.selectFrame(0);
      expect(s.read(0, 0), 0x4000ff00);
      expect(s.read(129, 33), 0xff123456);
      expect(s.read(64, 0), 0);
      final reopened = Sketch()..restoreFromDisk(s.snapshotForDisk());
      expect(reopened.read(129, 33), 0xff123456);
      reopened.selectFrame(1);
      expect(reopened.read(64, 0), 0xffffcc22);
    },
  );
  test(
    'quarter-size honors the minimum size and uses the center filter taps',
    () async {
      final s = Sketch(width: 64, height: 64);
      final tile = Uint32List(Sketch.tilePixels);
      for (final y in [1, 2]) {
        for (final x in [1, 2]) {
          tile[y * Sketch.tileSize + x] = 0xff102030;
        }
      }
      s.addImportedTiles(0, {0: tile});
      expect(await s.reduceResolution(3), false);
      expect(await s.reduceResolution(4), true);
      expect((s.width, s.height, s.read(0, 0)), (16, 16, 0xff102030));
      expect(await s.reduceResolution(2), false);
    },
  );
  test(
    'photo originals and per-frame poses remain editable after reduction',
    () async {
      final s = Sketch(width: 128, height: 128);
      final original = img.encodePng(
        img.Image(width: 16, height: 16, numChannels: 4)
          ..clear(img.ColorRgba8(17, 34, 51, 255)),
      );
      final photo = PhotoLayer.fromMetadata({
        'width': 16,
        'height': 16,
        'imageBytes': original.length,
        'masks': [],
        'x': 32,
        'y': 32,
        'scale': 2,
        'angle': 0,
        'stretchX': 1,
        'stretchY': 1,
        'filtered': false,
      }, original);
      await s.placePhoto(0, photo);
      s.addFrame(duplicate: true);
      final next = photo.positioned(96, 64, 1, 90);
      await s.placePhoto(0, next);
      s.addFrame();
      expect(await s.reduceResolution(2), isTrue);
      expect(s.photoAtFrame(0, 2), isNull);
      s.selectFrame(0);
      final first = s.layerPhoto(0)!;
      expect((first.x, first.y, first.scale), (16, 16, 1));
      expect(first.original, same(original));
      expect(s.read(16, 16), 0xff112233);
      s.selectFrame(1);
      final second = s.layerPhoto(0)!;
      expect(
        (second.x, second.y, second.scale, second.angle),
        (48, 32, .5, 90),
      );
      expect(second.original, same(original));
      expect(s.read(48, 32), 0xff112233);
    },
  );
  test('a frame whose final mark disappears becomes undrawn', () async {
    final s = Sketch(width: 64, height: 64);
    s.addImportedTiles(0, {0: Uint32List(Sketch.tilePixels)..[0] = 0xff123456});
    expect(s.drawingCoverage.painted, {s.frameId(0)});
    expect(await s.reduceResolution(4), true);
    expect(s.drawingCoverage.painted, isEmpty);
  });
  test('arbitrary percentages sample across sparse tile edges and enforce size limits', () async {
    final s = Sketch(width: 256, height: 64);
    s.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xffff0000),
      1: Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff0000ff),
    });
    expect(await s.reduceToPercent(20), isFalse);
    expect(await s.reduceToPercent(100), isFalse);
    expect(await s.reduceToPercent(34), isTrue);
    expect((s.width, s.height), (88, 22));
    expect(s.read(42, 0), 0xffff0000);
    expect(s.read(44, 0), 0xff0000ff);
    final seam = s.read(43, 0);
    expect(seam >>> 24, 255);
    expect(seam & 255, inInclusiveRange(1, 254));
  });
  for (final size in [const Size(320, 568), const Size(568, 320)]) {
    testWidgets(
      'resolution confirmation fits $size and only applies after approval',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final s = Sketch(width: 259, height: 67);
        var edits = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      showDocumentSettings(context, s, () => edits++),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        Future<void> open() async {
          await tester.ensureVisible(find.text('Reduce resolution'));
          await tester.tap(find.text('Reduce resolution'));
          await tester.pumpAndSettle();
          expect(find.text('50%'), findsOneWidget);
          tester.widget<Slider>(find.byType(Slider).last).onChanged!(37);
          await tester.pumpAndSettle();
          expect(find.text('259 × 67 → 96 × 25 px'), findsOneWidget);
        }

        await open();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect((s.width, edits), (259, 0));
        await open();
        await tester.tap(find.text('Reduce'));
        await tester.pumpAndSettle();
        expect((s.width, s.height, edits), (96, 25, 1));
      },
    );
  }
}
