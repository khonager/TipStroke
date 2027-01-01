import 'package:ink_lab/timeline_panel.dart' show TimelinePanel;
import 'package:ink_lab/page_browser.dart' show PageControls;
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerScrollEvent;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/prototype_board.dart';
import 'package:ink_lab/prototype_links.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/prototype_cleanup.dart';

Future<void> until(WidgetTester t, bool Function() done, String detail) async {
  for (var n = 0; n < 360; n++) {
    await t.pump(const Duration(milliseconds: 24));
    if (done()) {
      await t.pump(const Duration(milliseconds: 380));
      return;
    }
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail(
    'Timed out on $detail. ${t.widgetList<Text>(find.byType(Text)).map((e) => e.data).take(22)}',
  );
}

Finder key(String name) => find.byKey(ValueKey('prototype-$name'));

void main() {
  testWidgets('project mode switch shows only one desk and opens real editors', (t) async {
    final support = Directory.systemTemp.createTempSync('mode-flow-');
    addTearDown(() { if (support.existsSync()) support.deleteSync(recursive:true); });
    final board = (await t.runAsync(() async {
      final b = await PrototypeProject.create(support,'Mode study',width:120,height:150);
      await b.add('Two',const Offset(300,0));
      return b;
    }))!;
    await t.pumpWidget(MaterialApp(theme:tipStrokeTheme(),home:PrototypeBoard(
      project:board,preferencesRoot:support,
      editor:(p)=>p.book == null ? DrawingPage(mode:p.mode,sketchFile:p.sketchFile,brushDirectory:support)
          : BookEditor(book:p.book!, title:p.name),
    )));
    await t.pumpAndSettle();
    Future<void> change(String label, Finder ready) async {
      await t.tap(find.byTooltip('Project mode'));
      await t.pumpAndSettle();
      await t.tap(find.text(label).last);
      await until(t,()=>ready.evaluate().isNotEmpty,label);
    }
    await change('Animation',find.text('Animation · Mode study'));
    await until(t,()=>board.mode==ProjectMode.animation,'animation');
    expect(find.byTooltip('Play prototype'),findsNothing);
    Future<void> pageAction(String label) async {
      await t.tap(find.byTooltip('Options for Page 3'));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    await t.tap(find.byTooltip('Add shared page'));
    await until(t,()=>find.text('Page 3').evaluate().isNotEmpty,'add in animation');
    final added = board.pages.last.id;
    await pageAction('Move earlier');
    await until(t,()=>board.pages[1].id==added && t.widget<ListTile>(find.widgetWithText(ListTile,'Two')).enabled && t.getTopLeft(find.text('Two')).dy > t.getTopLeft(find.text('Page 3')).dy,'move shared page');
    expect(board.mode, ProjectMode.animation);
    await t.tap(find.text('Two'));
    await until(t,()=>find.byType(TimelinePanel).evaluate().isNotEmpty,'timeline editor');
    expect(t.widget<DrawingPage>(find.byType(DrawingPage)).mode,ProjectMode.animation);
    await t.binding.handlePopRoute();
    await until(t,()=>find.byType(DrawingPage).evaluate().isEmpty && find.byTooltip('Project mode').evaluate().isNotEmpty,'desk');
    await change('Comic',find.text('Open comic'));
    await pageAction('Delete page');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(board.pages[1].id,added);
    await pageAction('Delete page');
    await t.tap(find.text('Delete'));
    await until(t,()=>find.text('Page 3').evaluate().isEmpty && t.widget<ListTile>(find.widgetWithText(ListTile,'Open comic')).enabled,'delete in comic');
    expect(board.mode, ProjectMode.comic);
    expect(board.pages.length,2);
    await t.tap(find.text('Open comic'));
    await until(t,()=>find.byType(PageControls).evaluate().isNotEmpty,'comic editor');
    expect(find.byType(TimelinePanel), findsNothing);
    expect(t.widget<DrawingPage>(find.byType(DrawingPage)).mode,ProjectMode.comic);
    await t.binding.handlePopRoute();
    await until(t,()=>find.byType(DrawingPage).evaluate().isEmpty && find.text('Open comic').evaluate().isNotEmpty,'comic');
    await change('Prototype',find.byTooltip('Play prototype'));
    expect(find.text('Open comic'),findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  for (final authored in [false, true]) {
    testWidgets(
      'Drawing turns with the phone, preserving ${authored ? "both authored layouts" : "the original file"}',
      (t) async {
        const portrait = Size(460, 920), landscape = Size(920, 460);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = portrait;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final support = Directory.systemTemp.createTempSync('turn-screen-');
        addTearDown(() {
          if (support.existsSync()) support.deleteSync(recursive: true);
        });
        final book = (await t.runAsync(() async {
          final book = await PrototypeProject.create(
            support,
            'Tour',
            width: 240,
            height: 400,
          );
          if (authored) await book.addAlternate(book.start);
          return book;
        }))!;
        final home = book.start;
        final file = book.artwork(home);
        await t.pumpWidget(
          MaterialApp(
            theme: tipStrokeTheme(),
            home: PrototypeBoard(
              preferencesRoot: support,
              project: book,
              editor: (p) => DrawingPage(
                sketchFile: p.sketchFile,
                brushDirectory: support,
                title: p.name,
              ),
            ),
          ),
        );
        await t.tap(find.text('Draw'));
        final surface = find.byKey(const ValueKey('drawing-surface'));
        dynamic editor() => t.state(find.byType(DrawingPage));
        dynamic paper() => editor().surface.currentState;
        Future<void> check({required bool turned}) async {
          final target = book.artwork(home, alternate: turned && authored);
          final turns = turned && !authored ? 1 : 0;
          await until(
            t,
            () =>
                surface.evaluate().length == 1 &&
                t
                        .widget<DrawingPage>(find.byType(DrawingPage))
                        .sketchFile!
                        .path ==
                    target.path &&
                paper().fittedTurns == turns,
            'orientation $turned',
          );
          expect((
            editor().doc.width,
            editor().doc.height,
          ), turned && authored ? (400, 240) : (240, 400));
          expect(editor().doc.galleryRotationQuarterTurns, 0);
          final p = paper();
          final scale = p.base * p.zoom as double;
          final view = t.getSize(surface);
          final coords = <Offset>[];
          for (final x in [0.0, editor().doc.width.toDouble() as double]) {
            for (final y in [0.0, editor().doc.height.toDouble() as double]) {
              final point =
                  (p.origin as Offset) +
                  (p.rotate(Offset(x, y) * scale, p.rotation) as Offset);
              expect(
                (Offset.zero & view).inflate(.001).contains(point),
                isTrue,
              );
              expect(
                ((p.logical(point) as Offset) - Offset(x, y)).distance,
                lessThan(.0001),
              );
              coords.add(point);
            }
          }
          final bounds = Rect.fromPoints(coords.first, coords.last);
          expect(
            bounds.size.aspectRatio,
            closeTo(turned ? 400 / 240 : 240 / 400, .0001),
          );
        }

        await check(turned: false);
        await t.dragFrom(
          t.getCenter(surface) - const Offset(14, 0),
          const Offset(28, 0),
        );
        await t.pump();
        expect(editor().doc.tiles, isNotEmpty);
        t.view.physicalSize = landscape;
        await check(turned: true);
        if (authored) expect(editor().doc.tiles, isEmpty);
        await t.dragFrom(
          t.getCenter(surface) + const Offset(0, 25),
          const Offset(16, 0),
        );
        await t.pump();
        expect(editor().doc.tiles, isNotEmpty);
        t.view.physicalSize = portrait;
        await check(turned: false);
        expect(editor().doc.tiles, isNotEmpty);
        await t.binding.handlePopRoute();
        await until(
          t,
          () =>
              find.byType(DrawingPage).evaluate().isEmpty &&
              t.widget<IconButton>(key('layout')).onPressed != null,
          'final checkpoint',
        );
        expect(book.hasAlternate(home), authored);
        await t.runAsync(() async {
          final original = Sketch();
          expect(await SketchStore(file).open(original), isTrue);
          expect(original.galleryRotationQuarterTurns, 0);
          expect(original.tiles, isNotEmpty);
          if (authored) {
            final other = Sketch();
            expect(
              await SketchStore(book.artwork(home, alternate: true))
                  .open(other),
              isTrue,
            );
            expect((other.width, other.height), (400, 240));
            expect(other.tiles, isNotEmpty);
          }
        });
        await disposePrototypeFixture(t, support);
      },
    );
  }

  testWidgets(
    'Create, draw, link, play three screens and reopen from Drawings',
    (t) async {
      final support = Directory.systemTemp.createTempSync('prototype-flow-');
      addTearDown(() {
        if (support.existsSync()) support.deleteSync(recursive: true);
      });
      final root = Directory('${support.path}/flutter-ink-lab');
      await t.binding.setSurfaceSize(const Size(992, 742));
      addTearDown(() => t.binding.setSurfaceSize(null));
      Future<void> start() async {
        await t.pumpWidget(
          MaterialApp(
            theme: tipStrokeTheme(),
            home: GalleryPage(
              supportDirectory: support,
              editor: (p) => DrawingPage(
                sketchFile: p.sketchFile,
                brushDirectory: p.preferencesRoot,
                title: p.name,
              ),
            ),
          ),
        );
        await until(
          t,
          () =>
              find.byTooltip('Gallery options').evaluate().isNotEmpty &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty,
          'opening gallery',
        );
      }

      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pump();
        await t.pump(const Duration(milliseconds: 440));
        await t.pump();
      }

      await start();
      await tap(find.text('New drawing'));
      await until(
        t,
        () => find.text('Single canvas').evaluate().isNotEmpty,
        'new drawing',
      );
      await tap(find.text('Single canvas'));
      await tap(find.text('Prototype · linked pages').last);
      await t.enterText(
        find.widgetWithText(TextField, 'Prototype name'),
        'Ticket machine',
      );
      await t.enterText(find.widgetWithText(TextField, 'Width'), '240');
      await t.enterText(find.widgetWithText(TextField, 'Height'), '400');
      await t.pump();
      await tap(find.text('Create'));
      await until(
        t,
        () => find.byType(PrototypeBoard).evaluate().isNotEmpty,
        'board',
      );
      PrototypeProject book() =>
          t.widget<PrototypeBoard>(find.byType(PrototypeBoard)).project;
      final project = book();
      expect(project.title, 'Ticket machine');
      expect(project.width, 240);
      final first = project.start;
      await tap(find.text('Draw'));
      final surface = find.byKey(const ValueKey('drawing-surface'));
      await until(t, () => surface.evaluate().isNotEmpty, 'drawing');
      expect(
        t.widget<DrawingPage>(find.byType(DrawingPage)).brushDirectory?.path,
        root.path,
      );
      await t.dragFrom(
        t.getCenter(surface) - const Offset(32, 0),
        const Offset(64, 0),
      );
      await t.pump();
      Future<void> pinch(Offset center, double start, double end) async {
        final a = await t.startGesture(center - Offset(start, 0), pointer: 11);
        final b = await t.startGesture(center + Offset(start, 0), pointer: 12);
        for (var i = 1; i <= 6; i++) {
          final extent = start + (end - start) * i / 6;
          await a.moveTo(center - Offset(extent, 0));
          await b.moveTo(center + Offset(extent, 0));
          await t.pump(const Duration(milliseconds: 60));
        }
        await a.up();
        await b.up();
        await t.pump();
      }

      await pinch(t.getCenter(surface), 148, 38);
      await until(
        t,
        () =>
            find.byType(PrototypeBoard).evaluate().isNotEmpty &&
            find.byType(DrawingPage).evaluate().isEmpty &&
            t
                    .widget<TextButton>(find.widgetWithText(TextButton, 'Page'))
                    .onPressed !=
                null,
        'saving drawing',
      );
      final persisted = Sketch();
      await t.runAsync(() async {
        expect(
          await SketchStore(project.artwork(first)).open(persisted),
          isTrue,
        );
      });
      expect(persisted.width, 240);
      expect(persisted.tiles, isNotEmpty);
      for (var i = 2; i <= 3; i++) {
        await tap(find.text('Page'));
        await until(
          t,
          () =>
              project.pages.length == i &&
              t
                      .widget<TextButton>(
                        find.widgetWithText(TextButton, 'Page'),
                      )
                      .onPressed !=
                  null,
          'add page $i',
        );
      }
      expect(project.start, first);
      final second = project.pages[1].id;
      await pinch(t.getCenter(key('page:$second')), 32, 119);
      await until(
        t,
        () => surface.evaluate().isNotEmpty,
        'zoom into second page',
      );
      expect(find.byType(DrawingPage), findsOneWidget);
      expect(
        t.widget<DrawingPage>(find.byType(DrawingPage)).sketchFile!.path,
        project.artwork(second).path,
      );
      await t.binding.handlePopRoute();
      await until(
        t,
        () =>
            find.byType(DrawingPage).evaluate().isEmpty &&
            t
                    .widget<TextButton>(find.widgetWithText(TextButton, 'Page'))
                    .onPressed !=
                null,
        'save and close second',
      );
      await tap(find.byTooltip('Fit pages'));
      final before = project.artwork(first).readAsBytesSync();
      Future<void> select(int i) async {
        await t.pumpAndSettle();
        await tap(key("page:${project.pages[i].id}"));
        await t.pump();
      }

      for (final i in [0, 1, 2]) {
        await select(i);
        await tap(find.text('Links'));
        await until(
          t,
          () => key('artwork').evaluate().isNotEmpty,
          'open links',
        );
        final bounds = t.getRect(key('artwork'));
        final delta = Offset(bounds.width * .36, bounds.height * .23);
        await t.dragFrom(bounds.center - delta, delta * 2);
        await t.pumpAndSettle();
        await tap(key('target:${project.pages[(i + 1) % 3].id}'));
        await until(
          t,
          () =>
              project.pages[i].links.length == 1 &&
              t.widget<IconButton>(key('close')).onPressed != null,
          'saving link',
        );
        await tap(key('close'));
        await t.pumpAndSettle();
      }
      expect(project.artwork(first).readAsBytesSync(), before);
      await tap(find.byTooltip('Play prototype'));
      for (final i in [0, 1, 2, 0]) {
        await until(
          t,
          () => key('artwork').evaluate().isNotEmpty,
          'page $i in play',
        );
        expect(find.text(project.pages[i].title), findsOneWidget);
        expect(find.byType(DrawingPage), findsNothing);
        expect(
          key('hotspot:${project.pages[i].links.single.id}'),
          findsNothing,
        );
        if (i != 0 || t.widget<IconButton>(key('play-back')).onPressed == null)
          await tap(key('artwork'));
      }
      await tap(key('close'));
      await t.pumpAndSettle();
      expect(find.byType(PrototypeLinks), findsNothing);
      await t.binding.handlePopRoute();
      await until(
        t,
        () =>
            find.text('Ticket machine').evaluate().isNotEmpty &&
            find.byType(PrototypeBoard).evaluate().isEmpty,
        'shelf',
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      await t.binding.setSurfaceSize(const Size(360, 740));
      await start();
      expect(find.byKey(const ValueKey('gallery-prototypes')), findsNothing);
      await until(
        t,
        () => find.text('Ticket machine').evaluate().isNotEmpty,
        'reopen',
      );
      await tap(find.byKey(ValueKey('gallery-prototype:${project.directory.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}')));
      await until(
        t,
        () => find.byType(PrototypeBoard).evaluate().isNotEmpty,
        'reading the selected board',
      );
      expect(book().start, first);
      expect(
        book().pages.map((p) => p.links.single.target),
        project.pages.map((p) => p.links.single.target),
      );
      expect(book().artwork(first).readAsBytesSync(), before);
      final reopened = book();
      await tap(key('layout'));
      await tap(find.text('Add layout'));
      await until(
        t,
        () =>
            reopened.hasAlternate(first) &&
            t.widget<IconButton>(key('layout')).onPressed != null,
        'author landscape page',
      );
      expect(find.byTooltip('Use portrait layout'), findsOneWidget);
      await tap(find.text('Draw'));
      await until(t, () => surface.evaluate().isNotEmpty, 'landscape drawing');
      final landscape = reopened.artwork(first, alternate: true);
      expect(
        t.widget<DrawingPage>(find.byType(DrawingPage)).sketchFile!.path,
        landscape.path,
      );
      await t.dragFrom(
        t.getCenter(surface) - const Offset(24, 0),
        const Offset(48, 0),
      );
      await t.pump();
      await t.binding.handlePopRoute();
      await until(
        t,
        () =>
            find.byType(DrawingPage).evaluate().isEmpty &&
            t.widget<IconButton>(key('layout')).onPressed != null,
        'save landscape',
      );
      final alt = Sketch();
      await t.runAsync(() async {
        expect(await SketchStore(landscape).open(alt), isTrue);
      });
      expect((alt.width, alt.height), (400, 240));
      expect(alt.tiles, isNotEmpty);
      await tap(find.text('Links'));
      await until(
        t,
        () => key('artwork').evaluate().isNotEmpty,
        'alternate links',
      );
      expect(t.getSize(key('artwork')).aspectRatio, closeTo(400 / 240, .01));
      await tap(key('close'));
      await t.pumpAndSettle();
      await tap(key('layout'));
      expect(find.byTooltip('Use landscape layout'), findsOneWidget);
      expect(reopened.artwork(first).readAsBytesSync(), before);

      await t.runAsync(() async {
        expect(await GalleryStore(root).list(), isEmpty);
      });
      await disposePrototypeFixture(t, support);
    },
  );

  testWidgets(
    'Board pans, zooms, repositions and edits independently of page ink on a phone',
    (t) async {
      final support = Directory.systemTemp.createTempSync('prototype-layout-');
      addTearDown(() {
        if (support.existsSync()) support.deleteSync(recursive: true);
      });
      await t.binding.setSurfaceSize(const Size(360, 680));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final book = (await t.runAsync(() async {
        final doc = await PrototypeProject.create(
          support,
          'Travel',
          width: 144,
          height: 220,
        );
        final p = await doc.add('Map', const Offset(225, 0));
        await doc.putLink(doc.start, p.id, const Rect.fromLTWH(.1, .2, .7, .2));
        return doc;
      }))!;
      final home = book.start;
      final map = book.pages.last.id;
      final original = book.artwork(home).readAsBytesSync();
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          home: PrototypeBoard(
            project: book,
            preferencesRoot: support,
            editor: (_) => throw StateError('Unexpected draw'),
          ),
        ),
      );
      final tile = key('page:$map'), board = key('board');
      final originalPos = t.getCenter(tile);
      await t.dragFrom(
        t.getTopLeft(board) + const Offset(24, 24),
        const Offset(36, 0),
      );
      await t.pump();
      expect(t.getCenter(tile).dx, greaterThan(originalPos.dx));
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: t.getCenter(board),
          scrollDelta: const Offset(0, -140),
        ),
      );
      await t.pump();
      expect(t.getSize(tile).width, greaterThan(113));
      await t.tap(find.byTooltip('Fit pages'));
      await t.pumpAndSettle();
      final pos = book.page(map).position;
      await t.drag(tile, const Offset(0, 65));
      Future<void> saved(bool Function() condition) async {
        await until(
          t,
          () =>
              condition() &&
              t
                      .widget<TextButton>(
                        find.widgetWithText(TextButton, 'Page'),
                      )
                      .onPressed !=
                  null,
          'save board',
        );
      }

      await saved(() => book.page(map).position.dy > pos.dy);
      Future<void> menu(String option) async {
        await t.tap(find.byTooltip('Page options'));
        await t.pumpAndSettle();
        await t.tap(find.text(option));
        await t.pumpAndSettle();
      }

      await menu('Rename page');
      await t.enterText(find.byType(TextFormField), 'Stations');
      await t.tap(find.text('Save'));
      await saved(() => book.page(map).title == 'Stations');
      await menu('Set as start page');
      await saved(() => book.start == map);
      await menu('Move earlier');
      await saved(() => book.pages.first.id == map);
      await menu('Duplicate page');
      await saved(() => book.pages.length == 3);
      await menu('Delete page');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(book.pages.length, 3);
      await menu('Delete page');
      await t.tap(find.text('Delete'));
      await saved(() => book.pages.length == 2);
      final loaded = (await t.runAsync(
        () => PrototypeProject.open(book.directory),
      ))!;
      expect(loaded.pages.first.id, map);
      expect(loaded.page(home).links.single.target, map);
      expect(loaded.start, map);
      expect(loaded.page(map).title, 'Stations');
      expect(loaded.page(map).position.dy, greaterThan(pos.dy));
      expect(loaded.artwork(home).readAsBytesSync(), original);
      await t.binding.setSurfaceSize(const Size(900, 450));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await disposePrototypeFixture(t, support);
    },
  );
}
