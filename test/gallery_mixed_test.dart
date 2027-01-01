import 'package:ink_lab/gallery_linked.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'package:ink_lab/prototype_project.dart';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets('create a shared copy from a stack, cancel first, save and reopen', (t) async {
    await t.binding.setSurfaceSize(const Size(720,1100));
    addTearDown(()=>t.binding.setSurfaceSize(null));
    final support=Directory.systemTemp.createTempSync('shared-copy-');
    addTearDown(()=>support.deleteSync(recursive:true));
    final store=GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    final layout=GalleryLayout(store.root);
    final item=(await t.runAsync(() async {
      await store.initialize();
      final p=await store.create('Walk',initializeDrawing:(file) async {
        await SketchStore(file).save(Sketch(width:72,height:64)..addFrame()..setExposure(3));
      });
      layout.move(p.id,layout.addStack('Motion'));
      await layout.save();
      return p;
    }))!;
    Future<void> wait(Finder finder) async {
      for(int i=0;i<350;i++){
        await t.pump(const Duration(milliseconds:40));
        if (finder.evaluate().isNotEmpty && find.byType(LinearProgressIndicator).evaluate().isEmpty) {
          await t.pump(const Duration(milliseconds:420));
          return;
        }
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:10)));
      }
      fail('Missing $finder: ${t.widgetList<Text>(find.byType(Text)).map((w)=>w.data).take(20)}');
    }
    Future<void> launch() async {
      await t.pumpWidget(MaterialApp(home:GalleryPage(supportDirectory:support,editor:(_)=>const SizedBox())));
      final album=find.byKey(ValueKey(layout.stacks.keys.single));
      await wait(album);
      await t.tap(album);
      await wait(find.byTooltip('Options for Walk'));
    }
    await launch();
    for(final action in ['Cancel','Animation']){
      await t.ensureVisible(find.byTooltip('Options for Walk'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Options for Walk'));
      await t.pumpAndSettle();
      await t.tap(find.text('Create shared copy'));
      await t.pump();
      await t.pump(const Duration(milliseconds:450));
      await t.tap(find.text(action).last);
      if(action=='Cancel') await wait(find.byTooltip('Options for Walk'));
    }
    await wait(find.text('Animation · Walk · Shared'));
    await t.binding.handlePopRoute();
    await wait(find.text('Walk · Shared'));
    await t.pumpWidget(const SizedBox());
    await launch();
    expect(find.text('Walk · Shared'),findsOneWidget);
    await t.runAsync(() async {
      await layout.load();
      expect(layout.membership.length,2);
      expect(layout.membership.values.toSet(),{layout.membership[item.id]});
    });
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('phone overview omits floating menu and preserves context actions', (t) async {
    final support = Directory.systemTemp.createTempSync('compact-menu');
    addTearDown(()=>support.deleteSync(recursive:true));
    final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    final layout = GalleryLayout(store.root);
    final ids = (await t.runAsync(() async {
      await store.initialize();
      final ids = <String>[];
      for (int i=0;i<12;i++) {
        final item = await HybridProjects(store.root).create('Wash $i');
        ids.add('gallery-hybrid:${item.id}');
      }
      layout.order.addAll(ids);
      layout.move(ids.last,layout.addStack('Collection'));
      layout.fields = {};
      layout.previewSize = 0;
      await layout.save();
      return ids;
    }))!;
    await t.binding.setSurfaceSize(const Size(360,620));
    addTearDown(()=>t.binding.setSurfaceSize(null));
    final card = find.byKey(ValueKey('drop-${ids.first}'));
    Future<void> launch() async {
      await t.pumpWidget(MaterialApp(home: GalleryPage(supportDirectory:support,editor:(_)=>const SizedBox())));
      for (int i=0;i<300 && card.evaluate().isEmpty;i++){
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:10)));
        await t.pump(const Duration(milliseconds:25));
      }
      await t.pumpAndSettle();
    }
    await launch();
    expect(t.getSize(card).width,lessThan(160));
    expect(find.byTooltip('Options for Wash 0'),findsNothing);
    expect(find.byTooltip('Options for Collection'),findsNothing);
    final album = find.byKey(ValueKey('drop-${layout.stacks.keys.single}'));
    await t.longPress(album);
    await t.pumpAndSettle();
    expect(find.text('Rename stack'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.longPress(card);
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancel selection'),findsOneWidget);
    await t.tap(find.byTooltip('Selected drawing options'));
    await t.pumpAndSettle();
    expect(find.text('Manage Hybrid canvases'),findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Cancel selection'));
    await t.pumpAndSettle();
    await t.tap(card,kind:PointerDeviceKind.mouse,buttons:2);
    await t.pumpAndSettle();
    expect(find.text('Duplicate'),findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {layout.previewSize = .75; await layout.save();});
    await launch();
    expect(find.byTooltip('Options for Wash 0'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    final existing = kind == PointerDeviceKind.touch;
    testWidgets('mixed projects stack together with ${kind.name}', (
      t,
    ) async {
      await t.binding.setSurfaceSize(Size(existing ? 380 : 1024, 780));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final support = Directory.systemTemp.createTempSync('gallery-multidrag');
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final layout = GalleryLayout(store.root);
      final projects = <GalleryProject>[];
      final original = <String, String>{};
      await t.runAsync(() async {
        await store.initialize();
        for (final name in ['B', 'D']) {
          final p = await store.create(
            name,
            initializeDrawing: (file) async {
              final doc = Sketch(width: 48, height: 32);
              await SketchStore(file).save(doc);
              await saveGalleryThumbnail(doc, file);
            },
          );
          original[p.id] = await p.sketchFile.readAsString();
          projects.add(p);
        }
        if (existing) layout.move(projects.last.id, layout.addStack('Album'));
        final hybrid = await HybridProjects(store.root).create('C', adaptive: true);
        final board = await PrototypeProject.create(Directory('${store.root.path}/prototypes'), 'A', width: 128, height: 64);
        final id = board.directory.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        layout.order.addAll(['gallery-prototype:$id', projects.first.id, 'gallery-hybrid:${hybrid.id}', projects.last.id]);
        await layout.save();
      });
      final [a, b, c, d] = layout.order.where((id) => !layout.stacks.containsKey(id)).toList();
      final destination = existing ? layout.stacks.keys.single : b;
      Finder card(String id) => find.byKey(ValueKey('drop-$id'));
      Future<void> ready() async {
        await t.pump();
        for (
          var i = 0;
          i < 250 &&
              (find.byType(GridView).evaluate().isEmpty ||
                  find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 30));
        }
        await t.pumpAndSettle();
      }

      Future<void> open() async {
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

      Future<void> drag(String id, String target, {bool cancel = false}) async {
        final gesture = await t.startGesture(t.getCenter(card(id)), kind: kind);
        await t.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(t.getCenter(card(target)));
        await t.pump();
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.up();
        }
        await ready();
      }

      await open();
      expect(find.byTooltip('Adaptive Hybrid'), findsOneWidget);
      expect(find.byTooltip('Prototype'), findsOneWidget);
      expect(find.descendant(of:card(a), matching:find.byType(Tooltip)), findsWidgets);
      if (!existing) {
        await t.tap(find.byTooltip('Gallery options'));
        await t.pumpAndSettle();
        await t.tap(find.text('Drawing info'));
        await t.pumpAndSettle();
        await t.tap(find.text('Name'));
        await t.pumpAndSettle();
        expect(find.byTooltip('Prototype'), findsOneWidget);
        await t.tap(find.text('Canvas type'));
        await t.pumpAndSettle();
        expect(find.byTooltip('Prototype'), findsNothing);
        await t.tap(find.text('Name'));
        await t.tap(find.text('Apply'));
        await ready();
        await t.runAsync(layout.load);
        expect(layout.fields.any((f)=>f.name=='canvasType'),isFalse);
        for (final grouped in [true, false]) {
          await t.tap(find.byTooltip('Gallery options'));
          await t.pumpAndSettle();
          await t.tap(find.text('Sort and group'));
          await t.pumpAndSettle();
          await t.tap(find.text('Group by category'));
          await ready();
          expect(find.byKey(const ValueKey('gallery-prototypes')), grouped ? findsOneWidget : findsNothing);
          expect(find.byKey(const ValueKey('gallery-hybrid')), grouped ? findsOneWidget : findsNothing);
          await t.tap(find.text('Apply'));
          await ready();
          await t.runAsync(layout.load);
          expect(layout.view.grouped, grouped);
        }
      }
      await t.tap(find.byTooltip('Gallery options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Select drawings'));
      await t.pumpAndSettle();
      // Select in reverse order and leave an intervening drawing unselected.
      for (final id in [c, a]) {
        await t.tap(card(id));
        await t.pumpAndSettle();
      }
      await drag(a, c);
      await drag(c, destination, cancel: true);
      expect(find.text('2 selected'), findsOneWidget);
      expect(t.widget<IconButton>(find.byWidgetPredicate((w) => w is IconButton && (w.tooltip?.startsWith('Export Hybrid') ?? false))).onPressed, isNull);
      await t.runAsync(layout.load);
      expect(layout.membership.keys, existing ? [d] : isEmpty);
      await drag(existing ? c : a, destination);
      expect(find.byTooltip('Cancel selection'), findsNothing);
      await t.runAsync(layout.load);
      final stack = layout.stacks.keys.single;
      final members = [existing ? d : b, a, c];
      final other = existing ? b : d;
      expect(layout.order.where((id) => layout.membership[id] == stack), members);
      expect(layout.order.where((id) => layout.membership[id] == null), [stack, other]);
      await t.pumpWidget(const SizedBox.shrink());
      await open();
      expect(find.text('3 drawings'), findsOneWidget);
      await drag(other, stack);
      await t.runAsync(layout.load);
      expect(layout.order.where((id) => layout.membership[id] == stack), [...members, other]);
      expect(layout.order.toSet().length, layout.order.length);
      await t.tap(card(stack));
      await t.pumpAndSettle();
      await ready();
      expect(card(a), findsOneWidget);
      expect(card(c), findsOneWidget);
      if (!existing) {
        Future<void> action(String name, String command) async {
          await t.tap(find.byTooltip('Options for $name'));
          await t.pumpAndSettle();
          await t.tap(find.text(command));
          await t.pump(); await t.pump(const Duration(milliseconds: 320));
          await ready();
        }
        await action('C', 'Move out of stack');
        await t.runAsync(layout.load);
        expect(layout.membership.containsKey(c), isFalse);
        expect(card(c), findsNothing);
        await action('A', 'Duplicate');
        expect(find.text('A copy'), findsOneWidget);
        await action('A copy', 'Move to Trash');
        expect(find.text('A copy'), findsNothing);
        await t.tap(find.text('Undo'));
        await ready();
        expect(find.text('A copy'), findsOneWidget);
      }
      await t.runAsync(() async {
        expect((await HybridProjects(store.root).list()).single.title, 'C');
        expect((await PrototypeProject.list(Directory('${store.root.path}/prototypes'))).map((p) => p.title), unorderedEquals(['A', if (!existing) 'A copy']));
        final saved = await store.list();
        expect(saved.length, projects.length);
        for (final p in saved) {
          expect(await p.sketchFile.readAsString(), original[p.id]);
        }
      });
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  test('whole-project copies, reversible Trash, expiry and layout IDs', () async {
    final root = await Directory.systemTemp.createTemp('linked-gallery');
    addTearDown(() => root.delete(recursive: true));
    var now = DateTime.utc(2027);
    final store = GalleryStore(root, clock: () => now)..linkedCatalog = LinkedProject.catalog;
    await store.initialize();
    final board = await PrototypeProject.create(Directory('${root.path}/prototypes'), 'Checkout', width: 96, height: 64);
    final page = await board.add('Confirm', const Offset(132, 0));
    await board.addAlternate(page.id);
    await board.putLink(board.start, page.id, const Rect.fromLTWH(.1,.2,.3,.4));
    final alternate = await board.artwork(page.id, alternate: true).readAsBytes();
    final original = await File('${board.directory.path}/prototype.json').readAsBytes();
    final canvas = await HybridProjects(root).create('Clouds', adaptive: true);
    final paint = await Directory('${canvas.canvas.path}/tiles').create();
    final bytes = [23, 43, 67, 88];
    await File('${paint.path}/pigment').writeAsBytes(bytes);
    final items = await LinkedProject.catalog(root);
    expect(items, hasLength(2));
    final copies = <String>{};
    for (final item in items) {
      copies.add(await item.duplicateIn(root));
      await item.moveIn(store, toTrash: true);
    }
    final live = await LinkedProject.catalog(root);
    expect(live.map((p) => p.id), unorderedEquals(copies));
    final cloned = await PrototypeProject.open(live.first.directory);
    expect(cloned.start, board.start);
    expect(cloned.page(cloned.start).links.single.target, page.id);
    expect(await cloned.artwork(page.id, alternate: true).readAsBytes(), alternate);
    final tile = File('${live.last.hybrid!.canvas.path}/tiles/pigment');
    expect(await tile.readAsBytes(), bytes);
    await tile.writeAsBytes([99]);
    final reopened = GalleryStore(root, clock: () => now)..linkedCatalog = LinkedProject.catalog;
    await reopened.initialize();
    expect((await reopened.linkedDiscarded()).map((v) => v.id), unorderedEquals(items.map((v) => v.id)));
    for (final item in await reopened.linkedDiscarded()) {
      await (item as LinkedProject).moveIn(reopened, toTrash: false);
    }
    expect(await File('${paint.path}/pigment').readAsBytes(), bytes);
    expect(await File('${board.directory.path}/prototype.json').readAsBytes(), original);
    for (final item in live) {
      await item.moveIn(reopened, toTrash: true);
    }
    now = now.add(GalleryStore.retention);
    await reopened.purgeExpired();
    expect(reopened.removedIds, copies);
    expect((await LinkedProject.catalog(root)).map((p) => p.id), unorderedEquals(items.map((p) => p.id)));
  });
}
