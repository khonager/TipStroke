import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

const width = 320, height = 80;
const selected = Rect.fromLTWH(8, 12, 52, 40);

void stroke(Sketch doc, Offset from, Offset to) {
  doc.start(from, 1, 0, 0);
  doc.extend(to, 1, 0, 0);
  doc.finish();
}

Sketch fixture() {
  final doc = Sketch(width: width, height: height)
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 11
    ..color = 0xff121820;
  stroke(
    doc,
    const Offset(3, 46),
    const Offset(308, 46),
  ); // an underlying layer visible through holes
  doc.addLayer();
  doc.selectFrame(0);
  doc.size = 7;
  doc.color = 0xff172236;
  stroke(
    doc,
    const Offset(20, 19),
    const Offset(29, 36),
  ); // already flattened dark pigment inside the selected area
  stroke(doc, const Offset(104, 10), const Offset(104, 58));
  stroke(doc, const Offset(249, 10), const Offset(249, 58));
  doc.color = 0x9edd5577;
  stroke(doc, const Offset(17, 29), const Offset(40, 29));
  doc.tool = DrawingTool.smudge;
  doc.smudgeStrength = .85;
  doc.size = 13;
  stroke(doc, const Offset(20, 29), const Offset(51, 29));
  doc.setLayerOpacity(1, .72);
  doc.region = null;
  doc.addFrame();
  doc.selectFrame(0);
  doc.selection = selected;
  doc.resetHistory();
  return doc;
}

List<int> pixels(Sketch doc) =>
    List.generate(width * height, (i) => doc.read(i % width, i ~/ width));
int over(int bottom, int top) {
  if (top == 0) return bottom;
  final a = top >>> 24, b = bottom >>> 24, denom = a * 255 + b * (255 - a);
  if (denom == 0) return 0;
  int channel(int shift) =>
      (((top >> shift & 255) * a * 255 +
                  (bottom >> shift & 255) * b * (255 - a)) /
              denom)
          .round();
  return (denom / 255).round() << 24 |
      channel(16) << 16 |
      channel(8) << 8 |
      channel(0);
}

void main() {
  test(
    'an autosave begun while floating keeps the committed revision while the next drag and Apply finish',
    () async {
      final tmp = await Directory.systemTemp.createTemp('floating-selection');
      addTearDown(() => tmp.delete(recursive: true));
      final file = File('${tmp.path}/sketch'), store = SketchStore(file);
      final doc = fixture(), before = pixels(doc);
      expect(doc.beginFloatingMove(), true);
      doc.previewFloatingMove(const Offset(74, 0));
      final saving = store.save(doc);
      doc.previewFloatingMove(const Offset(220, 0));
      expect(doc.commitFloatingMove(), true);
      final committed = pixels(doc);
      await saving;
      final disk = Sketch();
      await SketchStore(file).open(disk);
      expect(pixels(disk), before);
      await store.save(doc);
      await SketchStore(file).open(disk);
      expect(pixels(disk), committed);
    },
  );
  test(
    'a floating smudged selection crosses two painted strokes without picking up or bleaching either',
    () {
      final doc = fixture(), before = pixels(doc), area = doc.region!;
      expect(before.where((p) => p >>> 24 > 0 && p >>> 24 < 255), isNotEmpty);
      expect(
        before[29 * width + 23],
        isNot(0),
      ); // mixed dark and rose from the original layer
      expect(
        before[46 * width + 30],
        0,
      ); // transparent hole above underlying dark pigment
      expect(doc.beginFloatingMove(), true);
      expect(doc.hasFloatingMove, true);
      void verify(int dx, int dy) {
        final result = pixels(doc);
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final sourceX = x - dx, sourceY = y - dy;
            final source = area.contains(sourceX, sourceY)
                ? before[sourceY * width + sourceX]
                : 0;
            final destination = area.contains(x, y) ? 0 : before[y * width + x];
            if (result[y * width + x] != over(destination, source)) {
              fail('Incorrect ARGB at ($x,$y) after offset ($dx,$dy)');
            }
          }
        }
        expect(doc.layerOpacity(1), .72);
        expect(doc.selectedFrame, 0);
      }

      for (final offset in [
        const Offset(74, 0),
        const Offset(220, 0),
        const Offset(-29, 13),
        const Offset(-400, 20),
        const Offset(74, 0),
        Offset.zero,
        const Offset(220, 0),
      ]) {
        doc.previewFloatingMove(offset);
        expect(doc.floatingMoveOffset, offset);
        expect(pixels(doc), before);
        expect(doc.undoCount, 0);
        if (offset != Offset.zero) {
          expect(doc.commitFloatingMove(), true);
          verify(offset.dx.toInt(), offset.dy.toInt());
          doc.undo();
          expect(pixels(doc), before);
          expect(doc.beginFloatingMove(), true);
        }
        doc.previewFloatingMove(offset);
      }
      expect(doc.compositePixel(250, 46), isNot(0xffffffff));
      expect(doc.snapshotForDisk().layers.length, 2);
      final saved = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(pixels(saved), before);
      expect(doc.commitFloatingMove(), true);
      final committed = pixels(doc);
      expect(doc.hasFloatingMove, false);
      expect(doc.undoCount, 1);
      expect(doc.commitFloatingMove(), false);
      final afterSave = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(pixels(afterSave), committed);
      afterSave.selectFrame(1);
      expect(pixels(afterSave).every((p) => p == 0), true);
      doc.undo();
      expect(pixels(doc), before);
      expect(doc.region, same(area));
      doc.redo();
      expect(pixels(doc), committed);
    },
  );

  test(
    'cancel, undo while floating, return to origin, and frame switches restore the exact original without an edit',
    () {
      final doc = fixture(), before = pixels(doc);
      doc.setLayerOpacity(1, .8);
      final history = doc.undoCount;
      for (final cancel in [doc.cancelFloatingMove, doc.undo, doc.cancel]) {
        expect(doc.beginFloatingMove(), true);
        doc.previewFloatingMove(const Offset(125, 0));
        cancel();
        expect(doc.hasFloatingMove, false);
        expect(pixels(doc), before);
        expect(doc.undoCount, history);
        expect(doc.layerOpacity(1), .8);
      }
      expect(doc.beginFloatingMove(), true);
      doc.previewFloatingMove(const Offset(82, 0));
      doc.previewFloatingMove(Offset.zero);
      expect(doc.commitFloatingMove(), false);
      expect(pixels(doc), before);
      expect(doc.undoCount, history);
      expect(doc.beginFloatingMove(), true);
      doc.previewFloatingMove(const Offset(220, 0));
      doc.selectFrame(1);
      expect(doc.hasFloatingMove, false);
      doc.selectFrame(0);
      expect(pixels(doc), before);
      expect(doc.undoCount, history);
    },
  );
}
