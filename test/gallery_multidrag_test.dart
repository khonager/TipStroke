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
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    final existing = kind == PointerDeviceKind.touch;
    testWidgets('selected drawings stack together with ${kind.name}', (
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
        for (final name in ['A', 'B', 'C', 'D']) {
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
        layout.order.addAll(projects.map((p) => p.id));
        await layout.save();
      });
      final [a, b, c, d] = projects.map((p) => p.id).toList();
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
      expect(find.byTooltip('Export selected drawings'), findsOneWidget);
      await t.runAsync(layout.load);
      expect(layout.membership.keys, existing ? [d] : isEmpty);
      await drag(existing ? c : a, destination);
      expect(find.byTooltip('Cancel selection'), findsNothing);
      await t.runAsync(layout.load);
      final stack = layout.stacks.keys.single;
      final members = [existing ? d : b, a, c];
      final other = existing ? b : d;
      expect(layout.visibleIds(projects, stack), members);
      expect(layout.visibleIds(projects, null), [stack, other]);
      await t.pumpWidget(const SizedBox.shrink());
      await open();
      expect(find.text('3 drawings'), findsOneWidget);
      await drag(other, stack);
      await t.runAsync(layout.load);
      expect(layout.visibleIds(projects, stack), [...members, other]);
      expect(layout.order.toSet().length, layout.order.length);
      await t.runAsync(() async {
        final saved = await store.list();
        expect(saved.length, projects.length);
        for (final p in saved) {
          expect(await p.sketchFile.readAsString(), original[p.id]);
        }
      });
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  test('a failed batch save rolls back the new stack and membership', () async {
    final root = await Directory.systemTemp.createTemp('gallery-rollback');
    addTearDown(() => root.delete(recursive: true));
    final layout = GalleryLayout(root)..order.addAll(['a', 'b', 'c']);
    final projects = [
      for (final id in layout.order)
        GalleryProject(Directory('${root.path}/$id'), id, DateTime(2026)),
    ];
    await layout.save();
    await Directory('${root.path}/organization.json.tmp').create();
    await expectLater(
      layout.stackDrawings(projects, ['a', 'c'], 'b'),
      throwsA(isA<FileSystemException>()),
    );
    expect(layout.order, ['a', 'b', 'c']);
    expect(layout.stacks, isEmpty);
    expect(layout.membership, isEmpty);
  });
}
