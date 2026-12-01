import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

const dark = 0xff242328;

class CanvasSnapshot {
  CanvasSnapshot(this.tester);
  final WidgetTester tester;
  final boundaryKey = GlobalKey();
  final canvas = find.byKey(const ValueKey('drawing-surface'));

  Future<void> cycle() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump();
  }

  Future<void> open(Sketch seed) async {
    await tester.binding.setSurfaceSize(const Size(630, 1130));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dir = Directory.systemTemp.createTempSync('tile-raster');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/sketch');
    await tester.runAsync(() => SketchStore(file).save(seed));
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: boundaryKey,
          child: DrawingPage(sketchFile: file, brushDirectory: dir),
        ),
      ),
    );
    for (var i = 0; i < 120 && canvas.evaluate().isEmpty; i++) {
      await cycle();
    }
    expect(canvas, findsOneWidget);
  }

  dynamic get paper => tester.state(
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
  );
  Offset screen(double x, double y) =>
      tester.getTopLeft(canvas) +
      (paper.origin as Offset) +
      Offset(x, y) * (paper.base * paper.zoom as double);

  Future<int Function(int, int)> pixels() async {
    for (var i = 0; i < 8; i++) {
      await cycle();
    }
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      final width = image.width;
      image.dispose();
      return (int x, int y) => bytes!.getUint32((y * width + x) * 4);
    }))!;
  }
}

void main() {
  testWidgets(
    'adjacent opaque tiles cover their shared edge on fractional canvas coordinates',
    (t) async {
      final doc = Sketch(width: 384, height: 512);
      for (var i = 0; i < doc.tileCount; i++) {
        doc.addImportedTiles(0, {
          i: Uint32List(Sketch.tilePixels)
            ..fillRange(0, Sketch.tilePixels, dark),
        });
      }
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final image = await view.pixels(), edge = view.screen(128, 128);
      // Sampling both rows around the edge catches pixel coverage at any subpixel phase.
      for (var y = edge.dy.floor() - 2; y <= edge.dy.ceil() + 2; y++) {
        for (var x = edge.dx.floor() - 2; x <= edge.dx.ceil() + 2; x++) {
          expect(
            image(x, y),
            0x242328ff,
            reason: 'pixel ($x,$y) deviated from flat paint',
          );
        }
      }
    },
  );

  testWidgets(
    'switching a distant layer to a blend mode preserves dark paper in cached tiles',
    (t) async {
      final doc = Sketch(width: 384, height: 512)
        ..setBackground(dark, 1)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 6
        ..color = 0xffdddddd
        ..start(const Offset(143, 140), 1, 0, 0)
        ..finish()
        ..addLayer()
        ..start(const Offset(25, 20), 1, 0, 0)
        ..finish();
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final p = view.screen(184, 155);
      expect((await view.pixels())(p.dx.floor(), p.dy.floor()), 0x242328ff);
      final dynamic page = t.state(find.byType(DrawingPage));
      final Sketch active = page.doc;
      active.setLayerBlendMode(1, LayerBlendMode.multiply);
      page.setState(() {});
      expect(active.compositePixel(184, 155), dark);
      expect((await view.pixels())(p.dx.floor(), p.dy.floor()), 0x242328ff);
    },
  );
}
