import 'dart:io';

import 'package:flutter/services.dart' show FontLoader;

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
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Canvas view'));
      await t.pumpAndSettle();
      if (name == 'Animation') await capture('menu');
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
    }

    DrawingPage page() => t.widget<DrawingPage>(find.byType(DrawingPage));
    Future<void> mark() async {
      await t.dragFrom(
        t.getCenter(surface) - const Offset(34, 0),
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
    await mark();
    final second = editorDocument(t);
    expect(second.layerName(1), 'Line art');
    await choose('Top to bottom');
    await wait(() => page().book!.layout == PageLayout.down, 'vertical');
    await choose('Prototype');
    await wait(() => page().mode == ProjectMode.prototype, 'prototype');
    await t.tap(find.byTooltip('Switch canvas view'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Edit links'));
    await t.tap(find.text('Edit links'));
    await t.pumpAndSettle();
    await wait(
      () => find.byType(PrototypeLinks).evaluate().isNotEmpty,
      'link UI',
    );
    await t.binding.handlePopRoute();
    await wait(() => find.byType(PrototypeLinks).evaluate().isEmpty, 'back');
    await choose('Drawing / Pages');
    await wait(() => page().mode == null, 'drawing');
    expect(editorDocument(t), same(second));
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
    expect(page().book!.count, 2);
    expect(page().book!.layout, PageLayout.down);
    expect(editorDocument(t).allocatedTileCount, greaterThan(0));
    await t.binding.handlePopRoute();
    await wait(() => surface.evaluate().isEmpty, 'closed');
    await t.pumpWidget(const SizedBox());
    expect((await t.runAsync(() => gallery.list()))!.single.id, item.id);
    await t.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: GalleryPage(supportDirectory: support, editor: galleryEditor),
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
    await t.enterText(find.widgetWithText(TextField, 'Drawing name'), 'Fresh');
    await t.tap(find.text('Create'));
    await wait(() => surface.evaluate().isNotEmpty, 'fresh canvas');
    final original = page().sketchFile!.path;
    await choose('Prototype');
    await wait(() => page().mode == ProjectMode.prototype, 'direct switch');
    expect(page().sketchFile!.path, original);
    await t.binding.handlePopRoute();
    await wait(() => surface.evaluate().isEmpty, 'closed');
    await t.pumpWidget(const SizedBox());
    expect((await t.runAsync(() => gallery.list()))!.length, 2);
  });
}
