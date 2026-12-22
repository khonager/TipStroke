import 'dart:io';
import 'dart:ui' show SemanticsAction;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_sort.dart';
import 'package:ink_lab/gallery_masonry.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/pending_io.dart';

void main() {
  test(
    'stack response resists ordinary movement for two sheets and grows with height and speed',
    () {
      expect(stackDeflection(2, 60), 0);
      expect(stackDeflection(2, 95), inExclusiveRange(0, .1));
      expect(stackDeflection(15, 50), greaterThan(stackDeflection(4, 50)));
      expect(stackDeflection(15, 50), greaterThan(stackDeflection(15, 15)));
      expect(stackDeflection(15, -50), -stackDeflection(15, 50));
    },
  );

  testWidgets(
    'the front sheet sizes the stack, back sheets retain their own proportions and settle',
    (t) async {
      await t.binding.setSurfaceSize(const Size(380, 550));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final support = Directory.systemTemp.createTempSync('stack-geometry');
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final layout = GalleryLayout(store.root);
      final stack = layout.addStack('Album');
      await t.runAsync(() async {
        await store.initialize();
        for (int i = 0; i < 10; i++) {
          final item = await store.create(
            'Drawing $i',
            initializeDrawing: (file) async {
              final sketch = Sketch(
                width: i == 0
                    ? 80
                    : i == 2
                    ? 200
                    : 20,
                height: 40,
              );
              await SketchStore(file).save(sketch);
              await saveGalleryThumbnail(sketch, file);
            },
          );
          layout.order.add(item.id);
          if (i < 6) layout.move(item.id, stack);
        }
        await layout.save();
      });
      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: support,
            editor: (_) => const SizedBox(),
          ),
        ),
      );
      Finder sheet(int i) => find.byKey(ValueKey('stack-sheet-$i'));
      for (
        int i = 0;
        i < 250 &&
            (sheet(0).evaluate().isEmpty ||
                find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      for (final (i, ratio) in [2.0, .5, 3.2].indexed) {
        expect(t.getSize(sheet(i)).aspectRatio, closeTo(ratio, .001));
      }
      final grid =
          t.widget<GridView>(find.byType(GridView)).gridDelegate
              as GalleryMasonryDelegate;
      expect(grid.ratios.first, 2);
      double difference() =>
          t.getCenter(sheet(1)).dy - t.getCenter(sheet(0)).dy;
      final rest = difference();
      final drag = await t.startGesture(const Offset(310, 380));
      await drag.moveBy(const Offset(0, -25));
      await t.pump();
      await drag.moveBy(const Offset(0, -65));
      await t.pump(const Duration(milliseconds: 16));
      expect(difference(), greaterThan(rest + .2));
      await drag.cancel();
      await t.pumpAndSettle();
      expect(difference(), closeTo(rest, .01));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('sort arrow describes the current order and reverses it', (t) async {
    GalleryView view = (sort: GallerySort.manual, descending: false, grouped: false);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => GallerySortBar(
              view: view,
              preview: (next) => update(() => view = next),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Created'));
    await t.pumpAndSettle();
    expect(view.sort, GallerySort.created);
    await t.tap(find.byTooltip('Newest first'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Oldest first'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
    expect(view.descending, isFalse);
    await t.tap(find.text('Manual order'));
    await t.pumpAndSettle();
    expect(view.sort, GallerySort.manual);
  });

  testWidgets(
    'portraits and strips pack by height and extreme crops open full artwork',
    (t) async {
      await t.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final support = Directory.systemTemp.createTempSync(
        'tipstroke-gallery-ratios',
      );
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final items = <GalleryProject>[];
      await t.runAsync(() async {
        await store.initialize();
        for (final (name, width, height) in [
          ('Portrait', 40, 80),
          ('Wide', 80, 40),
          ('Strip', 1600, 16),
        ]) {
          items.add(
            await store.create(
              name,
              initializeDrawing: (file) async {
                final sketch = Sketch(width: width, height: height);
                await SketchStore(file).save(sketch);
                await saveGalleryThumbnail(sketch, file);
              },
            ),
          );
        }
        await (GalleryLayout(
          store.root,
        )..order.addAll(items.map((p) => p.id))).save();
      });
      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: support,
            editor: (_) => const Scaffold(),
          ),
        ),
      );
      final keys = [
        for (final p in items) find.byKey(ValueKey('thumbnail-${p.id}')),
      ];
      for (var n = 0; n < 100 && keys.last.evaluate().isEmpty; n++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump();
      }
      expect(find.bySemanticsLabel('Open Portrait'), findsOneWidget);
      expect(find.bySemanticsLabel('Open Strip'), findsOneWidget);
      final rects = keys.map(t.getRect).toList();
      expect(rects[0].width / rects[0].height, closeTo(.5, .001));
      expect(rects[1].width / rects[1].height, closeTo(2, .001));
      expect(rects[2].left, rects[1].left);
      expect(rects[2].top, lessThan(rects[0].bottom));
      expect(rects[2].width / rects[2].height, closeTo(3.2, .001));
      final preview = t.getSemantics(find.bySemanticsLabel('Open Portrait'));
      final inspect = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Inspect drawing'),
      );
      preview.owner!.performAction(
        preview.id, SemanticsAction.customAction, inspect,
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Close preview'), findsOneWidget);
      await t.tap(find.byTooltip('Close preview'));
      await t.pumpAndSettle();
      final center = t.getCenter(keys.last);
      final a = await t.startGesture(center - const Offset(10, 0));
      final b = await t.startGesture(center + const Offset(10, 0));
      await a.moveBy(const Offset(-10, 0));
      await b.moveBy(const Offset(10, 0));
      await a.up();
      await b.up();
      await t.pumpAndSettle();
      expect(find.byTooltip('Close preview'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'gallery persists size, opens projects and stages drag reordering and supports cancellation',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(380, 780);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final support = Directory.systemTemp.createTempSync('tipstroke-grid');
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final projects = <GalleryProject>[];
      await t.runAsync(() async {
        await store.initialize();
        final sketch = Sketch(width: 32, height: 24);
        for (int i = 0; i < 8; i++) {
          projects.add(
            await store.create(
              'Page $i',
              initializeDrawing: (file) async {
                await SketchStore(file).save(sketch);
                await saveGalleryThumbnail(sketch, file);
              },
            ),
          );
        }
        await (GalleryLayout(
          store.root,
        )..order.addAll(projects.map((p) => p.id))).save();
      });
      Future<void> cycle() async {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 30));
      }

      Future<void> ready() async {
        await t.pump();
        for (
          int i = 0;
          i < 250 &&
              (find.byType(GridView).evaluate().isEmpty ||
                  find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
          i++
        ) {
          await cycle();
        }
      }

      Future<void> launch() async {
        await t.pumpWidget(
          MaterialApp(
            home: GalleryPage(
              supportDirectory: support,
              editor: (p) =>
                  Scaffold(appBar: AppBar(title: Text('Editing ${p.name}'))),
            ),
          ),
        );
        await ready();
      }

      Future<void> menu(String name) async {
        await t.tap(find.byTooltip('Gallery options'));
        await t.pumpAndSettle();
        await t.tap(find.text(name));
        if (name == 'Reorder') {
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
        } else {
          await t.pumpAndSettle();
        }
      }

      await launch();
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(find.byTooltip('New drawing'), findsOneWidget);
      expect(
        t.getRect(find.byTooltip('Settings')).right,
        lessThanOrEqualTo(380),
      );
      expect(
        t.getTopLeft(find.text('Page 0')).dy,
        t.getTopLeft(find.text('Page 1')).dy,
      );
      await t.tap(find.text('Page 1'));
      await t.pumpAndSettle();
      expect(find.text('Editing Page 1'), findsOneWidget);
      await t.pageBack();
      await ready();
      final firstCard = find.byKey(ValueKey('thumbnail-${projects.first.id}'));
      final holdPoint = t.getCenter(firstCard);
      final cancelled = await t.startGesture(holdPoint);
      await t.pump(const Duration(milliseconds: 600));
      await cancelled.cancel();
      await t.pumpAndSettle();
      expect(find.byTooltip('Cancel selection'), findsNothing);
      final returned = await t.startGesture(holdPoint);
      await t.pump(const Duration(milliseconds: 600));
      await returned.moveBy(const Offset(24, 0));
      await returned.moveTo(holdPoint);
      await returned.up();
      await t.pumpAndSettle();
      expect(find.byTooltip('Cancel selection'), findsNothing);
      final stationary = await t.startGesture(holdPoint);
      await t.pump(const Duration(milliseconds: 600));
      await stationary.moveBy(const Offset(2, 1));
      await stationary.up();
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect((t.state(find.byType(GalleryPage)) as dynamic).selected,
          {projects.first.id});
      await t.tap(find.text('Page 1'));
      await t.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await t.tap(find.byTooltip('Cancel selection'));
      await t.pumpAndSettle();
      final originalWidth = t.getSize(firstCard).width;
      final center = Offset(190, t.getCenter(firstCard).dy);
      final left = await t.startGesture(center - const Offset(28, 0));
      final right = await t.startGesture(center + const Offset(28, 0));
      await left.moveBy(const Offset(-20, 0));
      await t.pump();
      expect(t.getSize(firstCard).width, greaterThan(originalWidth));
      await right.moveBy(const Offset(150, 0));
      await left.moveBy(const Offset(-120, 0));
      await left.up();
      await right.up();
      await cycle();
      expect(t.getRect(firstCard).left, 0);
      expect(t.getRect(firstCard).right, 380);
      expect(find.byTooltip('Close preview'), findsNothing);
      expect(
        t.getTopLeft(find.text('Page 0')).dy,
        lessThan(t.getTopLeft(find.text('Page 1')).dy),
      );
      final dynamic galleryState = t.state(find.byType(GalleryPage));
      await finishIO(t, (galleryState.layout as GalleryLayout).drained);
      await t.pumpWidget(const SizedBox.shrink());
      await launch();
      expect(t.getSize(firstCard).width, 380);
      expect(
        t.getTopLeft(find.text('Page 0')).dy,
        lessThan(t.getTopLeft(find.text('Page 1')).dy),
      );
      // The grid starts below the app bar. A held drag must scroll when
      // the finger reaches its visible bottom edge in window coordinates.
      ScrollableState galleryScroll() => t.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(GridView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final gridScroll = galleryScroll();
      final viewport = t.getRect(find.byType(GridView));
      final held = await t.startGesture(t.getCenter(find.text('Page 0')));
      await t.pump(const Duration(milliseconds: 600));
      await held.moveTo(Offset(viewport.center.dx, viewport.bottom - 3));
      await t.pump();
      for (var i = 0; i < 8; i++)
        await t.pump(const Duration(milliseconds: 120));
      expect(gridScroll.position.pixels, greaterThan(60));
      await held.cancel();
      await ready();
      gridScroll.position.jumpTo(0);
      await t.pumpAndSettle();
      final moveToLast = await t.startGesture(t.getCenter(find.text('Page 0')));
      await t.pump(const Duration(milliseconds: 600));
      // Leave the pointer stationary while cards scroll underneath it. Its
      // source eventually leaves the materialized portion of the grid.
      await moveToLast.moveTo(Offset(viewport.center.dx, viewport.bottom - 12));
      for (var i = 0; i < 220 && gridScroll.position.extentAfter > 0; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }
      expect(gridScroll.position.extentAfter, 0);
      await moveToLast.up();
      await ready();
      final reordered = GalleryLayout(store.root);
      await t.runAsync(reordered.load);
      expect(reordered.order.last, projects.first.id);
      // Restore the fixture order for the following in-stack actions.
      await t.runAsync(() async {
        reordered.order
          ..clear()
          ..addAll(projects.map((p) => p.id));
        await reordered.save();
      });
      await t.pumpWidget(const SizedBox.shrink());
      await launch();
      final mid = t.getCenter(firstCard);
      final pinchA = await t.startGesture(mid - const Offset(125, 0));
      final pinchB = await t.startGesture(mid + const Offset(125, 0));
      await pinchA.moveTo(mid - const Offset(8, 0));
      await pinchB.moveTo(mid + const Offset(8, 0));
      await pinchA.up();
      await pinchB.up();
      await cycle();
      expect(find.byTooltip('Close preview'), findsNothing);
      expect(galleryScroll().position.maxScrollExtent, 0);
      final card = find.byKey(ValueKey('drop-${projects[0].id}'));
      final prior = t.getRect(card);
      await menu('Select drawings');
      expect(t.getRect(card), prior);
      final last = find.byKey(ValueKey('drop-${projects[2].id}'));
      final sweep = await t.startGesture(t.getCenter(card));
      await sweep.moveTo(t.getCenter(last));
      await t.pump();
      expect(find.text('3 selected'), findsOneWidget);
      await sweep.moveTo(t.getCenter(find.text('Page 1')));
      await t.pump();
      expect(find.text('2 selected'), findsOneWidget);
      await sweep.up();
      await t.dragFrom(t.getCenter(card), t.getCenter(last) - t.getCenter(card));
      await t.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);
      final interrupted = await t.startGesture(t.getCenter(card));
      await interrupted.moveTo(t.getCenter(last));
      await t.pump();
      await interrupted.cancel();
      await t.pump();
      expect(find.text('0 selected'), findsOneWidget);
      await t.tap(find.byTooltip('Cancel selection'));
      await t.pumpAndSettle();
      await menu('Reorder');
      expect(t.getRect(card), prior);
      Future<void> moveFirst() async {
        final move = await t.startGesture(t.getCenter(find.text('Page 0')));
        await t.pump(const Duration(milliseconds: 200));
        await move.moveTo(t.getCenter(find.byKey(ValueKey('drop-${projects[1].id}'))));
        await t.pump();
        await move.up();
        await ready();
      }
      await moveFirst();
      await t.tap(find.byTooltip('Cancel arranging'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('Page 0')).dx,
          lessThan(t.getTopLeft(find.text('Page 1')).dx));
      await menu('Reorder');
      await moveFirst();
      await ready();
      expect(
        t.getTopLeft(find.text('Page 1')).dx,
        lessThan(t.getTopLeft(find.text('Page 0')).dx),
      );
      final cardBounds = t.getRect(
        find.byKey(ValueKey('drop-${projects[0].id}')),
      );
      final start = t.getCenter(find.text('Page 0'));
      final target =
          t.getTopLeft(find.byKey(ValueKey('drop-${projects[1].id}'))) +
          const Offset(5, 5);
      final drag = await t.startGesture(start);
      await t.pump(const Duration(milliseconds: 600));
      await drag.moveTo(target);
      await t.pump();
      Border dropBorder() {
        final indicator = t.widget<DecoratedBox>(
          find.byKey(ValueKey('drop-indicator-${projects[1].id}')),
        );
        return (indicator.decoration as BoxDecoration).border! as Border;
      }
      final placed = find.byKey(const ValueKey('gallery-placement'));
      final nextSlot = find.byKey(ValueKey('drop-${projects[1].id}'));
      expect(t.getTopLeft(placed).dx, lessThan(t.getTopLeft(nextSlot).dx));
      expect((t.widget<DecoratedBox>(
        find.byKey(ValueKey('drop-indicator-${projects[1].id}')),
      ).decoration as BoxDecoration).border, isNull);
      final preview = find.byKey(const ValueKey('gallery-drag-preview'));
      expect(t.getSize(preview), cardBounds.size);
      expect(t.getTopLeft(preview), cardBounds.topLeft + target - start);
      expect(
        find.descendant(of: preview, matching: find.text('Page 0')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: preview, matching: find.byType(Image)),
        findsOneWidget,
      );
      await drag.moveTo(cardBounds.center);
      await t.pump();
      expect(t.getTopLeft(placed).dx, greaterThan(t.getTopLeft(nextSlot).dx));
      await drag.moveTo(target);
      await t.pump();
      final landing = t.getRect(placed);
      await drag.up();
      await ready();
      expect(t.getRect(find.byKey(ValueKey('drop-${projects[0].id}'))), landing);
      expect(
        t.getTopLeft(find.text('Page 0')).dx,
        lessThan(t.getTopLeft(find.text('Page 1')).dx),
      );
      await t.tap(find.byTooltip('Save order'));
      await ready();
      final groupDrag = await t.startGesture(t.getCenter(find.text('Page 0')));
      await t.pump(const Duration(milliseconds: 600));
      await groupDrag.moveTo(
        t.getCenter(find.byKey(ValueKey('drop-${projects[1].id}'))),
      );
      await t.pump();
      expect(dropBorder().isUniform, true);
      expect(dropBorder().top.width, 3);
      await groupDrag.up();
      await ready();
      expect(find.text('2 drawings'), findsOneWidget);

      Rect sheet(int i) => t.getRect(
        find.descendant(
          of: find.byKey(ValueKey('stack-sheet-$i')),
          matching: find.byType(Image),
        ),
      );
      expect(sheet(0).overlaps(sheet(1)), isTrue);
      expect(sheet(0).center, isNot(sheet(1).center));
      await t.tap(find.text('Stack'));
      await t.pump();
      final moving = find.byKey(ValueKey('thumbnail-${projects[0].id}'));
      final startCenter = t.getCenter(moving);
      await t.pump(const Duration(milliseconds: 150));
      expect(t.getCenter(moving), isNot(startCenter));
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Page 1')).dx,
        lessThan(t.getTopLeft(find.text('Page 0')).dx),
      );
      await menu('Select drawings');
      await t.tap(find.byTooltip('Select visible drawings'));
      await t.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      t.view.physicalSize = const Size(680, 780);
      await t.pumpAndSettle();
      expect(find.byTooltip('Selection actions'), findsNothing);
      expect(find.byTooltip('Move selected drawings to Trash').hitTestable(), findsOneWidget);
      await t.tap(find.byTooltip('Duplicate selected drawings'));
      await ready();
      expect(find.text('Page 1 copy'), findsOneWidget);
      expect(find.text('Page 0 copy'), findsOneWidget);
      t.view.physicalSize = const Size(320, 780);
      await t.pumpAndSettle();
      await menu('Select drawings');
      await t.tap(find.text('Page 1 copy'));
      await t.tap(find.text('Page 0 copy'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Duplicate selected drawings'), findsNothing);
      await t.tap(find.byTooltip('Selection actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Move selected drawings to Trash'));
      await t.pumpAndSettle();
      await t.tap(find.text('Move to Trash'));
      await ready();
      t.view.physicalSize = const Size(380, 780);
      await t.pumpAndSettle();
      expect(find.text('Page 1 copy'), findsNothing);
      expect(find.text('Page 0 copy'), findsNothing);
      final deleted = await t.runAsync(() => store.list(trash: true));
      expect(deleted?.map((p) => p.name).toSet(), {
        'Page 0 copy',
        'Page 1 copy',
      });

      Future<TestGesture> carryOut() async {
        final drag = await t.startGesture(t.getCenter(find.text('Page 0')));
        await t.pump(const Duration(milliseconds: 600));
        await drag.moveTo(t.getCenter(find.byTooltip('Back to drawings')));
        await t.pump(const Duration(milliseconds: 500));
        await t.pump();
        expect(find.byTooltip('Back to drawings'), findsNothing);
        expect(find.text('Page 2'), findsOneWidget);
        return drag;
      }
      await (await carryOut()).cancel();
      await t.pumpAndSettle();
      expect(find.byTooltip('Back to drawings'), findsOneWidget);
      final carry = await carryOut();
      await carry.moveTo(t.getTopLeft(find.byKey(ValueKey('drop-${projects[2].id}'))) + const Offset(4,4));
      await t.pump();
      await carry.up();
      await ready();
      expect(find.text('1 drawing'), findsOneWidget);
      expect(find.byKey(const ValueKey('stack-sheet-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('stack-sheet-1')), findsNothing);
      expect(find.byKey(const ValueKey('stack-sheet-2')), findsNothing);
      expect(t.getTopLeft(find.text('Page 0')).dx, lessThan(t.getTopLeft(find.text('Page 2')).dx));
      await t.tap(find.text('Stack'));
      await t.pumpAndSettle();
      expect(find.text('Page 0'), findsNothing);
      expect(find.text('Page 1'), findsOneWidget);
      await menu('Rename stack');
      await t.enterText(find.byType(TextField), 'Studies');
      await t.tap(find.text('Rename'));
      await ready();
      expect(find.text('Studies'), findsOneWidget);
      await t.tap(find.byTooltip('Gallery options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Unstack'));
      await ready();
      expect(find.text('Page 0'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.byTooltip('Back to drawings'), findsNothing);
      t.view.physicalSize = const Size(780, 380);
      await t.pumpAndSettle();
      final grid = t.widget<GridView>(find.byType(GridView));
      final delegate = grid.gridDelegate as GalleryMasonryDelegate;
      expect(delegate.columns, greaterThan(1));
      expect(find.descendant(
        of: find.byTooltip('Import'),
        matching: find.byIcon(Icons.move_to_inbox_outlined),
      ), findsOneWidget);
      for (final action in ['Reorder', 'Import project', 'Preview size', 'Select drawings']) {
        expect(find.byTooltip(action), findsNothing);
      }
      await menu('Select drawings');
      await t.pumpAndSettle();
      expect(find.byTooltip('Cancel selection'), findsOneWidget);
      await t.tap(find.byTooltip('Cancel selection'));
      await t.pumpAndSettle();
      expect(find.text('New drawing'), findsOneWidget);
      t.view.physicalSize = const Size(320, 330);
      await t.pumpAndSettle();
      expect(find.byType(Slider), findsNothing);
      final overview = t.widget<GridView>(find.byType(GridView));
      expect((overview.gridDelegate as GalleryMasonryDelegate).caption, 0);
      final gallery = t.getRect(find.byType(GridView));
      for (final project in projects) {
        final card = t.getRect(find.byKey(ValueKey('thumbnail-${project.id}')));
        expect(card.top, greaterThanOrEqualTo(gallery.top));
        expect(card.bottom, lessThanOrEqualTo(gallery.bottom));
        expect(card.left, greaterThanOrEqualTo(gallery.left));
        expect(card.right, lessThanOrEqualTo(gallery.right));
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );
  testWidgets(
    'a thumbnail pinch opens a detailed preview and dismissal keeps the gallery scroll',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(380, 650);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final support = Directory.systemTemp.createTempSync('tipstroke-inspect');
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final projects = <GalleryProject>[];
      await t.runAsync(() async {
        await store.initialize();
        final sketch = Sketch(width: 80, height: 40)..color = 0xff881234;
        sketch.start(const Offset(40, 20), 1, 0, 0);
        sketch.finish();
        for (int i = 0; i < 16; i++) {
          projects.add(
            await store.create(
              'Preview $i',
              initializeDrawing: (file) async {
                await SketchStore(file).save(sketch);
                await saveGalleryThumbnail(sketch, file);
              },
            ),
          );
        }
        await (GalleryLayout(
          store.root,
        )..order.addAll(projects.map((p) => p.id))).save();
      });
      Future<void> cycle() async {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 30));
      }

      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: support,
            editor: (p) => const Scaffold(body: Text('Editor')),
          ),
        ),
      );
      for (
        int i = 0;
        i < 250 && find.byType(GridView).evaluate().isEmpty;
        i++
      ) {
        await cycle();
      }
      expect(
        find.byType(GridView),
        findsOneWidget,
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(' / '),
      );
      await t.drag(find.byType(GridView), const Offset(0, -510));
      await t.pumpAndSettle();
      final candidate = projects.firstWhere((p) {
        final f = find.byKey(ValueKey('thumbnail-${p.id}'));
        if (f.evaluate().isEmpty) return false;
        final c = t.getCenter(f);
        return c.dy > 150 && c.dy < 450;
      });
      final target = find.byKey(ValueKey('thumbnail-${candidate.id}'));
      final center = t.getCenter(target);
      final before = t.getTopLeft(target);
      final cancelled = await t.startGesture(
        center - const Offset(8, 0),
        pointer: 17,
      );
      final remaining = await t.startGesture(
        center + const Offset(8, 0),
        pointer: 18,
      );
      await cancelled.moveTo(center - const Offset(54, 0));
      await remaining.moveTo(center + const Offset(54, 0));
      await cancelled.cancel();
      final replacement = await t.startGesture(center, pointer: 19);
      await remaining.up();
      await replacement.up();
      await t.pumpAndSettle();
      expect(find.byTooltip('Close preview'), findsNothing);
      expect(t.getTopLeft(target), before);
      final a = await t.startGesture(center - const Offset(8, 0), pointer: 21);
      final b = await t.startGesture(center + const Offset(8, 0), pointer: 22);
      await a.moveTo(center - const Offset(54, 0));
      await b.moveTo(center + const Offset(54, 0));
      await t.pump();
      final close = find.byTooltip('Close preview');
      expect(close, findsNothing);
      await a.up();
      await b.up();
      await t.pump();
      expect(close.hitTestable(), findsOneWidget);
      expect(ModalRoute.of(t.element(close))!.animation!.isCompleted, isTrue);
      bool detail() => t
          .widgetList<Image>(find.byType(Image))
          .any((i) => i.image is MemoryImage);
      for (int i = 0; i < 250 && !detail(); i++) {
        await cycle();
      }
      expect(detail(), true);
      final previewCenter = t.getCenter(find.byType(Scaffold).last);
      final pull = await t.startGesture(previewCenter);
      await pull.moveBy(const Offset(0, 30));
      await pull.moveBy(const Offset(0, 55));
      await t.pump();
      await pull.cancel();
      await t.pumpAndSettle();
      expect(close, findsOneWidget);
      await t.dragFrom(previewCenter, const Offset(0, 210));
      await t.pump();
      await t.pumpAndSettle();
      expect(t.getTopLeft(target), before);
      expect(find.text('Editor'), findsNothing);
      final againA = await t.startGesture(center - const Offset(8, 0));
      final againB = await t.startGesture(center + const Offset(8, 0));
      await againA.moveBy(const Offset(-70, 0));
      await againB.moveBy(const Offset(70, 0));
      await againA.up();
      await againB.up();
      await t.pumpAndSettle();
      final middle = t.getCenter(find.byType(Scaffold).last);
      final left = await t.startGesture(
        middle - const Offset(90, 0),
        pointer: 31,
      );
      final right = await t.startGesture(
        middle + const Offset(90, 0),
        pointer: 32,
      );
      await left.moveTo(middle - const Offset(10, 0));
      await right.moveTo(middle + const Offset(10, 0));
      await left.up();
      await right.up();
      await t.pumpAndSettle();
      expect(find.byTooltip('Close preview'), findsNothing);
      expect(t.getTopLeft(target), before);
    },
  );
}
