import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/copy_paint_layer.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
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
    'only explicit recovery reads older drawings, respects the vault and retries failures',
    (t) async {
      final root = Directory.systemTemp.createTempSync('batch-native-copy');
      addTearDown(() => root.deleteSync(recursive: true));
      await t.runAsync(() async {
        for (final name in ['One', 'Two', 'Three']) {
          final directory = await Directory(
            '${root.path}/drawings/$name',
          ).create(recursive: true);
          await File('${directory.path}/manifest.json').writeAsString(
            jsonEncode({
              'schemaVersion': 14,
              'name': name,
              'widthPx': 64,
              'heightPx': 64,
              'layers': [paint('paint')],
              'selectedLayerId': 'paint',
            }),
          );
        }
      });
      final store = GalleryStore(Directory('${root.path}/flutter-ink-lab'));
      final damaged = File('${root.path}/drawings/Two/manifest.json');
      final repair = damaged.readAsBytesSync();
      damaged.writeAsStringSync('{');
      Directory('${root.path}/drawings/One').renameSync('${root.path}/drawings/.One.backup');
      await t.runAsync(() async {
        await store.initialize();
        final existing = await store.createNativeCopy('Three', 'Private', (_) async {});
        await store.moveVault(existing, intoVault: true);
      });
      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: root,
            editor: (_) => const Scaffold(),
          ),
        ),
      );
      final import = find.byTooltip('Import');
      await waitFor(t, () => find.byWidgetPredicate(
        (w) => w is PopupMenuButton<String> && w.tooltip == 'Import' && w.enabled,
      ).evaluate().isNotEmpty);
      expect(find.bySemanticsLabel('Open One'), findsNothing);
      expect(find.textContaining('Could not recover'), findsNothing);
      expect(await t.runAsync(() => store.list()), isEmpty);

      Future<void> recover() async {
        await t.tap(import);
        await t.pumpAndSettle();
        await t.tap(find.text('Recover older drawings'));
        await t.pump();
      }

      await recover();
      await waitFor(t, () => find.bySemanticsLabel('Open One').evaluate().isNotEmpty);
      expect(find.bySemanticsLabel('Open Two'), findsNothing);
      expect(find.bySemanticsLabel('Open Three'), findsNothing);
      expect(find.textContaining('Could not recover Two'), findsOneWidget);
      damaged.writeAsBytesSync(repair);
      await t.tap(find.text('Retry'));
      await waitFor(t, () => find.bySemanticsLabel('Open Two').evaluate().isNotEmpty);
      expect(find.bySemanticsLabel('Open One'), findsOneWidget);
      await recover();
      await waitFor(t, () => find.text('No older drawings to recover.').evaluate().isNotEmpty);
      expect(damaged.readAsBytesSync(), repair);
      await t.runAsync(() async {
        expect((await store.list()).map((p) => p.name), unorderedEquals(['One', 'Two']));
        expect((await store.listVault()).single.name, 'Private');
        expect(await File('${store.root.path}/native-gallery-migrated-v1').exists(), isFalse);
      });
    },
  );
  testWidgets(
    'opening an old drawing from the native editor keeps its original stack and reuses the edited copy',
    (t) async {
      final root = Directory.systemTemp.createTempSync('native-legacy-route');
      addTearDown(() => root.deleteSync(recursive: true));
      await t.runAsync(() async {
        await nativeProject(root, [paint('ink')], 'ink');
        await File('${root.path}/drawings/gallery.json').writeAsString(
          jsonEncode({
            'items': [
              {
                'kind': 'stack',
                'id': 'album',
                'name': 'Studies',
                'drawingIds': ['fixture'],
              },
            ],
          }),
        );
      });
      final opened = <String>[];
      Future<void> launch() async {
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: GalleryPage(
              supportDirectory: root,
              initialRoute: '/native-copy/fixture',
              editor: (p) {
                if (opened.isEmpty || opened.last != p.directory.path)
                  opened.add(p.directory.path);
                return const Scaffold(body: Text('Editing original copy'));
              },
            ),
          ),
        );
        await waitFor(
          t,
          () => find.text('Editing original copy').evaluate().isNotEmpty,
        );
        await t.binding.handlePopRoute();
        await t.pump(const Duration(milliseconds: 350));
        await waitFor(
          t,
          () =>
              find.byType(LinearProgressIndicator).evaluate().isEmpty &&
              find.text('Editing original copy').evaluate().isEmpty,
        );
      }

      await launch();
      final store = GalleryStore(Directory('${root.path}/flutter-ink-lab'));
      final layout = GalleryLayout(store.root);
      await t.runAsync(() async {
        await layout.load();
        expect(layout.membership['native-fixture'], 'native-stack-album');
        layout.move('native-fixture', null);
        await layout.save();
      });
      await launch();
      expect(opened, hasLength(1));
      await t.runAsync(() async {
        await layout.load();
        expect(layout.membership['native-fixture'], isNull);
        expect((await store.list()).single.id, 'native-fixture');
      });
    },
  );
  for (final theme in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final existingPaint in [true, false]) {
      testWidgets(
        '$theme native Edit copy draws over blank paper with ${existingPaint ? "selected paint below the photo" : "only an image selected"}',
        (tester) async {
          final root = Directory.systemTemp.createTempSync('native-copy-draw');
          addTearDown(() => root.deleteSync(recursive: true));
          final native = (await tester.runAsync(
            () => nativeProject(root, [
              if (existingPaint) paint('pen'),
              imageLayer,
            ], existingPaint ? 'pen' : 'photo'),
          ))!;
          final manifest = File('${native.path}/manifest.json'),
              source = File('${native.path}/assets/photo.source');
          final originalManifest = manifest.readAsBytesSync(),
              originalPhoto = source.readAsBytesSync();
          GalleryProject? project;
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(platform: theme),
              home: GalleryPage(
                supportDirectory: root,
                initialRoute: '/native-copy/fixture',
                editor: (opened) {
                  project = opened;
                  return DrawingPage(
                    sketchFile: opened.sketchFile,
                    brushDirectory: opened.directory.parent.parent,
                  );
                },
              ),
            ),
          );
          final surface = find.byKey(const ValueKey('drawing-surface'));
          await waitFor(tester, () => surface.evaluate().isNotEmpty);
          await tester.pumpAndSettle();
          expect(project!.modified.millisecondsSinceEpoch, 1600123456000);
          final doc = editorDocument(tester);
          final target = doc.activeLayer, photoIndex = existingPaint ? 1 : 0;
          expect(doc.layerCount, 2);
          expect(target, existingPaint ? 0 : 1);
          if (existingPaint) expect(doc.layerId(target), 'pen');
          expect(doc.layerPhoto(target), isNull);
          expect(doc.layerPhoto(photoIndex)!.original, originalPhoto);
          expect(
            doc.compositePixel(12, 12, includeBackground: false),
            0xff1e78ff,
          );
          expect(doc.compositePixel(128, 80, includeBackground: false), 0);
          // Send through the raw Flutter drawing surface at the document center.
          final center = tester.getCenter(surface);
          final gesture = await tester.startGesture(
            center,
            kind: PointerDeviceKind.stylus,
          );
          await tester.pump();
          expect(doc.wetStroke, true);
          await gesture.moveBy(const Offset(18, 0));
          await gesture.up();
          await tester.pump();
          expect(doc.read(128, 80) >>> 24, 255);
          expect(
            doc.compositePixel(128, 80, includeBackground: false) >>> 24,
            255,
          );
          // A mark on the photo also goes to paint. The original stacking
          // order determines whether that mark appears in front of the photo.
          final size = tester.getSize(surface);
          final scale = math.min(
            size.width / doc.width,
            size.height / doc.height,
          );
          await tester.tapAt(center + const Offset(-115.5, -67.5) * scale);
          await tester.pump();
          expect(doc.read(12, 12) >>> 24, 255);
          final overPhoto = existingPaint ? 0xff1e78ff : doc.read(12, 12);
          expect(
            doc.compositePixel(12, 12, includeBackground: false),
            overPhoto,
          );
          final copied = project!.sketchFile;
          await tester.tap(find.byType(BackButton));
          await waitFor(tester, () => surface.evaluate().isEmpty);
          final reopened = Sketch();
          expect(
            await tester.runAsync(() => SketchStore(copied).open(reopened)),
            true,
          );
          expect(reopened.layerId(reopened.activeLayer), doc.layerId(target));
          expect(reopened.read(128, 80), doc.read(128, 80));
          expect(
            reopened.compositePixel(12, 12, includeBackground: false),
            overPhoto,
          );
          expect(reopened.layerPhoto(photoIndex)!.original, originalPhoto);
          expect(manifest.readAsBytesSync(), originalManifest);
          expect(source.readAsBytesSync(), originalPhoto);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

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
