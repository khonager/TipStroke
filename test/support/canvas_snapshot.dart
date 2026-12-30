import 'package:ink_lab/drawing_time.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/selection_transform_editor.dart';
import 'package:ink_lab/sketch_store.dart';

class CanvasSnapshot {
  CanvasSnapshot(this.tester);
  final WidgetTester tester;
  DrawingTime? _clock;
  final boundaryKey = GlobalKey();
  final canvas = find.byKey(const ValueKey('drawing-surface'));

  // An ordered isolate can still be computing after Flutter's last frame.
  Future<void> settleInk() async {
    await tester.pumpAndSettle();
    for (var i = 0; i < 500 && paper.viewportPending; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(paper.viewportPending, isFalse);
    await tester.pumpAndSettle();
  }

  Future<void> cycle() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump();
  }

  Future<void> open(Sketch seed, {bool inkGroup = false, DrawingTime? drawingTime, ThemeData? theme}) async {
    await tester.binding.setSurfaceSize(const Size(630, 1130));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dir = Directory.systemTemp.createTempSync('tile-raster');
    addTearDown(() => dir.deleteSync(recursive: true));
    _clock = drawingTime ?? DrawingTime(dir);
    final file = File('${dir.path}/sketch');
    await tester.runAsync(() async {
      if (inkGroup) {
        final prefs = await BrushPreferences.load(dir);
        prefs.category('Inking');
        prefs.categories['Inking']!.add('ink-v1');
        prefs.moveCategory('Inking', 1 - prefs.categories.keys.toList().indexOf('Inking'));
        await prefs.save();
      }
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
        theme: theme,
        home: RepaintBoundary(
          key: boundaryKey,
          child: DrawingPage(sketchFile: file, brushDirectory: dir, drawingTime: _clock),
        ),
      ),
    );
    for (var i = 0; i < 120 && canvas.evaluate().isEmpty; i++) {
      await cycle();
    }
    expect(canvas, findsOneWidget);
  }

  // Unmount first so no further edits can be scheduled. A fake-time pump
  // alone cannot finish disk I/O or the background brush writer.
  Future<void> close() async {
    final dynamic editor = tester.state(find.byType(DrawingPage));
    await tester.pumpWidget(const SizedBox.shrink());
    var finished = false;
    final writes = Future.wait<void>([
      // DrawingPage.dispose starts the final time checkpoint. Repeating
      // pause on the stopped clock returns its pending write, if any.
      if (_clock case final clock?) clock.pause(),
      if (editor.writing case final Future<void> save) save,
      editor.preferenceWrite as Future<void>,
      if (editor.recording != null) editor.recording.drained as Future<void>,
      if (editor.brushPrefs != null) editor.brushPrefs.drained as Future<void>,
    ]).whenComplete(() => finished = true);
    for (var i = 0; i < 400 && !finished; i++) {
      await cycle();
    }
    expect(finished, isTrue, reason: 'Editor writes did not finish before cleanup');
    await writes;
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

  // Advance simulated timers for the time-sliced capture and real time for
  // native image decoding before sampling the overlay.
  Future<void> waitForSelectionPreview() async {
    final overlay = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SelectionTransformPainter,
    );
    final painter = tester.widget<CustomPaint>(overlay).painter as SelectionTransformPainter;
    for (var i = 0; i < 250 && !painter.tool.previewReady; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    expect(painter.tool.previewReady, isTrue, reason: 'Selection preview did not decode');
    await tester.pump();
  }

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
