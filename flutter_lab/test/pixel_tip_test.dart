import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

Sketch tip(PixelTip kind, {int side = 32}) => Sketch(width: side, height: side)
  ..choosePixelTip(kind)
  ..color = 0xff121212;
void start(Sketch s, double x, double y) => s.start(Offset(x, y), .25, .4, .7);
void move(Sketch s, double x, double y) => s.extend(Offset(x, y), .7, .3, 1);

void main() {
  test('pixel eraser adjustments are saved separately from the pen', () {
    final doc = tip(PixelTip.pencil)
      ..changeTipSize(3)
      ..tipOpacity = .7
      ..tool = DrawingTool.eraser;
    expect((doc.preferredSize, doc.tipOpacity), (3, .7));
    doc
      ..changeTipSize(9)
      ..tipOpacity = .4
      ..tool = DrawingTool.pen;
    expect((doc.preferredSize, doc.tipOpacity), (3, .7));

    final restored = tip(PixelTip.pencil);
    restored.tips.restore(doc.tips.toJson());
    restored.tool = DrawingTool.eraser;
    expect((restored.preferredSize, restored.tipOpacity), (9, .4));
    restored.usePixelEraser = false;
    expect((restored.preferredSize, restored.tipOpacity), (34, 1));
  });

  test(
    'native pixel pencil covers exactly the integer cells from start to finish',
    () {
      final s = tip(PixelTip.pencil);
      start(s, 2.8, 3.2);
      move(s, 7.1, 3.8);
      s.finish();
      for (int y = 0; y < 32; y++) {
        for (int x = 0; x < 32; x++)
          expect(s.read(x, y), y == 3 && x >= 2 && x <= 7 ? s.color : 0);
      }
      expect(s.undoCount, 1);
      s.undo();
      expect(s.read(3, 3), 0);
      s.redo();
      expect(s.read(3, 3), s.color);
    },
  );

  test(
    'one-pixel line replaces its provisional endpoint without leaving a trail',
    () {
      final s = tip(PixelTip.line);
      start(s, 2, 2);
      move(s, 15, 20);
      expect(s.read(15, 20), s.color);
      move(s, 8, 2);
      expect(s.read(15, 20), 0);
      s.finish();
      for (int x = 2; x <= 8; x++) expect(s.read(x, 2), s.color);
      expect(s.undoCount, 1);
      start(s, 2, 4);
      move(s, 9, 2);
      move(s, 3, 13);
      s.cancel();
      expect(s.read(3, 13), 0);
      expect(s.read(7, 2), s.color);
    },
  );

  test(
    'dither is anchored across a tile seam and erases on the solid pixel grid',
    () {
      final s = tip(PixelTip.dither, side: 192);
      start(s, 123, 4);
      move(s, 136, 4);
      for (int x = 123; x <= 136; x++)
        expect(s.read(x, 4), (x + 4).isEven ? s.color : 0);
      s.finish();
      s.choosePixelTip(PixelTip.pencil);
      start(s, 123, 4);
      move(s, 136, 4);
      s.finish();
      s.choosePixelTip(PixelTip.dither);
      s.tool = DrawingTool.eraser;
      start(s, 123, 4);
      move(s, 136, 4);
      s.finish();
      for (int x = 123; x <= 136; x++) expect(s.read(x, 4), 0);
      s.undo();
      expect(s.read(129, 4), s.color);
    },
  );

  test(
    'shared 1–32 cell size rounds screen sizing to whole cells and fractional opacity does not accumulate',
    () {
      final s = tip(PixelTip.pencil)..tipOpacity = .5;
      s.tips.useScreenSize = true;
      s.changeTipSize(500);
      expect(s.preferredSize, 32);
      expect(s.diameterAtScale(12), 3);
      expect(s.diameterAtScale(.5), 32);
      expect(s.diameterAtScale(100), 1);
      s.changeTipSize(2);
      start(s, 4.7, 5.2);
      move(s, 6, 5);
      move(s, 4, 5);
      s.finish();
      for (int y = 5; y < 7; y++) {
        for (int x = 4; x <= 7; x++) expect(s.read(x, y) >>> 24, 128);
      }
      expect(s.read(3, 5), 0);
      expect(s.read(4, 4), 0);
      s.choosePixelTip(PixelTip.dither);
      expect(s.preferredSize, 2);
      s.changeTipSize(-2);
      expect(s.size, 1);
    },
  );

  test(
    'selection and mirror copies stay in document coordinates on the pixel grid',
    () {
      final s = tip(PixelTip.pencil)..aids.mirrorCopies = 2;
      s.selection = const Rect.fromLTWH(20, 0, 12, 32);
      start(s, 6, 10);
      move(s, 8, 10);
      s.finish();
      expect(s.read(6, 10), 0);
      expect(s.read(26, 10), s.color);
      expect(s.read(24, 10), s.color);
      expect(s.undoCount, 1);
      s.undo();
      expect(s.read(24, 10), 0);
    },
  );

  test(
    'progressive line frames omit superseded corners from partial and final poses',
    () {
      final s = tip(PixelTip.line);
      s.addFrame();
      s.addFrame();
      final vertices = [
        const Offset(2, 2),
        const Offset(9, 12),
        const Offset(22, 2),
      ];
      final samples = <RevealPoint>[
        for (int i = 0; i < vertices.length; i++)
          (
            point: vertices[i],
            pressure: .5,
            tilt: 0.0,
            direction: 0.0,
            micros: i * 500,
            speed: 0.0,
          ),
      ];
      expect(
        s.recordStrokeReveal(samples, 0, 2, RecordingTiming.fitRange),
        true,
      );
      s.selectFrame(2);
      expect(s.read(9, 12), 0);
      for (int x = 2; x <= 22; x++) expect(s.read(x, 2), s.color);
      s.selectFrame(0);
      expect(s.read(6, 8), s.color);
      expect(s.read(22, 2), 0);
    },
  );
}
