import 'dart:io';
import 'dart:ui' show PointerDeviceKind, Size, Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/canvas_snapshot.dart';
import 'support/editor_document.dart';

const _svg =
    '<svg viewBox="0 0 128 128">'
    '<rect x="10" y="10" width="80" height="70" fill="#ee2255"/>'
    '<path d="M20 100 C25 70 75 95 98 112" stroke="#003399" fill="none" stroke-width="5"/>'
    '</svg>';

void _draw(Sketch doc, int color) {
  doc
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 18
    ..color = color
    ..start(const Offset(40, 40), 1, 0, 0);
  expect(doc.finish(), isTrue);
}

Future<Sketch> _drawing() async {
  final doc = Sketch(width: 128, height: 128);
  _draw(doc, 0xff8855cc);
  expect(await doc.importSvg(_svg, name: 'Flower'), isTrue);
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a paint copy is independent and undo restores original and selection',
    () async {
      final doc = await _drawing();
      doc.setLayerBlendMode(1, LayerBlendMode.multiply);
      doc.setLayerOpacity(1, .45);
      doc.groupWithBelow(1);
      doc.setGroupAppearance(1, opacity: .75);
      doc.setLayerClip(1, 0);
      doc.selectLayer(0);
      doc.toggleLayerSelection(1);
      final artwork = doc.compositeTile(0)!.toList();
      final oldId = doc.layerId(1), geometry = doc.vectorSource(1)!.metadata;
      final oldCount = doc.undoCount;
      expect(doc.makePaintCopy(1), isTrue);
      expect(doc.undoCount, oldCount + 1);
      expect(doc.activeLayer, 2);
      expect(doc.selectedLayerCount, 1);
      expect(doc.hasAnimationTimeline, isFalse);
      expect(doc.canEditPaint(2), isTrue);
      expect(doc.layerGroup(2), doc.layerGroup(1));
      expect(doc.layerClip(2), 0);
      expect(doc.layerBlendMode(2), LayerBlendMode.multiply);
      expect(doc.layerOpacity(2), .45);
      expect(doc.vectorSource(2), isNull);
      expect(doc.isLayerVisible(1), isFalse);
      expect(doc.compositeTile(0), orderedEquals(artwork));
      _draw(doc, 0xff00dd33);
      expect(doc.layerPixel(2, 40, 40), 0xff00dd33);
      expect(doc.layerPixel(1, 40, 40), 0xffee2255);
      expect(doc.vectorSource(1)!.metadata, geometry);
      doc.undo();
      doc.undo();
      expect(doc.layerCount, 2);
      expect(doc.activeLayer, 0);
      expect(doc.selectedLayerCount, 2);
      expect(doc.isLayerVisible(1), isTrue);
      expect(doc.layerId(1), oldId);
      expect(doc.compositeTile(0), orderedEquals(artwork));
      doc.redo();
      doc.redo();
      expect(doc.isLayerVisible(1), isFalse);
      expect(doc.activeLayer, 2);
      expect(doc.layerPixel(2, 40, 40), 0xff00dd33);
      final dir = await Directory.systemTemp.createTemp('svg-copy-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/drawing');
      await SketchStore(file).save(doc);
      final restored = Sketch();
      expect(await SketchStore(file).open(restored), isTrue);
      expect(restored.vectorSource(1)!.metadata, geometry);
      expect(restored.layerPixel(2, 40, 40), 0xff00dd33);
      expect(restored.layerPixel(1, 40, 40), 0xffee2255);
      expect(restored.isLayerVisible(1), isFalse);
      expect(restored.layerClip(2), 0);
      expect(restored.layerGroup(2), restored.layerGroup(1));
      expect(restored.compositeTile(0), orderedEquals(doc.compositeTile(0)!));
    },
  );

  test(
    'dependent or unavailable SVG layers never lose their visibility or links',
    () async {
      final doc = await _drawing();
      expect(doc.makePaintCopy(-1), isFalse);
      expect(doc.makePaintCopy(0), isFalse);
      doc.setLayerLocked(1, true);
      expect(doc.makePaintCopy(1), isFalse);
      doc.setLayerLocked(1, false);
      doc.setReferenceLayer(1, true);
      expect(doc.makePaintCopy(1), isFalse);
      doc.setReferenceLayer(1, false);
      doc.setLayerVisible(1, false);
      expect(doc.makePaintCopy(1), isFalse);
      doc.setLayerVisible(1, true);
      doc.setLayerClip(0, 1);
      final count = doc.undoCount;
      expect(doc.paintCopyUnavailableReason(1), contains('clipping mask'));
      expect(doc.makePaintCopy(1), isFalse);
      expect(doc.undoCount, count);
      expect(doc.layerCount, 2);
      expect(doc.isLayerVisible(1), isTrue);
      expect(doc.layerClip(0), 1);
    },
  );

  test('an animation keeps the paint copy and paths on all frames', () async {
    final doc = await _drawing();
    doc.addFrame();
    expect(doc.makePaintCopy(1), isTrue);
    expect(doc.isTimelineBackground(2), isTrue);
    for (final frame in [0, 1]) {
      doc.selectFrame(frame);
      expect(doc.layerPixel(2, 40, 40), 0xffee2255);
      expect(doc.isLayerVisible(1), isFalse);
    }
    doc.undo();
    expect(doc.isLayerVisible(1), isTrue);
    expect(doc.layerCount, 2);
  });

  for (final spec in [
    (const Size(320, 690), PointerDeviceKind.touch),
    (const Size(1100, 790), PointerDeviceKind.mouse),
  ]) {
    testWidgets(
      'Layers adds paths or paint and makes a paint copy at ${spec.$1}',
      (t) async {
        final view = CanvasSnapshot(t);
        final seed = await t.runAsync(_drawing);
        await view.open(seed!);
        await t.binding.setSurfaceSize(spec.$1);
        await t.pumpAndSettle();
        final doc = editorDocument(t);
        Future<void> tap(Finder f) async {
          expect(f, findsOneWidget);
          await t.tap(f, kind: spec.$2);
          await t.pumpAndSettle();
        }

        await tap(find.byTooltip('Layers'));
        if (spec.$2 == PointerDeviceKind.touch) {
          await t.longPress(find.text('Add layer'));
          await t.pumpAndSettle();
        } else {
          await tap(find.byTooltip('Layer types'));
        }
        expect(find.text('Import SVG'), findsOneWidget);
        await tap(find.text('Add SVG layer'));
        expect(doc.layerCount, 3);
        expect(doc.vectorSource(2)!.frame().marks, isEmpty);
        expect(doc.activeLayer, 2);
        expect(doc.makePaintCopy(2), isFalse);
        await tap(find.text('Add layer'));
        expect(doc.layerCount, 4);
        expect(doc.activeLayer, 3);
        expect(doc.vectorSource(3), isNull);
        await tap(find.byTooltip('Options for Flower'));
        await t.ensureVisible(find.text('Make paint copy'));
        await t.pumpAndSettle();
        await tap(find.text('Make paint copy'));
        expect(doc.layerCount, 5);
        expect(doc.activeLayer, 2);
        expect(doc.isLayerVisible(1), isFalse);
        expect(doc.layerPixel(2, 40, 40), 0xffee2255);
        await tap(find.byTooltip('Close layers'));
        await tap(find.byTooltip('Undo'));
        expect(doc.isLayerVisible(1), isTrue);
        expect(doc.activeLayer, 3);
        expect(doc.layerCount, 4);
        await view.close();
      },
    );
  }
}
