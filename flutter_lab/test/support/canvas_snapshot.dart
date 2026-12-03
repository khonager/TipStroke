import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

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
    await tester.runAsync(() async {
      await persistImportedMedia(seed, dir);
      await SketchStore(file).save(seed);
      // The editor queues this baseline on its first open. Finish the seed
      // recording here so it cannot race the fixture's directory cleanup.
      final history = ProgressRecording(Directory('${file.path}.progress'));
      await history.open(seed);
      await history.drained;
    });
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
      (paper.rotate(
            Offset(x, y) * (paper.base * paper.zoom as double),
            paper.rotation,
          )
          as Offset);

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
