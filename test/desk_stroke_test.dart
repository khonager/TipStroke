import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/gesture_options.dart';

import 'support/canvas_snapshot.dart';

void main() {
  Future<Sketch> open(CanvasSnapshot view) async {
    await view.open(
      Sketch(width: 256, height: 128)..setBackground(0xffffffff, 1),
    );
    return (view.paper.widget.doc as Sketch)
      ..tool = DrawingTool.pen
      ..libraryBrush = null
      ..nib = InkNib.direct
      ..changeTipSize(12)
      ..color = 0xffef3020;
  }

  testWidgets('a single stroke runs across the desk and paper, then back', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await open(view);
    final history = doc.undoCount;
    final start = view.screen(80, -40);
    final exit = view.screen(80, 158);
    int pixel(int Function(int, int) image, Offset p) =>
        image(p.dx.floor(), p.dy.floor());
    final before = await view.pixels();
    final pen = await t.startGesture(start, kind: PointerDeviceKind.stylus);
    await pen.moveTo(view.screen(80, -20));
    await t.pump();
    expect(pixel(await view.pixels(), start), 0xef3020ff);
    await pen.moveTo(exit);
    await pen.moveTo(view.screen(160, 158));
    await pen.moveTo(view.screen(160, 100));
    await t.pump();
    expect(pixel(await view.pixels(), exit), 0xef3020ff);
    await pen.up();
    await t.pump();
    final after = await view.pixels();
    for (final p in [start, exit]) {
      expect(pixel(after, p), pixel(before, p));
    }
    expect(doc.read(80, 0), doc.color);
    expect(doc.read(80, 127), doc.color);
    expect(doc.read(120, 127), 0);
    expect(doc.read(160, 127), doc.color);
    expect(doc.undoCount, history + 1);
    doc.undo();
    expect(doc.read(80, 0), 0);
    expect(doc.read(160, 127), 0);
    await view.close();
  });

  testWidgets('desk taps, misses and cancelled crossings leave no ink', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await open(view);
    final history = doc.undoCount;
    const stylus = PointerDeviceKind.stylus;
    await t.tapAt(view.screen(90, -1), kind: stylus);
    expect(doc.read(90, 0), 0);
    final start = view.screen(90, -40);
    final miss = await t.startGesture(start, kind: stylus);
    await miss.moveTo(view.screen(180, -40));
    await miss.up();
    final pen = await t.startGesture(start, kind: stylus);
    await pen.moveTo(view.screen(90, 60));
    expect(doc.read(90, 0), doc.color);
    await pen.cancel();
    await t.pump();
    expect(doc.read(90, 0), 0);
    expect(doc.wetStroke, isFalse);
    expect(doc.undoCount, history);
    await view.close();
  });

  testWidgets('a miss over an empty stretch of video creates no cel', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await open(view);
    final film = VideoAsset('film', 'Movie', 'video', 'sample.mp4', 1000000);
    doc.setVideoEdit(
      VideoEdit(
        {'film': film},
        [VideoClip('part', 'film', 'Movie', 0, 1000000)],
      ),
    );
    doc.seekVideo(750000);
    expect(doc.mediaDrawingActive, isFalse);
    final count = doc.frameCount, history = doc.undoCount;
    final pen = await t.startGesture(
      view.screen(70, -40),
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveTo(view.screen(110, -40));
    await pen.moveTo(view.screen(140, -40));
    await pen.up();
    expect(doc.frameCount, count);
    expect(doc.undoCount, history);
    expect(doc.mediaDrawingActive, isFalse);
    await view.close();
  });

  testWidgets('a second finger cancels desk ink on a turned page', (t) async {
    final view = CanvasSnapshot(t);
    final doc = await open(view);
    final history = doc.undoCount;
    final paper = view.paper;
    paper.widget.gestures.drag = FingerDrag.draw;
    paper.rotation = .2;
    final first = await t.startGesture(view.screen(100, -30));
    await first.moveTo(view.screen(100, 50));
    await t.pump();
    expect(doc.read(100, 0), doc.color);
    final second = await t.startGesture(view.screen(170, 50));
    await t.pump();
    expect(doc.read(100, 0), 0);
    expect(doc.wetStroke, isFalse);
    await second.up();
    await first.up();
    await t.pump();
    expect(doc.undoCount, history);
    await view.close();
  });
}
