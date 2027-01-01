import 'package:ink_lab/page_book.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/drawing_time.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory home, root;
  setUp(() async {
    home = await Directory.systemTemp.createTemp('tipstroke-prototypes-');
    root = Directory('${home.path}/prototypes');
  });
  tearDown(() => home.delete(recursive: true));

  Future<PrototypeProject> create() =>
      PrototypeProject.create(root, '  My board  ', width: 80, height: 48);
  File index(PrototypeProject p) => File('${p.directory.path}/prototype.json');
  const area = Rect.fromLTRB(.1, .2, .7, .8);

  test('switching modes retains shared art, timelines, layouts and independent comic order', () async {
    var board = await create();
    final folder = board.directory;
    final a = board.start;
    final b = (await board.add('Details', const Offset(85, 22))).id;
    expect(board.mode, isNull);
    await board.activate(ProjectMode.animation);
    board = await PrototypeProject.open(folder);
    expect(board.mode, ProjectMode.animation);
    final source = board.artwork(a);
    final doc = Sketch();
    final store = SketchStore(source);
    await store.open(doc);
    doc..addLayer()..start(const Offset(13, 14), 1, 0, 0)..finish()..addFrame()..setExposure(5);
    final frame = doc.frameId(1);
    await store.save(doc);
    expect(doc.setFrameMediaTiming(1, sourceTimeUs: 42000, durationUs: 123456), isTrue);
    doc..start(const Offset(44, 26), 1, 0, 0)..finish();
    await store.save(doc);
    final original = await source.readAsBytes();
    await board.activate(ProjectMode.prototype);
    board = await PrototypeProject.open(folder);
    expect(board.mode, ProjectMode.prototype);
    await board.addAlternate(a);
    await board.putLink(a,b,area,alternate:true);
    await board.putLink(b,a,area);
    final other = board.artwork(a,alternate:true);
    await board.activate(ProjectMode.comic);
    board = await PrototypeProject.open(folder);
    expect(board.mode, ProjectMode.comic);
    final comic = await board.comic();
    expect(comic.artwork(a).path, source.path);
    const swatch = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    comic.setColor(swatch,(name: 'Azure',rgb: 0xff123456));
    await comic.edit('arrange',order:[1,0]);
    await expectLater(comic.edit('delete'),throwsStateError);
    await comic.finishSession();
    await board.activate(ProjectMode.animation);
    board = await PrototypeProject.open(folder);
    expect(board.mode,ProjectMode.animation);
    expect(board.pages.first.id,a);
    expect(board.targetAt(a,area.center,alternate:true),b);
    expect(board.targetAt(b,area.center),a);
    expect(board.artwork(a,alternate:true).path,other.path);
    expect(await other.exists(),isTrue);
    expect(await source.readAsBytes(),original);
    final reopened = Sketch();
    await SketchStore(source).open(reopened);
    expect(reopened.frameCount,2);
    expect(reopened.frameExposure(1),5);
    expect(reopened.frameSourceTimeUs(1),42000);
    expect(reopened.frameDurationUs(1),123456);
    expect(reopened.frameId(1),frame);
    final extra = await board.add('Extra', const Offset(500, 100));
    await board.reorder(extra.id, 0);
    await board.activate(ProjectMode.comic);
    board = await PrototypeProject.open(folder);
    final expanded = await board.comic();
    expect(await expanded.idAt(0), b);
    expect(await expanded.idAt(2), extra.id);
    await expanded.finishSession();
    await board.remove(extra.id);
    board = await PrototypeProject.open(folder);
    expect(board.mode, ProjectMode.comic);
    expect(board.targetAt(a,area.center,alternate:true),b);
    expect(board.targetAt(b,area.center),a);
    expect(await source.readAsBytes(),original);
    final back = await board.comic();
    expect(back.count, 2);
    expect(back.colors[swatch]?.rgb,0xff123456);
    expect(await back.idAt(0),b);
  });

  test('native animation and comic forks retain page IDs, frames, order and linked colors', () async {
    final store = GalleryStore(Directory('${home.path}/source'));
    await store.initialize();
    for (final comic in [false,true]) {
      final palette = PageBook.newId();
      final source = await store.create('Original',initializeDrawing:(file) async {
        if (comic) {
          final pages = await PageBook.create(file.parent,80,48,PageLayout.left);
          pages.setColor(palette,(name:'Ink',rgb:0xff3080ff));
          await pages.edit('add');
          await pages.edit('move', destination:0);
          file = pages.artwork(pages.currentId);
        }
        final doc = Sketch(width:80,height:48);
        final writer = SketchStore(file);
        if (comic) await writer.open(doc);
        doc..addLayer()..start(const Offset(12,12),1,0,0)..finish()..addFrame()..setExposure(7);
        if (comic) doc.addLinkedColorLayer(0xff3080ff,pageColorId:palette);
        doc.setFrameMediaTiming(1,sourceTimeUs:55331,durationUs:127813);
        await writer.save(doc);
      });
      final original = await source.sketchFile.readAsBytes();
      final id = source.book?.currentId ?? source.id;
      final copy = await PrototypeProject.sharedCopy(root,source,ProjectMode.animation);
      expect(copy.start,id);
      expect(copy.artwork(id).path,isNot(source.sketchFile.path));
      expect(await copy.artwork(id).readAsBytes(),original);
      await copy.activate(ProjectMode.prototype);
      await copy.addAlternate(id);
      await copy.putLink(id,id,area,alternate:true);
      await copy.activate(ProjectMode.comic);
      final pages = await copy.comic();
      if (comic) {
        expect(pages.layout,PageLayout.left);
        expect(pages.colors[palette]?.rgb,0xff3080ff);
        expect(await pages.idAt(1),await source.book!.idAt(1));
        await pages.edit('arrange',order:[1,0]);
        await pages.edit('undo');
        expect(await pages.idAt(0),id);
      }
      await copy.activate(ProjectMode.animation);
      final again = await PrototypeProject.open(copy.directory);
      expect(again.targetAt(id,area.center,alternate:true),id);
      final check = Sketch();
      final writer = SketchStore(again.artwork(id));
      await writer.open(check);
      expect(check.frameExposure(1),7);
      expect(check.frameDurationUs(1),127813);
      expect(check.frameSourceTimeUs(1),55331);
      check.addLayer();
      await writer.save(check);
      expect(await source.sketchFile.readAsBytes(),original);
      expect(await again.artwork(id).readAsBytes(),isNot(original));
      var polls = 0;
      await expectLater(PrototypeProject.sharedCopy(root,source,ProjectMode.comic,
        cancelled:()=>++polls>2),throwsA(isA<BoardCopyCancelled>()));
    }
    expect((await root.list().toList()).length,2);
  });

  test(
    'isolated editable drawings, names, board order and start reopen',
    () async {
      final gallery = GalleryStore(home);
      await gallery.initialize();
      final plain = await gallery.create('Separate gallery drawing');
      expect(await PrototypeProject.list(root), isEmpty);
      final project = await create();
      final first = project.pages.single;
      expect(
        (first.title, first.position, project.start),
        ('Page 1', Offset.zero, first.id),
      );
      expect(first.id, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(project.title, 'My board');
      final doc = Sketch();
      expect(await SketchStore(project.artwork(first.id)).open(doc), isTrue);
      expect((doc.width, doc.height, doc.read(8, 8)), (80, 48, 0));

      final second = await project.add('Checkout', const Offset(30, 60));
      final third = await project.add('Receipt', const Offset(45, 20));
      await project.reorder(first.id, 2);
      await project.move(first.id, const Offset(-45.5, 220));
      await project.rename(first.id, '  Start / 首页  ');
      await project.renameProject('Shop');
      await project.setStart(third.id);
      expect(first.title, 'Start / 首页');
      expect((await project.drawing(first.id)).name, first.title);

      final loaded = await PrototypeProject.open(project.directory);
      expect(loaded.title, 'Shop');
      expect(loaded.start, third.id);
      expect(loaded.pages.map((p) => p.id), [second.id, third.id, first.id]);
      expect(loaded.page(first.id).position, const Offset(-45.5, 220));
      expect(
        (await loaded.drawing(second.id)).sketchFile.path,
        loaded.artwork(second.id).path,
      );
      expect((await gallery.list()).single.id, plain.id);
    },
  );

  test(
    'duplicate copies real tiles and link destinations but no drawing time',
    () async {
      final project = await create();
      final source = project.start;
      final doc = Sketch();
      final store = SketchStore(project.artwork(source));
      await store.open(doc);
      void tap(int color) {
        doc
          ..tool = DrawingTool.pen
          ..size = 5
          ..color = color
          ..start(const Offset(12, 12), 1, 0, 0)
          ..finish();
      }

      tap(0xff123456);
      await store.save(doc);
      final original = await project.drawing(source);
      await File('${original.directory.path}/${DrawingTime.filename}')
          .writeAsString('{"version":1,"years":{"2026":9000}}');
      final other = await project.add('Other', Offset.zero);
      await project.putLink(source, other.id, area);
      await project.putLink(source, source, const Rect.fromLTRB(.8, .8, 1, 1));
      final copy = await project.duplicate(source, const Offset(99, 42));
      expect(copy.id, isNot(source));
      expect(copy.title, 'Page 1 copy');
      expect(copy.links.first.id, isNot(project.page(source).links.first.id));
      expect(copy.links.map((l) => l.target), [other.id, copy.id]);
      expect(await DrawingTime.read(original.directory), {2026: 9000});
      expect(
        await DrawingTime.read((await project.drawing(copy.id)).directory),
        isEmpty,
      );

      tap(0xffddccbb);
      await store.save(doc);
      final loaded = Sketch();
      await SketchStore(project.artwork(copy.id)).open(loaded);
      expect(loaded.read(12, 12), 0xff123456);
      expect(doc.read(12, 12), 0xffddccbb);
    },
  );

  test(
    'overlap, edit and remove links, delete start and incoming links',
    () async {
      final project = await create();
      final first = project.start;
      await expectLater(project.remove(first), throwsStateError);
      final second = (await project.add('Two', Offset.zero)).id;
      final third = (await project.add('Three', Offset.zero)).id;
      const point = Offset(.4, .5);
      await project.putLink(first, second, area);
      await project.putLink(first, third, const Rect.fromLTRB(.3, .4, .6, .7));
      final top = project.page(first).links.last.id;
      expect(project.targetAt(first, point), third);
      expect(project.targetAt(first, const Offset(.2, .21)), second);
      expect(project.targetAt(first, Offset.zero), isNull);
      await project.putLink(
        first,
        third,
        const Rect.fromLTRB(.8, .8, 1, 1),
        linkId: top,
      );
      expect(project.targetAt(first, point), second);
      expect(project.page(first).links.last.id, top);
      await project.removeLink(first, top);
      await project.putLink(third, second, area);
      await project.setStart(second);
      await project.remove(second);
      final reloaded = await PrototypeProject.open(project.directory);
      expect(reloaded.start, first);
      expect(reloaded.pages.length, 2);
      expect(reloaded.pages.every((p) => p.links.isEmpty), isTrue);
      expect(() => reloaded.artwork(second), throwsStateError);
      expect(
        (await GalleryStore(reloaded.directory).list(trash: true)).single.id,
        second,
      );
    },
  );

  test(
    'invalid or stale edits cannot change the published board or drawings',
    () async {
      final project = await create();
      final id = project.start;
      final stale = await PrototypeProject.open(project.directory);
      await project.renameProject('Updated');
      final original = await index(project).readAsString();
      await expectLater(stale.rename(id, 'Lost update'), throwsStateError);
      await expectLater(project.add(' ', Offset.zero), throwsFormatException);
      await expectLater(
        project.add('Invalid', const Offset(double.infinity, 0)),
        throwsFormatException,
      );
      expect((await GalleryStore(project.directory).list()).single.id, id);
      await expectLater(
        project.move(id, const Offset(double.nan, 1)),
        throwsFormatException,
      );
      await expectLater(project.reorder(id, 1), throwsRangeError);
      await expectLater(project.putLink(id, 'missing', area), throwsStateError);
      await expectLater(
        project.putLink(id, id, area, linkId: 'missing'),
        throwsStateError,
      );
      for (final bad in [
        Rect.zero,
        const Rect.fromLTRB(-.1, 0, .4, .8),
        const Rect.fromLTRB(0, 0, 1, 1.1),
      ]) {
        await expectLater(project.putLink(id, id, bad), throwsFormatException);
      }
      expect(project.pages.single.position, Offset.zero);
      expect(project.pages.single.links, isEmpty);
      expect((await project.drawing(id)).name, 'Page 1');
      expect(await index(project).readAsString(), original);
    },
  );

  test(
    'discovery uses artwork dates and leaves corrupt sibling metadata intact',
    () async {
      final older = await create();
      final newer = await create();
      final before = await older.drawing(older.start);
      await older
          .artwork(older.start)
          .setLastModified(DateTime.now().add(const Duration(days: 2)));
      await older.noteArtworkEdit(before);
      expect((await PrototypeProject.list(root)).first.start, older.start);
      final data = jsonDecode(await index(newer).readAsString());
      data['pages'][0]['id'] = data['start'] = '../../projects';
      final invalid = jsonEncode(data);
      await index(newer).writeAsString(invalid);
      await expectLater(
        PrototypeProject.open(newer.directory),
        throwsFormatException,
      );
      expect((await PrototypeProject.list(root)).single.start, older.start);
      expect(await index(newer).readAsString(), invalid);
    },
  );
  test('22 layered drawings keep layout pixels, titles and graph without shelf artwork reads', () async {
    final project = await create();
    final ids = <String>[];
    String title(int i) => 'Étape / 画面 ${100 - i}';
    for (var i = 0; i < 22; i++) {
      if (i == 0) {
        await project.rename(project.start, title(i));
      } else {
        await project.add(title(i), Offset(250.0 * i, -30));
      }
      final id = project.pages.last.id;
      ids.add(id);
      final doc = Sketch();
      final store = SketchStore(project.artwork(id));
      expect(await store.open(doc), isTrue);
      expect((doc.width, doc.height), (80, 48));
      if (i == 0) {
        doc.renameLayer(0, 'Surface');
        expect(doc.addLayer(), isTrue);
        doc.renameLayer(1, 'Controls');
      }
      expect(doc.layerCount, 2);
      expect([doc.layerName(0), doc.layerName(1)], ['Surface', 'Controls']);
      expect(doc.read(10, 10), 0);
      doc
        ..selectLayer(0)
        ..tool = DrawingTool.pen
        ..size = 6
        ..color = 0xff220000 + i
        ..start(const Offset(10, 10), 1, 0, 0)
        ..finish();
      doc
        ..selectLayer(1)
        ..color = 0xff007700 + i
        ..start(const Offset(48, 24), 1, 0, 0)
        ..finish();
      await store.save(doc);
      if (i > 0) await project.putLink(ids[i - 1], id, area);
    }
    await project.putLink(ids.last, ids.first, area);
    await project.setStart(ids[10]);
    await project.reorder(ids.last, 0);
    final header = index(project);
    // Fail at file construction even for a stat, a thumbnail lookup or an
    // attempted recovery of a page from its .previous manifest.
    final reopened = await IOOverrides.runZoned(
      () async {
        final fromShelf = (await PrototypeProject.list(root)).single;
        expect(fromShelf.pages.length, 22);
        final board = await PrototypeProject.open(fromShelf.directory);
        expect(board.start, ids[10]);
        expect(board.pages.map((p) => p.id), [ids.last, ...ids.take(21)]);
        for (var i = 0; i < ids.length; i++) {
          expect(board.page(ids[i]).title, title(i));
          expect(
            board.targetAt(ids[i], const Offset(.3, .4)),
            ids[(i + 1) % ids.length],
          );
        }
        return board;
      },
      createFile: (path) {
        expect(path.replaceAll('\\', '/'), header.path.replaceAll('\\', '/'));
        return header;
      },
    );
    for (var i = 0; i < ids.length; i++) {
      final doc = Sketch();
      expect(await SketchStore(reopened.artwork(ids[i])).open(doc), isTrue);
      expect((doc.width, doc.height, doc.layerCount), (80, 48, 2));
      expect(doc.layerPixel(0, 10, 10), 0xff220000 + i);
      expect(doc.layerPixel(1, 48, 24), 0xff007700 + i);
      expect(doc.layerPixel(1, 10, 10), 0);
    }
  });

  test('metadata budget permits over 1024 pages and 256 links, rejects oversized index', () async {
    final project = await create();
    final file = index(project);
    final data = jsonDecode(await file.readAsString());
    String id(int i) => i.toRadixString(16).padLeft(32, '0');
    final pages = data['pages'] as List;
    for (var i = 1; i <= 1024; i++) {
      pages.add({
        'id': id(i),
        'title': 'Screen $i',
        'position': [i, 0],
        'links': [],
      });
    }
    pages.first['links'] = [
      for (var i = 1; i <= 257; i++)
        {
          'id': id(2000 + i),
          'target': id(i),
          'rect': [0, 0, 1, 1],
        },
    ];
    await file.writeAsString(jsonEncode(data));
    final opened = await PrototypeProject.open(project.directory);
    expect(opened.pages.length, 1025);
    expect(opened.targetAt(opened.start, const Offset(.5, .5)), id(257));
    await opened.renameProject('Large project');
    expect(
      (await PrototypeProject.open(project.directory)).pages.first.links.length,
      257,
    );
    final handle = await file.open(mode: FileMode.append);
    await handle.truncate(4 * 1024 * 1024 + 1);
    await handle.close();
    await expectLater(
      PrototypeProject.open(project.directory),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'size',
          contains('4 MiB'),
        ),
      ),
    );
  });

  test(
    'trash collision leaves removal committed and both folders intact',
    () async {
      final project = await create();
      final old = project.start;
      final live = await project.add('Survivor', Offset.zero);
      final artwork = project.artwork(old);
      await project.putLink(live.id, old, area);
      final conflict = Directory('${project.directory.path}/trash/$old');
      await conflict.create();
      final other = await File('${conflict.path}/keep').writeAsString('prior');
      await project.remove(old);
      expect(project.start, live.id);
      expect(project.pages.single.links, isEmpty);
      expect((await PrototypeProject.open(project.directory)).start, live.id);
      expect(await artwork.exists(), isTrue);
      expect(await other.readAsString(), 'prior');
    },
  );
}
