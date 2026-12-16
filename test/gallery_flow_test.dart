import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_inspection.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/legacy_gallery.dart';
import 'package:ink_lab/new_drawing_dialog.dart';
import 'package:ink_lab/paper_size_browser.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  late Directory root;
  setUp(
    () async =>
        root = await Directory.systemTemp.createTemp('tipstroke-ui-gallery'),
  );
  tearDown(() => root.delete(recursive: true));

  test(
    'gallery inherits native card size until the shared size is saved',
    () async {
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'legacyGalleryCardWidth');
        reads++;
        return 320;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final layout = GalleryLayout(root);
      await layout.load();
      expect(layout.cardWidth, 320);
      layout.previewSize = .6;
      await layout.save();
      final reopened = GalleryLayout(root);
      await reopened.load();
      expect(reopened.cardWidth, 320);
      expect(reopened.previewSize, .6);
      expect(reads, 1);
    },
  );

  testWidgets(
    'a wrapped paper name and its pixel dimensions fit the selected row',
    (t) async {
      const name = 'Max one-layer square';
      for (final scale in [1.0, 1.6]) {
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: TargetPlatform.iOS),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: const Material(
                  child: Center(
                    child: SizedBox(
                      width: 260,
                      child: PaperSizeBrowser(
                        presets: [(name: name, width: 2304, height: 2304)],
                        selectedName: name,
                        customSize: null,
                        onSelected: null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final row = find.ancestor(
          of: find.text(name),
          matching: find.byType(InkWell),
        );
        final bounds = t.getRect(row);
        expect(
          t.getTopLeft(find.text(name)).dy,
          greaterThanOrEqualTo(bounds.top),
        );
        expect(
          t.getBottomLeft(find.text('2304 × 2304')).dy,
          lessThanOrEqualTo(bounds.bottom),
        );
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'jumping to a distant size keeps the chosen sheet on top during motion',
    (t) async {
      const presets = [
        (name: 'Large', width: 1024, height: 1024),
        (name: 'Wide', width: 1024, height: 512),
        (name: 'Small', width: 128, height: 128),
      ];
      final selected = ValueNotifier('Large');
      addTearDown(selected.dispose);
      final boundary = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(
              child: SizedBox(
                width: 450,
                child: RepaintBoundary(
                  key: boundary,
                  child: ValueListenableBuilder<String>(
                    valueListenable: selected,
                    builder: (_, name, _) => PaperSizeBrowser(
                      presets: presets,
                      selectedName: name,
                      customSize: null,
                      onSelected: (p) => selected.value = p.name,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<int> highlightedArea() async => (await t.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int count = 0;
          for (var i = 0; i < bytes.lengthInBytes; i += 4) {
            if (bytes.getUint32(i) == 0xfffdf7ff) count++;
          }
          return count;
        } finally {
          image.dispose();
        }
      }))!;
      await t.pumpAndSettle();
      final largeArea = await highlightedArea();
      expect(largeArea, greaterThan(2000));
      selected.value = 'Small';
      await t.pump();
      await t.pump(const Duration(milliseconds: 45));
      final movingArea = await highlightedArea();
      expect(movingArea, inInclusiveRange(20, largeArea ~/ 20));
      await t.pumpAndSettle();
      expect(await highlightedArea(), inInclusiveRange(20, largeArea ~/ 20));
      expect(selected.value, 'Small');
    },
  );

  test('reorder, stack membership and unstack survive restart', () async {
    final store = GalleryStore(root);
    await store.initialize();
    final a = await store.create('A'),
        b = await store.create('B'),
        c = await store.create('C');
    final items = [a, b, c];
    final layout = GalleryLayout(root);
    final stack = layout.addStack('Book');
    layout.move(a.id, stack);
    layout.move(b.id, stack);
    final top = layout.visibleIds(items, null);
    layout.reorder(top, 0, 1);
    final inside = layout.visibleIds(items, stack);
    layout.reorder(inside, 0, 1);
    await layout.save();
    final reopened = GalleryLayout(root);
    await reopened.load();
    expect(reopened.visibleIds(items, null), [c.id, stack]);
    expect(reopened.visibleIds(items, stack), [b.id, a.id]);
    reopened.unstack(stack);
    expect(
      reopened.visibleIds(items, null),
      unorderedEquals([a.id, b.id, c.id]),
    );
  });

  test('selected legacy drawings keep stack names and order', () async {
    final source = Directory('${root.path}/drawings');
    for (final (id, name) in [
      ('one', 'First'),
      ('two', 'Second'),
      ('three', 'Other'),
    ]) {
      final directory = await Directory(
        '${source.path}/$id',
      ).create(recursive: true);
      await File(
        '${directory.path}/manifest.json',
      ).writeAsString(jsonEncode({'id': id, 'name': name}));
    }
    await File('${source.path}/gallery.json').writeAsString(
      jsonEncode({
        'items': [
          {
            'kind': 'stack',
            'id': 'album',
            'name': 'Album',
            'drawingIds': ['two', 'one'],
          },
          {'kind': 'drawing', 'id': 'three'},
        ],
      }),
    );
    final legacy = LegacyGallery(root);
    final library = await legacy.list();
    expect(library.drawings.map((item) => item.id), ['two', 'one', 'three']);
    final store = GalleryStore(Directory('${root.path}/shared'));
    await store.initialize();
    final layout = GalleryLayout(store.root);
    for (final item in library.drawings) {
      final copy = await store.createNativeCopy(
        item.id,
        item.name,
        (_) async {},
      );
      organizeLegacyDrawing(layout, copy.id, item, library.stacks);
    }
    await layout.save();
    final reopened = GalleryLayout(store.root);
    await reopened.load();
    final projects = await store.list();
    expect(reopened.stacks, {'native-stack-album': 'Album'});
    expect(reopened.visibleIds(projects, null), [
      'native-stack-album',
      'native-three',
    ]);
    expect(reopened.visibleIds(projects, 'native-stack-album'), [
      'native-two',
      'native-one',
    ]);
    expect(await Directory('${source.path}/one').exists(), isTrue);
  });

  test(
    'thumbnail samples real artwork and preserves canvas proportions',
    () async {
      final doc = Sketch(width: 64, height: 32)
        ..tool = DrawingTool.pen
        ..size = 20
        ..color = 0xffc02010;
      doc.start(const Offset(32, 16), 1, 0, 0);
      doc.finish();
      final project = File('${root.path}/sketch.bin');
      await saveGalleryThumbnail(doc, project);
      final image = img.decodePng(
        await File('${root.path}/thumbnail.png').readAsBytes(),
      )!;
      expect([image.width, image.height], [64, 32]);
      final pixel = image.getPixel(32, 16);
      expect([pixel.r, pixel.g, pixel.b], [192, 32, 16]);
    },
  );

  test(
    'an upgrade reconstructs a legacy white thumbnail from the saved artwork',
    () async {
      final store = GalleryStore(root);
      await store.initialize();
      final doc = Sketch(width: 288, height: 288)
        ..tool = DrawingTool.pen
        ..size = 6
        ..color = 0xff25232b;
      doc.start(const Offset(20, 145), 1, 0, 0);
      doc.extend(const Offset(260, 145), 1, 0, 0);
      doc.finish();
      final project = await store.create(
        'Legacy',
        initializeDrawing: (file) => SketchStore(file).save(doc),
      );
      final old = img.Image(width: 144, height: 144, numChannels: 4)
        ..clear(img.ColorRgba8(255, 255, 255, 255));
      await File(
        '${project.directory.path}/thumbnail.png',
      ).writeAsBytes(img.encodePng(old));
      final stream = galleryThumbnail(
        project,
      ).resolve(ImageConfiguration.empty);
      final seen = Completer<ImageInfo>();
      final listener = ImageStreamListener(
        (info, _) => seen.complete(info),
        onError: (Object error, StackTrace? stack) =>
            seen.completeError(error, stack),
      );
      stream.addListener(listener);
      final info = await seen.future;
      try {
        final bytes = (await info.image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        expect(bytes.getUint8((72 * 144 + 70) * 4), lessThan(90));
        expect(bytes.getUint8((12 * 144 + 70) * 4), 255);
      } finally {
        stream.removeListener(listener);
        info.dispose();
      }
    },
  );

  test(
    'full preview samples saved original media at the current playhead',
    () async {
      final media = await Directory('${root.path}/media').create();
      final asset = VideoAsset('blue', 'Blue', 'image', 'blue.png', 1000000);
      await File('${media.path}/blue.png').writeAsBytes(
        img.encodePng(
          img.Image(width: 20, height: 10, numChannels: 4)
            ..clear(img.ColorRgba8(30, 90, 160, 255)),
        ),
      );
      final doc = Sketch(width: 120, height: 60)
        ..setVideoEdit(
          VideoEdit(
            {'blue': asset},
            [VideoClip('clip', 'blue', 'Clip', 0, 1000000)],
          ),
        );
      doc.videoDirectory = root;
      final file = File('${root.path}/sketch.bin');
      await SketchStore(file).save(doc);
      await saveGalleryThumbnail(doc, file);
      final thumbnail = img.decodePng(
        await File('${root.path}/thumbnail.png').readAsBytes(),
      )!;
      final thumbPx = thumbnail.getPixel(60, 30);
      expect([thumbPx.r, thumbPx.g, thumbPx.b], [30, 90, 160]);
      final preview = img.decodePng(await galleryArtworkFile(file, 60))!;
      expect((preview.width, preview.height), (60, 30));
      final px = preview.getPixel(30, 15);
      expect([px.r, px.g, px.b], [30, 90, 160]);
    },
  );
  test('a gallery thumbnail keeps its original paint and orientation while video decodes', () async {
    const channel = MethodChannel('dev.tipstroke/media');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final encoded = img.encodePng(img.Image(width: 8, height: 8)..clear(img.ColorRgb8(0, 0, 200)));
    for (final width in [72, 288]) {
      final started = Completer<void>(), release = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'frame');
        started.complete();
        await release.future;
        return encoded;
      });
      final asset = VideoAsset('v', 'Video', 'video', 'source.mp4', 1000000);
      final doc = Sketch(width: width, height: width ~/ 2)
        ..setVideoEdit(VideoEdit({'v': asset}, [VideoClip('c', 'v', 'Clip', 0, 1000000)]))
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 16
        ..color = 0xffdd1100;
      final center = Offset(width / 2, width / 4);
      doc.start(center, 1, 0, 0);
      doc.finish();
      final save = saveGalleryThumbnail(doc, File('${root.path}/sketch.bin'));
      await started.future;
      doc.galleryRotationQuarterTurns = 1;
      doc.color = 0xff00cc11;
      doc.start(center, 1, 0, 0);
      doc.finish();
      release.complete();
      await save;
      final preview = img.decodePng(await File('${root.path}/thumbnail.png').readAsBytes())!;
      expect(preview.width, preview.height * 2);
      final px = preview.getPixel(preview.width ~/ 2, preview.height ~/ 2);
      expect([px.r, px.g, px.b], [221, 17, 0]);
    }
  });
  testWidgets(
    'pinned paper sizes keep pin order when a phone hides extra shortcuts',
    (tester) async {
      const names = ['4K UHD', 'Small icon', 'Square', 'Manga panel'];
      final file = File('${root.path}/canvas-presets.json');
      await tester.runAsync(
        () =>
            file.writeAsString(jsonEncode({'custom': [], 'favorites': names})),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showNewDrawingDialog(ctx, root),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      final first = find.widgetWithText(OutlinedButton, names.first);
      for (var i = 0; i < 80 && first.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(first, findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, names[1]), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, names[2]), findsNothing);
      expect(find.byTooltip('Shortcut row full'), findsOneWidget);
      tester.view.physicalSize = const Size(900, 1000);
      await tester.pumpAndSettle();
      final centers = [
        for (final name in names)
          tester.getCenter(find.widgetWithText(OutlinedButton, name)),
      ];
      for (var i = 1; i < centers.length; i++) {
        expect(centers[i].dx, greaterThan(centers[i - 1].dx));
        expect(centers[i].dy, centers.first.dy);
      }
      await tester.tap(find.widgetWithText(OutlinedButton, names.last));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Manga panel paper, 1200 by 1800 pixels'),
        findsOneWidget,
      );
      expect(find.text('Comics'), findsOneWidget);
      expect((jsonDecode(file.readAsStringSync()) as Map)['favorites'], names);
    },
  );

  testWidgets(
    'saved canvas sizes are available in the next New drawing dialog',
    (tester) async {
      NewDrawing? created;
      var imagesRequested = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  created = await showNewDrawingDialog(
                    ctx,
                    root,
                    fromImage: () async {
                      imagesRequested++;
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> advance() async {
        for (int i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pumpAndSettle();
        }
      }

      await tester.tap(find.text('Open'));
      await advance();
      final wheel = find.byKey(const ValueKey('paper-size-wheel'));
      expect(find.byKey(const ValueKey('paper-stack')), findsOneWidget);
      await tester.drag(wheel, const Offset(0, -70));
      await advance();
      final chosen =
          tester.widget<ListWheelScrollView>(wheel).controller
              as FixedExtentScrollController;
      expect(chosen.selectedItem, greaterThan(1));
      await tester.ensureVisible(find.widgetWithText(TextField, 'Width'));
      await tester.enterText(find.widgetWithText(TextField, 'Width'), '333');
      await tester.enterText(find.widgetWithText(TextField, 'Height'), '444');
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextField, 'Preset name (optional)'),
        'Comic draft',
      );
      await tester.pump();
      Future<void> tapReady(Finder control) async {
        final create = find.widgetWithText(FilledButton, 'Create');
        for (int i = 0; i < 80; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (create.evaluate().isNotEmpty &&
              tester.widget<FilledButton>(create).onPressed != null &&
              control.evaluate().isNotEmpty) {
            await tester.ensureVisible(control);
            await tester.pumpAndSettle();
            await tester.tap(control);
            await tester.pump();
            return;
          }
        }
        fail('The preset dialog did not enable $control');
      }

      await tapReady(find.text('Save as preset'));
      await advance();
      await tapReady(find.text('Set as default'));
      await advance();
      await tapReady(find.byTooltip('Pin preset'));
      await advance();
      await tapReady(find.text('Create'));
      await advance();
      expect(created, (name: 'Untitled', width: 333, height: 444, layout: null));
      await tester.tap(find.text('Open'));
      await advance();
      expect(
        find.bySemanticsLabel('Comic draft paper, 333 by 444 pixels'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Comic draft'),
        findsOneWidget,
      );
      expect(find.text('Default size'), findsOneWidget);
      expect(find.textContaining('64 fully painted layers'), findsOneWidget);
      await tester.ensureVisible(
        find.widgetWithText(TextField, 'Drawing name'),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Drawing name'),
        '  ',
      );
      await tester.pump();
      await tester.tap(find.text('Create'));
      await advance();
      expect(created, (name: 'Untitled drawing', width: 333, height: 444, layout: null));
      await tester.tap(find.text('Open'));
      await advance();
      await tapReady(find.byTooltip('Delete preset'));
      await advance();
      expect(
        find.bySemanticsLabel(RegExp('^Screen size paper,')),
        findsOneWidget,
      );
      expect(find.widgetWithText(OutlinedButton, 'Comic draft'), findsNothing);
      final preferences = jsonDecode(
        File('${root.path}/canvas-presets.json').readAsStringSync(),
      );
      expect(preferences['custom'], isEmpty);
      expect(preferences['favorites'], isEmpty);
      expect(preferences['default'], 'Max one-layer square');
      await tester.ensureVisible(find.widgetWithText(TextField, 'Width'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Width'),
        '8,192 px',
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Width'))
            .controller!
            .text,
        '8192',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Height'), '8192');
      await tester.pump();
      expect(find.textContaining('1 fully painted layer ·'), findsOneWidget);
      await tester.tap(find.byTooltip('From image'));
      await advance();
      expect(created, isNull);
      expect(imagesRequested, 1);
    },
  );
}
