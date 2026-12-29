import 'dart:ui' show PointerDeviceKind;

// Use the same Flutter widget API as the shared editor.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_adjustment_stamp.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'support/canvas_snapshot.dart';
import 'support/editor_document.dart';
import 'support/photo_picker.dart' show waitFor;

Finder byId(String id) => find.byKey(ValueKey(id));

class _Fixture {
  _Fixture(this.t, this.input) : view = CanvasSnapshot(t);
  final WidgetTester t;
  final PointerDeviceKind input;
  final CanvasSnapshot view;
  late final Sketch doc;
  late final BrushPreferences prefs;

  Future<void> open(Size viewport) async {
    final seed = Sketch(width: 128, height: 128)..addPathLayer();
    await view.open(seed, inkGroup: true);
    await t.binding.setSurfaceSize(viewport);
    final dynamic host = t.state(find.byType(DrawingPage));
    await waitFor(t, () => host.brushPrefs != null);
    prefs = host.brushPrefs as BrushPreferences;
    doc = editorDocument(t);
    await t.pumpAndSettle();
    expect(doc.onPathLayer, isTrue);
    expect(find.byType(TipGroupPicker), findsNothing);
    expect(byId('svg-pen-pen').hitTestable(), findsOneWidget);
  }

  Future<void> tap(Finder target) async {
    await t.tap(target, kind: input);
    await t.pumpAndSettle();
  }

  Future<void> draw() async {
    final n = doc.vectorSource(doc.activeLayer)!.length;
    final tap = await t.startGesture(
      view.screen(32, 41),
      kind: PointerDeviceKind.stylus,
    );
    await tap.moveTo(view.screen(57, 79));
    await tap.moveTo(view.screen(91, 87));
    await tap.up();
    await waitFor(t, () => doc.vectorSource(doc.activeLayer)!.length == n + 1);
    await t.pumpAndSettle();
  }
}

void main() {
  test(
    'SVG size and opacity stay separate even from pixel line and pixel eraser',
    () {
      final s = Sketch()
        ..choosePixelTip(PixelTip.line)
        ..changeTipSize(2)
        ..tipOpacity = .25;
      expect(s.addPathLayer(), isTrue);
      s.changeTipSize(96);
      s.tipOpacity = .58;
      expect(s.diameterAtScale(1), 96);
      expect(s.tipOpacity, .58);
      s.tool = DrawingTool.eraser;
      s.changeTipSize(58);
      expect(s.size, 58);
      s.tool = DrawingTool.pen;
      expect(s.size, 96);
      s.selectLayer(0);
      expect(s.size, 2);
      expect(s.tipOpacity, .25);
      expect(s.activePixelTip, PixelTip.line);
      s.selectLayer(1);
      expect(s.tipOpacity, .58);
      expect(s.size, 96);
    },
  );

  testWidgets(
    'shared SVG dock draws chosen shapes with the actual slider settings',
    (t) async {
      final fixture = _Fixture(t, PointerDeviceKind.mouse);
      await fixture.open(const Size(1180, 820));
      final doc = fixture.doc;
      final raster = doc.libraryBrush!;
      final original = (raster.id, raster.size, raster.opacity);
      await fixture.tap(byId('svg-pen-pen'));
      final size = byId('tip-Size'), alpha = byId('tip-Opacity');
      expect(size.hitTestable(), findsOneWidget);
      expect(alpha.hitTestable(), findsOneWidget);
      await t.tap(size);
      await t.pump();
      expect(find.byType(TipAdjustmentPreview), findsOneWidget);
      expect(find.byType(TipAdjustmentStamp), findsNothing);
      expect(doc.size, greaterThan(32));
      await t.tap(alpha);
      await t.pumpAndSettle();
      final width = doc.size, opacity = doc.tipOpacity;
      expect(opacity, closeTo(.53, .02));
      expect((raster.id, raster.size, raster.opacity), original);
      await fixture.tap(byId('svg-pen-pen'));
      for (final kind in ['pen', 'line', 'rectangle', 'ellipse']) {
        if (kind != 'pen') await fixture.tap(byId('svg-pen-$kind'));
        await fixture.draw();
        final source = doc.vectorSource(1)!;
        final mark = source.mark(source.length - 1);
        expect(mark.width, width);
        expect(mark.stroke!.toARGB32() >>> 24, (opacity * 255).round());
        expect(mark.commands.join(), switch (kind) {
          'pen' => 'MLC',
          'line' => 'ML',
          'rectangle' => 'MLLLZ',
          _ => 'MCCCCZ',
        });
      }
      expect(doc.rawPaintTile(0, 0), isNull);
      fixture.view.paper.widget.onShortcut(PenShortcut.nextTip, Offset.zero);
      await t.pumpAndSettle();
      expect(
        t.getSemantics(find.bySemanticsIdentifier('editor-current-tip')).label,
        contains('Round pen'),
      );
      await fixture.tap(byId('dock-eraser'));
      await fixture.tap(byId('dock-eraser'));
      expect(size.hitTestable(), findsOneWidget);
      expect(alpha, findsNothing);
      expect(find.byType(TipGroupPicker), findsNothing);
      expect(doc.libraryBrush, same(raster));
      expect((raster.id, raster.size, raster.opacity), original);
      expect(fixture.prefs.tips.sizes['svg.pen'], width);
      await fixture.view.close();
    },
  );

  for (final (viewport, kind) in [
    (const Size(390, 844), PointerDeviceKind.touch),
    (const Size(1160, 800), PointerDeviceKind.mouse),
  ]) {
    testWidgets(
      'paint tips need consent and leave paths visible and undoable at $viewport',
      (t) async {
        final f = _Fixture(t, kind);
        await f.open(viewport);
        final doc = f.doc;
        await f.draw();
        final original = doc.vectorSource(1)!.metadata;
        final previous = doc.undoCount;
        final library = byId('svg-paint-tips');
        await f.tap(library);
        expect(find.text('Paint tips need a paint layer'), findsOneWidget);
        await f.tap(find.text('Cancel'));
        expect(doc.layerCount, 2);
        expect(doc.undoCount, previous);
        expect(doc.vectorSource(1)!.metadata, original);
        await f.tap(library);
        await f.tap(find.text('Add paint layer'));
        expect(doc.activeLayer, 2);
        expect(doc.onPathLayer, isFalse);
        expect(doc.vectorSource(1)!.metadata, original);
        expect(doc.layerPixel(1, 32, 41) >>> 24, greaterThan(0));
        if (viewport.width > 700) {
          final list = t.widget<ReorderableListView>(
            find.byType(ReorderableListView),
          );
          final controller = list.scrollController!;
          controller.jumpTo(controller.position.maxScrollExtent);
          await t.pumpAndSettle();
          final chosen = byId('expanded-Paint-paint-wash-v1');
          await t.ensureVisible(chosen);
          await t.pumpAndSettle();
          await f.tap(chosen);
          expect(doc.activeBrush?.id, 'paint-wash-v1');
        }
        expect(find.byTooltip('Collapse library'), findsOneWidget);
        await f.tap(find.byTooltip('Collapse library'));
        expect(find.byTooltip('Open tip library'), findsOneWidget);
        await f.tap(find.byTooltip('Open tip library'));
        expect(find.byTooltip('Collapse library'), findsOneWidget);
        await f.tap(find.byTooltip('Collapse library'));
        await f.tap(find.byTooltip('Undo'));
        expect(doc.layerCount, 2);
        expect(doc.onPathLayer, isTrue);
        expect(find.byType(TipGroupPicker), findsNothing);
        expect(doc.vectorSource(1)!.metadata, original);
        await f.tap(find.byTooltip('Redo'));
        expect(doc.layerCount, 3);
        expect(doc.onPathLayer, isFalse);
        expect(doc.vectorSource(1)!.metadata, original);
        await f.view.close();
      },
    );
  }
}
