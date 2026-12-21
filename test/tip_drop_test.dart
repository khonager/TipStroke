import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

const ink = 0xffdd5522;
Sketch rooms({int floor = 0}) {
  final doc = Sketch(width: 48, height: 32)..color = ink;
  final tile = Uint32List(Sketch.tilePixels);
  for (var y = 0; y < 32; y++) {
    for (var x = 0; x < 48; x++) {
      tile[y * 128 + x] = (x == 16 && y != 9 || x == 32 && y != 20)
          ? 0xff101010
          : floor;
    }
  }
  doc.addImportedTiles(0, {0: tile});
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<LibraryBrush> preset(String id) async {
    final catalog = await rootBundle.loadString(
      'assets/brushes/android_presets.json',
    );
    return LibraryBrush.parse(catalog).firstWhere((b) => b.id == id);
  }

  test(
    'one fitted calligraphy mark covers the whole oval without bands',
    () async {
      final tip = await preset('calligraphy-v1')
        ..size = 3;
      final doc = Sketch(width: 350, height: 440)..color = ink;
      final tiles = <int, Uint32List>{};
      double radius(int x, int y) {
        final dx = (x - 190) / 126, dy = (y - 206) / 171;
        return dx * dx + dy * dy;
      }

      for (var y = 0; y < doc.height; y++) {
        for (var x = 0; x < doc.width; x++) {
          final r = radius(x, y);
          if (r >= 1 && r <= 1.08) {
            final tile = tiles[y ~/ 128 * doc.columns + x ~/ 128] ??=
                Uint32List(Sketch.tilePixels);
            tile[y % 128 * 128 + x % 128] = 0xff101010;
          }
        }
      }
      doc.addImportedTiles(0, tiles);
      expect(await doc.dropTip(92, 206, brush: tip), isTrue);
      for (var y = 0; y < doc.height; y++) {
        for (var x = 0; x < doc.width; x++) {
          final r = radius(x, y);
          final expected = r < 1
              ? ink
              : r <= 1.08
              ? 0xff101010
              : 0;
          if (doc.read(x, y) != expected) fail('Unexpected pixel at $x, $y');
        }
      }
      expect(tip.size, 3);
      expect(doc.undoCount, 1);
      doc.undo();
      expect(doc.read(190, 206), 0);
    },
  );

  test(
    'airbrush follows the selection with one soft profile across tile seams',
    () async {
      final tip = await preset('airbrush-v1');
      for (final vertical in [true, false]) {
        final doc = Sketch(width: 670, height: 670)..color = ink;
        final area = const Rect.fromLTWH(49, 80, 560, 96);
        doc.selection = vertical
            ? Rect.fromLTWH(area.top, area.left, area.height, area.width)
            : area;
        int alpha(int x, int y) =>
            (vertical ? doc.read(y, x) : doc.read(x, y)) >>> 24;
        expect(await doc.dropTip(100, 100, brush: tip), isTrue);
        for (final x in [49, 127, 128, 257, 512, 608]) {
          expect(alpha(x, 79), 0);
          expect(alpha(x, 176), 0);
          expect(alpha(x, 80), greaterThan(0));
          expect(alpha(x, 128), greaterThan(alpha(x, 80)));
          for (var y = 81; y < 128; y++) {
            expect(alpha(x, y), greaterThanOrEqualTo(alpha(x, y - 1)));
            expect(alpha(x, 255 - y), closeTo(alpha(x, y), 1));
          }
        }
      }
    },
  );

  test('fitting incorporates accepted gaps without asking twice', () async {
    final doc = rooms();
    final tip = await preset('ink-v1');
    var questions = 0;
    expect(
      await doc.dropTip(
        2,
        2,
        brush: tip,
        gap: 1,
        review: (_, __) async => ++questions == 1,
      ),
      isTrue,
    );
    expect(questions, 2);
    expect(doc.read(20, 12), ink);
    expect(doc.read(40, 12), 0);
    expect(doc.undoCount, 1);
  });

  test('large dither drops share repeated tiles and undo cleanly', () async {
    final doc = Sketch(width: 4096, height: 4096)..color = ink;
    expect(await doc.dropTip(5, 5, pixel: PixelTip.dither), isTrue);
    expect(doc.tiles.toSet().length, lessThanOrEqualTo(4));
    expect(doc.read(4095, 4095), ink);
    expect(doc.read(4094, 4095), 0);
    doc.undo();
    expect(doc.allocatedTileCount, 0);
  });
  setUp(() => rootBundle.evict('assets/brushes/android_presets.json'));
  for (final (pattern, scale) in [
    ('dots-10', null),
    ('dots-30', null),
    ('dots-50', null),
    ('dots-30', 21.0),
    ('hatch', null),
    ('crosshatch', null),
    ('lines', null),
  ]) {
    test(
      'Manga $pattern at ${scale ?? "default"} matches drawing across tiles',
      () async {
        final brush = await preset('manga-$pattern-v1');
        if (scale != null) brush.grainScale = scale;
        final drawn = Sketch(width: 615, height: 110)
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = 96
          ..color = ink;
        drawn.start(const Offset(2, 55), 1, 0, 0);
        drawn.extend(const Offset(613, 55), 1, 0, 0);
        drawn.finish();
        for (final area in [null, const Rect.fromLTWH(21, 17, 570, 74)]) {
          final filled = Sketch(width: 615, height: 110)
            ..selection = area
            ..color = ink;
          expect(await filled.dropTip(120, 55, brush: brush), isTrue);
          var marks = 0;
          for (var y = 40; y < 72; y++) {
            for (var x = 25; x < 590; x++) {
              final expected = drawn.read(x, y);
              if (expected != 0) marks++;
              if (filled.read(x, y) != expected)
                fail('Mismatch at $x,$y in $area');
            }
          }
          expect(marks, inExclusiveRange(0, 565 * 32));
        }
      },
    );
  }

  test('live review only exposes reached rooms and cancel removes the whole preview', () async {
    final doc = rooms();
    final gap = doc.suggestedFillGap(3, 3);
    expect(gap, lessThan(16));
    final plan = doc.prepareFill(3, 3, ink, gap: gap)!;
    var updates = 0, questions = 0;
    plan.previewWhileReviewing(() => updates++);
    int visible(int x) =>
        doc.compositeTile(0, showPhotoPreview: true)![12 * 128 + x];
    await plan.prepareDrop((fill, rect) async {
      questions++;
      expect(fill.reviewBridge, const Offset(0, 1));
      expect(visible(5), ink);
      expect(visible(24), questions == 2 ? ink : 0);
      expect(visible(40), 0);
      expect(doc.compositeTile(0)![12 * 128 + 5], 0);
      expect(doc.read(5, 12), 0);
      expect(doc.undoCount, 0);
      return questions == 1 ? true : null;
    });
    expect(questions, 2);
    expect(updates, greaterThanOrEqualTo(2));
    expect(visible(5), 0);
    expect(visible(24), 0);
    expect(plan.commit(), false);
    expect(doc.undoCount, 0);
  });

  test('eraser review removes paint on screen and preserves the original until commit', () async {
    const floor = 0xff12a8af;
    final doc = rooms(floor: floor);
    var questions = 0;
    expect(
      await doc.dropTip(
        4,
        4,
        erase: true,
        gap: doc.suggestedFillGap(4, 4),
        onPreparing: (plan) => plan.previewWhileReviewing(() {}),
        review: (plan, rect) async {
          questions++;
          final tile = doc.compositeTile(0, showPhotoPreview: true)!;
          expect(tile[5], 0);
          expect(tile[25], floor);
          expect(doc.read(5, 0), floor);
          return false;
        },
      ),
      true,
    );
    expect(questions, 1);
    expect(doc.read(5, 0), 0);
    expect(doc.undoCount, 1);
    doc.undo();
    expect(doc.read(5, 0), floor);
  });

  testWidgets('bucket asks about each reachable opening on a phone', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(rooms());
    final doc = view.paper.widget.doc as Sketch;
    doc.color = ink;
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pumpAndSettle();
    for (final finder in [
      find.byKey(const ValueKey('dock-tools')),
      find.text('Bucket fill'),
      find.byTooltip('Close outline gaps'),
      find.textContaining('Ask about gaps'),
    ]) {
      await t.tap(finder);
      await t.pumpAndSettle();
    }
    final before = view.screen(7, 12);
    final zoom = view.paper.zoom as double;
    await t.tapAt(before);
    await t.pumpAndSettle();
    expect(find.text('Fill through this gap?'), findsOneWidget);
    await t.tap(find.byTooltip('Cancel fill'));
    await t.pumpAndSettle();
    expect(view.screen(7, 12), before);
    expect(doc.undoCount, 0);
    expect(doc.read(7, 12), 0);
    if (find.byTooltip('Close outline gaps').evaluate().isEmpty) {
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      await t.tap(find.text('Bucket fill'));
      await t.pumpAndSettle();
    }
    await t.tap(find.byTooltip('Close outline gaps'));
    await t.pumpAndSettle();
    expect(find.textContaining('Ask up to'), findsNothing);
    await t.tap(find.widgetWithText(PopupMenuItem<int>, 'Ask about gaps'));
    await t.pumpAndSettle();
    expect(find.text('Ask about gaps'), findsOneWidget);
    await t.tapAt(before);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(view.paper.zoom, greaterThan(zoom));
    final marker = find.byKey(const ValueKey('fill-gap-marker'));
    final focus = t.getCenter(marker);
    expect((view.screen(16.5, 9.5) - focus).distance, lessThan(.1));
    expect(focus.dy, lessThan(390));
    final first = await t.startGesture(focus - const Offset(5, 0));
    final second = await t.startGesture(focus + const Offset(5, 0));
    await first.moveTo(focus - const Offset(140, 0));
    await second.moveTo(focus + const Offset(140, 0));
    await first.up();
    await second.up();
    await t.pumpAndSettle();
    expect(t.getRect(marker).left, greaterThanOrEqualTo(0));
    expect(t.getRect(marker).right, lessThanOrEqualTo(360));
    await t.dragFrom(focus, const Offset(45, 70));
    await t.pumpAndSettle();
    expect(t.getCenter(marker), isNot(focus));
    await t.dragFrom(focus, const Offset(-700, -700));
    await t.pumpAndSettle();
    expect(t.getRect(marker).left, greaterThanOrEqualTo(0));
    expect(t.getRect(marker).top, greaterThanOrEqualTo(0));
    await t.tap(find.byTooltip('Recenter gap'));
    await t.pumpAndSettle();
    expect((t.getCenter(marker) - focus).distance, lessThan(.1));
    await t.tap(find.text('Fill through'));
    await t.pumpAndSettle();
    expect((view.screen(32.5, 20.5) - focus).distance, lessThan(.1));
    await t.tap(find.text('Keep closed'));
    await t.pumpAndSettle();
    expect(marker, findsNothing);
    expect(view.screen(7, 12), before);
    expect(doc.read(24, 12), ink);
    expect(doc.read(40, 12), 0);
    expect(doc.undoCount, 1);
    await view.close();
  });

  for (final slope in [0, 1, 2, -2]) {
    for (final count in [1, 12, 40, 64]) {
      test(
        'review one $count px break across tile seam, slope $slope/2',
        () async {
          final doc = Sketch(width: 256, height: 256)..color = ink;
          final tiles = <int, Uint32List>{};
          for (var y = 0; y < 256; y++) {
            if (y >= 128 - count ~/ 2 && y < 128 - count ~/ 2 + count) continue;
            final x = (128 + (y - 128) * slope ~/ 2).clamp(0, 255);
            (tiles[y ~/ 128 * 2 + x ~/ 128] ??= Uint32List(
              Sketch.tilePixels,
            ))[y % 128 * 128 + x % 128] = 0xff000000;
          }
          doc.addImportedTiles(0, tiles);
          final plan = doc.prepareFill(20, 128, ink, gap: count)!;
          final gaps = <Rect>[];
          await plan.prepareDrop((_, rect) async {
            gaps.add(rect);
            return false;
          });
          expect(gaps, hasLength(1));
          expect(gaps.single.height, count);
          expect(plan.commit(), true);
          expect(doc.read(235, 128), 0);
          doc.undo();
          final open = doc.prepareFill(20, 128, ink, gap: count - 1)!;
          await open.prepareDrop(
            (_, rect) async => fail('unexpected gap $rect'),
          );
          expect(open.commit(), true);
          expect(doc.read(235, 128), ink);
        },
      );
    }
  }

  test('review openings in reachable order and commit one edit', () async {
    final doc = rooms();
    final plan = doc.prepareFill(3, 3, ink, gap: 1)!;
    final seen = <Rect>[];
    await plan.prepareDrop((fill, gap) async {
      expect(doc.read(3, 3), 0);
      seen.add(gap);
      return seen.length == 1;
    });
    expect(seen, [
      const Rect.fromLTWH(16, 9, 1, 1),
      const Rect.fromLTWH(32, 20, 1, 1),
    ]);
    expect(plan.commit(), true);
    expect(doc.read(16, 9), ink);
    expect(doc.read(24, 12), ink);
    expect(doc.read(40, 12), 0);
    doc.undo();
    expect(doc.read(3, 3), 0);
    expect(doc.read(24, 12), 0);
  });

  test(
    'cancel review discards earlier decisions and eraser respects boundaries',
    () async {
      final doc = rooms(floor: 0xff0088aa);
      var n = 0;
      expect(
        await doc.dropTip(
          2,
          2,
          erase: true,
          gap: 1,
          review: (_, __) async => ++n == 1 ? true : null,
        ),
        false,
      );
      expect(n, 2);
      expect(doc.undoCount, 0);
      expect(await doc.dropTip(2, 2, erase: true, gap: 1), true);
      expect(doc.read(2, 2), 0);
      expect(doc.read(16, 3), 0xff101010);
      expect(doc.read(20, 3), 0xff0088aa);
      expect(doc.color, ink);
      doc.undo();
      expect(doc.read(2, 2), 0xff0088aa);
      doc.setAlphaLocked(0, true);
      expect(await doc.dropTip(2, 2, erase: true), false);
    },
  );

  test('dither spans tile seams, clips to selection and can undo', () async {
    final doc = Sketch(width: 260, height: 20)
      ..color = ink
      ..selection = const Rect.fromLTWH(2, 1, 256, 10);
    expect(await doc.dropTip(3, 3, pixel: PixelTip.dither), true);
    for (var x = 0; x < 260; x++) {
      expect(
        doc.read(x, 2),
        x >= 2 && x < 258 && x.isEven ? ink : 0,
        reason: 'x=$x',
      );
    }
    doc.undo();
    expect(doc.allocatedTileCount, 0);
  });

  testWidgets('drag inactive pencil and eraser without equipping them', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128), inkGroup: true);
    final doc = view.paper.widget.doc as Sketch;
    doc.color = ink;
    final pencil = find.byKey(const ValueKey('tip-button-category:Pens & Pencils'));
    for (var i = 0; i < 80 && pencil.hitTestable().evaluate().isEmpty; i++) {
      await view.cycle();
    }
    if (doc.activeBrush?.id != 'ink-v1') {
      await t.tap(find.byKey(const ValueKey('tip-button-category:Inking')));
      await t.pumpAndSettle();
    }
    final before = (doc.tool, doc.activeBrush, doc.size);
    Future<void> drop(Finder source) async {
      final p = await t.startGesture(t.getCenter(source));
      await p.moveBy(const Offset(0, -45));
      await t.pump();
      await p.moveTo(view.screen(64, 64));
      await t.pump();
      await p.up();
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    await drop(pencil);
    expect(doc.undoCount, 1);
    expect(
      {for (var x = 0; x < 100; x++) doc.read(x, 60)}.length,
      greaterThan(2),
    );
    expect((doc.tool, doc.activeBrush, doc.size), before);
    doc.undo();
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, ink),
    });
    await t.pump();
    await drop(find.byKey(const ValueKey('dock-eraser')));
    expect(doc.read(60, 60), 0);
    expect((doc.tool, doc.activeBrush, doc.size), before);
    await view.close();
  });
}
