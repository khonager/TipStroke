import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/character_panel.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/selection_transform_editor.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/canvas_snapshot.dart';

CharacterPart part(String slot, String choice) =>
    (character: 'Pip', slot: slot, choice: choice);
void mark(Sketch doc, int color, double x, double y) {
  doc
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 6
    ..color = color;
  doc.start(Offset(x, y), 1, 0, 0);
  expect(doc.finish(), isTrue);
}

Sketch seed() {
  final s = Sketch(width: 160, height: 120);
  mark(s, 0xff884411, 30, 30);
  expect(s.assignPart(0, part('Head', 'Base')), isTrue);
  for (final (slot, label, x, y, color) in [
    ('Eyes', 'Open', 30.0, 28.0, 0xff333333),
    ('Eyes', 'Closed', 30.0, 28.0, 0xff222222),
    ('Mouth', 'O', 30.0, 38.0, 0xffff3333),
    ('Mouth', 'Smile', 30.0, 38.0, 0xffaa3333),
    ('Outfit', 'Red', 30.0, 60.0, 0xffff0000),
    ('Outfit', 'Blue', 30.0, 60.0, 0xff0000ff),
    ('Outfit', 'Blue', 30.0, 70.0, 0xff0088ff),
  ]) {
    expect(s.drawPart(part(slot, label)), isTrue);
    mark(s, color, x, y);
  }
  return s;
}

void main() {
  testWidgets(
    'manage character parts inline and detach only the chosen layer',
    (t) async {
      final doc = seed();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPanel(doc: doc, changed: () {}),
          ),
        ),
      );
      await t.tap(find.byTooltip('Manage Eyes'));
      await t.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsNothing);
      expect(find.text('Position all Eyes choices'), findsOneWidget);
      final detach = find.byTooltip('Detach and keep layer');
      expect(detach, findsNWidgets(2));
      await t.tap(detach.first);
      await t.pumpAndSettle();
      expect(doc.characterPart(1), isNull);
      expect(doc.characterPart(2), isNotNull);
      expect(doc.layerCount, 8);
    },
  );

  test(
    'copies pose independently, blink, swap a layered outfit, undo and reopen',
    () async {
      final s = seed();
      expect(s.copyCharacter('Pip', 'Dot'), isTrue);
      final hidden = s.prepareCharacterPose('Dot')!;
      expect(hidden.length, 3);
      final pose = PixelTransform(
        center: s.region!.bounds.center,
        offset: const Offset(64, 0),
        scale: 1.2,
        degrees: 30,
      );
      s.previewSelection(pose, hiddenParts: hidden);
      expect(s.commitSelectionPreview(keepSelection: false), isTrue);
      final eye = pose.forward(const Offset(30, 28));
      int atEye() => s.compositePixel(eye.dx.floor(), eye.dy.floor());
      expect(atEye(), 0xff222222);
      expect(s.choosePart('Dot', 'Eyes', 'Open'), isTrue);
      expect(atEye(), 0xff333333);
      expect(s.compositePixel(30, 28), 0xff222222);
      expect(s.choosePart('Dot', 'Outfit', 'Red'), isTrue);
      expect(s.isLayerVisible(13), isTrue);
      expect(s.isLayerVisible(14), isFalse);
      expect(s.isLayerVisible(15), isFalse);
      s.undo();
      expect(atEye(), 0xff333333);
      expect(s.isLayerVisible(14), isTrue);
      expect(s.isLayerVisible(15), isTrue);
      s.redo();
      expect(s.isLayerVisible(13), isTrue);
      expect(s.isLayerVisible(5), isFalse);
      expect(s.choosePart('Dot', 'Outfit', null), isTrue);
      expect(s.isLayerVisible(13), isFalse);
      final dir = Directory.systemTemp.createTempSync('cast-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch');
      await SketchStore(file).save(s);
      final restored = Sketch();
      await SketchStore(file).open(restored);
      expect(restored.characters, {'Pip', 'Dot'});
      expect(restored.choosePart('Dot', 'Eyes', 'Closed'), isTrue);
      expect(
        restored.compositePixel(eye.dx.floor(), eye.dy.floor()),
        0xff222222,
      );
      expect(restored.isLayerVisible(13), isFalse);
      expect(restored.isLayerVisible(6), isTrue);
    },
  );
  test('assign, detach and edit a copy without changing the source', () {
    final s = seed();
    expect(s.copyCharacter('Pip', 'Dot'), isTrue);
    s.selectLayer(8);
    mark(s, 0xff55eeee, 45, 33);
    expect(s.layerPixel(0, 45, 33), 0);
    expect(s.assignPart(8, null), isTrue);
    expect(s.characterPart(8), isNull);
    s.undo();
    expect(s.characterPart(8)?.character, 'Dot');
    expect(s.assignPart(8, part('Eyes', 'Open')), isFalse);
    expect(s.addLayer(), isTrue);
    final added = s.activeLayer;
    expect(s.assignPart(added, part('Eyes', 'Wink')), isTrue);
    expect(s.isLayerVisible(2), isFalse);
    s.undo();
    expect(s.isLayerVisible(2), isTrue);
    expect(s.characterPart(added), isNull);
  });
  testWidgets('create from a canvas layer, draw a new option and pose it', (
    t,
  ) async {
    final s = Sketch(width: 128, height: 128);
    mark(s, 0xff205088, 40, 40);
    final view = CanvasSnapshot(t);
    await view.open(s);
    final doc = view.paper.widget.doc as Sketch;
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> open() async {
      await tap(find.byTooltip('Canvas actions'));
      await tap(find.text('Character creator'));
    }

    await open();
    await tap(find.text('New character'));
    await t.enterText(find.byType(TextField), 'Pip');
    await t.pump();
    await tap(find.text('Assign'));
    expect(doc.characters, {'Pip'});
    await tap(find.byTooltip('Add Eyes'));
    await t.enterText(find.byType(TextField), 'Blink');
    await t.pump();
    await tap(find.text('Draw'));
    expect(doc.characterPart(doc.activeLayer), part('Eyes', 'Blink'));
    expect(find.byType(CharacterPanel), findsNothing);
    await open();
    await tap(find.text('Pose all'));
    expect(find.byType(TransformControls), findsOneWidget);
    await tap(find.byTooltip('Cancel transform'));
    expect(doc.selectedLayerCount, 1);
    await view.close();
  });
}
