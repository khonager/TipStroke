import 'dart:io';
import 'dart:typed_data';

import 'package:ink_lab/sketch_store.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/page_history.dart';

import 'support/canvas_snapshot.dart';

Sketch fresh() => Sketch(width: 128, height: 128)
  ..tool = DrawingTool.pen
  ..nib = InkNib.direct
  ..size = 6;
void dot(Sketch doc, int x, [int color = 0xffee5511]) {
  doc.color = color;
  doc.start(Offset(x.toDouble(), 20), 1, 0, 0);
  expect(doc.finish(), isTrue);
}

void main() {
  test('large forks evict inactive tile weight before active edits', () {
    final doc = Sketch(width: 2048, height: 2048)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct;
    final tile = Uint32List(Sketch.tilePixels)..[0] = 0xff111111;
    doc.addImportedTiles(0, {for (var i = 0; i < 200; i++) i: tile});
    expect(doc.clear(), isTrue);
    doc.undo();
    dot(doc, 40);
    expect(doc.historyWeight, 201);
    expect(doc.clear(), isTrue);
    expect(doc.hasBranches, isFalse);
    expect(doc.undoCount, 2);
    expect(doc.historyWeight, 201);
  });
  test(
    'queued saves keep the chosen ending and reopen with no branches',
    () async {
      final directory = Directory.systemTemp.createTempSync('branch-save');
      addTearDown(() => directory.deleteSync(recursive: true));
      final store = SketchStore(File('${directory.path}/sketch'));
      final doc = fresh();
      dot(doc, 10);
      dot(doc, 30);
      doc.undo();
      dot(doc, 50);
      final first = store.save(doc);
      expect(doc.switchBranch(doc.branches.single), isTrue);
      await Future.wait([first, store.save(doc)]);
      final reopened = Sketch();
      await store.open(reopened);
      expect(reopened.read(30, 20), doc.color);
      expect(reopened.read(50, 20), 0);
      expect(reopened.historyLength, 0);
      expect(reopened.hasBranches, isFalse);
    },
  );
  test('nested endings share edits, including a switch at a partially undone cursor', () {
    final doc = fresh();
    dot(doc, 10);
    dot(doc, 20);
    dot(doc, 30);
    doc.undo();
    doc.undo();
    dot(doc, 40);
    dot(doc, 50);
    final first = doc.branches.single;
    expect(first.pixels!.length, 48 * 48);
    expect(doc.historyWeight, 5);
    expect(doc.parkedPageBytes, 256 * 1024 + 6 * Sketch.tilePixels * 4);
    doc.undo();
    dot(doc, 60);
    expect(doc.historyWeight, 6);
    final second = doc.branches.first;
    doc.undo();
    expect(doc.switchBranch(first), isTrue);
    expect(doc.read(30, 20), doc.color);
    expect(doc.read(40, 20), 0);
    final third = doc.branches.first;
    expect(doc.switchBranch(second), isTrue);
    expect(doc.read(50, 20), doc.color);
    expect(doc.read(20, 20), 0);
    expect(doc.switchBranch(third), isTrue);
    expect(doc.read(50, 20), 0);
    expect(doc.read(60, 20), doc.color);
    expect(doc.historyLength, 6);
    doc.undo();
    expect(doc.read(60, 20), 0);
    doc.redo();
    expect(doc.read(60, 20), doc.color);
    doc.resetHistory();
    expect(doc.hasBranches, isFalse);
    expect(doc.historyWeight, 0);
  });
  test('fork changes layer and frame structure without leaking edits', () {
    final doc = fresh();
    dot(doc, 10);
    doc.addLayer();
    dot(doc, 30);
    doc.undo();
    doc.undo();
    doc.addFrame();
    dot(doc, 50);
    expect(doc.switchBranch(doc.branches.single), isTrue);
    expect(doc.frameCount, 1);
    expect(doc.layerCount, 2);
    expect(doc.read(30, 20), doc.color);
    expect(doc.switchBranch(doc.branches.single), isTrue);
    expect(doc.frameCount, 2);
    expect(doc.layerCount, 1);
    expect(doc.read(50, 20), doc.color);
  });
  test('oldest paths go first, shared history is bounded and pressure releases alternatives', () {
    final doc = fresh();
    dot(doc, 10);
    for (var i = 1; i <= 9; i++) {
      doc.undo();
      dot(doc, 10 + i);
    }
    expect(doc.branches.length, 6);
    expect(doc.historyWeight, 7);
    final old = doc.branches.first;
    doc.reportMemoryPressure();
    expect(doc.switchBranch(old), isFalse);
    expect(doc.historyWeight, 1);
    doc.undo();
    dot(doc, 60);
    for (var i = 0; i < 270; i++) {
      dot(doc, 60, 0xff000000 + i);
      expect(doc.historyWeight, lessThanOrEqualTo(doc.undoBudgetTiles));
      expect(doc.historyLength, lessThanOrEqualTo(256));
    }
    expect(doc.hasBranches, isFalse);
    expect(doc.undoCount, 256);
  });
  test('page history follows the chosen path', () {
    final doc = fresh(), pages = PageHistory();
    void add(int x) {
      dot(doc, x);
      pages.remember('p', doc.undoToken);
    }

    add(10);
    add(20);
    add(30);
    pages.apply('p', doc, redo: false);
    pages.apply('p', doc, redo: false);
    add(40);
    doc.switchBranch(doc.branches.single);
    pages.switched('p', doc);
    for (final x in [30, 20, 10]) {
      expect(pages.target('p', doc, redo: false), 'p');
      pages.apply('p', doc, redo: false);
      expect(doc.read(x, 20), 0);
    }
  });
  testWidgets('hold Redo to choose an ending and tap Redo to follow it', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(fresh());
    final doc = view.paper.widget.doc as Sketch;
    Future<void> tap(double x) async {
      await t.tapAt(view.screen(x, 50), kind: PointerDeviceKind.stylus);
      await t.pump();
    }

    await tap(20);
    await tap(60);
    await t.tap(find.byTooltip('Undo'));
    await t.pump();
    await tap(100);
    expect(doc.hasBranches, isTrue);
    await t.longPress(find.byTooltip('Redo'));
    await t.pumpAndSettle();
    expect(find.text('Other endings'), findsOneWidget);
    await t.tap(find.text('Most recent'));
    await t.pumpAndSettle();
    expect(doc.read(60, 50), isNot(0));
    expect(doc.read(100, 50), 0);
    await t.tap(find.byTooltip('Undo'));
    await t.pump();
    await t.tap(find.byTooltip('Redo'));
    await t.pump();
    expect(doc.read(60, 50), isNot(0));
    await view.close();
  });
}
