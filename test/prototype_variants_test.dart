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
  late Directory root;
  late PrototypeProject board;
  late String first;
  const left = Rect.fromLTRB(.1, .2, .4, .8);
  const right = Rect.fromLTRB(.6, .2, .9, .8);
  const hit = Offset(.2, .5);
  const hitRight = Offset(.8, .5);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tipstroke-layouts-');
    board = await PrototypeProject.create(
      root,
      'Layouts',
      width: 48,
      height: 80,
    );
    first = board.start;
  });
  tearDown(() => root.delete(recursive: true));

  File index() => File('${board.directory.path}/prototype.json');
  Future<int> version() async =>
      jsonDecode(await index().readAsString())['version'] as int;

  Future<Sketch> read(String id, {bool alternate = false}) async {
    final sketch = Sketch();
    expect(
      await SketchStore(board.artwork(id, alternate: alternate)).open(sketch),
      isTrue,
    );
    return sketch;
  }

  Future<void> paint(String id, int color, {bool alternate = false}) async {
    final store = SketchStore(board.artwork(id, alternate: alternate));
    final sketch = Sketch();
    expect(await store.open(sketch), isTrue);
    expect(sketch.addLayer(), isTrue);
    sketch
      ..tool = DrawingTool.pen
      ..color = color
      ..size = 6
      ..start(const Offset(12, 12), 1, 0, 0)
      ..finish();
    await store.save(sketch);
  }

  test('v1 remains readable and unchanged until an explicit blank alternate is added', () async {
    expect(await version(), 1);
    final other = (await board.add('Next', const Offset(16, 32))).id;
    await board.putLink(first, other, left);
    await board.rename(first, 'Entry');
    await board.reorder(first, 1);
    await paint(first, 0xff221100);
    final prior = await board.artwork(first).readAsBytes();
    final stale = await PrototypeProject.open(board.directory);
    expect(await version(), 1);
    expect(board.hasAlternate(first), isFalse);
    expect(() => board.artwork(first, alternate: true), throwsStateError);
    await expectLater(board.drawing(first, alternate: true), throwsStateError);
    expect(() => board.linksFor(first, alternate: true), throwsStateError);
    expect(() => board.targetAt(first, hit, alternate: true), throwsStateError);
    await expectLater(
      board.putLink(first, other, left, alternate: true),
      throwsStateError,
    );
    expect(await version(), 1);

    await board.addAlternate(first);
    expect(await version(), 2);
    expect(await board.artwork(first).readAsBytes(), prior);
    await expectLater(board.addAlternate(first), throwsStateError);
    await expectLater(stale.addAlternate(other), throwsStateError);
    expect((await GalleryStore(board.directory).list()).length, 3);
    board = await PrototypeProject.open(board.directory);
    expect(board.hasAlternate(first), isTrue);
    expect(board.hasAlternate(other), isFalse);
    final primary = await read(first);
    final alt = await read(first, alternate: true);
    expect(
      (primary.width, primary.height, primary.layerCount, primary.read(12, 12)),
      (48, 80, 2, 0xff221100),
    );
    expect(
      (alt.width, alt.height, alt.layerCount, alt.read(12, 12)),
      (80, 48, 1, 0),
    );
    expect(board.linksFor(first, alternate: true), isEmpty);
    expect(board.targetAt(first, hit), other);

    final before = await board.drawing(first, alternate: true);
    expect(before.id, isNot(first));
    expect(before.sketchFile.path, board.artwork(first, alternate: true).path);
    await paint(first, 0xff1122cc, alternate: true);
    final future = DateTime.now().add(const Duration(days: 1));
    await before.sketchFile.setLastModified(future);
    await board.noteArtworkEdit(before);
    expect(
      await index().lastModified(),
      await before.sketchFile.lastModified(),
    );
    expect(await board.artwork(first).readAsBytes(), prior);
    await board.rename(first, 'Lobby');
    for (final alt in [false, true]) {
      expect((await board.drawing(first, alternate: alt)).name, 'Lobby');
    }
    board = (await PrototypeProject.list(root)).single;
    expect((await read(first, alternate: true)).read(12, 12), 0xff1122cc);
    final newPage = await board.add('Normal', Offset.zero);
    expect(board.hasAlternate(newPage.id), isFalse);
    final normal = await read(newPage.id);
    expect((normal.width, normal.height), (48, 80));
  });

  test(
    'layout-local hotspots stay independent and only target logical pages',
    () async {
      final a = (await board.add('A', Offset.zero)).id;
      final b = (await board.add('B', Offset.zero)).id;
      await board.addAlternate(first);
      await board.putLink(first, a, left);
      await board.putLink(first, b, left, alternate: true);
      final primary = board.linksFor(first).single;
      final alt = board.linksFor(first, alternate: true).single;
      expect(alt.id, isNot(primary.id));
      expect(board.targetAt(first, hit), a);
      expect(board.targetAt(first, hit, alternate: true), b);
      expect(board.hasAlternate(b), isFalse);
      final artworkId = (await board.drawing(first, alternate: true)).id;
      await expectLater(
        board.putLink(first, artworkId, left),
        throwsStateError,
      );
      await expectLater(
        board.removeLink(first, primary.id, alternate: true),
        throwsStateError,
      );
      await expectLater(
        board.putLink(first, a, left, linkId: alt.id),
        throwsStateError,
      );
      await board.putLink(first, b, right, linkId: alt.id, alternate: true);
      board = await PrototypeProject.open(board.directory);
      expect(board.targetAt(first, hit), a);
      expect(board.targetAt(first, hitRight), isNull);
      expect(board.targetAt(first, hit, alternate: true), isNull);
      expect(board.targetAt(first, hitRight, alternate: true), b);
      await board.removeLink(first, alt.id, alternate: true);
      expect(board.linksFor(first, alternate: true), isEmpty);
      expect(board.linksFor(first).single.id, primary.id);
    },
  );

  test('duplicate isolates artwork, copies self-links and excludes past time in both layouts', () async {
    await board.addAlternate(first);
    final other = (await board.add('End', Offset.zero)).id;
    final ids = <String>{};
    for (final alt in [false, true]) {
      final original = await board.drawing(first, alternate: alt);
      ids.add(original.id);
      await paint(first, alt ? 0xff123456 : 0xff654321, alternate: alt);
      await File('${original.directory.path}/${DrawingTime.filename}')
          .writeAsString('{"version":1,"years":{"2026":15000}}');
      await board.putLink(first, first, left, alternate: alt);
      await board.putLink(first, other, right, alternate: alt);
    }
    final copy = await board.duplicate(first, const Offset(-10, 80));
    board = await PrototypeProject.open(board.directory);
    expect(board.pages.length, 3);
    expect(board.hasAlternate(copy.id), isTrue);
    for (final alt in [false, true]) {
      final copied = await board.drawing(copy.id, alternate: alt);
      expect(ids.add(copied.id), isTrue);
      expect(await DrawingTime.read(copied.directory), isEmpty);
      final links = board.linksFor(copy.id, alternate: alt);
      expect(links.map((l) => l.target), [copy.id, other]);
      expect(
        links.first.id,
        isNot(board.linksFor(first, alternate: alt).first.id),
      );
      await paint(first, 0xffff0000, alternate: alt);
      final untouched = await read(copy.id, alternate: alt);
      expect(untouched.layerCount, 2);
      expect(untouched.read(12, 12), alt ? 0xff123456 : 0xff654321);
    }
    expect(ids.length, 4);
  });

  test('deletion prunes both incoming sets and retires only the two removed artworks', () async {
    final survivor = (await board.add('Survivor', Offset.zero)).id;
    await board.addAlternate(first);
    await board.addAlternate(survivor);
    final alternateId = (await board.drawing(first, alternate: true)).id;
    for (final alt in [false, true]) {
      await board.putLink(survivor, first, left, alternate: alt);
      await board.putLink(survivor, survivor, right, alternate: alt);
    }
    await board.remove(first);
    board = await PrototypeProject.open(board.directory);
    expect(board.start, survivor);
    expect(board.pages.single.id, survivor);
    for (final alt in [false, true]) {
      expect(board.targetAt(survivor, hit, alternate: alt), isNull);
      expect(board.targetAt(survivor, hitRight, alternate: alt), survivor);
      expect(await board.artwork(survivor, alternate: alt).exists(), isTrue);
    }
    final trash = await GalleryStore(board.directory).list(trash: true);
    expect(trash.map((e) => e.id), unorderedEquals([first, alternateId]));
    await board.add('Blank', Offset.zero);
    await board.remove(survivor);
    expect(await version(), 2);
    expect(
      (await PrototypeProject.open(board.directory)).pages.single.title,
      'Blank',
    );
  });

  test('missing second layout rolls back staged duplicate without changing published files', () async {
    await board.addAlternate(first);
    final header = await index().readAsString();
    final alternate = board.artwork(first, alternate: true);
    final held = await alternate.rename('${alternate.path}.held');
    await expectLater(
      board.duplicate(first, Offset.zero),
      throwsFormatException,
    );
    expect(await index().readAsString(), header);
    expect(board.pages.single.id, first);
    expect(
      await Directory('${board.directory.path}/projects').list().length,
      2,
    );
    await held.rename(alternate.path);
    expect((await read(first, alternate: true)).width, 80);
  });

  test('rejects aliasing, unsafe IDs, malformed alternates, broken targets and unsupported versions', () async {
    final second = (await board.add('Second', Offset.zero)).id;
    await board.addAlternate(first);
    await board.addAlternate(second);
    await board.putLink(first, second, left, alternate: true);
    final header = await index().readAsString();
    Future<void> invalid(
      void Function(Map board, Map primary, Map alt) change,
    ) async {
      final data = jsonDecode(header) as Map;
      final primary = data['pages'][0] as Map;
      final alt = primary['alternate'] as Map;
      change(data, primary, alt);
      await index().writeAsString(jsonEncode(data));
      await expectLater(
        PrototypeProject.open(board.directory),
        throwsFormatException,
      );
    }

    await invalid((d, p, a) => d['version'] = 1);
    await invalid((d, p, a) => d['version'] = 3);
    await invalid((d, p, a) => a['artwork'] = '../elsewhere');
    await invalid((d, p, a) => a['artwork'] = second);
    await invalid(
      (d, p, a) => a['artwork'] = d['pages'][1]['alternate']['artwork'],
    );
    await invalid((d, p, a) => a['links'][0]['target'] = a['artwork']);
    await invalid((d, p, a) => a['links'][0]['rect'] = [-1, 0, 1, 1]);
    await invalid((d, p, a) => p['alternate'] = null);
    await invalid((d, p, a) => a.remove('links'));
  });
}
