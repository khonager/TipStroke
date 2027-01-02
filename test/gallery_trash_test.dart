import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_masonry.dart';
import 'package:ink_lab/gallery_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  late GalleryStore store;
  late DateTime now;
  setUp(() {
    support = Directory.systemTemp.createTempSync('tipstroke-trash-');
    now = DateTime.utc(2026, 1, 1);
    store = GalleryStore(
      Directory('${support.path}/flutter-ink-lab'),
      clock: () => now,
    );
  });
  tearDown(() => support.delete(recursive: true));

  test(
    'expiry follows deletion, restarts on re-trash and protects legacy items',
    () async {
      await store.initialize();
      final a = await store.move(await store.create('First'), toTrash: true);
      final b = await store.move(await store.create('Second'), toTrash: true);
      now = now.add(const Duration(days: 29, hours: 23, minutes: 59));
      await store.purgeExpired();
      expect(await store.list(trash: true), hasLength(2));
      final restored = await store.move(b, toTrash: false);
      await store.move(restored, toTrash: true);
      final old = await store.move(
        await store.create('Undated'),
        toTrash: true,
      );
      await File('${old.directory.path}/trashed-at').delete();
      await File(
        '${old.directory.path}/name.txt',
      ).setLastModified(DateTime.utc(2000));
      now = now.add(const Duration(minutes: 1));
      final reopened = GalleryStore(store.root, clock: () => now);
      await reopened.initialize();
      expect(await a.directory.exists(), false);
      expect(
        (await reopened.list(trash: true)).map((p) => p.name),
        unorderedEquals(['Second', 'Undated']),
      );
      now = now.add(const Duration(days: 30));
      await reopened.initialize();
      expect(await reopened.list(trash: true), isEmpty);
    },
  );

  test(
    'emptying never removes active, vault or original migration files',
    () async {
      await store.root.create(recursive: true);
      final original = await File(
        '${store.root.path}/sketch.bin',
      ).writeAsString('legacy');
      await store.initialize();
      await store.move((await store.list()).single, toTrash: true);
      await store.create('Active');
      await store.moveVault(await store.create('Private'), intoVault: true);
      await store.emptyTrash();
      await store.initialize();
      expect(await original.readAsString(), 'legacy');
      expect((await store.list()).single.name, 'Active');
      expect((await store.listVault()).single.name, 'Private');
      expect(await store.list(trash: true), isEmpty);
    },
  );

  test('old size seeds folders once and unstack drops its size', () async {
    await store.initialize();
    await File('${store.root.path}/organization.json').writeAsString(
      '{"previewSize":0.65,"stacks":{"a":"A","b":"B"},"order":[],"membership":{}}',
    );
    final layout = GalleryLayout(store.root)..cardWidth = 156;
    await layout.load();
    expect(layout.trashPreviewSize, .65);
    expect(layout.stackPreviewSizes, {'a': .65, 'b': .65});
    layout.previewSize = .1;
    layout.unstack('a');
    await layout.save();
    await layout.load();
    expect(layout.stackPreviewSizes, {'b': .65});
    expect(layout.trashPreviewSize, .65);
  });

  testWidgets(
    'Trash and each stack keep their own pinch size and deletion requires confirmation',
    (t) async {
      late String a, b;
      await t.runAsync(() async {
        store = GalleryStore(store.root);
        await store.initialize();
        final layout = GalleryLayout(store.root);
        a = layout.addStack('Small stack');
        b = layout.addStack('Big stack');
        for (final id in [a, b]) {
          for (var i = 0; i < 4; i++)
            layout.move((await store.create('Drawing $i')).id, id);
        }
        for (var i = 0; i < 16; i++)
          await store.move(await store.create('Trash $i'), toTrash: true);
        layout.previewSize = .35;
        layout.stackPreviewSizes.addAll({a: .6, b: .7});
        layout.trashPreviewSize = .8;
        await layout.save();
      });
      Future<void> cycle() async {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }

      Future<void> ready({bool requireGrid = true}) async {
        await t.pump();
        for (
          var i = 0;
          i < 400 &&
              ((requireGrid && find.byType(GridView).evaluate().isEmpty) ||
                  find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
          i++
        )
          await cycle();
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.byType(MaterialBanner), findsNothing);
        await t.pumpAndSettle();
      }

      Future<void> launch() async {
        await t.pumpWidget(
          MaterialApp(
            home: GalleryPage(
              supportDirectory: support,
              editor: (_) => const SizedBox(),
            ),
          ),
        );
        await ready();
      }

      double size() =>
          (t.widget<GridView>(find.byType(GridView)).gridDelegate
                  as GalleryMasonryDelegate)
              .previewSize;
      Future<double> shrink(double initial) async {
        expect(size(), closeTo(initial, .001));
        final center = t.getCenter(find.byType(GridView));
        final left = await t.startGesture(center - const Offset(130, 0));
        final right = await t.startGesture(center + const Offset(130, 0));
        await left.moveTo(center - const Offset(90, 0));
        await right.moveTo(center + const Offset(90, 0));
        await left.up();
        await right.up();
        await cycle();
        expect(size(), lessThan(initial));
        return size();
      }

      // Advance the animation clock and allow real filesystem work to finish.
      Future<void> transition() async {
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        await cycle();
      }

      Future<void> openTrash() async {
        await t.tap(find.byTooltip('Gallery options'));
        await t.pumpAndSettle();
        await t.tap(find.text('Trash'));
        await transition();
        await ready();
      }

      await launch();
      for (final id in [a, b]) {
        expect(size(), .35);
        await t.tap(find.byKey(ValueKey(id)));
        await transition();
        await shrink(id == a ? 0.6 : 0.7);
        await t.tap(find.byTooltip('Back to drawings'));
        await transition();
      }
      await openTrash();
      final trashSize = await shrink(.8);
      await t.tap(find.byTooltip('Back to drawings'));
      // Freeze real file I/O and render the intermediate busy frames.
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(size(), trashSize);
        expect(find.text('Empty Trash'), findsOneWidget);
        expect(find.byKey(ValueKey(a)), findsNothing);
      }
      await ready();
      expect(size(), .35);
      expect(find.byKey(ValueKey(a)), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await launch();
      expect(size(), .35);
      final saved = GalleryLayout(store.root);
      await t.runAsync(saved.load);
      expect(saved.stackPreviewSizes[a], lessThan(.6));
      expect(saved.stackPreviewSizes[b], lessThan(.7));
      expect(saved.stackPreviewSizes[a], isNot(saved.stackPreviewSizes[b]));
      await openTrash();
      expect(size(), trashSize);
      await t.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpAndSettle();
      // Measure rendered widths during a single pinch. A continuous stored
      // value alone can still produce only one or two whole-column layouts.
      final center = t.getCenter(find.byType(GridView));
      final left = await t.startGesture(center - const Offset(140, 0));
      final right = await t.startGesture(center + const Offset(140, 0));
      final widths = <int>{};
      for (double dx = 130; dx >= 40; dx -= 10) {
        await left.moveTo(center - Offset(dx, 0));
        await right.moveTo(center + Offset(dx, 0));
        await t.pump();
        final grid =
            t.widget<GridView>(find.byType(GridView)).gridDelegate
                as GalleryMasonryDelegate;
        widths.add(grid.tileBounds(0, 0).width.round());
      }
      await left.up();
      await right.up();
      await cycle();
      expect(widths.length, greaterThan(5));
      expect(size(), 0);
      await t.tap(find.byTooltip('Restore Trash 0'));
      await t.pumpAndSettle();
      await t.tap(find.text('Restore Trash 0'));
      await transition();
      await ready();
      expect(find.byTooltip('Restore Trash 0'), findsNothing);
      await t.tap(find.text('Empty Trash'));
      await transition();
      await t.tap(find.text('Cancel'));
      await transition();
      await ready();
      expect(find.byTooltip('Restore Trash 1'), findsOneWidget);
      final survivors = await t.runAsync(() async {
        final active = await store.list();
        expect(active.where((p) => p.name == 'Trash 0'), hasLength(1));
        expect(active, hasLength(9));
        expect(await store.list(trash: true), hasLength(15));
        return active.map((p) => p.id).toSet();
      });
      expect(survivors, isNotNull);
      await t.tap(find.text('Empty Trash'));
      await transition();
      await t.tap(find.widgetWithText(FilledButton, 'Empty Trash'));
      await transition();
      // The outgoing cards stay visible through purge, layout save and
      // reload. Wait for the same idle signal as Restore. Empty has no grid.
      await ready(requireGrid: false);
      expect(find.text('Trash is empty'), findsOneWidget);
      await t.runAsync(() async {
        expect(await store.list(trash: true), isEmpty);
        expect(await store.list(), hasLength(9));
        final reopened = GalleryStore(store.root);
        await reopened.initialize();
        expect(await reopened.list(trash: true), isEmpty);
        expect(
          (await reopened.list()).map((p) => p.id),
          unorderedEquals(survivors!),
        );
      });
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
