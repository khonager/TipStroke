import 'dart:io';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'support/editor_document.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_sort.dart';
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/file_drag.dart';
import 'package:ink_lab/file_drops.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late GalleryStore store;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('gallery-check-');
    store = GalleryStore(Directory('${root.path}/flutter-ink-lab'));
    await store.initialize();
  });
  tearDown(() => root.delete(recursive: true));
  test(
    'sorting in both directions keeps categories and manual order independent',
    () async {
      final drawings = <GalleryProject>[];
      for (final (i, name) in ['Zulu', 'Amber', 'Blue'].indexed) {
        final project = await store.create(
          name,
          initializeDrawing: (f) async {
            await f.writeAsString(
              jsonEncode({
                'width': 80 + i * 20,
                'height': 100,
                'layers': List.filled(i + 1, {}),
                'timeline': {
                  'fps': 12,
                  'frames': List.filled(i == 1 ? 3 : 1, {'exposure': 1}),
                },
              }),
            );
            await f.setLastModified(DateTime(2010 + i));
            final cover = img.Image(width: 16, height: 16)
              ..clear(
                [
                  img.ColorRgb8(255, 0, 1),
                  img.ColorRgb8(0, 255, 0),
                  img.ColorRgb8(0, 0, 255),
                ][i],
              );
            await File(
              '${f.parent.path}/thumbnail.png',
            ).writeAsBytes(img.encodePng(cover));
          },
        );
        await (await File(
          '${project.directory.path}/opened',
        ).create()).setLastModified(DateTime(2015 + i));
        await File(
          '${project.directory.path}/extra',
        ).writeAsBytes(List.filled(i * 2000, 0));
        drawings.add(project);
      }
      final index = GalleryIndex();
      final projects = {for (final d in drawings) d.id: d};
      final layout = GalleryLayout(store.root)..order.addAll(projects.keys);
      for (final sort in GallerySort.values.skip(1)) {
        for (final reverse in [false, true]) {
          layout.view = (sort: sort, descending: reverse, grouped: true);
          await index.prepare(drawings, layout.view);
          final ordered = index
              .arrange(
                layout.visibleIds(drawings, null),
                layout.view,
                projects,
                {},
                {},
              )
              .map((id) => projects[id]!.name);
          final flip = sort == GallerySort.duration
              ? false
              : sort == GallerySort.name
              ? !reverse
              : reverse;
          expect(
            ordered,
            flip ? ['Blue', 'Zulu', 'Amber'] : ['Zulu', 'Blue', 'Amber'],
            reason: '$sort $reverse',
          );
        }
      }
      await layout.save();
      final next = GalleryLayout(store.root);
      await next.load();
      expect(next.view, layout.view);
      expect(next.order, projects.keys);
    },
  );

  testWidgets(
    'drop originals remain intact, export interoperable copies and group the gallery',
    (t) async {
      final original = File('${root.path}/Photo.PNG');
      final source = img.Image(width: 32, height: 32)
        ..clear(img.ColorRgb8(255, 0, 0));
      original.writeAsBytesSync(img.encodePng(source));
      final drawing = (await t.runAsync(
        () => store.create(
          'Painting',
          initializeDrawing: (f) async {
            await SketchStore(f).save(Sketch(width: 64, height: 64));
          },
        ),
      ))!;
      final png = (await t.runAsync(
        () => prepareDrag(drawing, BatchFormat.png, root),
      ))!;
      expect(img.decodePng(png.readAsBytesSync())!.width, 64);
      final project = (await t.runAsync(
        () => prepareDrag(drawing, BatchFormat.editable, root),
      ))!;
      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: root,
            editor: (_) => const SizedBox(),
          ),
        ),
      );
      Future<void> ready() async {
        await t.pump();
        for (
          int i = 0;
          i < 250 &&
              (find.byType(GridView).evaluate().isEmpty ||
                  find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 30));
        }
      }

      await ready();
      await t.runAsync(() async {
        await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          FileDrops.channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('drop', [original.path, project.path]),
          ),
          null,
        );
      });
      await ready();
      expect(original.existsSync(), true);
      expect(project.existsSync(), true);
      expect(find.text('Photo.PNG'), findsOneWidget);
      expect(find.text('Painting'), findsNWidgets(2));
      await t.tap(find.byTooltip('Gallery options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sort and group'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Painting'), findsNWidgets(2));
      await t.tap(find.text('Group by category'));
      await ready();
      await t.pumpAndSettle();
      expect(find.text('Image imports'), findsOneWidget);
      await t.tap(find.byTooltip('Cancel sorting'));
      await t.pumpAndSettle();
      expect(find.text('Image imports'), findsNothing);
      await t.tap(find.byTooltip('Gallery options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sort and group'));
      await t.pumpAndSettle();
      await t.tap(find.text('Group by category'));
      await ready();
      await t.pumpAndSettle();
      await t.tap(find.text('Apply'));
      await t.pump(const Duration(milliseconds: 300));
      await ready();
      await t.pumpAndSettle();
      expect(find.text('Image imports'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Image imports')).dy,
        greaterThan(t.getBottomLeft(find.text('Painting').first).dy),
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('file drops onto a drawing', (t) async {
    final root = Directory.systemTemp.createTempSync('canvas-drop');
    addTearDown(() => root.deleteSync(recursive: true));
    final file = File('${root.path}/sketch.bin');
    final image = img.Image(width: 20, height: 30)
      ..clear(img.ColorRgb8(20, 90, 180));
    final photo = File('${root.path}/photo.png')
      ..writeAsBytesSync(img.encodePng(image));
    final clip = File('${root.path}/film.gif')
      ..writeAsBytesSync(img.encodeGif(image));
    await t.runAsync(() async {
      await SketchStore(file).save(Sketch(width: 320, height: 320));
    });
    await t.pumpWidget(
      MaterialApp(
        home: DrawingPage(sketchFile: file, brushDirectory: root),
      ),
    );
    for (
      int i = 0;
      i < 200 &&
          find.byKey(const ValueKey('drawing-surface')).evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
    await t.pumpAndSettle();
    final doc = editorDocument(t);
    final before = doc.layerCount;
    await t.runAsync(() async {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        FileDrops.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('drop', [photo.path, clip.path]),
        ),
        null,
      );
    });
    await t.pump();
    expect(doc.layerCount, greaterThan(before));
    expect(doc.videoEdit!.assets.values.first.kind, 'gif');
    final media = doc.videoEdit!.assets.values.first;
    expect(File('${root.path}/media/${media.fileName}').existsSync(), isTrue);
    for (int i = 0; i < 100; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 30));
      if (file.readAsStringSync().contains(media.fileName)) break;
    }
    expect(file.readAsStringSync(), contains(media.fileName));
    await t.pumpWidget(const SizedBox());
  });
}
