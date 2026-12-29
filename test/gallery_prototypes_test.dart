import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_sort.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/prototype_board.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/sample_drawings.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/prototype_cleanup.dart';

final _group = find.byKey(const ValueKey('gallery-prototypes'));

Future<void> _waitFor(WidgetTester t, Finder target) async {
  // Both the gallery index and the shelf read real files between widget pumps.
  for (var i = 0; i < 300; i++) {
    await t.pump(const Duration(milliseconds: 24));
    final hits = target.evaluate();
    if (hits.length == 1 &&
        ModalRoute.of(hits.single)?.animation?.isCompleted == true &&
        find.byType(LinearProgressIndicator).evaluate().isEmpty) {
      await t.pumpAndSettle();
      if (target.evaluate().length == 1) return;
    }
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Timed out waiting for $target');
}

Future<void> _home(WidgetTester t, Directory support, Size size) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    MaterialApp(
      home: GalleryPage(
        supportDirectory: support,
        editor: (_) => throw StateError('Unexpected drawing editor'),
      ),
    ),
  );
  await _waitFor(t, _group);
}

void main() {
  late Directory support, prototypes;
  late GalleryStore store;
  setUp(() {
    support = Directory.systemTemp.createTempSync('gallery-prototypes-');
    store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    prototypes = Directory('${store.root.path}/prototypes');
  });
  tearDown(() {
    if (support.existsSync()) support.deleteSync(recursive: true);
  });

  testWidgets('empty gallery offers a new prototype even without Samples', (
    t,
  ) async {
    await t.runAsync(() async {
      await store.initialize();
      await SampleLibrary(store).remove();
    });
    await _home(t, support, const Size(360, 760));
    await t.tap(_group);
    await _waitFor(t, find.text('New prototype'));
    await t.tap(find.text('New prototype'));
    final name = find.widgetWithText(TextField, 'Prototype name');
    await _waitFor(t, name);
    await t.enterText(name, 'Tickets');
    await t.tap(find.text('Create'));
    await _waitFor(t, find.byType(PrototypeBoard));
    await t.binding.handlePopRoute();
    await _waitFor(t, find.widgetWithText(ListTile, 'Tickets'));
    await t.binding.handlePopRoute();
    await _waitFor(t, _group);
    await t.runAsync(() async {
      expect((await PrototypeProject.list(prototypes)).single.title, 'Tickets');
      expect(await store.list(), isEmpty);
    });
    await disposePrototypeFixture(t, support);
  });

  testWidgets('tablet grouped empty section opens the new board form', (
    t,
  ) async {
    await t.runAsync(() async {
      await store.initialize();
      final layout = GalleryLayout(store.root);
      layout.view = (
        sort: GallerySort.manual,
        descending: false,
        grouped: true,
      );
      await layout.save();
    });
    await _home(t, support, const Size(800, 1024));
    expect(find.text('Prototypes'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('gallery-new-prototype')));
    await _waitFor(t, find.widgetWithText(TextField, 'Prototype name'));
    await t.binding.handlePopRoute();
    await _waitFor(t, _group);
    expect(await t.runAsync(() => PrototypeProject.list(prototypes)), isEmpty);
    await disposePrototypeFixture(t, support);
  });

  for (final grouped in [false, true]) {
    final kind = grouped ? PointerDeviceKind.mouse : PointerDeviceKind.touch;
    testWidgets('gallery opens existing linked pages with ${kind.name}', (
      t,
    ) async {
      final layout = GalleryLayout(store.root);
      final project = (await t.runAsync(() async {
        await store.initialize();
        for (final name in ['Sketch', 'Walk cycle']) {
          final item = await store.create(
            name,
            initializeDrawing: (file) async {
              final drawing = Sketch(width: 96, height: 64);
              if (name == 'Walk cycle') drawing.addFrame();
              await SketchStore(file).save(drawing);
              await saveGalleryThumbnail(drawing, file);
            },
          );
          layout.order.add(item.id);
        }
        layout.view = (
          sort: GallerySort.manual,
          descending: false,
          grouped: grouped,
        );
        await layout.save();
        final book = await PrototypeProject.create(
          prototypes,
          'Checkout',
          width: 240,
          height: 400,
        );
        final page = await book.add('Receipt', const Offset(280, 0));
        await book.putLink(
          book.start,
          page.id,
          const Rect.fromLTWH(.1, .3, .5, .2),
        );
        return book;
      }))!;
      final id = project.directory.uri.pathSegments.lastWhere(
        (s) => s.isNotEmpty,
      );
      final board = find.byKey(ValueKey('gallery-prototype:$id'));
      final index = File('${project.directory.path}/prototype.json');
      final original = index.readAsBytesSync();
      final organization = File('${store.root.path}/organization.json');
      final originalLayout = organization.readAsBytesSync();

      Future<void> open(Finder target) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target, kind: kind);
      }

      await _home(
        t,
        support,
        grouped ? const Size(1280, 1024) : const Size(390, 830),
      );
      expect(find.text('Samples'), findsOneWidget);
      expect(find.text('Sketch'), findsOneWidget);
      expect(find.text('Walk cycle'), findsOneWidget);
      expect(find.text('Prototypes'), findsOneWidget);
      if (grouped) {
        expect(find.text('Animations'), findsOneWidget);
        expect(find.text('Checkout'), findsOneWidget);
        expect(
          t.getTopLeft(_group).dy,
          greaterThan(t.getBottomLeft(find.text('Walk cycle')).dy),
        );
        expect(
          t.getTopLeft(board).dy,
          greaterThanOrEqualTo(t.getBottomLeft(_group).dy),
        );
        await open(board);
      } else {
        expect(board, findsNothing);
        await open(_group);
        await _waitFor(t, find.widgetWithText(ListTile, 'Checkout'));
        await open(find.text('Checkout'));
      }
      await _waitFor(t, find.byType(PrototypeBoard));
      final opened = t
          .widget<PrototypeBoard>(find.byType(PrototypeBoard))
          .project;
      expect(opened.start, project.start);
      expect(opened.pages, hasLength(2));
      expect(
        opened.page(opened.start).links.single.target,
        project.pages.last.id,
      );
      await t.binding.handlePopRoute();
      if (!grouped) {
        await _waitFor(t, find.widgetWithText(ListTile, 'Checkout'));
        expect(find.byType(PrototypeShelf), findsOneWidget);
        await t.binding.handlePopRoute();
      }
      await _waitFor(t, _group);
      if (grouped) {
        await open(find.text('Prototypes'));
        await _waitFor(t, find.byType(PrototypeShelf));
        await _waitFor(t, find.widgetWithText(ListTile, 'Checkout'));
        await t.binding.handlePopRoute();
        await _waitFor(t, _group);
      }

      await t.tap(find.byTooltip('Gallery options'), kind: kind);
      await t.pumpAndSettle();
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Prototypes'),
        findsNothing,
      );
      await t.tap(find.text('Select drawings'), kind: kind);
      await t.pumpAndSettle();
      // Keep non-drawing cells in place so Samples and other stacks do
      // not jump. They cannot open, select, or contribute export entries.
      expect(_group, findsOneWidget);
      expect(board, grouped ? findsOneWidget : findsNothing);
      await open(_group);
      if (grouped) await open(board);
      expect(find.byType(PrototypeBoard), findsNothing);
      expect(find.byType(PrototypeShelf), findsNothing);
      expect(find.text('0 selected'), findsOneWidget);
      final first = find.byKey(ValueKey('drop-${layout.order.first}'));
      if (first.evaluate().isEmpty) {
        await t.scrollUntilVisible(first, -300, scrollable: find.descendant(
          of: find.byType(GridView), matching: find.byType(Scrollable),
        ).first);
      }
      await open(first);
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await t.tap(find.byTooltip('Cancel selection'), kind: kind);
      await _waitFor(t, _group);
      expect(board, grouped ? findsOneWidget : findsNothing);

      await t.runAsync(() async {
        expect(await PrototypeProject.list(prototypes), hasLength(1));
        expect(
          (await store.list()).map((p) => p.id),
          unorderedEquals(layout.order),
        );
      });
      expect(index.readAsBytesSync(), original);
      expect(organization.readAsBytesSync(), originalLayout);
      await disposePrototypeFixture(t, support);
    });
  }
}
