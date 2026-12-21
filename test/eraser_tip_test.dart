import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/photo_layer.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'support/editor_document.dart';
import 'package:ink_lab/main.dart';

List<LibraryBrush> presets() => LibraryBrush.parse(
  File('assets/brushes/android_presets.json').readAsStringSync(),
);

PhotoLayer whitePhoto(int width, int height) {
  final image = img.Image(width: width, height: height, numChannels: 4)
    ..clear(img.ColorRgba8(255, 255, 255, 255));
  final bytes = img.encodePng(image);
  return PhotoLayer.fromMetadata({
    'imageBytes': bytes.length,
    'width': width,
    'height': height,
    'x': width / 2,
    'y': height / 2,
    'scale': 1,
    'angle': 0,
    'stretchX': 1,
    'stretchY': 1,
    'filtered': false,
    'masks': [],
  }, bytes);
}

void stroke(Sketch s) {
  s.start(const Offset(7.5, 24.5), .4, .1, .2);
  s.extend(const Offset(25.5, 26.5), 1, .5, .4);
  s.extend(const Offset(46.5, 29.5), .6, .3, .7);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('retired erasers use editable library tips with independent tuning', () async {
    final dir = await Directory.systemTemp.createTemp('retired-eraser');
    addTearDown(() => dir.delete(recursive: true));
    for (final (old, next) in const [
      ('eraser-clean-v1', 'jetpack-round-v1'),
      ('eraser-fine-v1', 'ink-v1'),
      ('eraser-soft-v1', 'airbrush-v1'),
    ]) {
      await File('${dir.path}/brushes.json').writeAsString(
        '{"eraserId":"$old","eraserTips":{"$old":{"size":43,"opacity":0.6}}}',
      );
      final prefs = await BrushPreferences.load(dir);
      expect(prefs.eraserId, next);
      expect(prefs.eraserTip!.size, 43);
      expect(prefs.eraserTip!.opacity, .6);
      expect(prefs.brushes.singleWhere((b) => b.id == next).size, isNot(43));
      await prefs.save();
      expect((await BrushPreferences.load(dir)).eraserTip!.id, next);
    }
  });

  test('a chosen pixel eraser keeps its own size across reloads', () async {
    final dir = await Directory.systemTemp.createTemp('pixel-eraser');
    addTearDown(() => dir.delete(recursive: true));
    final prefs = await BrushPreferences.load(dir);
    prefs.eraserId = PixelTip.dither.id;
    prefs.eraserTip!.size = 7;
    await prefs.save();
    final restored = await BrushPreferences.load(dir);
    expect(restored.editorEraser!.size, 7);
    expect(PixelTip.forBrush(restored.editorEraser), PixelTip.dither);
    expect(restored.brushes.singleWhere((b) => b.id == PixelTip.dither.id).size, 1);
  });

  for (final id in ['round', 'ink-v1', 'pixel']) {
    test(
      '$id eraser opacity applies once per contact independently of paint alpha',
      () {
        final doc = Sketch(width: 64, height: 64)
          ..tool = DrawingTool.eraser
          ..color = 0x1000ff00
          ..size = 20;
        doc.addImportedTiles(0, {
          0: Uint32List(Sketch.tilePixels)
            ..fillRange(0, Sketch.tilePixels, 0xff123456),
        });
        if (id == 'pixel') doc.pixelTip = PixelTip.pencil;
        if (id == 'ink-v1')
          doc.eraserBrush = presets().singleWhere((b) => b.id == id);
        doc.tipOpacity = .25;
        void pass() {
          doc.start(const Offset(32, 32), 1, 0, 0);
          for (var i = 0; i < 8; i++) {
            doc.extend(const Offset(37, 32), 1, 0, 0);
            doc.extend(const Offset(32, 32), 1, 0, 0);
          }
          doc.finish();
        }

        pass();
        expect(doc.read(32, 32) >>> 24, 191);
        pass();
        expect(doc.read(32, 32) >>> 24, 143);
        doc.undo();
        expect(doc.read(32, 32) >>> 24, 191);
      },
    );
  }
  for (final id in ['round', 'ink-v1', 'airbrush-v1']) {
    test(
      '100 px $id eraser matches mask across tile seams and undoes',
      () async {
        final brush = presets().where((tip) => tip.id == id).firstOrNull;
        final doc = Sketch(width: 384, height: 128)..color = 0xff123456;
        await doc.fillAt(0, 0);
        doc
          ..tool = DrawingTool.eraser
          ..eraserBrush = brush
          ..size = 100;
        final mask = PhotoMaskCoverage(384, 128);
        final source = Sketch.forPhotoMask(
          mask,
          brush,
          diameter: 100,
          opacity: doc.tipOpacity,
        );
        for (final sketch in [doc, source]) {
          sketch.start(const Offset(110, 63), 1, 0, 0);
          sketch.extend(const Offset(275, 65), 1, 0, 0);
          sketch.extend(const Offset(170, 64), .5, 0, 0);
          sketch.finish();
        }
        expect(mask.alphaAt(256, 65), greaterThan(0));
        for (var y = 0; y < 128; y++) {
          for (var x = 0; x < 384; x++) {
            if (mask.alphaAt(x, y) != 255 - (doc.read(x, y) >>> 24)) {
              fail('Photo mask and eraser disagree at ($x, $y)');
            }
          }
        }
        doc.undo();
        expect(doc.read(256, 65), 0xff123456);
        mask.dispose();
      },
    );
  }
  test(
    'pen and eraser retain separate IDs and settings even on the same tip',
    () async {
      final dir = await Directory.systemTemp.createTemp('eraser-tip');
      addTearDown(() => dir.delete(recursive: true));
      final prefs = await BrushPreferences.load(dir);
      prefs.penId = prefs.eraserId = 'manga-lines-v1';
      prefs.penTip!
        ..size = 29
        ..opacity = .8;
      prefs.eraserTip!
        ..size = 14
        ..opacity = .45;
      prefs.eraserId = 'ink-v1';
      prefs.eraserTip!.size = 6;
      await prefs.save();
      final restored = await BrushPreferences.load(dir);
      expect(restored.penTip!.id, 'manga-lines-v1');
      expect(restored.eraserTip!.id, 'ink-v1');
      expect(restored.eraserTip!.size, 6);
      restored.eraserId = restored.penId;
      expect(restored.eraserTip!.size, 14);
      expect(restored.eraserTip!.opacity, .45);
      expect(restored.penTip!.size, 29);
      expect(restored.penTip!.opacity, .8);
      restored.eraserId = null;
      await restored.save();
      expect((await BrushPreferences.load(dir)).eraserTip, isNull);
    },
  );

  for (final id in [
    'manga-lines-v1',
    'calligraphy-v1',
    'jetpack-stamp-v1',
    'pencil-v1',
    'airbrush-v1',
    'hard-airbrush-v1',
    'custom-split',
  ]) {
    test(
      '$id limits erasing per stroke and matches source mask coverage',
      () async {
        final brush =
            [
                ...presets(),
                ...decodeBrushFile(
                  File(
                    'test/fixtures/flutter_custom.tipbrushpack',
                  ).readAsBytesSync(),
                ).brushes,
              ].singleWhere((b) => b.id == id)
              ..size = 14
              ..opacity = .73;
        final pen = Sketch(width: 56, height: 56)
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = brush.size;
        final erase = Sketch(width: 56, height: 56)..color = 0xff627384;
        await erase.fillAt(0, 0);
        erase
          ..tool = DrawingTool.eraser
          ..eraserBrush = brush
          ..size = brush.size;
        final mask = PhotoMaskCoverage(56, 56);
        final source = Sketch.forPhotoMask(
          mask,
          brush,
          diameter: brush.size,
          opacity: .73,
        );
        for (final s in [pen, erase, source]) {
          stroke(s);
          s.finish();
        }
        var touched = 0, feathered = 0;
        for (int y = 0; y < 56; y++) {
          for (int x = 0; x < 56; x++) {
            final alpha = pen.read(x, y) >>> 24,
                removed = 255 - (erase.read(x, y) >>> 24);
            if (alpha != 0) touched++;
            if (removed > 0 && removed < 255) feathered++;
            // The pen may build up on repeated dabs. The eraser is capped
            // by the selected opacity for the whole contact.
            expect(removed, lessThanOrEqualTo((brush.opacity * 255).round()));
            if (brush.singleCoverageTip) {
              expect(
                removed,
                closeTo(alpha.clamp(0, (brush.opacity * 255).round()), 1),
              );
            } else {
              expect(removed, lessThanOrEqualTo(alpha + 1));
            }
            expect(
              mask.alphaAt(x, y),
              removed,
              reason: 'source mask at ($x,$y)',
            );
          }
        }
        expect(touched, greaterThan(0));
        expect(feathered, greaterThan(0));
        mask.dispose();
      },
    );
  }

  test(
    'a direct photo gesture previews, cancels and commits source coverage only on its frame',
    () async {
      final original = whitePhoto(56, 56);
      final doc = Sketch(width: 56, height: 56);
      await doc.placePhoto(0, original, importing: true);
      expect(doc.addFrame(duplicate: true), true);
      final brush = presets().singleWhere((b) => b.id == 'manga-lines-v1')
        ..size = 17;
      doc
        ..tool = DrawingTool.eraser
        ..eraserBrush = brush
        ..size = brush.size;
      final before = doc.undoCount;
      stroke(doc);
      expect(doc.erasingPhoto, true);
      final x = 24, y = 24;
      final wet = doc.read(x, y);
      expect(wet, isNot(0xffffffff));
      expect(doc.layerPhoto(0)!.masks, isEmpty);
      doc.cancel();
      expect(doc.read(x, y), 0xffffffff);
      expect(doc.undoCount, before);

      stroke(doc);
      final pending = doc.finishPhotoEraser();
      doc.cancel();
      expect(await pending, false);
      expect(doc.read(x, y), 0xffffffff);
      expect(doc.layerPhoto(0)!.masks, isEmpty);

      stroke(doc);
      final wetAlpha = [
        for (int j = 0; j < 56; j++)
          for (int i = 0; i < 56; i++) doc.read(i, j) >>> 24,
      ];
      expect(await doc.finishPhotoEraser(), true);
      expect(doc.undoCount, before + 1);
      expect(doc.erasingPhoto, false);
      final edited = doc.layerPhoto(0)!;
      expect(
        edited.original.sublist(0, edited.encodedLength),
        original.original,
      );
      expect(edited.masks, isNotEmpty);
      for (int j = 0; j < 56; j++)
        for (int i = 0; i < 56; i++) {
          expect(
            doc.read(i, j) >>> 24,
            wetAlpha[j * 56 + i],
            reason: 'committed coverage at ($i,$j)',
          );
        }
      doc.undo();
      expect(doc.read(x, y), 0xffffffff);
      expect(doc.layerPhoto(0)!.masks, isEmpty);
      doc.redo();
      expect(doc.read(x, y), wet);
      doc.selectFrame(0);
      expect(doc.read(x, y), 0xffffffff);
      expect(doc.layerPhoto(0)!.masks, isEmpty);
      doc.selectFrame(1);
      await doc.placePhoto(0, edited.positioned(edited.x + 4, edited.y, 1, 0));
      expect(doc.read(x + 4, y), wet);
      doc.setLayerLocked(0, true);
      stroke(doc);
      expect(doc.erasingPhoto, false);
      expect(await doc.finishPhotoEraser(), false);
    },
  );

  test(
    'moving a provisional pixel line on an image discards its old mask',
    () async {
      final doc = Sketch(width: 56, height: 56);
      await doc.placePhoto(0, whitePhoto(56, 56), importing: true);
      doc.choosePixelTip(PixelTip.line);
      doc
        ..tool = DrawingTool.eraser
        ..color = 0xff000000
        ..size = 1;
      doc.start(const Offset(10, 10), 1, 0, 0);
      doc.extend(const Offset(20, 10), 1, 0, 0);
      expect(doc.read(18, 10), 0);
      doc.extend(const Offset(10, 20), 1, 0, 0);
      expect(doc.read(18, 10), 0xffffffff);
      expect(await doc.finishPhotoEraser(), true);
      expect(doc.read(18, 10), 0xffffffff);
      expect(doc.read(10, 18), 0);
    },
  );
  testWidgets(
    'a picked eraser edits an imported photo from the canvas and keeps the selected pen',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('eraser-screen');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch');
      await tester.runAsync(() async {
        final doc = Sketch(width: 96, height: 96);
        await doc.placePhoto(0, whitePhoto(96, 96), importing: true);
        await SketchStore(file).save(doc);
      });
      await tester.pumpWidget(
        MaterialApp(
          initialRoute: '/drawing',
          routes: {
            '/': (_) => const SizedBox(),
            '/drawing': (_) => DrawingPage(sketchFile: file),
          },
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      Future<void> waitFor(
        bool Function() condition, {
        int attempts = 120,
      }) async {
        for (int i = 0; i < attempts && !condition(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(condition(), true);
      }

      await waitFor(() => surface.evaluate().isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Eraser · Pixel pencil'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All')).selected, isTrue);
      for (final name in ['Erasers', 'Clean edge', 'Fine point', 'Soft fade', 'Round eraser', 'Stroke eraser']) {
        expect(find.text(name), findsNothing);
      }
      await tester.enterText(find.byType(TextField), 'Pixel pencil');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('pixel-pencil-v1')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Eraser · Pixel pencil'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Ink');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ink-v1')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Eraser · Ink'), findsOneWidget);
      final doc = editorDocument(tester);
      final center = tester.getCenter(surface);
      final contact = await tester.startGesture(center);
      await tester.pump();
      expect(doc.erasingPhoto, true);
      expect(doc.read(48, 48), isNot(0xffffffff));
      await contact.up();
      await tester.pump();
      await waitFor(() => doc.layerPhoto(0)!.masks.isNotEmpty);
      await tester.tap(find.widgetWithIcon(IconButton, Icons.undo));
      await tester.pumpAndSettle();
      expect(doc.layerPhoto(0)!.masks, isEmpty);
      expect(doc.read(48, 48), 0xffffffff);
      await tester.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open tip library'), findsNothing);
      await tester.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open tip library'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse library'), findsOneWidget);
      await tester.tap(find.byTooltip('Manage library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other library tools'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Pixel pencil');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('pixel-pencil-v1')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Tips · Pixel pencil'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Eraser · Ink'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      // Closing flushes the project, replay recording and thumbnail to real disk.
      // A busy CI machine can need longer than the timeout for tool changes.
      await waitFor(() => surface.evaluate().isEmpty, attempts: 500);
      final reopened = Sketch();
      await tester.runAsync(() => SketchStore(file).open(reopened));
      expect(reopened.layerPhoto(0)!.masks, isEmpty);
      expect(reopened.read(48, 48), 0xffffffff);
    },
  );
}
