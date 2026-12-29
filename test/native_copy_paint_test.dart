import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/copy_paint_layer.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'support/editor_document.dart';

const imageLayer = {
  'id': 'photo',
  'name': 'Small side reference',
  'kind': 'image',
  'originalWidthPx': 16,
  'originalHeightPx': 16,
  'centerX': 12,
  'centerY': 12,
  'scale': 1,
  'filtered': false,
};
Map<String, Object> paint(String id) => {
  'id': id,
  'name': id,
  'kind': 'raster',
};

Future<Directory> nativeProject(
  Directory support,
  List<Map<String, Object>> layers,
  String selected, {
  Map<String, Object>? animation,
}) async {
  final dir = Directory('${support.path}/drawings/fixture'),
      assets = Directory('${dir.path}/assets');
  await assets.create(recursive: true);
  await File('${dir.path}/manifest.json').writeAsString(
    jsonEncode({
      'schemaVersion': 14,
      'modifiedAtMillis': 1600123456000,
      'widthPx': 256,
      'heightPx': 160,
      'name': 'Side reference',
      'selectedLayerId': selected,
      'layers': layers,
      if (animation != null) 'animation': animation,
    }),
  );
  final image = img.Image(width: 16, height: 16, numChannels: 4)
    ..clear(img.ColorRgba8(30, 120, 255, 255));
  await File('${assets.path}/photo.source').writeAsBytes(img.encodePng(image));
  return dir;
}

Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
  final deadline = Stopwatch()..start();
  while (!ready() && deadline.elapsed < const Duration(seconds: 25)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
  expect(ready(), true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'native copies fit mismatched assets and pad partial edge masks',
    () async {
      final root = await Directory.systemTemp.createTemp('native-dimensions');
      addTearDown(() => root.delete(recursive: true));
      final dir = await nativeProject(root, [
        {...imageLayer, 'originalWidthPx': 20, 'originalHeightPx': 12},
      ], 'photo');
      final asset = File('${dir.path}/assets/photo.source');
      final original = await asset.readAsBytes();
      final mask = await File(
        '${dir.path}/layers/photo/mask/0_0.png',
      ).create(recursive: true);
      await mask.writeAsBytes(original);
      final drawing = await importNativeDrawing(dir);
      final copy = SketchStore(File('${root.path}/copy.bin'));
      await copy.save(drawing.sketch);
      final reopened = Sketch();
      expect(await copy.open(reopened), isTrue);
      final photo = reopened.layerPhoto(0)!;
      final decoded = img.decodePng(photo.original)!;
      expect((decoded.width, decoded.height), (20, 12));
      expect(decoded.getPixel(19, 11).b, 255);
      final padded = img.decodePng(photo.maskBytes)!;
      expect(padded.getPixel(15, 11).a, 255);
      expect(padded.getPixel(16, 11).a, 0);
      expect(await asset.readAsBytes(), original);
      expect(await mask.readAsBytes(), original);
    },
  );
  testWidgets(
    'a previously saved image-only Flutter copy paints at first contact without recreating the copy',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('old-image-copy');
      addTearDown(() => root.deleteSync(recursive: true));
      final file = File('${root.path}/existing.bin');
      await tester.runAsync(() async {
        final original = await nativeProject(root, [imageLayer], 'photo');
        final decoded = (await importNativeDrawing(original)).sketch;
        expect(decoded.layerCount, 1);
        await SketchStore(file).save(decoded);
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
      await waitFor(tester, () => surface.evaluate().isNotEmpty);
      final doc = editorDocument(tester);
      expect(doc.activeLayer, 0);
      final gesture = await tester.startGesture(tester.getCenter(surface));
      await gesture.up();
      await tester.pump();
      expect(doc.layerCount, 2);
      expect(doc.activeLayer, 1);
      expect(doc.read(128, 80) >>> 24, 255);
      expect(doc.layerId(0), 'photo');
      await tester.tap(find.byType(BackButton));
      await waitFor(tester, () => surface.evaluate().isEmpty);
      final saved = Sketch();
      expect(await tester.runAsync(() => SketchStore(file).open(saved)), true);
      expect(saved.read(128, 80), doc.read(128, 80));
    },
  );

  test(
    'hidden, locked, clipped and dormant photo layers stay intact on the selected frame',
    () async {
      final root = await Directory.systemTemp.createTemp('dormant-photo-copy');
      addTearDown(() => root.delete(recursive: true));
      final dir = await nativeProject(
        root,
        [
          imageLayer,
          {...paint('hidden'), 'visible': false},
          {...paint('locked'), 'iosLocked': true},
          {...paint('clipped'), 'clipSourceId': 'photo'},
          {...paint('transparent'), 'iosAlphaLocked': true},
        ],
        'photo',
        animation: {
          'frames': [
            {'id': 'one', 'exposure': 1},
            {'id': 'two', 'exposure': 2},
          ],
          'selectedIndex': 1,
          'fps': 12,
          'imageCels': [
            {
              'layerId': 'photo',
              'frames': [
                {'frameId': 'one', 'centerX': 12, 'centerY': 12, 'scale': 1},
              ],
            },
          ],
        },
      );
      final doc = (await importNativeDrawing(dir)).sketch;
      expect(doc.photoAtFrame(0, 1), isNull);
      expect(prepareImageCopyForPainting(doc, newCopy: true).available, true);
      expect(doc.activeLayer, 5);
      expect(doc.selectedFrame, 1);
      expect(doc.photoAtFrame(0, 1), isNull);
      expect(doc.photoAtFrame(0, 0), isNotNull);
      expect(doc.isLayerLocked(2), true);
      expect(doc.isLayerVisible(1), false);
      expect(doc.isAlphaLocked(4), true);
      expect(doc.layerClip(3), 0);
      doc
        ..tool = DrawingTool.pen
        ..size = 6;
      doc.start(const Offset(60, 40), 1, 0, 0);
      expect(doc.finish(), true);
      doc.selectFrame(0);
      expect(doc.read(60, 40), 0);
    },
  );

  test(
    'an imported reference restriction can be released without changing the source project',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'reference-photo-copy',
      );
      addTearDown(() => root.delete(recursive: true));
      final dir = await nativeProject(root, [
        {...imageLayer, 'iosReference': true},
        paint('active'),
      ], 'active');
      final doc = (await importNativeDrawing(dir)).sketch;
      expect(doc.isReferenceLayer(0), true);
      final target = prepareImageCopyForPainting(doc, newCopy: true);
      expect(target.available, true);
      expect(target.notice, contains('Reference strokes'));
      expect(doc.activeLayer, 1);
      expect(doc.isReferenceLayer(0), false);
      doc.start(const Offset(70, 50), 1, 0, 0);
      expect(doc.finish(), true);
      expect((await importNativeDrawing(dir)).sketch.isReferenceLayer(0), true);
    },
  );
  test(
    'ordinary Flutter projects keep their selected paint layer and its drawing constraints on first contact',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'intentional-paint-constraints',
      );
      addTearDown(() => root.delete(recursive: true));
      final dir = await nativeProject(root, [
        imageLayer,
        paint('active'),
      ], 'active');
      final doc = (await importNativeDrawing(dir)).sketch;
      doc.setAlphaLocked(1, true);
      doc.setLayerClip(1, 0);
      expect(prepareImageCopyForPainting(doc), (available: true, notice: null));
      expect(doc.activeLayer, 1);
      expect(doc.layerCount, 2);
      expect(doc.isAlphaLocked(1), true);
      expect(doc.layerClip(1), 0);
      doc.start(const Offset(128, 80), 1, 0, 0);
      expect(doc.finish(), false);
      expect(doc.read(128, 80), 0);
    },
  );
}
