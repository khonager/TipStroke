import 'camera_sequence.dart';
import 'package:ink_lab/page_browser.dart' show PageDesk;

import 'dart:io';

import 'package:flutter/services.dart' show FontLoader, MethodChannel;
import 'package:archive/archive_io.dart';
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/canvas_package.dart';
import 'package:ink_lab/native_package_picker.dart';

import 'dart:convert';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart' show galleryEditor, DrawingPage;
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/prototype_links.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/timeline_panel.dart';

import 'support/editor_document.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late GalleryStore gallery;
  late GalleryProject item;
  setUp(() async {
    support = await Directory.systemTemp.createTemp('views-');
    gallery = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    await gallery.initialize();
    item = await gallery.create(
      'My study',
      initializeDrawing: (f) async {
        final doc = Sketch(width: 320, height: 240)
          ..addLayer()
          ..renameLayer(1, 'Line art');
        await SketchStore(f).save(doc);
      },
    );
  });
  tearDown(() async {
    await support.delete(recursive: true);
  });
  test('anchor identity, independent comic order, links, animation timing and gallery identity', () async {
    final bytes = await item.sketchFile.readAsBytes();
    final board = await PrototypeProject.attach(
      item.directory,
      item.name,
      320,
      240,
    );
    final a = board.start;
    await board.rename(a, 'First');
    expect((await gallery.refresh(item)).name, 'My study');
    expect(board.artwork(a).path, item.sketchFile.path);
    await expectLater(board.remove(a), throwsStateError);
    final b = (await board.add('Second', const Offset(280, 0))).id;
    final sketch = Sketch();
    final store = SketchStore(board.artwork(b));
    await store.open(sketch);
    expect(sketch.layerName(1), 'Line art');
    sketch
      ..start(const Offset(44, 55), 1, 0, 0)
      ..finish()
      ..addFrame()
      ..setExposure(7);
    sketch.setFrameMediaTiming(1, durationUs: 125000);
    await store.save(sketch);
    final frame = sketch.frameId(1);
    const box = Rect.fromLTWH(.1, .1, .2, .2);
    await board.putLink(a, b, box);
    final book = await board.comic();
    await book.edit('arrange', order: [1, 0]);
    book.layout = PageLayout.left;
    await book.save();
    for (final m in [
      ProjectMode.animation,
      ProjectMode.comic,
      ProjectMode.prototype,
      null,
    ]) {
      await board.activate(m);
      final next = await PrototypeProject.attach(
        item.directory,
        item.name,
        320,
        240,
      );
      expect(next.mode, m);
      expect(next.targetAt(a, box.center), b);
      final reopened = await next.comic();
      expect(reopened.layout, PageLayout.left);
      expect(await reopened.idAt(0), b);
      expect(reopened.artwork(a).path, item.sketchFile.path);
      final check = Sketch();
      await SketchStore(reopened.artwork(b)).open(check);
      expect(check.frameDurationUs(1), 125000);
      expect(check.frameId(1), frame);
      expect(check.frameExposure(1), 7);
    }
    await board.activate(ProjectMode.prototype);
    await board.addAlternate(b);
    await File('${item.directory.path}/private.txt')
        .writeAsString('not artwork');
    final attachment = File('${support.path}/transfer.tipstroke');
    final exported = await encodeGallerySelection(
      [item],
      BatchFormat.editable,
      1024,
      (_, _) {},
    );
    await attachment.writeAsBytes(exported.bytes);
    if (Platform.environment['CANVAS_CAPTURE'] == '1')
      await attachment.copy('/tmp/ts-public-roundtrip.tipstroke');
    final zip = ZipDecoder().decodeBytes(exported.bytes);
    final header = jsonDecode(
      utf8.decode(zip.findFile('tipstroke.json')!.content),
    );
    expect(header['version'], 3);
    expect(header['canvases']['0']['renderer'], 'pixel');
    expect(header.containsKey('drawings'), false);
    expect(
      zip.any(
        (e) => e.name.endsWith('private.txt') || e.name.endsWith('.previous'),
      ),
      false,
    );
    await expectLater(openNativePackage(attachment), throwsFormatException);
    final other = GalleryStore(Directory('${support.path}/received'));
    await other.initialize();
    Future<void> receive(File file) => visitNativePackage(
      file,
      (_, _, _, _) async => fail('flattened'),
      visitBook: (_, _) async => fail('book'),
      visitCanvas: (dir, name) async {
        await other.create(
          name,
          initializeDrawing: (file) => restoreCanvas(dir, file.parent),
        );
      },
    );
    await receive(attachment);
    final received = (await other.list()).single;
    final transferred = await PrototypeProject.open(
      PrototypeProject.views(received.directory),
      canvas: true,
    );
    expect(transferred.mode, ProjectMode.prototype);
    expect(transferred.targetAt(a, box.center), b);
    expect(transferred.hasAlternate(b), true);
    final order = await transferred.comic();
    expect(order.layout, PageLayout.left);
    expect(await order.idAt(0), b);
    expect(order.currentId, book.currentId);
    for (final id in [a, b]) {
      expect(
        await transferred.artwork(id).readAsBytes(),
        await board.artwork(id).readAsBytes(),
      );
    }
    final d = Sketch();
    final imported = SketchStore(transferred.artwork(b));
    await imported.open(d);
    expect(d.frameDurationUs(1), 125000);
    expect(d.frameExposure(1), 7);
    expect(d.frameId(1), frame);
    expect(d.layerName(1), 'Line art');
    d.addLayer();
    d.undo();
    d.redo();
    await imported.save(d);
    final reopened = Sketch();
    await SketchStore(transferred.artwork(b)).open(reopened);
    expect(reopened.layerCount, 3);
    final badOrder = Archive();
    for (final e in zip) {
      if (e.name.contains('/order/')) {
        final order = jsonDecode(utf8.decode(e.content)) as List;
        order[1] = order[0];
        badOrder.addFile(ArchiveFile.string(e.name, jsonEncode(order)));
      } else {
        badOrder.addFile(e);
      }
    }
    await attachment.writeAsBytes(ZipEncoder().encode(badOrder));
    await expectLater(receive(attachment), throwsFormatException);
    expect((await other.list()).length, 1);
    final broken = Archive();
    for (final e in zip) {
      if (!e.name.contains('sketch.bin.tiles/')) broken.addFile(e);
    }
    await attachment.writeAsBytes(ZipEncoder().encode(broken));
    await expectLater(receive(attachment), throwsFormatException);
    expect((await other.list()).length, 1);
    expect(await item.sketchFile.readAsBytes(), bytes);
    expect((await gallery.list()).single.id, item.id);
    final copy = await gallery.duplicate(item);
    final copyBoard = await PrototypeProject.attach(
      copy.directory,
      copy.name,
      320,
      240,
    );
    expect(copyBoard.artwork(a).path, copy.sketchFile.path);
    expect(copyBoard.targetAt(a, box.center), b);
    await expectLater(
      PrototypeProject.open(board.directory),
      throwsFormatException,
    );
  });
  test('Mixed selection keeps native drawing, legacy book and multi-view routes distinct', () async {
    final plain = await gallery.duplicate(item);
    final book = await gallery.create(
      'Book',
      initializeDrawing: (file) async {
        await PageBook.create(file.parent, 64, 64, PageLayout.down);
      },
    );
    final canvas = await PrototypeProject.attach(
      item.directory,
      item.name,
      320,
      240,
    );
    await canvas.comic();
    final mixed = await encodeGallerySelection(
      [plain, book, item],
      BatchFormat.editable,
      1024,
      (_, _) {},
    );
    final file = await File('${support.path}/mixed.tipstroke')
        .writeAsBytes(mixed.bytes);
    var regular = 0, legacy = 0, views = 0;
    await visitNativePackage(
      file,
      (_, name, sketch, _) async {
        expect(sketch.layerName(1), 'Line art');
        regular++;
      },
      visitBook: (root, _) async {
        expect((await PageBook.open(root)).layout, PageLayout.down);
        legacy++;
      },
      visitCanvas: (root, _) async {
        final restored = await PrototypeProject.open(
          PrototypeProject.views(root),
          canvas: true,
        );
        expect(restored.start, canvas.start);
        views++;
      },
    );
    expect([regular, legacy, views], [1, 1, 1]);
  });

  testWidgets('ordinary drawing to animation, comic and prototype and back', (
    t,
  ) async {
    final boundary = GlobalKey();
    final captures = Platform.environment['CANVAS_CAPTURE'] == '1';
    if (captures)
      await t.runAsync(() async {
        for (final entry in {
          'ViewsCapture': '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
          'MaterialIcons':
              'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
        }.entries) {
          final loader = FontLoader(entry.key)
            ..addFont(
              File(entry.value)
                  .readAsBytes()
                  .then((b) => b.buffer.asByteData()),
            );
          await loader.load();
        }
      });
    final surface = find.byKey(const ValueKey('drawing-surface'));
    Future<void> wait(bool Function() done, String what) async {
      for (int i = 0; i < 700; i++) {
        await t.pump(const Duration(milliseconds: 24));
        if (done()) {
          await t.pump(const Duration(milliseconds: 420));
          return;
        }
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 6)),
        );
      }
      fail(
        'Timed out at $what ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data).take(25)}',
      );
    }

    Future<void> capture(String name) async {
      if (Platform.environment['CANVAS_CAPTURE'] != '1') return;
      await t.pump();
      final b =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await b.toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/tmp/ts-views-$name.png')
            .writeAsBytes(png!.buffer.asUint8List());
        image.dispose();
      });
    }

    Future<void> open() async {
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: captures
                ? tipStrokeTheme().copyWith(
                    textTheme: tipStrokeTheme().textTheme.apply(
                      fontFamily: 'ViewsCapture',
                    ),
                  )
                : tipStrokeTheme(),
            home: GalleryPage(supportDirectory: support, editor: galleryEditor),
          ),
        ),
      );
      await wait(() => find.text(item.name).evaluate().isNotEmpty, 'gallery');
      await t.tap(find.text(item.name));
      await wait(() => surface.evaluate().isNotEmpty, 'surface');
    }

    Future<void> choose(String name) async {
      await wait(
        () => find
            .byTooltip('Canvas actions')
            .hitTestable()
            .evaluate()
            .isNotEmpty,
        'interactive',
      );
      if (['Drawing', 'Animation', 'Comic', 'Prototype'].contains(name)) {
        await t.tap(find.byTooltip('Canvas actions'));
        await t.pumpAndSettle();
        await t.tap(find.text('Canvas view'));
        await t.pumpAndSettle();
        expect(find.text('Page direction'), findsNothing);
        expect(find.text('Add page'), findsNothing);
        expect(find.text('Edit links'), findsNothing);
      } else if (name == 'Add page') {
        await t.tap(find.byTooltip(name));
        await t.pump();
        return;
      } else {
        await t.tap(find.byKey(const ValueKey('manage-view')));
        await wait(
          () =>
              find.byType(BottomSheet).evaluate().isNotEmpty ||
              find
                  .byKey(const ValueKey('prototype-board'))
                  .evaluate()
                  .isNotEmpty,
          'page actions',
        );
        await t.pumpAndSettle();
        if (t.widget<DrawingPage>(find.byType(DrawingPage)).mode !=
            ProjectMode.comic)
          expect(find.text('Page direction'), findsNothing);
      }
      if (name == 'Animation') await capture('menu');
      if (name.startsWith('Page ') &&
          find.byKey(const ValueKey('prototype-board')).evaluate().isNotEmpty) {
        await t.tap(find.text(name).first);
        await t.pumpAndSettle();
        if (find.byKey(const ValueKey('open-screen')).evaluate().isNotEmpty) {
          await t.tap(find.byKey(const ValueKey('open-screen')));
          await t.pumpAndSettle();
        }
        return;
      }
      final target = find.text(name).last;
      for (int i = 0; i < 6 && find.text(name).evaluate().isEmpty; i++) {
        await t.drag(find.byType(BottomSheet).last, const Offset(0, -240));
        await t.pumpAndSettle();
      }
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      if (name == 'Prototype') {
        await wait(
          () => find
              .byKey(const ValueKey('prototype-board'))
              .evaluate()
              .isNotEmpty,
          'spatial board',
        );
        await t.pumpAndSettle();
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
    }

    DrawingPage page() => t.widget<DrawingPage>(find.byType(DrawingPage));
    Future<void> mark([double offset = 0]) async {
      await t.dragFrom(
        t.getCenter(surface) - Offset(34, offset),
        const Offset(68, 0),
        kind: ui.PointerDeviceKind.stylus,
      );
      await wait(() => editorDocument(t).canUndo, 'ink');
    }

    await open();
    await mark();
    final first = editorDocument(t);
    await choose('Animation');
    await wait(
      () => find.byType(TimelinePanel).evaluate().isNotEmpty,
      'animation',
    );
    expect(editorDocument(t), same(first));
    expect(first.canUndo, true);
    await capture('animation');
    await choose('Comic');
    await wait(() => page().mode == ProjectMode.comic, 'comic');
    expect(find.byType(TimelinePanel), findsNothing);
    await choose('Add page');
    await wait(
      () =>
          surface.evaluate().isNotEmpty &&
          editorDocument(t) != first &&
          page().book?.selected == 1,
      'second',
    );
    await mark(64);
    final second = editorDocument(t);
    expect(second.layerName(1), 'Line art');
    await choose('Top to bottom');
    await wait(() => page().book!.layout == PageLayout.down, 'vertical');
    await choose('Prototype');
    await wait(() => page().mode == ProjectMode.prototype, 'prototype');
    expect(find.byType(PageDesk), findsNothing);
    await t.tap(find.byTooltip('Edit links'));
    await t.pumpAndSettle();
    await wait(
      () => find.byType(PrototypeLinks).evaluate().isNotEmpty,
      'link UI',
    );
    await t.binding.handlePopRoute();
    await wait(() => find.byType(PrototypeLinks).evaluate().isEmpty, 'back');
    await choose('Drawing');
    await wait(() => page().mode == null, 'drawing');
    final paperSurface = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper');
    final dynamic camera = t.state(paperSurface);
    await checkCameraSequence(t, paperSurface, (point) => camera.logical(point) as Offset,
      () => camera.zoom as double, () => capture('camera'));
    if (captures) {
      for (final label in ['Canvas preview', 'Hide canvas preview']) {
        await t.tap(find.byTooltip('Canvas actions'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text(label));
        await t.tap(find.text(label));
        await t.pumpAndSettle();
        if (label == 'Canvas preview') await capture('preview');
      }
    }
    await capture('drawing');
    await t.tap(find.bySemanticsIdentifier('editor-layers'));
    await t.pumpAndSettle();
    await capture('pixel-layers');
    await t.tap(find.byTooltip('Hide layer 2'));
    await t.pumpAndSettle();
    expect(second.isLayerVisible(1),isFalse);
    await t.tap(find.byTooltip('Show layer 2'));
    await t.pumpAndSettle();
    expect(second.isLayerVisible(1),isTrue);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(editorDocument(t), same(second));
    expect(find.byKey(const ValueKey('manage-view')), findsNothing);
    await choose('Comic');
    await wait(() => page().mode == ProjectMode.comic, 'return to pages');
    await choose('Page 1');
    await wait(
      () =>
          surface.evaluate().isNotEmpty &&
          editorDocument(t) != second &&
          page().book?.selected == 0,
      'first',
    );
    expect(editorDocument(t), same(first));
    await t.pumpAndSettle();
    expect(first.compositePixel(160, 120), isNot(0xffffffff));
    // On Skia the tile decoder completes outside the simulated frame clock.
    await wait(() {
      final dynamic paper = t.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
      );
      return paper.pending.isEmpty == true;
    }, 'page textures');
    await capture('pages');
    final canvas =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final center = await t.runAsync(() async {
      final image = await canvas.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final pixel = bytes!.getUint8(
        4 * (image.height ~/ 2 * image.width + image.width ~/ 2),
      );
      image.dispose();
      return pixel;
    });
    expect(
      center,
      lessThan(128),
      reason: 'Page one ink remains visible after returning',
    );
    first.undo();
    expect(first.canRedo, isTrue);
    first.redo();
    expect(first.canUndo, isTrue);
    await t.binding.handlePopRoute();
    await wait(() => surface.evaluate().isEmpty, 'closed');
    await t.pumpWidget(const SizedBox());
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await open();
    await choose('Animation');
    await wait(() => page().mode == ProjectMode.animation, 'phone');
    await capture('phone');
    await choose('Prototype');
    await wait(() => page().mode == ProjectMode.prototype, 'phone links');
    await capture('phone-links');
    await t.tap(find.byKey(const ValueKey('manage-view')));
    await wait(
      () => find.text('Edit links').evaluate().isNotEmpty,
      'storyboard',
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('prototype-board')), findsOneWidget);
    expect(find.byType(ListTile).hitTestable(), findsNothing);
    final thumbs = find.descendant(
      of: find.byKey(const ValueKey('prototype-board')),
      matching: find.byType(RawImage),
    );
    await wait(
      () =>
          t
              .widgetList<RawImage>(thumbs)
              .where((image) => image.image != null)
              .length ==
          2,
      'both saved covers',
    );
    await capture('storyboard');
    final bookOnBoard = page().book!;
    final firstId = bookOnBoard.currentId;
    for (final (direction, position) in [('later', 1), ('earlier', 0)]) {
      await t.tap(find.byTooltip('Move $direction'));
      await wait(
        () =>
            bookOnBoard.selected == position &&
            find.byType(LinearProgressIndicator).evaluate().isEmpty,
        'board reorder $direction',
      );
      expect(bookOnBoard.currentId, firstId);
    }
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    final phoneFirst = editorDocument(t);
    await choose('Page 2');
    await wait(
      () =>
          surface.evaluate().isNotEmpty &&
          page().book!.selected == 1 &&
          editorDocument(t) != phoneFirst &&
          find.byTooltip('Export').hitTestable().evaluate().isNotEmpty,
      'export from second page',
    );
    await wait(() {
      final dynamic paper = t.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
      );
      return paper.pending.isEmpty == true;
    }, 'second before export');
    final attachment = File('${support.path}/received.bin');
    const media = MethodChannel('dev.tipstroke/media'),
        incoming = MethodChannel('dev.tipstroke/incoming-projects');
    final messenger = t.binding.defaultBinaryMessenger;
    bool sent = false;
    messenger.setMockMethodCallHandler(media, (call) async {
      if (call.method != 'saveFileFromPath') return null;
      await File(call.arguments['path']).copy(attachment.path);
      sent = true;
      return true;
    });
    await t.tap(find.byTooltip('Export'));
    await t.pumpAndSettle();
    await capture('portable');
    await t.tap(find.text('Export editable project'));
    await wait(
      () => find.text('Continue').evaluate().isNotEmpty,
      'export confirmation',
    );
    await t.tap(find.text('Continue'));
    await wait(
      () =>
          sent && find.byTooltip('Export').hitTestable().evaluate().isNotEmpty,
      'editable delivery',
    );
    messenger.setMockMethodCallHandler(media, null);
    expect(page().book!.count, 2);
    expect(page().book!.layout, PageLayout.down);
    expect(editorDocument(t).allocatedTileCount, greaterThan(0));
    await t.binding.handlePopRoute();
    await wait(() => surface.evaluate().isEmpty, 'closed');
    await t.pumpWidget(const SizedBox());
    expect((await t.runAsync(() => gallery.list()))!.single.id, item.id);
    messenger.setMockMethodCallHandler(
      incoming,
      (call) async => attachment.path,
    );
    final other = Directory('${support.path}/fresh');
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: captures
              ? tipStrokeTheme().copyWith(
                  textTheme: tipStrokeTheme().textTheme.apply(
                    fontFamily: 'ViewsCapture',
                  ),
                )
              : tipStrokeTheme(),
          home: GalleryPage(
            supportDirectory: other,
            incomingProjects: incoming,
            editor: galleryEditor,
          ),
        ),
      ),
    );
    await wait(() => surface.evaluate().isNotEmpty, 'portable restore');
    expect(page().mode, ProjectMode.prototype);
    expect(page().book!.layout, PageLayout.down);
    expect(page().book!.count, 2);
    expect(page().book!.selected, 1);
    expect(editorDocument(t).allocatedTileCount, greaterThan(0));
    final restoredSecond = editorDocument(t);
    expect(
      restoredSecond.compositePixel(160, 120),
      isNot(first.compositePixel(160, 120)),
    );
    await wait(() {
      final dynamic paper = t.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
      );
      return paper.pending.isEmpty == true;
    }, 'second uploaded');
    await capture('restored-second');
    await choose('Page 1');
    await wait(
      () =>
          surface.evaluate().isNotEmpty &&
          page().book!.selected == 0 &&
          editorDocument(t) != restoredSecond,
      'restored page 1',
    );
    expect(
      editorDocument(t).compositePixel(160, 120),
      first.compositePixel(160, 120),
    );
    await wait(() {
      final dynamic paper = t.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
      );
      return paper.pending.isEmpty == true;
    }, 'restored textures');
    await capture('restored');
    await t.binding.handlePopRoute();
    await wait(() => surface.evaluate().isEmpty, 'closed');
    await t.pumpWidget(const SizedBox());
    messenger.setMockMethodCallHandler(incoming, null);
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: captures
              ? tipStrokeTheme().copyWith(
                  textTheme: tipStrokeTheme().textTheme.apply(
                    fontFamily: 'ViewsCapture',
                  ),
                )
              : tipStrokeTheme(),
          home: GalleryPage(supportDirectory: support, editor: galleryEditor),
        ),
      ),
    );
    await wait(
      () => find.text(item.name).evaluate().isNotEmpty,
      'return to gallery',
    );
    await t.tap(find.byTooltip('New drawing'));
    await wait(
      () =>
          find.widgetWithText(TextField, 'Drawing name').evaluate().isNotEmpty,
      'create',
    );
    await capture('creator');
    await t.tap(find.text('Pixel'));
    await t.pumpAndSettle();
    expect(find.text('Prototype · linked pages'), findsNothing);
    expect(find.textContaining('Pages · '), findsNothing);
    await capture('renderer');
    await t.tap(find.text('Pixel').last);
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Drawing name'), 'Fresh');
    await t.tap(find.text('Create'));
    await wait(() => surface.evaluate().isNotEmpty, 'fresh canvas');
    final original = page().sketchFile!.path;
    await choose('Prototype');
    await wait(() => page().mode == ProjectMode.prototype, 'direct switch');
    expect(page().sketchFile!.path, original);
    final live = editorDocument(t);
    for (final (label, mode) in const [
      ('Comic', ProjectMode.comic),
      ('Animation', ProjectMode.animation),
      ('Drawing', null),
    ]) {
      await choose(label);
      await wait(() => page().mode == mode, label);
      expect(editorDocument(t), same(live));
      expect(page().sketchFile!.path, original);
    }
    final anchor = page().book!.currentId;
    await choose('Prototype');
    await wait(() => page().mode == ProjectMode.prototype, 'screens');
    await t.tap(find.byTooltip('Add screen'));
    await wait(
      () =>
          surface.evaluate().isNotEmpty &&
          editorDocument(t) != live &&
          page().book?.selected == 1 &&
          page().book?.currentId != anchor,
      'add screen',
    );
    final screen = page().book!.currentId;
    final secondPage = editorDocument(t);
    await choose('Animation');
    await wait(() => page().mode == ProjectMode.animation, 'frames');
    await t.tap(find.byTooltip('Add frame').first);
    await wait(
      () =>
          surface.evaluate().isNotEmpty &&
          editorDocument(t) != secondPage &&
          page().book?.selected == 2,
      'third',
    );
    final frame = page().book!.currentId;
    for (final (label, mode) in const [
      ('Comic', ProjectMode.comic),
      ('Prototype', ProjectMode.prototype),
      ('Animation', ProjectMode.animation),
      ('Drawing', null),
    ]) {
      await choose(label);
      await wait(() => page().mode == mode, label);
      final book = page().book!;
      expect(book.count, 3);
      expect(
        await t.runAsync(
          () => Future.wait([for (int i = 0; i < 3; i++) book.idAt(i)]),
        ),
        [anchor, screen, frame],
      );
    }
    await t.binding.handlePopRoute();
    await wait(() => surface.evaluate().isEmpty, 'closed');
    await t.pumpWidget(const SizedBox());
    expect((await t.runAsync(() => gallery.list()))!.length, 2);
  });
}
