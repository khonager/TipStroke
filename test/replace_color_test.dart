import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/replace_color_panel.dart';
import 'support/editor_document.dart';
import 'support/canvas_snapshot.dart';

const skin = 0xffc08060, blue = 0xff3080cf;
const replace = ColorReplacement(source: skin, target: blue);
Uint32List paint() =>
    Uint32List(Sketch.tilePixels)
      ..setAll(0, [skin, skin, skin, 0x80c08060, 0xffc18161]);

void main() {
  test(
    'RGB offsets preserve texture at equal lightness and clamp each channel',
    () {
      const shift = ColorReplacement(
        source: 0xffff0033,
        target: 0xff883c4f,
        tolerance: 16,
      );
      expect(shift.map(0xffff0033), 0xff883c4f);
      expect(shift.map(0xffff1033), 0xff884c4f);
      expect(shift.map(0x7aff1033), 0x7a884c4f);
      expect(shift.map(0xffff1133), 0xffff1133);
      const clipped = ColorReplacement(
        source: 0xff808080,
        target: 0xff00fe01,
        tolerance: 16,
      );
      expect(clipped.map(0x80709070), 0x8000ff00);
    },
  );

  test('match straight RGB exactly or transfer nearby shades and coverage', () {
    expect(replace.map(0x80c08060), 0x803080cf);
    expect(replace.map(0xffc18161), 0xffc18161);
    const shift = ColorReplacement(source: skin, target: blue, tolerance: 10);
    expect(shift.map(0x40b67656), 0x402676c5);
    expect(shift.map(0xffcb8060), 0xffcb8060);
    expect(shift.map(0), 0);
    const redToBlue = ColorReplacement(
      source: 0xffff0000,
      target: 0xff0000ff,
      tolerance: 128,
      shading: ShadeTransfer.lightness,
    );
    expect(redToBlue.map(0xff800000), 0xff000080);
    expect(redToBlue.map(0xffff8080), 0xff8080ff);
    expect(
      const ColorReplacement(
        source: skin,
        target: blue,
        tolerance: 10,
        shading: ShadeTransfer.flat,
      ).map(0x40b67656),
      0x403080cf,
    );
  });

  test(
    'moving selection protects the shield, duplicated cels and saved snapshots undo together',
    () async {
      final doc = Sketch(width: 8, height: 8)
        ..addImportedTiles(0, {0: paint()})
        ..addFrame(duplicate: true)
        ..addFrame(duplicate: true);
      final history = doc.undoCount;
      final previous = doc.snapshotForDisk();
      final left = PixelSelection.rectangle(const Rect.fromLTWH(0, 0, 3, 1))
          .combined(
            PixelSelection.rectangle(const Rect.fromLTWH(1, 0, 2, 1)),
            SelectionOperation.subtract,
          );
      final right = PixelSelection.rectangle(const Rect.fromLTWH(2, 0, 1, 1));
      doc.region = left;
      expect(
        await doc.replacePaint(
          replace,
          layers: {0},
          first: 0,
          last: 1,
          area: left,
          overrides: {1: right},
        ),
        2,
      );
      expect(doc.undoCount, history + 1);
      expect(doc.selectedFrame, 2);
      expect(doc.read(2, 0), skin);
      expect(previous.layers.single.cels[doc.frameId(0)]![0]![0], skin);
      final copy = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      copy.selectFrame(0);
      expect([for (var x = 0; x < 3; x++) copy.read(x, 0)], [blue, skin, skin]);
      copy.selectFrame(1);
      expect([for (var x = 0; x < 3; x++) copy.read(x, 0)], [skin, skin, blue]);
      doc.undo();
      expect(doc.region, left);
      for (var f = 0; f < 3; f++) {
        doc.selectFrame(f);
        expect(doc.read(0, 0), skin);
        expect(doc.read(2, 0), skin);
      }
      doc.redo();
      doc.selectFrame(1);
      expect(doc.read(2, 0), blue);
      doc.selectFrame(0);
      expect(doc.read(0, 0), blue);
    },
  );

  test(
    'locked and linked layers stay intact, shared backgrounds only change once',
    () async {
      final doc = Sketch(width: 8, height: 8)
        ..addImportedTiles(0, {0: paint()})
        ..setTimelineBackground(0, true)
        ..addLayer()
        ..addImportedTiles(1, {0: paint()})
        ..setLayerLocked(1, true)
        ..addLinkedColorLayer(skin)
        ..addFrame(duplicate: true);
      final history = doc.undoCount;
      expect(doc.canReplacePaint(2), false);
      expect(
        await doc.replacePaint(replace, layers: {0, 1, 2}, first: 1, last: 1),
        0,
      );
      expect(doc.undoCount, history);
      expect(
        await doc.replacePaint(replace, layers: {0, 1, 2}, first: 0, last: 1),
        4,
      );
      doc.selectLayer(1);
      expect(doc.read(0, 0), skin);
      doc.selectLayer(0);
      expect(doc.read(3, 0), 0x803080cf);
      expect(doc.samplePaint(0, 3, 0, {0}), blue);
      doc.undo();
      expect(doc.read(0, 0), skin);
    },
  );

  test(
    'cancelled multi-layer replacement is atomic and leaves no undo',
    () async {
      final doc = Sketch(width: 8, height: 8)
        ..addImportedTiles(0, {0: paint()})
        ..addLayer()
        ..addImportedTiles(1, {0: paint()});
      final history = doc.undoCount;
      expect(
        await doc.replacePaint(
          replace,
          layers: {0, 1},
          first: 0,
          last: 0,
          cancelled: () => true,
        ),
        0,
      );
      expect(doc.undoCount, history);
      expect(doc.read(0, 0), skin);
      expect(
        await doc.replacePaint(replace, layers: {0, 1}, first: 0, last: 0),
        8,
      );
      expect(doc.undoCount, history + 1);
      doc.undo();
      expect(doc.read(0, 0), skin);
      doc.selectLayer(0);
      expect(doc.read(0, 0), skin);
    },
  );

  test('an oversized animation leaves the entire document unchanged', () async {
    final doc = Sketch(width: 8, height: 8)..addImportedTiles(0, {0: paint()});
    for (int i = 0; i < doc.undoBudgetTiles; i++) {
      doc.addFrame(duplicate: true);
    }
    final before = doc.undoToken;
    await expectLater(
      doc.replacePaint(
        replace,
        layers: {0},
        first: 0,
        last: doc.frameCount - 1,
      ),
      throwsFormatException,
    );
    expect(doc.undoToken, same(before));
    expect(doc.read(0, 0), skin);
    doc.selectFrame(0);
    expect(doc.read(0, 0), skin);
  });

  testWidgets(
    'open from Tools, sample actual ink, preview and apply across frames',
    (t) async {
      final canvas = CanvasSnapshot(t);
      await canvas.open(
        Sketch(width: 64, height: 64)
          ..addImportedTiles(0, {
            0: Uint32List(Sketch.tilePixels)
              ..fillRange(0, Sketch.tilePixels, skin),
          })
          ..addFrame(duplicate: true),
      );
      final doc = editorDocument(t)..color = blue;
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Replace color'));
      await t.tap(find.text('Replace color'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.binding.setSurfaceSize(const Size(360, 740));
      await t.pump();
      final raw = find.descendant(
        of: find.byType(ReplaceColorPanel),
        matching: find.byType(RawImage),
      );
      for (var i = 0; i < 100 && raw.evaluate().isEmpty; i++) {
        await canvas.cycle();
      }
      expect(raw, findsOneWidget);
      expect(doc.read(0, 0), skin);
      await t.pump(const Duration(milliseconds: 600));
      final picker = await t.startGesture(t.getCenter(raw));
      await t.pump();
      expect(
        find.byKey(const ValueKey('finger-color-preview')),
        findsOneWidget,
      );
      await picker.moveBy(const Offset(15, 5));
      await picker.up();
      await t.pump();
      expect(find.byKey(const ValueKey('finger-color-preview')), findsNothing);
      final center = t.getCenter(raw);
      final a = await t.startGesture(center - const Offset(30, 0));
      final b = await t.startGesture(center + const Offset(30, 0));
      await a.moveBy(const Offset(-35, 0));
      await b.moveBy(const Offset(35, 0));
      await a.up();
      await b.up();
      await t.pump();
      expect(
        t.widget<TextButton>(find.widgetWithText(TextButton, 'Fit')).onPressed,
        isNotNull,
      );
      await t.tap(find.text('Fit'));
      await t.pump();
      await t.tap(find.text('Lasso'));
      await canvas.cycle();
      final bounds = t.getRect(raw);
      final pen = await t.startGesture(bounds.topLeft + const Offset(4, 4));
      await pen.moveTo(bounds.topCenter + const Offset(0, 4));
      await pen.moveTo(bounds.bottomCenter - const Offset(0, 4));
      await pen.moveTo(bounds.bottomLeft + const Offset(4, -4));
      await pen.up();
      await canvas.cycle();
      expect(doc.read(10, 10), skin);
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(find.byType(ReplaceColorPanel), findsNothing);
      final result = doc.read(10, 10);
      expect(result, isNot(skin));
      doc.selectFrame(0);
      expect(doc.read(10, 10), result);
      expect(doc.read(50, 10), skin);
      doc.undo();
      expect(doc.read(10, 10), skin);
      await t.pumpWidget(const SizedBox());
      await canvas.cycle();
    },
  );
}
