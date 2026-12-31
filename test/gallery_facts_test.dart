import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_facts.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_masonry.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_sort.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/studio_activity.dart';
import 'package:ink_lab/year_review.dart';

import 'support/pending_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late GalleryStore store;
  setUp(() {
    support = Directory.systemTemp.createTempSync('tipstroke-info');
    store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
  });
  tearDown(() => support.deleteSync(recursive: true));

  Future<GalleryProject> make(String title, Sketch s) =>
      store.create(title, initializeDrawing: (f) => SketchStore(f).save(s));

  Sketch painted() {
    final s = Sketch(width: 128, height: 96)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct;
    s.addLayer();
    s.start(const Offset(20, 20), 1, 0, 0);
    s.finish();
    return s;
  }

  test('inspect all cels and hidden layers without relying on a cover or tracking activity', () async {
    await store.initialize();
    final inspector = GalleryInspector(metadata: true, storage: true);
    final empty = await make(
      'Empty',
      Sketch(width: 128, height: 96)..addLayer(),
    );
    final hidden = await make('Hidden', painted()..setLayerVisible(1, false));
    final animation = await make('Earlier', painted()..addFrame());
    final damaged = await store.create(
      'Damaged',
      initializeDrawing: (f) async {
        await f.writeAsString('oops');
      },
    );
    await File('${empty.directory.path}/test.sidecar')
        .writeAsBytes(List.filled(345, 0));
    final result = await Future.wait(
      [empty, hidden, animation, damaged].map(inspector.read),
    );
    expect(result.map((f) => f.content), [
      DrawingContent.empty,
      DrawingContent.hidden,
      DrawingContent.drawn,
      null,
    ]);
    expect(result[0].layers, 2);
    expect(result[2].frames, 2);
    expect(result[1].label(GalleryField.dimensions), '128 × 96 px');
    final bytes = empty.directory
        .listSync(recursive: true)
        .whereType<File>()
        .fold<int>(0, (n, f) => n + f.lengthSync());
    expect(result[0].bytes, bytes);
    expect(result[0].label(GalleryField.storage), GalleryFacts.size(bytes));
    final light = await GalleryInspector(
      metadata: true,
      storage: false,
    ).read(hidden);
    expect(light.bytes, isNull);
    expect(
      File('${store.root.path}/studio-activity.json').existsSync(),
      isFalse,
    );
  });

  test(
    'the cover page can be blank even if a different comic page contains paint',
    () async {
      await store.initialize();
      final book = await store.create(
        'Pages',
        initializeDrawing: (f) async {
          final book = await PageBook.create(
            f.parent,
            128,
            96,
            PageLayout.right,
          );
          final page = book.artwork(book.currentId);
          final s = Sketch();
          final disk = SketchStore(page);
          await disk.open(s);
          s.start(const Offset(42, 40), 1, 0, 0);
          s.finish();
          await disk.save(s);
          await book.edit('add');
        },
      );
      final f = await GalleryInspector(
        metadata: true,
        storage: false,
      ).read(book);
      expect(f.content, DrawingContent.drawn);
      expect(f.pages, 2);
      expect(f.layers, 2);
    },
  );

  test('explicitly hiding all gallery fields survives reopening', () async {
    await store.initialize();
    final layout = GalleryLayout(store.root);
    expect(layout.fields, defaultGalleryFields);
    layout.fields = {};
    await layout.save();
    final next = GalleryLayout(store.root);
    await next.load();
    expect(next.fields, isEmpty);
  });

  testWidgets(
    'drawing info previews on real cards, cancels and saves on a phone',
    (t) async {
      await t.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.runAsync(() async {
        await store.initialize();
        await make('Nothing yet', Sketch(width: 120, height: 96));
        await make('Secret', painted()..setLayerVisible(1, false));
      });
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 600 && finder.evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
        expect(finder, findsWidgets);
      }

      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: support,
            editor: (_) => const SizedBox(),
          ),
        ),
      );
      await waitFor(find.text('Secret'));
      expect(find.text('Empty'), findsNothing);
      Future<void> open() async {
        await t.tap(find.byTooltip('Gallery options'));
        await t.pumpAndSettle();
        await t.tap(find.text('Drawing info'));
        await t.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      }

      Future<void> field(String label) async {
        final chip = find.widgetWithText(FilterChip, label);
        await t.ensureVisible(chip);
        await t.pumpAndSettle();
        await t.tap(chip);
        await t.pump();
      }

      await open();
      await field('Name');
      expect(find.text('Secret'), findsNothing);
      await field('Content');
      await waitFor(find.text('Hidden artwork'));
      expect(find.text('Empty'), findsOneWidget);
      await t.tap(find.byTooltip('Cancel drawing info'));
      await t.pumpAndSettle();
      expect(find.text('Secret'), findsOneWidget);
      expect(find.text('Empty'), findsNothing);
      await open();
      for (final label in [
        'Date',
        'Content',
        'File size',
        'Layers',
        'Dimensions',
        'Frames / pages',
        'Active time',
      ]) {
        await field(label);
      }
      await waitFor(find.text('2 layers'));
      expect(find.text('1 frame'), findsNWidgets(2));
      expect(find.text('128 × 96 px'), findsOneWidget);
      await t.tap(find.text('Apply'));
      await t.pump();
      await waitFor(find.byTooltip('Gallery options'));
      final saved = GalleryLayout(store.root);
      await t.runAsync(saved.load);
      expect(
        saved.fields,
        GalleryField.values.toSet()..remove(GalleryField.modified),
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('drawing info keeps pinch resizing live before and after Apply', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.runAsync(() async {
      await store.initialize();
      for (var n = 0; n < 12; n++) {
        await make('Card $n', Sketch(width: 128, height: 96));
      }
      final layout = GalleryLayout(store.root)..previewSize = .55;
      await layout.save();
    });
    final grid = find.byType(GridView);
    GalleryMasonryDelegate cards() =>
        t.widget<GridView>(grid).gridDelegate as GalleryMasonryDelegate;
    await t.pumpWidget(MaterialApp(
      home: GalleryPage(supportDirectory: support, editor: (_) => const SizedBox()),
    ));
    for (var n = 0; n < 600 && grid.evaluate().isEmpty; n++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(grid, findsOneWidget);
    Future<void> pinch(double from, double to) async {
      final center = t.getCenter(grid);
      final a = await t.startGesture(center - Offset(from, 0));
      final b = await t.startGesture(center + Offset(from, 0));
      await a.moveTo(center - Offset(to, 0));
      await b.moveTo(center + Offset(to, 0));
      await a.up();
      await b.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      expect(find.byTooltip('Close preview'), findsNothing);
      expect(t.takeException(), isNull);
    }

    await t.tap(find.byTooltip('Gallery options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Drawing info'));
    await t.pumpAndSettle();
    for (final field in GalleryField.values.where((f) => !defaultGalleryFields.contains(f))) {
      final chip = find.widgetWithText(FilterChip, field.label);
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      await t.tap(chip);
      await t.pump();
    }
    final initial = cards().previewSize;
    await pinch(120, 65);
    expect(cards().previewSize, lessThan(initial));
    final smaller = cards().previewSize;
    await pinch(65, 120);
    expect(cards().previewSize, greaterThan(smaller));
    expect(find.text('Drawing info'), findsOneWidget);
    final dynamic gallery = t.state(find.byType(GalleryPage));
    await finishIO(t, (gallery.layout as GalleryLayout).drained);
    await t.tap(find.text('Apply'));
    await t.pump();
    final enabledMenu = find.byWidgetPredicate((w) =>
        w is PopupMenuButton<String> && w.tooltip == 'Gallery options' && w.enabled);
    for (var n = 0; n < 600 && enabledMenu.evaluate().isEmpty; n++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(enabledMenu, findsOneWidget);
    final applied = cards().previewSize;
    await pinch(120, 65);
    expect(cards().previewSize, lessThan(applied));
    await finishIO(t, (gallery.layout as GalleryLayout).drained);
    final saved = GalleryLayout(store.root);
    await t.runAsync(saved.load);
    expect(saved.fields, GalleryField.values.toSet());
    expect(saved.previewSize, closeTo(cards().previewSize, .001));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('year review counts saved projects only when expanded', (
    t,
  ) async {
    final project = (await t.runAsync(() async {
      await store.initialize();
      return make('Blank', Sketch(width: 80, height: 80));
    }))!;
    await t.pumpWidget(
      MaterialApp(
        home: YearReview(
          projects: {project: DateTime.now()},
          activity: StudioActivity(File('${support.path}/activity')),
          names: const {},
        ),
      ),
    );
    expect(find.text('1 empty project'), findsNothing);
    await t.tap(find.text('Project details'));
    for (
      var i = 0;
      i < 400 && find.text('1 empty project').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('1 empty project'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('grouped reorder reserves the actual portrait slot until drop', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(800, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    late GalleryProject tall, wide, other;
    await t.runAsync(() async {
      await store.initialize();
      tall = await make('Tall', Sketch(width: 120, height: 200));
      wide = await make('Wide', Sketch(width: 200, height: 100));
      other = await make(
        'Animation',
        Sketch(width: 128, height: 128)..addFrame(),
      );
      final layout = GalleryLayout(store.root);
      layout.view = (
        sort: GallerySort.manual,
        descending: false,
        grouped: true,
      );
      layout.order.addAll([tall.id, wide.id, other.id]);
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
    for (var i = 0; i < 600 && find.text('Tall').evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    await t.tap(find.byTooltip('Gallery options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reorder'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    Finder slot(GalleryProject project) =>
        find.byKey(ValueKey('drop-${project.id}'));
    final original = t.getRect(slot(tall));
    final dest = t.getCenter(slot(wide));
    final otherCategory = t.getCenter(slot(other));
    final drag = await t.startGesture(original.center);
    await t.pump(const Duration(milliseconds: 200));
    await drag.moveTo(otherCategory);
    await t.pump();
    expect(t.getRect(slot(tall)), original);
    await drag.moveTo(dest);
    await t.pump();
    final preview = t.getRect(find.byKey(const ValueKey('gallery-placement')));
    expect(preview.size, original.size);
    expect(preview.left, greaterThan(original.left));
    await drag.moveBy(const Offset(1, 1));
    await t.pump();
    expect(t.getRect(slot(tall)), preview);
    await drag.up();
    await t.pump();
    expect(t.getRect(slot(tall)), preview);
    await t.tap(find.byTooltip('Cancel arranging'));
    await t.pumpAndSettle();
    expect(t.getRect(slot(tall)), original);
    await t.pumpWidget(const SizedBox());
  });
}
