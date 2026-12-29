import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp;
import 'support/canvas_snapshot.dart';
import 'studio_texture_test.dart' show pixels;

Future<LibraryBrush> shapeFixture(int edge) async {
  final tip = await texturedTip();
  final height = edge == 1 ? 1 : edge - 3;
  setBrushSource(tip, (
    width: edge,
    height: height,
    coverage: Uint8List.fromList(
      List.generate(
        edge * height,
        (i) => i % 11 == 3 ? 0 : (i * 397 + 37) % 256,
      ),
    ),
  ), grain: false);
  tip
    ..angle = 0
    ..minWidth = .46
    ..aspect = .86
    ..spacing = .07;
  tip.dynamics!.values.addAll({
    'rotationJitter': 0,
    'pull': 0,
    'spacingJitter': .15,
  });
  return tip;
}

Sketch surface(LibraryBrush tip, InkMode mode) =>
    Sketch(width: 640, height: 432)
      ..tool = DrawingTool.pen
      ..inkMode = mode
      ..libraryBrush = tip
      ..color = 0xff2677dc;

void sampleStroke(Sketch s, int size, {bool split = false}) {
  s.size = size.toDouble();
  bool limit() => split;
  void drain() {
    while (s.hasPendingStamps) {
      s.resumeStamps(limit);
    }
  }

  s.start(
    const Offset(248.7, 171.13),
    .93,
    .13,
    .2,
    colorSeed: 138,
    deadline: limit,
  );
  drain();
  if (size <= 1024) {
    s
      ..strokeSpeed = 470
      ..extend(const Offset(371.9, 286.47), .76, .53, .4, deadline: limit);
    drain();
    s
      ..strokeSpeed = 1600
      ..extend(const Offset(260.83, 156.93), .84, .42, .16, deadline: limit);
    drain();
  }
  s.finish();
}

void matchPixels(Sketch a, Sketch b) {
  int painted = 0;
  for (int y = 0; y < a.height; y++)
    for (int x = 0; x < a.width; x++) {
      final base = a.read(x, y), other = b.read(x, y);
      if (base != 0) painted++;
      if (base != other) fail('mismatch ($x, $y) $base / $other');
    }
  expect(painted, greaterThan(0));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'editor pressure stroke remains identical on eligible dry texture',
    (t) async {
      final tip = (await t.runAsync(() => shapeFixture(61)))!;
      List<int>? reference;
      for (final mode in [InkMode.sliced, InkMode.throughput]) {
        final view = CanvasSnapshot(t);
        await view.open(Sketch(width: 384, height: 256));
        final Sketch doc = view.paper.widget.doc;
        doc
          ..inkMode = mode
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = 320
          ..color = 0xff2091b6;
        final pen = await t.startGesture(
          view.screen(111, 103),
          kind: PointerDeviceKind.stylus,
        );
        for (int i = 1; i <= 3; i++) {
          await pen.moveTo(
            view.screen(111 + i * 37.0, 103 + i * 15.0),
            timeStamp: Duration(milliseconds: 8 * i),
          );
          await t.pump(const Duration(milliseconds: 16));
        }
        await pen.up(timeStamp: const Duration(milliseconds: 28));
        for (int i = 0; i < 150 && doc.wetStroke; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(doc.wetStroke, false);
        expect(doc.undoCount, 1);
        expect(doc.usedShapeRows, mode == InkMode.throughput);
        reference ??= pixels(doc);
        expect(pixels(doc), reference);
        await view.close();
      }
    },
  );
  test(
    'stationary and moving grain match with edge clamps and split deadlines',
    () async {
      for (final edge in [1, 31, 261]) {
        final tip = await shapeFixture(edge);
        tip.dynamics!
          ..flipX = true
          ..flipY = true;
        final ref = surface(tip, InkMode.sliced),
            comp = surface(tip, InkMode.throughput);
        for (final size in [96, 512, 4096]) {
          tip.grainOnCanvas = size == 96;
          sampleStroke(ref, size);
          sampleStroke(comp, size, split: true);
          matchPixels(ref, comp);
        }
      }
    },
  );

  test(
    'cancel, forced drain and editable replay keep the original paint',
    () async {
      final tip = await shapeFixture(128);
      final doc = surface(tip, InkMode.throughput)..retainLastStroke = true;
      final ref = surface(tip, InkMode.sliced);
      for (final s in [ref, doc]) {
        s
          ..color = 0xfff4372a
          ..size = 96;
        sampleStroke(s, 96);
        s
          ..color = 0xff2634a8
          ..size = 1024;
      }
      void paint(Sketch s) => s.start(
        const Offset(24.5, 193.8),
        .85,
        .36,
        0,
        colorSeed: 12,
        deadline: () => true,
      );
      paint(doc);
      expect(doc.hasPendingStamps, true);
      doc.cancel();
      matchPixels(ref, doc);
      paint(doc);
      paint(ref);
      doc.finish();
      ref.finish();
      matchPixels(ref, doc);
      final edit = doc.editLastStroke()!;
      expect(await edit.preview(), true);
      matchPixels(ref, doc);
      edit.cancel();
      doc.undo();
      doc.redo();
      matchPixels(ref, doc);
    },
  );
  test(
    'rotated, wet, independent dual, additive and selected ink stay exact',
    () async {
      for (final kind in ['rotated', 'wet', 'dual', 'add', 'selection']) {
        final tip = await shapeFixture(41);
        if (kind == 'rotated') tip.dynamics!.values['rotationJitter'] = 61;
        if (kind == 'wet') {
          tip.dynamics!
            ..wetPaint = true
            ..values['pull'] = .7;
        }
        if (kind == 'dual') {
          tip
            ..secondary = await roundStamp(20, .4)
            ..independentMask = true;
        }
        if (kind == 'add')
          tip
            ..linearEmission = true
            ..stampBlend = LayerBlendMode.add;
        final ref = surface(tip, InkMode.sliced),
            doc = surface(tip, InkMode.throughput);
        if (kind == 'selection') {
          for (final s in [ref, doc])
            s.selection = const Rect.fromLTWH(100, 50, 385, 360);
        }
        sampleStroke(ref, 264);
        sampleStroke(doc, 264, split: true);
        expect(doc.usedShapeRows, isFalse, reason: kind);
        matchPixels(ref, doc);
      }
    },
  );
}
