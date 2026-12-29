import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsRole;
import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/main.dart';
import 'package:flutter/gestures.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/page_browser.dart';
import 'package:ink_lab/page_exchange.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('multi-page-test-');
  });
  tearDown(() => root.delete(recursive: true));

  testWidgets('Page options aligns reading directions and marks the current layout', (t) async {
    final book = (await t.runAsync(() => PageBook.create(root, 32, 32, PageLayout.right)))!;
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    for (final next in [PageLayout.down, PageLayout.left]) {
      final choice = showPageBrowser(t.element(find.byType(Scaffold)), book);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Page options'));
      await t.pumpAndSettle();
      final x = t.getTopLeft(find.text('Duplicate current page')).dx;
      for (final layout in PageLayout.values) {
        final label = find.text(layout.label);
        expect(t.getTopLeft(label).dx, x);
        final row = find.widgetWithText(TrailingCheckedMenuItem<String>, layout.label);
        expect(
          t.getSemantics(label),
          isSemantics(
            role: SemanticsRole.menuItemCheckbox,
            hasCheckedState: true,
            isChecked: layout == book.layout,
            hasTapAction: true,
          ),
        );
        final tick = find.descendant(of: row, matching: find.byIcon(Icons.check));
        if (layout == book.layout) {
          expect(t.getCenter(tick).dx, greaterThan(t.getCenter(label).dx));
        } else {
          expect(tick, findsNothing);
        }
      }
      await t.tap(find.text(next.label));
      await t.pumpAndSettle();
      final result = (await choice)!;
      expect(result.action, 'layout');
      expect(result.index, next.index);
      book.layout = PageLayout.values[result.index!];
      expect(book.layout, next);
    }
  });

  testWidgets('comic pages drag in the original grid and stage until accepted', (t) async {
    final book = (await t.runAsync(() async {
      final b = await PageBook.create(root, 32, 32, PageLayout.right);
      await b.edit('add');
      await b.edit('add');
      return b;
    }))!;
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    final choice = showPageBrowser(t.element(find.byType(Scaffold)), book);
    await t.pumpAndSettle();
    final grid = find.byType(GridView);
    final rect = t.getRect(grid);
    for (final save in [false, true]) {
      await t.tap(find.byTooltip('Page options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Arrange pages'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(t.getRect(grid), rect);
      expect(find.byType(Dialog), findsOneWidget);
      final start = t.getCenter(find.text('Page 1'));
      final target = t.getCenter(find.text('Page 3'));
      final drag = await t.startGesture(start);
      await t.pump(const Duration(milliseconds: 200));
      await drag.moveTo(target);
      await t.pump();
      await drag.up();
      await t.pump();
      expect((t.getCenter(find.text('Page 1')) - target).distance, lessThan(4));
      await t.tap(find.byTooltip(save ? 'Apply page order' : 'Cancel arranging pages'));
      await t.pumpAndSettle();
      if (!save) expect((t.getCenter(find.text('Page 1')) - start).distance, lessThan(4));
    }
    expect((await choice)!.order, [1, 2, 0]);
  });

  test('arranging multiple pages preserves the open page and undoes together', () async {
    final book = await PageBook.create(root, 32, 32, PageLayout.left);
    await book.edit('add');
    await book.edit('add');
    final original = [for (int i = 0; i < 3; i++) await book.idAt(i)];
    await book.edit('arrange', order: [2, 1, 0]);
    expect(book.currentId, original.last);
    expect(book.selected, 0);
    expect(await book.idAt(2), original.first);
    await book.edit('undo');
    expect(book.selected, 2);
    expect(await book.idAt(0), original.first);
  });

  test(
    'Ordered pages, project colors and independent coverage survive exchange',
    () async {
      final book = await PageBook.create(root, 32, 32, PageLayout.left);
      final first = book.currentId, ink = PageBook.newId();
      book.setColor(ink, (name: 'Hair', rgb: 0xff581511));
      await book.save();
      final source = Sketch(), store = SketchStore(book.artwork(first));
      await store.open(source);
      source.addLinkedColorLayer(
        book.colors[ink]!.rgb,
        name: 'Hair',
        pageColorId: ink,
      );
      await source.fillAt(10, 10);
      await store.save(source);
      await book.edit('duplicate');
      final duplicate = book.currentId;
      await book.edit('add');
      final blank = book.currentId;
      await book.edit('move', destination: 0);
      expect(await book.idAt(0), blank);
      await book.edit('delete');
      expect(book.currentId, first);
      await book.edit('undo');
      expect(await book.idAt(0), blank);
      await book.select(2);
      expect(book.currentId, duplicate);
      final original = await book.artwork(first).readAsBytes();
      final palette = book.colors[ink]!;
      source.changePageColor(
        ink,
        palette.rgb,
        0xff5566cc,
        (rgb) => book.setColor(ink, (name: palette.name, rgb: rgb)),
      );
      source.undo();
      expect(book.colors[ink]!.rgb, palette.rgb);
      source.redo();
      await book.save();
      expect(await book.artwork(first).readAsBytes(), original);
      final archive = File('${root.path}/portable.tipstroke');
      await writePageArchive(archive, [
        (directory: root, title: 'Test series'),
      ]);
      await visitNativePackage(
        archive,
        (_, _, _, _) async => fail('Expected one book'),
        visitBook: (dir, title) async {
          final restored = await PageBook.open(dir);
          expect(title, 'Test series');
          expect(restored.layout, PageLayout.left);
          expect(restored.count, 3);
          expect(restored.currentId, duplicate);
          final doc = Sketch();
          await SketchStore(restored.artwork(first)).open(doc);
          expect(doc.pageColorId(doc.activeLayer), ink);
          restored.resolveColors(doc);
          expect(doc.compositePixel(10, 10), 0xff5566cc);
          final sequence = File('${root.path}/output.zip');
          await writePageSequence(sequence, restored, (_) {});
          final entries = ZipDecoder().decodeBytes(
            await sequence.readAsBytes(),
          );
        final pixel=img.decodePng(entries.findFile('page-2.png')!.content)!.getPixel(10,10);
        expect([pixel.r,pixel.g,pixel.b],[0x55,0x66,0xcc]);

          expect(entries.files.map((e) => e.name), [
            'page-1.png',
            'page-2.png',
            'page-3.png',
          ]);
        },
      );
    },
  );
  test(
    '10,000-page project opens and jumps without reading skipped blocks or artwork',
    () async {
      final seed = await PageBook.create(root, 128, 128, PageLayout.down);
      final header = File('${root.path}/pages.json');
      final data = jsonDecode(await header.readAsString());
      final order = <List<Object>>[];
      var remaining = 10000;
      while (remaining > 0) {
        final size = remaining > 128 ? 128 : remaining;
        final block = PageBook.newId();
        order.add([block, size]);
        // Only the destination block exists. Accidental eager reads fail.
        if (remaining <= 128) {
          final ids = List.generate(size, (_) => PageBook.newId())
            ..last = seed.currentId;
          await File(
            '${root.path}/order/$block',
          ).writeAsString(jsonEncode(ids));
        }
        remaining -= size;
      }
      data['order'] = order;
      await header.writeAsString(jsonEncode(data));
      final book = await PageBook.open(root);
      expect(book.count, 10000);
      await book.select(9999);
      expect(book.currentId, seed.currentId);
      expect((await PageBook.open(root)).selected, 9999);
    },
  );
  test('A stale book cannot replace a newer order', () async {
    final first = await PageBook.create(root, 16, 16, PageLayout.right);
    final stale = await PageBook.open(root);
    await first.edit('add');
    await expectLater(stale.edit('add'), throwsStateError);
    expect(stale.count, 1);
    expect((await PageBook.open(root)).currentId, first.currentId);
  });
  testWidgets('Draw, add a page, then undo and redo on the originating sheet', (tester) async {
    final book=(await tester.runAsync(()=>PageBook.create(Directory('${root.path}/projects/book'),256,256,PageLayout.right)))!;
    final first=book.currentId;
    final canvas=find.byKey(const ValueKey('drawing-surface'));
    await tester.pumpWidget(MaterialApp(home:BookEditor(book:book,title:'Series')));
    Future<void> until(bool Function() done)async{
      for(var i=0;i<200 && !done();i++){
        await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));
        await tester.pump(const Duration(milliseconds:16));
      }
      expect(done(),isTrue);
    }
    await until(()=>canvas.evaluate().isNotEmpty);
    final point=tester.getCenter(canvas);
    final stroke=await tester.startGesture(point,kind:PointerDeviceKind.stylus);
    await stroke.moveBy(const Offset(35,0));await stroke.up();await tester.pump();
    await tester.tap(find.byTooltip('Add page'));
    await until(()=>book.count==2 && find.text('2 / 2').evaluate().isNotEmpty && canvas.evaluate().isNotEmpty);
    await tester.tap(find.byTooltip('Undo'));
    await until(()=>book.currentId==first && find.text('1 / 2').evaluate().isNotEmpty && canvas.evaluate().isNotEmpty);
    dynamic paper()=>tester.state(find.byWidgetPredicate((w)=>w.runtimeType.toString()=='_Paper'));
    expect((paper().widget.doc as Sketch).tiles,isEmpty);
    await tester.tap(find.byTooltip('Redo'));await tester.pump();
    expect((paper().widget.doc as Sketch).tiles,isNotEmpty);
    await tester.tap(find.byTooltip('Next page'));
    await until(()=>book.selected==1 && find.text('2 / 2').evaluate().isNotEmpty && canvas.evaluate().isNotEmpty);
    final reopened=Sketch();
    await tester.runAsync(()=>SketchStore(book.artwork(first)).open(reopened));
    expect(reopened.tiles,isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final layout in PageLayout.values) {
    testWidgets('Page counter drag turns a sheet in ${layout.label}', (
      tester,
    ) async {
      final book = (await tester.runAsync(() async {
        final b = await PageBook.create(root, 32, 32, layout);
        await b.edit('add');
        await b.select(0);
        return b;
      }))!;
      final desk = GlobalKey<PageDeskState>();
      int? landed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: PageDesk(
                    key: desk,
                    book: book,
                    paper: const ColoredBox(color: Colors.white),
                    onTurn: (n) => landed = n,
                  ),
                ),
                PageControls(
                  book: book,
                  desk: desk,
                  turn: (n) => landed = n,
                  manage: () {},
                  add: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.drag(find.text('1 / 2'), switch (layout) {
        PageLayout.left => const Offset(650, 0),
        PageLayout.right => const Offset(-650, 0),
        PageLayout.down => const Offset(0, -550),
      });
      await tester.pumpAndSettle();
      expect(landed, 1);
    });
  }
}
