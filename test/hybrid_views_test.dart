import 'camera_sequence.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/tip_group_picker.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/hybrid_editor.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/world_pad.dart';
import 'package:ink_lab/sample_drawings.dart';

import 'support/prototype_cleanup.dart';

void main() {
  test(
    'World index refuses stale writes, wrong readers and failed page creation',
    () async {
      final dir = await Directory.systemTemp.createTemp('world-index-');
      addTearDown(() => dir.delete(recursive: true));
      final book = await WorldBook.open(dir, adaptive: false);
      await book.close();
      expect(await WorldPages.read(dir, false), isNull);
      final b = await WorldPages.startAt(
        dir,
        false,
        'Legacy',
        const Size(420, 800),
        const Offset(-104, 523),
        2,
      );
      final stale = (await WorldPages.read(dir, false))!;
      expect(stale.frame, b.frame);
      await expectLater(WorldPages.read(dir, true), throwsFormatException);
      await expectLater(
        PrototypeProject.open(b.directory),
        throwsFormatException,
      );
      await b.setDuration(b.start, 610);
      await expectLater(stale.setDirection(PageLayout.down), throwsA(anything));
      await expectLater(
        b.addWorld((_) async => throw StateError('no space')),
        throwsStateError,
      );
      expect(await b.directory.list().where((e) => e is Directory).length, 0);
      final reopened = (await WorldPages.read(dir, false))!;
      expect(reopened.pages.single.id, b.start);
      expect(reopened.direction, PageLayout.right);
      expect(reopened.duration(b.start), 610);
      expect(() => reopened.artwork(b.start), throwsUnsupportedError);
      for (var n = 0; n < 3; n++) {
        await reopened.addWorld((dir) async {
          final page = await WorldBook.open(dir, adaptive: false);
          await page.close();
        });
        await reopened.move(reopened.selectedWorld, Offset.zero);
      }
      final legacy = (await WorldPages.read(dir, false))!;
      expect(legacy.pages.every((p) => p.position == Offset.zero), isTrue);
      final fallback = legacy.resolvedOrigins;
      expect(fallback.values.toSet(), hasLength(3));
      await legacy.reorder(legacy.selectedWorld, 0);
      expect(legacy.resolvedOrigins, fallback);
      expect(fallback.values, isNot(contains(legacy.nextScreen)));
      await legacy.move(
        legacy.start,
        const Offset(-84, 32),
        resolved: fallback,
      );
      final arranged = (await WorldPages.read(dir, false))!;
      expect(arranged.pages.map((p) => p.position).toSet(), hasLength(4));
      expect(arranged.resolvedOrigins, isEmpty);
    },
  );
  testWidgets(
    'Adaptive gallery: wet ink, pages, comic, animation, links and original world history',
    (t) async {
      final root = Directory.systemTemp.createTempSync('world-views-');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(780, 1688);
      addTearDown(t.view.reset);
      final gallery = GalleryStore(Directory('${root.path}/flutter-ink-lab'));
      final projects = HybridProjects(gallery.root);
      final capture = Platform.environment['CANVAS_CAPTURE'] == '1';
      late HybridProject item;
      await t.runAsync(() async {
        await gallery.initialize();
        await SampleLibrary(gallery).remove();
        item = await projects.create('Lake', adaptive: true);
        if (capture) {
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
        }
      });
      final box = GlobalKey();
      Future<void> shot(String name) async {
        if (!capture) return;
        await t.pump();
        final boundary =
            box.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage();
          await File('/tmp/wh-$name.png').writeAsBytes(
            (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
                .asUint8List(),
          );
          image.dispose();
        });
      }

      Finder key(String k) => find.byKey(ValueKey(k));
      final pad = find.byType(WorldPad);
      WorldBook book() => t.widget<WorldPad>(pad).book;
      HybridEditor editor() =>
          t.widget<HybridEditor>(find.byType(HybridEditor));
      Future<void> until(bool Function() ok, String label) async {
        for (int i = 0; i < 900; i++) {
          await t.pump(const Duration(milliseconds: 20));
          if (ok()) {
            await t.pump(const Duration(milliseconds: 350));
            return;
          }
          await t.runAsync(
            () => Future.delayed(const Duration(milliseconds: 6)),
          );
        }
        fail(
          'Timeout: $label ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data).take(20)}',
        );
      }

      Future<void> ready() async => until(
        () =>
            pad.evaluate().isNotEmpty &&
            !book().busy &&
            !t.state<WorldPadState>(pad).pending &&
            !t.state<WorldPadState>(pad).refreshing &&
            find.byType(LinearProgressIndicator).evaluate().isEmpty &&
            find.byTooltip('More').hitTestable().evaluate().isNotEmpty,
        'ready',
      );
      Future<void> open() async {
        await t.pumpWidget(
          RepaintBoundary(
            key: box,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: capture
                  ? tipStrokeTheme().copyWith(
                      textTheme: tipStrokeTheme().textTheme.apply(
                        fontFamily: 'ViewsCapture',
                      ),
                    )
                  : tipStrokeTheme(),
              home: GalleryPage(
                supportDirectory: root,
                editor: (_) => throw StateError('Pixel conversion'),
              ),
            ),
          ),
        );
        final card = key('gallery-hybrid:${item.id}');
        await until(() => card.evaluate().isNotEmpty, 'gallery');
        await t.tap(card);
        await ready();
      }

      Future<void> waitForScreens() async {
        final board = key('prototype-board');
        await until(
          () =>
              find
                  .descendant(of: board, matching: find.byType(RawImage))
                  .evaluate()
                  .where((e) => (e.widget as RawImage).image != null)
                  .length ==
              4,
          'four native world thumbnails',
        );
      }

      Future<void> menu(String label) async {
        await ready();
        if (['Drawing', 'Animation', 'Comic', 'Prototype'].contains(label)) {
          await t.tap(find.byTooltip('More'));
          await t.pumpAndSettle();
          await t.tap(find.text('Canvas view'));
          await t.pumpAndSettle();
          expect(find.text('Page direction'), findsNothing);
          expect(find.text('Edit links'), findsNothing);
          expect(find.text('Add page'), findsNothing);
          if (label == 'Animation') await shot('selector');
        } else if (label.startsWith('Add ')) {
          await t.tap(find.byTooltip(label));
          await t.pump();
          return;
        } else {
          await t.tap(key('manage-view'));
          if (editor().views?.mode != ProjectMode.prototype)
            await t.pumpAndSettle();
          if (editor().views?.mode == ProjectMode.prototype) {
            await until(
              () => key('prototype-board').evaluate().isNotEmpty,
              'board',
            );
            await t.pumpAndSettle();
            if (label == 'Play prototype') {
              await t.tap(find.byTooltip(label).hitTestable().last);
              await t.pump();
              return;
            }
          }
          if (label == 'Edit links') await shot('screens');
          if (label == 'Top to bottom') await shot('menu');
          if (editor().views?.mode != ProjectMode.comic)
            expect(find.text('Page direction'), findsNothing);
        }
        for (var i = 0; i < 5 && find.text(label).evaluate().isEmpty; i++) {
          await t.drag(find.byType(BottomSheet).last, const Offset(0, -210));
          await t.pumpAndSettle();
        }
        final target = label.startsWith('Page ')
            ? key(
                'view-item:${editor().views!.pages.singleWhere((p) => p.title == label).id}',
              )
            : find.text(label).last;
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pump();
        await t.pump(const Duration(milliseconds: 450));
        if (label == 'Prototype') {
          await until(
            () => key('prototype-board').evaluate().isNotEmpty,
            'spatial overview',
          );
          await t.pumpAndSettle();
          final positions = <Offset>{};
          for (final p in editor().views!.pages) {
            positions.add(t.getCenter(key('view-item:${p.id}')));
          }
          expect(positions.length, editor().views!.pages.length);
          await waitForScreens();
          await shot('spatial');
          await t.binding.handlePopRoute();
          await ready();
        } else if (label.startsWith('Page ') &&
            key('open-screen').evaluate().isNotEmpty) {
          await t.tap(key('open-screen'));
          await t.pump();
        }
      }

      Future<void> stroke(double dy, {bool inspectLive = false}) async {
        final n = book().length;
        final center = t.getCenter(pad) + Offset(0, dy);
        final pen = await t.startGesture(
          center - const Offset(80, 20),
          kind: ui.PointerDeviceKind.stylus,
        );
        await pen.moveTo(center + const Offset(0, 36));
        await pen.moveTo(center + const Offset(80, -20));
        if (inspectLive) {
          await until(() => t.state<WorldPadState>(pad).liveWashVisible, 'live wash');
          await t.pump();
          await shot('live-preview');
          expect(book().length, n);
          final boundary = t.renderObject<RenderRepaintBoundary>(
            key('world-preview-content'),
          );
          final colored = await t.runAsync(() async {
            final image = await boundary.toImage();
            try {
              final bytes = (await image.toByteData())!;
              var count = 0;
              for (var i = 0; i < bytes.lengthInBytes; i += 4) {
                if (bytes.getUint8(i + 3) > 0 && bytes.getUint8(i) < 240) count++;
              }
              return count;
            } finally {
              image.dispose();
            }
          });
          expect(colored, greaterThan(10));
        }
        await pen.up();
        await until(() => book().length == n + 1, 'commit');
        await ready();
      }

      Future<List<int>> pixels() async {
        final f = File('${root.path}/proof.png');
        final out = f.openWrite();
        final job = book()
            .export(out, const Rect.fromLTWH(-120, -96, 240, 192), 1)
            .whenComplete(out.close);
        bool done = false;
        job.then((_) {
          done = true;
        });
        await until(() => done, 'png');
        await job;
        return f.readAsBytesSync();
      }

      await open();
      await t.tap(key('hybrid-wash'));
      await t.pumpAndSettle();
      Future<void> togglePreview(String label) async {
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text(label));
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await togglePreview('Canvas preview');
      await stroke(0, inspectLive: true);
      final original = book(), before = await pixels();
      final window = key('canvas-preview-window');
      final dynamic preview = t.state(find.byType(WorldPreview));
      await until(() => preview.current == true, 'whole-art preview');
      final padState = t.state<WorldPadState>(pad);
      final viewBefore = (padState.zoom, padState.center, original.revision);
      final startRect = t.getRect(window);
      await t.drag(window, const Offset(86, 95), kind: ui.PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(t.getRect(window).top, greaterThan(startRect.top));
      final middle = t.getCenter(window);
      final one = await t.startGesture(middle - const Offset(16,0));
      final two = await t.startGesture(middle + const Offset(16,0));
      await one.moveBy(const Offset(-8,0));
      await two.moveBy(const Offset(8,0));
      await one.up();
      await two.up();
      await t.pumpAndSettle();
      expect(t.getSize(window).width, greaterThan(startRect.width));
      expect((padState.zoom, padState.center, original.revision), viewBefore);
      await shot('preview');
      await t.drag(window, const Offset(410,0));
      await t.pumpAndSettle();
      expect(preview.hidden, isTrue);
      final previous = preview.published;
      await stroke(24);
      expect(preview.published,previous);
      final pull = await t.startGesture(t.getCenter(window));
      await pull.moveBy(const Offset(-150,0));
      await until(() => preview.current == true, 'fresh during edge pull');
      await pull.up();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Undo'));
      await ready();
      await until(() => preview.current == true, 'undo in preview');
      expect(await pixels(),before);
      await togglePreview('Hide canvas preview');
      expect(window, findsNothing);
      await menu('Comic');
      await ready();
      expect(book(), same(original));
      await menu('Add page');
      await until(
        () => pad.evaluate().isNotEmpty && book() != original,
        'new page',
      );
      await ready();
      expect(original.isClosed, true);
      expect(book().length, 0);
      final b = editor().views!, other = b.selectedWorld;
      await stroke(-48);
      final second = await pixels();
      await menu('Add page');
      await until(
        () =>
            pad.evaluate().isNotEmpty &&
            b.selectedWorld != other &&
            editor().directory.path == b.worldDirectory(b.selectedWorld).path,
        'third',
      );
      await ready();
      final third = b.selectedWorld;
      bool installed = false;
      Future<void> install() async {
        final prefs = await BrushPreferences.load(gallery.root);
        final pack = await convertProcreate(
          'DepthModes.brushset',
          await File('test/fixtures/procreate/DepthModes.brushset')
              .readAsBytes(),
        );
        prefs.installCollection(pack.pack);
        await prefs.save();
        installed = true;
      }

      final installing = install();
      await until(() => installed, 'install');
      await installing;
      await t.tap(key('hybrid-stamp'));
      await until(
        () => find.byTooltip('Search tips').evaluate().isNotEmpty,
        'tips',
      );
      expect(find.byType(ExpandedTipGroups), findsOneWidget);
      Future<void> click(Finder finder) async {
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await click(find.byTooltip('Manage library'));
      await click(find.text('Manage tips'));
      final prefs = t
          .widget<ExpandedTipGroups>(find.byType(ExpandedTipGroups))
          .data
          .library;
      Finder handle(String n) => key('hold-group-$n');
      final names = prefs.categories.keys
          .where((n) => handle(n).hitTestable().evaluate().isNotEmpty)
          .toList();
      expect(names.length, greaterThanOrEqualTo(2));
      final first = names.first, secondGroup = names[1];
      final contents = prefs.categories[first]!.toSet();
      await t.longPress(handle(first));
      await t.pumpAndSettle();
      await click(handle(secondGroup));
      expect(find.text('2 groups'), findsOneWidget);
      Future<void> captureTips(String name) async {
        if (!capture) return;
        // Specimens are computed off the UI thread.
        for (var i = 0; i < 100; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await t.pump(const Duration(milliseconds: 40));
        }
        await shot(name);
      }

      await captureTips('shared-groups');
      await click(find.byTooltip('Clear selection'));
      final dragGroup = await t.startGesture(t.getCenter(handle(first)));
      await t.pump(const Duration(milliseconds: 600));
      await dragGroup.moveTo(t.getCenter(handle(secondGroup)));
      await t.pump();
      await dragGroup.up();
      await t.pumpAndSettle();
      expect(
        prefs.categories.keys.toList().indexOf(first),
        greaterThan(prefs.categories.keys.toList().indexOf(secondGroup)),
      );
      await click(find.byTooltip('Done'));
      BrushPreferences? stored;
      final reload = BrushPreferences.load(gallery.root).then((value) {
        stored = value;
      });
      await until(() => stored != null, 'reordered groups persisted');
      await reload;
      expect(stored!.categories.keys, orderedEquals(prefs.categories.keys));
      expect(stored!.categories[first], contents);
      await t.tap(find.byTooltip('Search tips'));
      await t.pumpAndSettle();
      if (capture) {
        await t.enterText(key('tip-library-query'), 'DepthModes');
        await captureTips('shared-search');
      }
      await t.enterText(key('tip-library-query'), 'Moving');
      await until(
        () =>
            find.widgetWithText(InkWell, 'Moving').first.evaluate().isNotEmpty,
        'texture',
      );
      await t.tap(find.widgetWithText(InkWell, 'Moving').first);
      await ready();
      expect(t.widget<WorldPad>(pad).brush?.name, 'Moving');
      final center = t.getCenter(pad);
      final left = await t.startGesture(
        center - const Offset(48, 0),
        pointer: 41,
      );
      final right = await t.startGesture(
        center + const Offset(48, 0),
        pointer: 42,
      );
      await left.moveTo(center - const Offset(96, 0));
      await right.moveTo(center + const Offset(96, 0));
      await left.up();
      await right.up();
      await ready();
      expect(t.state<WorldPadState>(pad).zoom, closeTo(2, 1e-6));
      await stroke(50);
      final texture = await pixels();
      final camera = t.state<WorldPadState>(pad);
      await checkCameraSequence(t, pad, camera.toWorld, () => camera.zoom, () async {
        await ready();
        await shot('camera');
      });
      await ready();
      expect(await pixels(), texture);

      Future<void> openLayers() async {
        await t.tap(find.bySemanticsIdentifier('editor-layers'));
        await until(
          () => key('apply-planes').hitTestable().evaluate().isNotEmpty,
          'Layers',
        );
        await t.pumpAndSettle();
      }

      Future<void> applyLayers() async {
        await t.tap(key('apply-planes'));
        await until(
          () => key('apply-planes').evaluate().isEmpty,
          'apply layers',
        );
        await ready();
      }

      await openLayers();
      await shot('hybrid-layers');
      await click(find.byTooltip('Hide layer 1'));
      await click(find.byTooltip('Undo layer change'));
      expect(find.byTooltip('Hide layer 1'), findsOneWidget);
      await click(find.byTooltip('Redo layer change'));
      await click(find.text('Cancel'));
      await ready();
      expect(await pixels(), texture);
      await openLayers();
      await click(find.byTooltip('Rename Pigment'));
      await t.enterText(find.byType(TextField), 'Gouache');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await click(key('plane-paths'));
      await applyLayers();
      expect(t.widget<WorldPad>(pad).wash, isFalse);
      await stroke(-10);
      final withLines = await pixels();
      expect(withLines, isNot(texture));
      await openLayers();
      await click(find.byTooltip('Hide layer 2'));
      await click(key('plane-pigment'));
      await applyLayers();
      expect(book().layers.pigment.name, 'Gouache');
      expect(t.widget<WorldPad>(pad).brush?.name, 'Moving');
      expect(await pixels(), texture);

      final sequence = [PrototypeProject.anchor, other, third];
      expect(b.pages.map((p) => p.id), sequence);
      await menu('Page 2');
      await until(
        () =>
            pad.evaluate().isNotEmpty &&
            editor().directory.path == b.worldDirectory(other).path,
        'second page',
      );
      await ready();
      expect(book().layers.pigment.name, 'Pigment');
      expect(await pixels(), second);
      await menu('Top to bottom');
      await ready();
      expect(b.direction, PageLayout.down);
      await menu('Read comic');
      await until(() => find.byType(RawImage).evaluate().isNotEmpty, 'reader');
      await t.tap(find.byTooltip('Next page'));
      await until(
        () => find.text('Comic · 2/3').evaluate().isNotEmpty,
        'second',
      );
      await t.binding.handlePopRoute();
      await ready();
      await menu('Animation');
      await ready();
      expect(b.pages.map((p) => p.id), sequence);
      await shot('frames');
      await t.tap(key('manage-view'));
      await t.pumpAndSettle();
      final options = find.byTooltip('Options for Page 2');
      await t.ensureVisible(options);
      await t.pumpAndSettle();
      await t.tap(options);
      await t.pumpAndSettle();
      await t.tap(find.text('Move earlier'));
      await until(() => b.pages.first.id == other, 'move');
      await ready();
      await menu('Frame duration · 250 ms');
      await until(
        () => find.byType(TextFormField).evaluate().isNotEmpty,
        'duration',
      );
      await t.enterText(find.byType(TextFormField), '475');
      await t.tap(find.text('Save'));
      await ready();
      await menu('Preview animation');
      await until(() => find.text('Replay').evaluate().isNotEmpty, 'playback');
      await shot('animation');
      await t.binding.handlePopRoute();
      await ready();
      await menu('Add frame');
      await until(
        () =>
            pad.evaluate().isNotEmpty &&
            b.pages.length == 4 &&
            editor().directory.path == b.worldDirectory(b.selectedWorld).path,
        'fourth',
      );
      await ready();
      final fourth = b.selectedWorld;
      await stroke(15);
      final fourthInk = await pixels();
      await menu('Comic');
      await ready();
      expect(b.pages.map((p) => p.id), [
        other,
        PrototypeProject.anchor,
        third,
        fourth,
      ]);
      expect(await pixels(), fourthInk);
      await shot('comic');
      await menu('Page 2');
      await until(
        () =>
            pad.evaluate().isNotEmpty &&
            editor().directory.path == b.worldDirectory(other).path,
        'second again',
      );
      await ready();
      await menu('Prototype');
      await ready();
      await shot('storyboard');
      await menu('Edit links');
      await until(() => key('prototype-artwork').evaluate().isNotEmpty, 'link');
      await shot('links');
      await t.binding.handlePopRoute();
      await until(
        () => key('prototype-board').hitTestable().evaluate().isNotEmpty,
        'links return to board',
      );
      await t.binding.handlePopRoute();
      await ready();
      await t.runAsync(() async {
        await b.putLink(
          PrototypeProject.anchor,
          other,
          const Rect.fromLTWH(.2, .2, .6, .6),
        );
        expect(b.pages.map((p) => p.id), [
          other,
          PrototypeProject.anchor,
          third,
          fourth,
        ]);
      });
      await t.tap(key('manage-view'));
      await waitForScreens();
      final surface = key('prototype-board');
      final card = key('view-item:$other');
      bool boardIdle() =>
          find.byType(LinearProgressIndicator).evaluate().isEmpty;
      final prior = b.page(other).position;
      final initial = t.getCenter(card);
      final originalOrder = b.pages.map((p) => p.id).toList();
      await t.drag(card, const Offset(0, -44));
      await until(
        () => b.page(other).position != prior && boardIdle(),
        'persist dragged card',
      );
      final moved = b.page(other).position;
      expect(t.getCenter(card).dy, lessThan(initial.dy));
      expect(b.pages.map((p) => p.id), originalOrder);
      await t.tap(find.byTooltip('Move later'));
      await until(
        () => b.pages[1].id == other && boardIdle(),
        'later in order',
      );
      expect(b.page(other).position, moved);
      await t.tap(find.byTooltip('Move earlier'));
      await until(
        () => b.pages.first.id == other && boardIdle(),
        'earlier in order',
      );
      await t.tap(find.byTooltip('Fit pages'));
      await t.pump();
      final centerBoard = t.getCenter(surface);
      final width = t.getSize(card).width;
      final a = await t.startGesture(
        centerBoard - const Offset(100, 0),
        pointer: 86,
      );
      final z = await t.startGesture(
        centerBoard + const Offset(100, 0),
        pointer: 87,
      );
      await a.moveTo(centerBoard - const Offset(55, 0));
      await z.moveTo(centerBoard + const Offset(55, 0));
      await a.up();
      await z.up();
      await t.pump();
      expect(t.getSize(card).width, lessThan(width));
      final beforePan = t.getCenter(card);
      await t.dragFrom(
        t.getTopLeft(surface) + const Offset(8, 12),
        const Offset(40, 26),
      );
      await t.pump();
      expect(t.getCenter(card).dx, greaterThan(beforePan.dx));
      expect(b.page(other).position, moved);
      await t.tap(find.byTooltip('Fit pages'));
      await t.pump();
      await waitForScreens();
      await shot('linked');
      await t.tap(find.byTooltip('Focus screen'));
      await t.pump();
      expect(t.getSize(card).width, greaterThan(width));
      await shot('focus');
      await t.binding.handlePopRoute();
      await ready();
      await menu('Play prototype');
      await until(() => key('prototype-artwork').evaluate().isNotEmpty, 'play');
      await t.tap(key('prototype-artwork'));
      await until(() => find.text('Page 2').evaluate().isNotEmpty, 'target');
      await t.binding.handlePopRoute();
      await until(
        () =>
            find.text('Page 1').evaluate().isNotEmpty &&
            key('prototype-artwork').evaluate().isNotEmpty,
        'back',
      );
      await t.binding.handlePopRoute();
      await until(
        () => key('prototype-board').hitTestable().evaluate().isNotEmpty,
        'play returns to board',
      );
      await t.binding.handlePopRoute();
      await ready();
      await menu('Page 1');
      await until(
        () =>
            pad.evaluate().isNotEmpty &&
            editor().directory.path == item.canvas.path,
        'original',
      );
      await ready();
      expect(await pixels(), before);
      await menu('Drawing');
      await ready();
      expect(key('manage-view'), findsNothing);
      await shot('drawing');
      await t.tap(find.byTooltip('Undo'));
      await until(() => book().length == 0, 'undo');
      await ready();
      await t.tap(find.byTooltip('Redo'));
      await until(() => book().length == 1, 'redo');
      await ready();
      expect(await pixels(), before);
      await t.binding.handlePopRoute();
      await until(() => pad.evaluate().isEmpty, 'closed');
      await t.pumpWidget(const SizedBox());
      await open();
      expect((await t.runAsync(() => projects.list()))!.single.id, item.id);
      final saved = editor().views!;
      expect(saved.pages.map((p) => p.id), [
        other,
        PrototypeProject.anchor,
        third,
        fourth,
      ]);
      expect(saved.duration(other), 475);
      expect(saved.page(other).position, moved);
      expect(saved.targetAt(saved.start, const Offset(.5, .5)), other);
      expect(saved.direction, PageLayout.down);
      expect(saved.mode, isNull);
      expect(await pixels(), before);
      await menu('Prototype');
      await ready();
      await menu('Page 3');
      await until(
        () =>
            pad.evaluate().isNotEmpty &&
            editor().directory.path == saved.worldDirectory(third).path,
        'texture again',
      );
      await ready();
      expect(await pixels(), texture);
      expect(book().layers.pigment.name, 'Gouache');
      expect(book().layers.paths.visible, isFalse);
      await openLayers();
      await click(find.byTooltip('Show layer 2'));
      await applyLayers();
      expect(await pixels(), withLines);
      await t.binding.handlePopRoute();
      await until(() => pad.evaluate().isEmpty, 'closed');
      await disposePrototypeFixture(t, root);
    },
  );
}
