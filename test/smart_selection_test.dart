import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/selection_geometry.dart';

import 'support/canvas_snapshot.dart';

Sketch sample({bool speck = false}) {
  final tile = Uint32List(Sketch.tilePixels);
  for (var y = 0; y < 48; y++) {
    for (var x = 0; x < 60; x++) {
      if (x == 40 && (y < 18 || y >= 26) ||
          x >= 10 && x < 18 && y >= 12 && y < 20) {
        tile[y * 128 + x] = 0xff000000;
      } else {
        tile[y * 128 + x] = x >= 20 && x < 40 ? 0xff999999 : 0xff777777;
      }
    }
  }
  if (speck) tile[10 * 128 + 8] = 0xffffffff;
  return Sketch(width: 60, height: 48)..addImportedTiles(0, {0: tile});
}

void main() {
  test('wand respects tolerance, connectedness, holes and gap width', () async {
    final doc = sample()..selection = const Rect.fromLTWH(50, 10, 5, 5);
    final old = doc.region;
    for (final (tolerance, gap, right) in [
      (33, 0, 20),
      (34, 7, 60),
      (34, 8, 40),
    ]) {
      final result = (await doc.smartSelection(
        4,
        4,
        tolerance: tolerance,
        gap: gap,
      ))!;
      expect(result.bounds, Rect.fromLTWH(0, 0, right.toDouble(), 48));
      for (var y = 0; y < 48; y++) {
        for (var x = 0; x < 60; x++) {
          final inside = x < right && doc.read(x, y) != 0xff000000;
          expect(result.contains(x, y), inside, reason: '$x,$y');
          expect(result.path.contains(Offset(x + .5, y + .5)), inside);
        }
      }
      expect(doc.region, same(old));
      expect(doc.undoCount, 0);
    }
    final result = (await doc.smartSelection(4, 4))!;
    final both = old!.combined(result, SelectionOperation.add);
    expect(both.contains(51, 11), true);
    expect(both.contains(5, 5), true);
    expect(both.contains(12, 13), false);
  });

  test('long scanline chunks and partial tiles do not leave seams', () async {
    final doc = Sketch(width: 1200, height: 6)
      ..addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)..[3 * 128 + 7] = 0xff000000,
      });
    final area = (await doc.smartSelection(1100, 2))!;
    expect(area.contains(7, 3), false);
    expect(area.contains(1199, 5), true);
    expect(area.vertices!.length, lessThan(16));
    expect(await doc.smartSelection(9, 4, continueWork: () => false), isNull);
  });

  test('automatic wand covers soft paint and hairline voids without crossing outlines', () async {
    final tile = Uint32List(Sketch.tilePixels);
    for (var y = 2; y < 44; y++) {
      for (var x = 2; x < 42; x++) {
        tile[y * 128 + x] = x == 41 ? 0x8025232b : 0xff25232b;
        if (x == 10 && y > 4 && y < 34) tile[y * 128 + x] = 0xffffffff;
        if (x > 20 && x < 31 && y > 12 && y < 23) tile[y * 128 + x] = 0;
      }
    }
    tile[128 * 6 + 14] = 0;
    tile[128 * 6 + 15] = 0xffff0000;
    final doc = Sketch(width: 64, height: 48)..addImportedTiles(0, {0: tile});
    final mask = (await doc.smartSelection(5, 6, automatic: true))!;
    expect(mask.contains(10, 10), isTrue);
    expect(mask.contains(14, 6), isTrue);
    expect(mask.contains(15, 6), isFalse);
    expect(mask.contains(25, 16), isFalse);
    expect(mask.contains(41, 12), isTrue);
    expect(mask.contains(42, 12), isFalse);
    expect(doc.read(10, 10), 0xffffffff);
    doc.choosePixelTip(PixelTip.pencil);
    final exact = (await doc.smartSelection(5, 6, automatic: true))!;
    expect(exact.contains(10, 10), isFalse);
    expect(exact.contains(14, 6), isFalse);
    expect(exact.contains(41, 12), isFalse);
  });

  testWidgets('wand taps toggle independent connected regions on a phone', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(sample(speck: true));
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pumpAndSettle();
    final doc = view.paper.widget.doc as Sketch;
    // Small canvases default to a pixel tip. Exercise paint cleanup here.
    doc.pixelTip = null;
    for (final finder in [
      find.byKey(const ValueKey('dock-select')),
      find.byTooltip('Selection shape'),
      find.widgetWithText(CheckedPopupMenuItem<SelectionShape>, 'Magic wand'),
    ]) {
      await t.tap(finder);
      await t.pumpAndSettle();
    }
    await t.tapAt(view.screen(5, 20));
    await t.pumpAndSettle();
    expect(doc.selection?.right, 20);
    expect(find.byKey(const ValueKey('wand-tolerance')), findsNothing);
    await t.tapAt(view.screen(52, 20));
    await t.pumpAndSettle();
    expect(doc.region!.contains(5, 20), isTrue);
    expect(doc.region!.contains(52, 20), isTrue);
    expect(doc.region!.contains(29, 20), isFalse);
    expect(doc.region!.contains(8, 10), isTrue);
    await t.tapAt(view.screen(8.5, 10.5));
    await t.pumpAndSettle();
    expect(doc.region!.contains(5, 20), isFalse);
    expect(doc.region!.contains(52, 20), isTrue);
    await t.tapAt(view.screen(52, 20));
    await t.pumpAndSettle();
    expect(doc.region, isNull);
    expect(doc.undoCount, 0);
    expect(doc.read(5, 20), 0xff777777);
    await view.close();
  });
}
