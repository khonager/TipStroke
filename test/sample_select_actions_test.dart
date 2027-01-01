import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/adaptive_study.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_sort.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sample_drawings.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/prototype_cleanup.dart';

Finder _card(String id) => find.byKey(ValueKey('drop-$id'));
Finder get _samples => _card(SampleLibrary.stackId);

class _Gallery {
  _Gallery(this.t, this.support, this.kind);
  final WidgetTester t;
  final Directory support;
  final PointerDeviceKind kind;
  late final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));

  static Future<_Gallery> create(WidgetTester t, {bool phone = false}) async {
    final root = Directory.systemTemp.createTempSync('sample-selection-');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    await t.binding.setSurfaceSize(
      phone ? const Size(320, 850) : const Size(1280, 1000),
    );
    addTearDown(() => t.binding.setSurfaceSize(null));
    return _Gallery(
      t,
      root,
      phone ? PointerDeviceKind.touch : PointerDeviceKind.mouse,
    );
  }

  Future<void> wait(bool Function() condition) async {
    // Gallery reloads, sample extraction and native export use real files.
    for (int i = 0; i < 1200; i++) {
      await t.pump(const Duration(milliseconds: 24));
      if (condition() &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty) {
        await t.pumpAndSettle();
        if (condition()) return;
      }
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    fail(
      'Gallery did not settle. ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data).join(' ')}',
    );
  }

  Future<void> open() async {
    await t.pumpWidget(
      MaterialApp(
        home: GalleryPage(
          supportDirectory: support,
          editor: (_) => throw StateError('Selection opened the editor'),
        ),
      ),
    );
    await wait(() => find.byType(GridView).evaluate().isNotEmpty);
    if (_samples.evaluate().isEmpty) await reveal(_samples);
    expect(_samples, findsOneWidget);
  }

  Future<void> reveal(Finder target) async {
    if (target.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        target,
        240,
        scrollable: find
            .descendant(
              of: find.byType(GridView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  }

  Future<void> tap(Finder target) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target, kind: kind);
    await t.pumpAndSettle();
  }

  Future<void> select() async {
    await tap(find.byTooltip('Gallery options'));
    await tap(find.text('Select drawings'));
    expect(find.text('0 selected'), findsOneWidget);
  }

  Future<void> action(String label) async {
    final more = find.byTooltip('Selection actions');
    final direct = find.byTooltip(label);
    if (more.evaluate().isEmpty) {
      await t.tap(direct, kind: kind);
    } else {
      await tap(more);
      await t.tap(find.text(label), kind: kind);
    }
  }

  Future<void> close() => disposePrototypeFixture(t, support);
}

void main() {
  test('Adaptive study is opt-in, editable, and never replaces existing projects', () async {
    final root=await Directory.systemTemp.createTemp('study-');
    addTearDown(()=>root.delete(recursive:true));
    final projects=HybridProjects(root);
    expect(await projects.list(),isEmpty);
    final user=await projects.create('Wash study · 24 / 48',adaptive:true);
    final item=await openAdaptiveStudy(projects);
    expect(item.id,isNot(user.id));
    expect(await item.cover!.length(),greaterThan(100));
    final doc=await WorldBook.open(item.canvas,adaptive:true);
    try {
      expect(doc.length,4);
      await doc.undo();
    } finally {await doc.close();}
    await projects.rename(item.id,'Personal');
    final same=await openAdaptiveStudy(projects);
    expect(same.id,item.id);
    expect(same.title,'Personal');
    final again=await WorldBook.open(same.canvas,adaptive:true);
    try {expect(again.length,3);}finally{await again.close();}
    await projects.delete(item.id);
    expect((await HybridProjects(root).list()).single.id,user.id);
  });
  testWidgets('phone Samples opens one editable Adaptive study', (t) async {
    final g=await _Gallery.create(t,phone:true);
    await g.open();
    await g.tap(_samples);
    await g.tap(find.text('Adaptive study · 24 / 48'));
    await t.tap(find.text('Open study'));
    final ready = find.byKey(const ValueKey('hybrid-ready'));
    for(int i=0;i<1000 && ready.evaluate().isEmpty;i++){
      await t.pump(const Duration(milliseconds:20));
      await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:5)));
    }
    expect(ready, findsOneWidget);
    await t.pump(const Duration(milliseconds:500));
    await t.binding.handlePopRoute();
    await g.wait(()=>find.byType(GridView).evaluate().isNotEmpty);
    expect(await t.runAsync(() async=>(await HybridProjects(g.store.root).list()).length),1);
    await g.close();
  });

  for (final grouped in [false, true]) {
    testWidgets(
      'Select keeps Samples and ordinary stack slots fixed (grouped=$grouped)',
      (t) async {
        final g = await _Gallery.create(t);
        final layout = GalleryLayout(g.store.root);
        final album = layout.addStack('Album');
        final ids = <String>[];
        await t.runAsync(() async {
          await g.store.initialize();
          for (final title in ['First', 'Second', 'Loose']) {
            final p = await g.store.create(
              title,
              initializeDrawing: (file) async {
                final doc = Sketch(width: 48, height: 32);
                await SketchStore(file).save(doc);
                await saveGalleryThumbnail(doc, file);
              },
            );
            ids.add(p.id);
            if (title != 'Loose') layout.move(p.id, album);
          }
          layout.order.addAll(ids);
          layout.view = (
            sort: GallerySort.manual,
            descending: false,
            grouped: grouped,
          );
          await layout.save();
        });
        final organization = File('${g.store.root.path}/organization.json');
        final before = organization.readAsBytesSync();
        await g.open();
        final fixed = [_samples, _card(album), _card(ids.last)];
        final positions = fixed.map((f) => t.getRect(f)).toList();
        await g.select();
        for (final (index, card) in fixed.indexed) {
          expect(t.getRect(card), positions[index]);
        }
        final count = SampleDrawing.values.length;
        await g.tap(_samples);
        expect(find.text('$count selected'), findsOneWidget);
        await g.tap(_card(album));
        expect(find.text('${count + 2} selected'), findsOneWidget);
        await g.tap(_samples);
        expect(find.text('2 selected'), findsOneWidget);
        await g.tap(find.byTooltip('Select visible drawings'));
        expect(find.text('${count + 3} selected'), findsOneWidget);
        await g.tap(find.byTooltip('Clear visible selection'));
        expect(find.text('0 selected'), findsOneWidget);
        await g.tap(find.byTooltip('Cancel selection'));
        // Merely selecting bundled cards must never unpack a sample.
        expect(Directory('${g.store.root.path}/samples').existsSync(), isFalse);
        expect(organization.readAsBytesSync(), before);
        await g.tap(_card(album));
        await g.select();
        await g.tap(find.byTooltip('Select visible drawings'));
        expect(find.text('2 selected'), findsOneWidget);
        expect(_samples, findsNothing);
        expect(t.takeException(), isNull);
        await g.close();
      },
    );
  }

  testWidgets(
    'selected sample exports editable bytes and duplicates once into Drawings',
    (t) async {
      final g = await _Gallery.create(t, phone: true);
      final output = File('${g.support.path}/saved.tipstroke');
      const media = MethodChannel('dev.tipstroke/media');
      final messenger = t.binding.defaultBinaryMessenger;
      var saves = 0;
      messenger.setMockMethodCallHandler(media, (call) async {
        if (call.method != 'saveFileFromPath') return null;
        saves++;
        File(call.arguments['path'] as String).copySync(output.path);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(media, null));

      await g.open();
      await g.tap(_samples);
      await g.select();
      const lake = SampleDrawing.lake;
      await g.reveal(find.text(lake.title));
      await g.tap(find.text(lake.title));
      expect(find.text('1 selected'), findsOneWidget);
      await t.tap(find.byTooltip('Export selected drawings'));
      await g.wait(() => find.text('Export drawing').evaluate().isNotEmpty);
      await t.tap(find.text('Save'));
      await g.wait(
        () =>
            output.existsSync() && find.byType(AlertDialog).evaluate().isEmpty,
      );
      expect(saves, 1);
      expect(output.lengthSync(), greaterThan(0));
      await t.runAsync(() async {
        final entries = <String>[];
        await visitNativePackage(output, (_, title, sketch, _) async {
          entries.add(title);
          expect((sketch.width, sketch.height), (64, 64));
          expect(sketch.layerName(0), 'Sunset');
        });
        expect(entries, [lake.title]);
        expect(await g.store.list(), isEmpty);
      });

      expect(find.text('1 selected'), findsOneWidget);
      await g.action('Duplicate selected drawings');
      await g.wait(() => find.byTooltip('Cancel selection').evaluate().isEmpty);
      await t.runAsync(() async {
        final copy = (await g.store.list()).single;
        expect(copy.name, '${lake.title} copy');
        expect(copy.id, isNot(lake.id));
        final layout = GalleryLayout(g.store.root);
        await layout.load();
        expect(layout.visibleIds([copy], null), [copy.id]);
        expect(layout.membership, isNot(contains(copy.id)));
        final sketch = Sketch();
        await SketchStore(copy.sketchFile).open(sketch);
        expect(sketch.layerName(0), 'Sunset');
      });
      await t.pumpWidget(const SizedBox.shrink());
      await g.open();
      await t.scrollUntilVisible(
        find.text('${lake.title} copy'),
        -240,
        scrollable: find
            .descendant(
              of: find.byType(GridView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('${lake.title} copy'), findsOneWidget);
      await g.reveal(_samples);
      await g.tap(_samples);
      await g.reveal(find.text(lake.title));
      expect(find.text(lake.title), findsOneWidget);
      expect(find.text('${lake.title} copy'), findsNothing);
      expect(t.takeException(), isNull);
      await g.close();
    },
  );

  testWidgets(
    'cancel sample removal, confirm to Trash, reopen and restore safely',
    (t) async {
      final g = await _Gallery.create(t);
      const wisp = SampleDrawing.wisp;
      const move = 'Move selected drawings to Trash';
      await g.open();
      await g.tap(_samples);
      await g.select();
      await g.tap(find.text(wisp.title));
      await g.action(move);
      await t.pumpAndSettle();
      await g.tap(find.text('Cancel'));
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.text(wisp.title), findsOneWidget);
      expect(await t.runAsync(() => g.store.list(trash: true)), isEmpty);
      await g.action(move);
      await t.pumpAndSettle();
      await t.tap(find.text('Move to Trash'));
      await g.wait(
        () =>
            find.byTooltip('Cancel selection').evaluate().isEmpty &&
            find.text(wisp.title).evaluate().isEmpty,
      );
      final trashed = (await t.runAsync(() => g.store.list(trash: true)))!
          .single;
      expect(trashed.name, wisp.title);
      expect(trashed.id, isNot(wisp.id));
      expect(await t.runAsync(() => g.store.list()), isEmpty);

      await t.pumpWidget(const SizedBox.shrink());
      await g.open();
      final remaining = SampleDrawing.values.length - 1;
      expect(find.text('$remaining drawings'), findsOneWidget);
      final cover = find.descendant(
        of: find.byKey(const ValueKey('sample-sheet-0')),
        matching: find.byType(Image),
      );
      expect(t.widget<Image>(cover).image, SampleDrawing.beacon.cover);
      await g.select();
      await g.tap(_samples);
      expect(find.text('$remaining selected'), findsOneWidget);
      await g.tap(find.byTooltip('Cancel selection'));
      await g.tap(_samples);
      expect(find.text(wisp.title), findsNothing);
      expect(find.text(SampleDrawing.beacon.title), findsOneWidget);
      await g.tap(find.byTooltip('Back to drawings'));
      await g.tap(find.byTooltip('Gallery options'));
      await t.tap(find.text('Restore Samples'));
      await g.wait(
        () => find
            .text('${SampleDrawing.values.length} drawings')
            .evaluate()
            .isNotEmpty,
      );
      await g.tap(_samples);
      expect(find.text(wisp.title), findsOneWidget);
      // Restoring a built-in example must not erase its recoverable Trash copy.
      await t.runAsync(() async {
        final remainingTrash = (await g.store.list(trash: true)).single;
        expect(remainingTrash.id, trashed.id);
        final document = Sketch();
        await SketchStore(remainingTrash.sketchFile).open(document);
        expect(document.frameCount, 12);
        expect(document.isTimelineBackground(0), isTrue);
        expect(await g.store.list(), isEmpty);
      });
      expect(t.takeException(), isNull);
      await g.close();
    },
  );
}
