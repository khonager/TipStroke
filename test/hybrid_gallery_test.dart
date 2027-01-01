import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/prototype_board.dart' show PrototypeBoard;
import 'package:ink_lab/world/world_book.dart' show WorldBook;
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_sort.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/hybrid_editor.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'package:ink_lab/sample_drawings.dart';
import 'package:ink_lab/world/world_pad.dart';

import 'support/prototype_cleanup.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _wait(WidgetTester t, bool Function() ready) async {
  // Real files and writer locks need I/O turns between fake clock ticks.
  for (var i = 0; i < 350; i++) {
    await t.pump(const Duration(milliseconds: 25));
    if (ready()) return;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Timed out waiting for the Hybrid project transition. ${t.widgetList<Text>(find.byType(Text)).map((v)=>v.data).take(12)}');
}

Future<void> _ready(WidgetTester t, Finder target) async {
  await _wait(t, () {
    final found = target.evaluate();
    if (found.length != 1) return false;
    final route = ModalRoute.of(found.single);
    return route?.isCurrent == true &&
        route?.animation?.isCompleted == true &&
        find.byType(LinearProgressIndicator).evaluate().isEmpty;
  });
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> _home(WidgetTester t, Directory support, Size size, {String target = 'gallery-hybrid'}) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    MaterialApp(
      home: GalleryPage(
        supportDirectory: support,
        editor: (_) => throw StateError('Unexpected ordinary editor'),
      ),
    ),
  );
  await _ready(t, _key(target));
}

void main() {
  late Directory support;
  late GalleryStore gallery;
  late HybridProjects projects;

  setUp(() {
    support = Directory.systemTemp.createTempSync('tipstroke-hybrid-');
    gallery = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    projects = HybridProjects(gallery.root);
  });
  tearDown(() {
    if (support.existsSync()) support.deleteSync(recursive: true);
  });

  test(
    'separate versioned Hybrid metadata preserves drawings and unknown files',
    () async {
      await gallery.initialize();
      final normal = await gallery.create(
        'Hybrid canvas',
        initializeDrawing: (file) async {
          await file.writeAsBytes([11, 22, 33]);
        },
      );
      expect(await projects.list(), isEmpty);
      final a = await projects.create('');
      final b = await projects.create('');
      expect(a.title, 'Hybrid canvas');
      expect(b.title, 'Hybrid canvas 2');
      expect(a.id, isNot(b.id));
      final ink = await File('${a.canvas.path}/ink').writeAsString('art');
      await projects.rename(a.id, 'Folder / 旅');
      final saved = await HybridProjects(gallery.root).open(a.id);
      expect(saved.title, 'Folder / 旅');
      expect(saved.canvas.path, a.canvas.path);
      expect(await ink.readAsString(), 'art');
      await expectLater(
        projects.rename(a.id, 'bad\nname'),
        throwsFormatException,
      );
      expect((await projects.open(a.id)).title, 'Folder / 旅');
      await expectLater(projects.delete('../projects'), throwsFormatException);

      final index = File('${b.canvas.parent.path}/project.json');
      final future = jsonEncode({'id': b.id, 'version': 2, 'title': 'Future'});
      await index.writeAsString(future);
      await expectLater(projects.delete(b.id), throwsFormatException);
      await expectLater(
        projects.rename(b.id, 'overwrite'),
        throwsFormatException,
      );
      expect(await index.readAsString(), future);
      await index.writeAsString(
        jsonEncode({'id': a.id, 'version': 1, 'title': 'Wrong ID'}),
      );
      expect((await projects.list()).single.id, a.id);
      await index.writeAsString('{');
      expect((await projects.list()).single.id, a.id);
      await projects.delete(a.id);
      expect(await projects.list(), isEmpty);
      expect(index.existsSync(), isTrue);
      expect(await normal.sketchFile.readAsBytes(), [11, 22, 33]);
      expect((await gallery.list()).single.id, normal.id);
    },
  );

  test('a linked gallery folder cannot redirect Hybrid creation', () async {
    await gallery.initialize();
    final target = Directory('${gallery.root.path}/projects');
    await Link('${gallery.root.path}/hybrid-v1').create(target.path);
    await expectLater(
      projects.create('example'),
      throwsA(isA<FileSystemException>()),
    );
    expect(await target.list().toList(), isEmpty);
  }, skip: Platform.isWindows);

  testWidgets(
    'empty phone group, new layout, draw and reopen in the real editor',
    (t) async {
      await t.runAsync(() async {
        await gallery.initialize();
        await SampleLibrary(gallery).remove();
        final layout = GalleryLayout(gallery.root)..view = (sort: GallerySort.manual, descending: false, grouped: true);
        await layout.save();
      });
      await _home(t, support, const Size(390, 844));
      await t.tap(_key('gallery-hybrid'));
      await _ready(t, find.text('New Hybrid'));
      await t.tap(_key('gallery-new-hybrid'));
      final field = find.widgetWithText(TextField, 'Drawing name');
      await _ready(t, field);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await _wait(
        t,
        () =>
            t.widget<IconButton>(_key('gallery-new-hybrid')).onPressed != null,
      );
      await t.binding.handlePopRoute();
      await _ready(t, _key('gallery-hybrid'));
      expect(await t.runAsync(() => projects.list()), isEmpty);
      await t.tap(find.byTooltip('New drawing'));
      await _ready(t, find.text('Pixel canvas'));
      await t.tap(find.text('Pixel canvas'));
      await t.pumpAndSettle();
      await t.tap(find.text('Hybrid').last);
      await t.pumpAndSettle();
      expect(find.text('Width'), findsNothing);
      expect(t.widget<TextField>(field).controller!.text, 'Adaptive Hybrid');
      await t.enterText(field, 'Line study');
      await t.tap(find.text('Create'));
      await _ready(t, _key('hybrid-ready'));
      final editor = t.widget<HybridEditor>(find.byType(HybridEditor));
      expect(editor.title, 'Line study');
      expect(editor.adaptive, isTrue);
      final pad = find.byType(WorldPad);
      expect(t.getRect(pad), const Rect.fromLTWH(0, 0, 390, 844));
      final book = t.widget<WorldPad>(pad).book;
      final start = t.getCenter(pad);
      final pen = await t.startGesture(start, kind: PointerDeviceKind.stylus);
      await pen.moveTo(start + const Offset(40, 36));
      await pen.up();
      await _wait(t, () => !book.busy && book.length == 1);
      await t.binding.handlePopRoute();
      await _ready(t, _key('gallery-hybrid'));
      final item = (await t.runAsync(() => projects.list()))!.single;
      expect(item.canvas.path, editor.directory.path);
      expect(await t.runAsync(() => gallery.list()), isEmpty);
      await t.tap(_key('gallery-hybrid'));
      final card = _key('hybrid-project:${item.id}');
      await _ready(t, card);
      await t.tap(card);
      await _ready(t, _key('hybrid-ready'));
      expect(t.getRect(pad), const Rect.fromLTWH(0, 0, 390, 844));
      expect(t.widget<WorldPad>(pad).book.length, 1);
      await t.binding.handlePopRoute();
      await _ready(t, card);
      await disposePrototypeFixture(t, support);
    },
  );

  test('rejected stack publication exposes no new root projects', () async {
    await gallery.initialize();
    final layout = GalleryLayout(gallery.root);
    final stack = layout.addStack('Work');
    await layout.save();
    Future<Directory> publish(Directory pending, String path, String id) =>
        layout.publishInStack(stack, pending, path, id);
    final boards = Directory('${gallery.root.path}/prototypes');
    final blocker = await Directory('${gallery.root.path}/organization.json.tmp').create();
    try {
      await expectLater(projects.create('Unpublished', publish:publish), throwsA(isA<FileSystemException>()));
      await expectLater(PrototypeProject.create(boards,'Unpublished',publish:publish), throwsA(isA<FileSystemException>()));
      await expectLater(gallery.create('Unpublished',publish:publish), throwsA(isA<FileSystemException>()));
    } finally {
      await blocker.delete();
    }
    expect(await projects.list(),isEmpty);
    expect(await gallery.list(),isEmpty);
    expect(await PrototypeProject.list(boards),isEmpty);
    await layout.load();
    expect(layout.membership,isEmpty);
    final pixel = await gallery.create('Regular',publish:publish);
    final hybrid = await projects.create('Legacy',publish:publish);
    await layout.load();
    expect(layout.membership[pixel.id],stack);
    expect(layout.membership['gallery-hybrid:${hybrid.id}'],stack);
  });

  testWidgets('inside stack offers the root layouts, creates linked art and reopens in place', (t) async {
    final layout = GalleryLayout(gallery.root);
    final album = (await t.runAsync(() async {
      await gallery.initialize();
      await SampleLibrary(gallery).remove();
      final item = await projects.create('First');
      final id = layout.addStack('Collection');
      layout.move('gallery-hybrid:${item.id}',id);
      await layout.save();
      return id;
    }))!;
    await _home(t,support,const Size(860,900),target:album);
    Future<void> menu() async {
      await t.tap(find.text('New drawing'));
      await _ready(t,find.text('Pixel canvas'));
      await t.tap(find.text('Pixel canvas'));
      await t.pumpAndSettle();
      expect(find.text('Prototype · linked pages'),findsNothing);
      expect(find.textContaining('Pages · '),findsNothing);
      expect(find.text('Animation'),findsNothing);
      expect(find.text('Hybrid · open canvas'),findsNothing);
      expect(find.text('Adaptive Hybrid'),findsNothing);
      for (final label in ['Pixel canvas','Hybrid','Vector · SVG']) {
        expect(find.text(label),findsWidgets);
      }
    }
    Future<void> cancel() async {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await _ready(t,find.text('New drawing'));
    }
    await menu();
    await cancel();
    await t.tap(_key(album));
    await _ready(t,find.text('First'));
    await t.pumpAndSettle();
    await menu();
    await cancel();
    for (final name in ['Hybrid','Prototype · linked pages']) {
      final proto = name.startsWith('Prototype');
      if (proto) {
        await t.tap(find.byTooltip('Gallery options'));
        await t.pumpAndSettle();
        await t.tap(find.text('Standalone project'));
        await _ready(t,find.text(name));
        await t.tap(find.text(name));
        await t.pumpAndSettle();
        for (final label in ['Pages · Left to right','Pages · Right to left','Pages · Top to bottom']) {
          expect(find.text(label),findsWidgets);
        }
        expect(find.text('Pixel canvas'), findsNothing);
      } else {
        await menu();
      }
      await t.tap(find.text(name).last);
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField,proto ? 'Prototype name' : 'Drawing name'),'Inside $name');
      await t.tap(find.text('Create'));
      await _ready(t,proto ? find.byType(PrototypeBoard) : _key('hybrid-ready'));
      await t.binding.handlePopRoute();
      await _ready(t,find.text('Inside $name'));
    }
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      await layout.load();
      expect(layout.membership.values.where((id)=>id==album).length,3);
      expect((await projects.list()).length,2);
    });
    await _home(t,support,const Size(860,900),target:album);
    expect(find.text('Inside Hybrid'),findsNothing);
    await t.tap(_key(album));
    await _ready(t,find.text('Inside Hybrid'));
    expect(find.text('Inside Prototype · linked pages'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('last opened ranks linked art after real visits and restart', (t) async {
    final layout = GalleryLayout(gallery.root);
    final pair = (await t.runAsync(() async {
      await gallery.initialize();
      final board = await PrototypeProject.create(Directory('${gallery.root.path}/prototypes'), 'Board', width: 128, height: 64);
      final first = (await PrototypeProject.catalog(board.directory.parent)).single;
      final canvas = await projects.create('Wash',adaptive:true);
      final a = 'gallery-prototype:${first.id}', b = 'gallery-hybrid:${canvas.id}';
      layout.view = (grouped:false,descending:true,sort:GallerySort.opened);
      layout.order.addAll([a,b]);
      await layout.save();
      return (a,b,canvas.canvas.parent,board.directory);
    }))!;
    final a = _key(pair.$1), b = _key(pair.$2);
    await _home(t,support,const Size(860,800),target:pair.$1);
    expect(t.getTopLeft(a).dx,lessThan(t.getTopLeft(b).dx));
    await t.tap(b);
    await _ready(t,_key('hybrid-ready'));
    await t.binding.handlePopRoute();
    await _ready(t,b);
    expect(t.getTopLeft(b).dx,lessThan(t.getTopLeft(a).dx));
    await t.runAsync(() async {
      await File('${pair.$3.path}/opened').setLastModified(DateTime(2020));
    });
    await t.tap(a);
    await _ready(t,find.byType(PrototypeBoard));
    await t.binding.handlePopRoute();
    await _ready(t,a);
    expect(t.getTopLeft(a).dx,lessThan(t.getTopLeft(b).dx));
    await t.pumpWidget(const SizedBox());
    await _home(t,support,const Size(860,800),target:pair.$1);
    expect(t.getTopLeft(a).dx,lessThan(t.getTopLeft(b).dx));
    await t.runAsync(() async {
      expect(await File('${pair.$4.path}/opened').exists(),isTrue);
      await layout.load();
      expect(layout.view.sort,GallerySort.opened);
    });
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('visible generated square covers fit without replacing custom files', (t) async {
    final pair = (await t.runAsync(() async {
      await gallery.initialize();
      final a = await projects.create('Old landscape');
      final b = await projects.create('Custom');
      final book = await WorldBook.open(a.canvas);
      try {
        await book.pen([
          for (final x in [-150.0, 150.0])
            (point: Offset(x, 0), pressure: 1.0, tilt: 0.0, direction: 0.0, speed: 0.0, micros: x < 0 ? 0 : 2000),
        ], color: 0xffff2222, width: 24);
        final bytes = (await WorldPadState.renderCover(book))!;
        for (final p in [a, b]) {
          await File('${p.canvas.path}/cover.png').writeAsBytes(bytes);
        }
        return (a.id, b.id, bytes);
      } finally {
        await book.close();
      }
    }))!;
    for (var i = 0; i < 2; i++) {
      await _home(t, support, const Size(1280, 1000), target: 'gallery-hybrid:${pair.$1}');
      final fit = _key('fit-cover-${pair.$1}');
      await _wait(t, () => fit.evaluate().isNotEmpty);
      expect(_key('fit-cover-${pair.$2}'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        for (final id in [pair.$1, pair.$2]) {
          expect(await (await projects.open(id)).cover!.readAsBytes(), pair.$3);
        }
      });
    }
  });

  testWidgets('grouped desktop cards, rename, cancel and confirm deletion', (
    t,
  ) async {
    final item = (await t.runAsync(() async {
      await gallery.initialize();
      final layout = GalleryLayout(gallery.root);
      layout.view = (
        sort: GallerySort.manual,
        descending: false,
        grouped: true,
      );
      await layout.save();
      return projects.create('Journey');
    }))!;
    await _home(t, support, const Size(1280, 1000));
    const mouse = PointerDeviceKind.mouse;
    await t.tap(_key('gallery-hybrid:${item.id}'), kind: mouse);
    await _ready(t, _key('hybrid-ready'));
    expect(t.widget<HybridEditor>(find.byType(HybridEditor)).adaptive,isFalse);
    expect(
      t.widget<HybridEditor>(find.byType(HybridEditor)).directory.path,
      item.canvas.path,
    );
    await t.binding.handlePopRoute();
    await _ready(t, _key('gallery-hybrid'));
    await t.tap(_key('gallery-hybrid'), kind: mouse);
    final menu = _key('hybrid-actions:${item.id}');
    Future<void> select(String label) async {
      await _wait(
        t,
        () =>
            menu.evaluate().isNotEmpty &&
            t.widget<PopupMenuButton<String>>(menu).enabled,
      );
      await t.pumpAndSettle();
      await t.tap(menu, kind: mouse);
      await t.pumpAndSettle();
      await t.tap(find.text(label), kind: mouse);
      await t.pumpAndSettle();
    }

    await _ready(t, menu);
    await select('Rename');
    await t.enterText(find.byType(TextField), 'Destination');
    await t.tap(find.text('Rename'));
    await _ready(t, find.text('Destination'));
    await select('Delete');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(item.canvas.existsSync(), isTrue);
    await select('Delete');
    await t.tap(find.text('Delete'));
    await _ready(t, find.text('New Hybrid'));
    expect(item.canvas.existsSync(), isFalse);
    await t.binding.handlePopRoute();
    await _ready(t, _key('gallery-new-hybrid'));
    expect(find.text('Prototypes'), findsOneWidget);
    await disposePrototypeFixture(t, support);
  });
}
