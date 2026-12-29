import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/selection_transform_editor.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';
import 'support/photo_picker.dart' show waitFor;

const art =
    '<svg viewBox="0 0 256 256">'
    '<rect x="65" y="96" width="42" height="34" fill="#da4150"/>'
    '<path d="M 119 99 C 119 72 134 92 140 104" stroke="#127695" stroke-width="5" fill="none"/>'
    '<rect x="183" y="74" width="16" height="17" fill="#126394"/>'
    '</svg>';

Future<Sketch> drawing({required bool svg}) async {
  final doc = Sketch(width: 256, height: 256)
    ..tool = DrawingTool.pen
    ..size = 14
    ..color = 0xff6843cc
    ..nib = InkNib.direct;
  doc.start(const Offset(83, 110), 1, 0, 0);
  doc.finish();
  if (svg) expect(await doc.importSvg(art), isTrue);
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('path pickup never routes geometry into pixel operations or a mixed/locked selection', () async {
    final s = await drawing(svg: true);
    s.selection = const Rect.fromLTWH(65, 96, 42, 34);
    final source = s.vectorSource(1)!;
    expect(s.canMoveSelection, isTrue);
    expect(s.canTransformSelection(), isFalse);
    expect(s.eraseSelectedPixels(), isFalse);
    expect(s.beginFloatingMove(), isTrue);
    expect(s.commitFloatingMove(), isFalse);
    expect(s.hasFloatingMove, isTrue);
    s.cancelFloatingMove();
    s.setLayerLocked(1, true);
    s.selection = const Rect.fromLTWH(65, 96, 42, 34);
    expect(s.beginFloatingMove(), isFalse);
    s.setLayerLocked(1, false);
    s.setLayerVisible(1, false);
    s.selection = const Rect.fromLTWH(65, 96, 42, 34);
    expect(s.beginFloatingMove(), isFalse);
    s.setLayerVisible(1, true);
    s.toggleLayerSelection(0);
    s.selection = const Rect.fromLTWH(65, 96, 42, 34);
    expect(s.beginFloatingMove(), isFalse);
    expect(s.vectorSource(1), same(source));
  });
  test('paint pickup respects alpha lock, layer lock and visibility', () async {
    final doc = await drawing(svg: false);
    void checkBlocked() {
      doc.selection = const Rect.fromLTWH(75, 86, 56, 42);
      expect(doc.beginFloatingMove(), isFalse);
      expect(doc.hasFloatingMove, isFalse);
    }

    doc.setAlphaLocked(0, true);
    checkBlocked();
    doc.setAlphaLocked(0, false);
    doc.setLayerLocked(0, true);
    checkBlocked();
    doc.setLayerLocked(0, false);
    doc.setLayerVisible(0, false);
    checkBlocked();
    doc.setLayerVisible(0, true);
    expect(doc.read(83, 110), 0xff6843cc);
  });
  test('changing pose or cancelling while a proof is rendering discards the stale swap', () async {
    final s = await drawing(svg: true);
    s.selection = const Rect.fromLTWH(65, 96, 42, 34);
    final src = s.vectorSource(1), edits = s.undoCount;
    expect(s.beginFloatingMove(), isTrue);
    s.previewFloatingMove(const Offset(14, -1));
    final early = s.commitFloatingPaths();
    s.previewFloatingMove(const Offset(-5, 7));
    expect(await early, isFalse);
    expect(s.hasFloatingMove, isTrue);
    final late = s.commitFloatingPaths();
    s.cancelFloatingMove();
    expect(await late, isFalse);
    expect(s.vectorSource(1), same(src));
    expect(s.undoCount, edits);
    expect(s.region!.contains(78, 110), isTrue);
  });
  testWidgets(
    'pinch zooms until an SVG move is picked up, then transforms only the chosen geometry',
    (t) async {
      final view = CanvasSnapshot(t);
      final seed = await t.runAsync(() => drawing(svg: true));
      await view.open(seed!);
      await t.tap(find.byKey(const ValueKey('dock-select')));
      await t.pumpAndSettle();
      final paper = view.paper;
      final doc = paper.widget.doc as Sketch;
      final old = doc.vectorSource(1)!;
      final count = doc.undoCount;
      final pick = await t.startGesture(view.screen(72, 100));
      await pick.moveTo(view.screen(91, 117));
      await pick.up();
      await t.pump();
      final mask = doc.region;
      final zoom = paper.zoom as double;
      final a = await t.startGesture(view.screen(83, 110));
      final b = await t.startGesture(view.screen(145, 110));
      await b.moveTo(view.screen(175, 110));
      await b.up();
      await a.up();
      await t.pumpAndSettle();
      expect(paper.zoom, greaterThan(zoom));
      expect(doc.region, same(mask));
      expect(doc.hasFloatingMove, isFalse);

      final beforeMoveZoom = paper.zoom;
      final handle = await t.startGesture(view.screen(83, 110));
      await handle.moveTo(view.screen(105, 110));
      final rotate = await t.startGesture(view.screen(129, 110));
      await rotate.moveTo(view.screen(105, 146));
      await t.pump();
      expect(doc.floatingPaths, {0});
      expect(doc.floatingPose!.scale, closeTo(1.5, .001));
      expect(doc.floatingPose!.degrees, closeTo(90, .001));
      expect(paper.zoom, beforeMoveZoom);
      await rotate.up();
      await handle.up();
      await t.pump();
      final pose = doc.floatingPose!;
      await t.tap(find.byTooltip('Place selection'));
      await waitFor(t, () => !doc.hasFloatingMove);
      await t.pumpAndSettle();
      expect(doc.undoCount, count + 1);
      final next = doc.vectorSource(1)!;
      for (final (i, p) in old.mark(0).points.indexed) {
        expect(
          (next.mark(0).points[i] - pose.forward(p)).distance,
          lessThan(.001),
        );
      }
      expect(next.mark(1).points, old.mark(1).points);
      expect(next.mark(2).points, old.mark(2).points);
      doc.undo();
      expect(doc.vectorSource(1), same(old));
      await view.close();
    },
  );
  for (final (kind, svg, lasso) in [
    (PointerDeviceKind.touch, true, false),
    (PointerDeviceKind.mouse, true, true),
    (PointerDeviceKind.stylus, true, false),
    (PointerDeviceKind.mouse, false, false),
    (PointerDeviceKind.touch, false, true),
    (PointerDeviceKind.stylus, false, false),
  ]) {
    testWidgets(
      '${kind.name} ${svg ? "SVG" : "paint"} ${lasso ? "lasso" : "rectangle"} moves directly and places once',
      (t) async {
        final view = CanvasSnapshot(t);
        final seed = await t.runAsync(() => drawing(svg: svg));
        await view.open(seed!);
        if (kind == PointerDeviceKind.mouse)
          await t.binding.setSurfaceSize(const Size(1130, 800));
        await t.pumpAndSettle();
        final doc = view.paper.widget.doc as Sketch;
        final layer = doc.activeLayer;
        expect(layer, svg ? 1 : 0);
        final old = doc.vectorSource(layer);
        final ink = Uint32List.fromList(doc.rawPaintTile(0, 0)!);
        final count = doc.undoCount;
        await t.tap(find.byKey(const ValueKey('dock-select')));
        await t.pumpAndSettle();
        if (lasso) {
          await t.tap(find.byTooltip('Selection shape'));
          await t.pumpAndSettle();
          await t.tap(
            find.byWidgetPredicate(
              (w) =>
                  w is CheckedPopupMenuItem<SelectionShape> &&
                  w.value == SelectionShape.freehand,
            ),
          );
          await t.pumpAndSettle();
        }
        Future<void> outline(double x, double y, double w, double h) async {
          final g = await t.startGesture(view.screen(x, y), kind: kind);
          if (lasso) {
            await g.moveTo(view.screen(x + w, y));
            await t.pump(const Duration(milliseconds: 80));
          }
          await g.moveTo(view.screen(x + w, y + h));
          if (lasso) {
            await t.pump(const Duration(milliseconds: 80));
            await g.moveTo(view.screen(x, y + h));
            await t.pump(const Duration(milliseconds: 80));
            await g.moveTo(view.screen(x, y));
          }
          await g.up();
          await t.pumpAndSettle();
        }

        // A new drag outside the mark must replace the previous boundary.
        await outline(163, 65, 44, 34);
        expect(doc.region!.contains(185, 80), isTrue);
        await outline(75, 86, 56, 42);
        expect(doc.region!.contains(185, 80), isFalse);
        expect(doc.region!.contains(83, 110), isTrue);
        expect(doc.hasFloatingMove, isFalse);
        if ((svg && kind == PointerDeviceKind.touch) ||
            (!svg && kind == PointerDeviceKind.mouse)) {
          // Modify reserves even an inside drag for redrawing the mask.
          await t.tap(find.byTooltip('Modify selection'));
          await t.pumpAndSettle();
          expect(doc.region!.contains(77, 87), isTrue);
          await outline(79, 91, 54, 36);
          expect(doc.region!.contains(77, 87), isFalse);
          expect(doc.region!.contains(83, 110), isTrue);
          expect(doc.hasFloatingMove, isFalse);
          expect(doc.undoCount, count);
        }
        final start = view.screen(83, 110), end = view.screen(111, 164);
        final tiny = await t.startGesture(start, kind: kind);
        await tiny.moveBy(const Offset(1, 1));
        await tiny.up();
        await t.pump();
        expect(doc.hasFloatingMove, isFalse);
        final cancel = await t.startGesture(start, kind: kind);
        await cancel.moveTo(end);
        await t.pump();
        expect(doc.hasFloatingMove, isTrue);
        await cancel.cancel();
        await t.pumpAndSettle();
        expect(doc.hasFloatingMove, isFalse);
        expect(doc.undoCount, count);
        expect(doc.region!.contains(83, 110), isTrue);
        final move = await t.startGesture(start, kind: kind);
        await move.moveTo(end);
        await t.pump();
        await move.up();
        await t.pump();
        expect(doc.hasFloatingMove, isTrue);
        expect(doc.undoCount, count);
        expect(doc.read(111, 164), 0);
        expect(find.byType(TransformControls), findsNothing);
        if (svg) expect(doc.floatingPaths, {0, 1});
        await view.waitForSelectionPreview();
        if (svg && kind == PointerDeviceKind.touch) {
          final frame = await view.pixels();
          expect(frame(end.dx.floor(), end.dy.floor()), 0xda4150ff);
          expect(frame(start.dx.floor(), start.dy.floor()), 0x6843ccff);
        }
        await t.tap(find.byTooltip('Place selection'));
        await waitFor(t, () => !doc.hasFloatingMove);
        await t.pumpAndSettle();
        expect(doc.undoCount, count + 1);
        final placed = doc.read(111, 164);
        expect(placed, svg ? 0xffda4150 : 0xff6843cc);
        expect(doc.read(83, 110), 0);
        final after = doc.vectorSource(layer);
        if (svg) {
          expect(doc.rawPaintTile(0, 0), orderedEquals(ink));
          expect(after!.mark(1).commands, contains('C'));
          for (final i in [0, 1, 2]) {
            final before = old!.mark(i), moved = after.mark(i);
            for (final (j, p) in before.points.indexed) {
              final delta = moved.points[j] - p;
              expect(delta.dx, closeTo(i == 2 ? 0 : 28, .001));
              expect(delta.dy, closeTo(i == 2 ? 0 : 54, .001));
            }
          }
        }
        doc.undo();
        expect(doc.read(111, 164), 0);
        expect(doc.read(83, 110), placed);
        expect(doc.vectorSource(layer), same(old));
        expect(doc.region!.contains(83, 110), isTrue);
        doc.redo();
        expect(doc.read(111, 164), placed);
        expect(doc.vectorSource(layer), same(after));
        await view.close();
      },
    );
  }
}
