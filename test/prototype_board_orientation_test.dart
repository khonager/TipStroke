import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/prototype_board.dart';
import 'package:ink_lab/prototype_project.dart';

Finder _key(String name) => find.byKey(ValueKey('prototype-$name'));

Rect _paper(WidgetTester t, String id) => t.getRect(
  find.descendant(of: _key('page:$id'), matching: find.byType(RawImage)),
);

Future<PrototypeProject> _open(
  WidgetTester t, {
  required int width,
  required int height,
  required Size screen,
}) async {
  await t.binding.setSurfaceSize(screen);
  addTearDown(() => t.binding.setSurfaceSize(null));
  final root = Directory.systemTemp.createTempSync('board-orientation-');
  addTearDown(() => root.deleteSync(recursive: true));
  final project = (await t.runAsync(() async {
    final book = await PrototypeProject.create(
      root,
      'Shop',
      width: width,
      height: height,
    );
    final next = await book.add('Product', const Offset(216, 0));
    await book.addAlternate(book.start);
    await book.putLink(
      book.start,
      next.id,
      const Rect.fromLTWH(.7, .1, .2, .2),
      alternate: true,
    );
    return book;
  }))!;
  await t.pumpWidget(
    MaterialApp(
      theme: tipStrokeTheme(),
      home: PrototypeBoard(
        project: project,
        preferencesRoot: root,
        editor: (_) => throw StateError('Unexpected editor navigation'),
      ),
    ),
  );
  return project;
}

Future<void> _switch(WidgetTester t) async {
  await t.tap(_key('layout'));
  await t.pumpAndSettle();
}

void main() {
  for (final (w, h) in [(108, 240), (240, 108)]) {
    testWidgets(
      'An authored $w × $h board card turns around its center independently',
      (t) async {
        final book = await _open(
          t,
          width: w,
          height: h,
          screen: const Size(900, 680),
        );
        final first = book.start;
        final other = book.pages.last.id;
        final saved = File('${book.directory.path}/prototype.json');
        final originals = [
          saved,
          book.artwork(first),
          book.artwork(first, alternate: true),
        ];
        final bytes = [for (final f in originals) f.readAsBytesSync()];
        final before = _paper(t, first);
        final neighbor = _paper(t, other);
        expect(before.size.aspectRatio, closeTo(w / h, .00001));
        await _switch(t);
        final turned = _paper(t, first);
        expect(turned.size.aspectRatio, closeTo(h / w, .00001));
        expect(turned.width, closeTo(before.height, .00001));
        expect((turned.center - before.center).distance, lessThan(.00001));
        expect(_paper(t, other), neighbor);
        expect(turned.overlaps(neighbor), isFalse);
        expect(book.hasAlternate(other), isFalse);
        await _switch(t);
        expect(_paper(t, first), before);
        for (var i = 0; i < originals.length; i++) {
          expect(originals[i].readAsBytesSync(), bytes[i]);
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('Turning an edge card refits it without clipping the canvas', (
    t,
  ) async {
    final book = await _open(
      t,
      width: 144,
      height: 240,
      screen: const Size(360, 680),
    );
    final id = book.start;
    final board = t.getRect(_key('board'));
    final old = _paper(t, id);
    expect(old.center.dx - old.height / 2, lessThan(board.left));
    await _switch(t);
    final turned = _paper(t, id);
    expect(turned.intersect(board), turned);
    expect(turned.size.aspectRatio, closeTo(240 / 144, .00001));
    await t.tap(find.byTooltip('Fit pages'));
    await t.pumpAndSettle();
    final first = _paper(t, id);
    final second = _paper(t, book.pages.last.id);
    expect(first.intersect(board), first);
    expect(second.intersect(board), second);
    expect(first.overlaps(second), isFalse);
    expect(first.size.aspectRatio, closeTo(240 / 144, .00001));
    expect(second.size.aspectRatio, closeTo(144 / 240, .00001));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
