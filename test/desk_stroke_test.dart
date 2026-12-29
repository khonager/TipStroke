import 'dart:io';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';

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

  testWidgets('soft tips keep their opacity profile across the paper edge', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await open(view);
    final brushes = [
      ...decodeBrushFile(
        File('assets/brushes/Experimental.tipbrushpack').readAsBytesSync(),
      ).brushes,
      ...LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      ),
    ];
    final paper = view.paper;
    paper.zoom = 1 / paper.base;
    await t.binding.setSurfaceSize(const Size(632, 1130));
    await t.pump();
    final before = await view.pixels();
    for (final id in [
      'experimental-vellum-v1',
      'airbrush-v1',
      'hard-airbrush-v1',
      'jetpack-soft-v1',
    ]) {
      doc
        ..libraryBrush = (brushes.singleWhere((b) => b.id == id)
          ..stabilization = 0)
        ..changeTipSize(80)
        ..color = 0xffff0088;
      final finger = await t.startGesture(view.screen(128, 112));
      await finger.moveTo(view.screen(128, -120));
      await t.pump();
      final during = await view.pixels();
      // Compare coverage independently of the light paper and dark desk.
      double coverage(int dx, int y) {
        final p = view.screen(128.0 + dx, y.toDouble());
        final xx = p.dx.floor(), yy = p.dy.floor();
        final bg = before(xx, yy), fg = during(xx, yy);
        if (y < 0) return ((fg >>> 24) - (bg >>> 24)) / (255 - (bg >>> 24));
        return 1 - ((fg >>> 16) & 255) / ((bg >>> 16) & 255);
      }

      expect(coverage(0, 60), greaterThan(.15), reason: id);
      for (final dx in [0, 8, 16, 24, 32, 38, 42]) {
        expect(
          coverage(dx, -60),
          closeTo(coverage(dx, 60), .035),
          reason: '$id at $dx px from center',
        );
      }
      await finger.up();
      await t.pump();
      final after = await view.pixels();
      final p = view.screen(128, -60);
      expect(
        after(p.dx.floor(), p.dy.floor()),
        before(p.dx.floor(), p.dy.floor()),
      );
      doc.undo();
    }
    await view.close();
  });

  testWidgets('lifting a stabilized finger outside removes the final desk dab', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final doc = await open(view);
    view.paper.widget.gestures.drag = FingerDrag.draw;
    doc
      ..nib = InkNib.stabilized
      ..changeTipSize(36);
    final history = doc.undoCount;
    final before = await view.pixels();
    final finger = await t.startGesture(view.screen(128, 80));
    for (var i = 1; i <= 12; i++) {
      await finger.moveTo(
        view.screen(128, 80 + i * 10.0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
    }
    await t.pump();
    final preview = await view.pixels();
    final sample = view.screen(128, 145);
    final x = sample.dx.floor(), y = sample.dy.floor();
    expect(preview(x, y), isNot(before(x, y)));
    await finger.up();
    await t.pump();
    final after = await view.pixels();
    final top = view.screen(128, 130).dy.ceil();
    final bottom = view.screen(128, 225).dy.floor();
    for (var row = top; row <= bottom; row++) {
      for (var col = x - 60; col <= x + 60; col++) {
        if (after(col, row) != before(col, row)) {
          fail('Desk preview remained at ($col, $row) after finger lift');
        }
      }
    }
    expect(doc.read(128, 127), doc.color);
    expect(doc.undoCount, history + 1);
    await view.close();
  });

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

  testWidgets(
    'rotated 33% Ink preview matches light and heavy pressure across both edges',
    (t) async {
      final view = CanvasSnapshot(t);
      final doc = await open(view);
      final ink =
          LibraryBrush.parse(
              File('assets/brushes/android_presets.json').readAsStringSync(),
            ).singleWhere((brush) => brush.id == 'ink-v1')
            ..minOpacity = 1
            ..stabilization = 0;
      doc
        ..libraryBrush = ink
        ..changeTipSize(96);
      final paper = view.paper;
      paper.zoom = .33 / paper.base;
      paper.rotation = -.15;
      await t.binding.setSurfaceSize(const Size(632, 1130));
      await t.pump();
      const kind = PointerDeviceKind.stylus;
      const id = 15;
      await t.sendEventToBinding(
        PointerDownEvent(
          pointer: id,
          kind: kind,
          position: view.screen(128, -150),
          pressureMin: 0,
          pressure: .2,
        ),
      );
      var tick = 0;
      for (final y in [-120, -80, -40, 0, 40, 88, 128, 168, 208, 248]) {
        await t.sendEventToBinding(
          PointerMoveEvent(
            pointer: id,
            kind: kind,
            position: view.screen(128, y.toDouble()),
            pressureMin: 0,
            pressure: y <= 40 ? .2 : .8,
            timeStamp: Duration(milliseconds: ++tick * 10),
          ),
        );
      }
      await t.pump();
      final pixels = await view.pixels();
      int width(double y) {
        var count = 0;
        for (int i = -24; i <= 24; i++) {
          final p = view.screen(128 + i / .33, y);
          final color = pixels(p.dx.floor(), p.dy.floor());
          if ((color >> 24) - (color >> 16 & 255) > 90) count++;
        }
        return count;
      }

      expect(width(30), greaterThan(6));
      expect(width(98), greaterThan(width(30) + 5));
      expect(width(-60), closeTo(width(30), 2));
      expect(width(188), closeTo(width(98), 2));
      await t.sendEventToBinding(
        PointerUpEvent(
          pointer: id,
          kind: kind,
          position: view.screen(128, 248),
        ),
      );
      await t.pump();
      await view.close();
    },
  );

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
    doc
      ..nib = InkNib.chisel
      ..changeTipSize(24);
    final count = doc.frameCount, history = doc.undoCount;
    final pen = await t.startGesture(
      view.screen(70, -40),
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveTo(view.screen(110, -40));
    await pen.moveTo(view.screen(140, -40));
    await t.pump();
    final pixels = await view.pixels();
    int pixel(double y) {
      final point = view.screen(105, y);
      return pixels(point.dx.floor(), point.dy.floor());
    }

    // A rotated chisel has a narrower footprint than a round 24 px tip.
    expect(pixel(-40), 0xef3020ff);
    expect(pixel(-33), 0xef3020ff);
    expect(pixel(-29), isNot(0xef3020ff));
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
