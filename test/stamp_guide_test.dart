import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_guide.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;

const _start = ui.Offset(16, 40);
RevealPoint _sample(double x, double pressure) => (
  point: ui.Offset(x, 40),
  pressure: pressure,
  tilt: 0.0,
  direction: 0.0,
  speed: 0.0,
  micros: x.round(),
);

Future<int Function(int, int)> _render(
  WidgetTester t,
  StampGuide guide,
  Sketch doc,
  List<RevealPoint> waiting, {
  bool drawn = true,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  expect(guide.paint(canvas, doc, _start, 1, waiting), drawn);
  final picture = recorder.endRecording();
  final data = (await t.runAsync(() async {
    final image = await picture.toImage(180, 80);
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    return bytes;
  }))!;
  return (int x, int y) => data[4 * (180 * y + x) + 3];
}

void main() {
  testWidgets(
    'atlas retains soft edges, a hollow center, rotation and source replacement',
    (t) async {
      final guide = StampGuide();
      addTearDown(guide.clear);
      final tip = (await t.runAsync(() => roundStamp(32, 1.5)))!
        ..angle = 0
        ..minWidth = 1
        ..minOpacity = 1;
      // Transparent centre, full left edge and half-density right edge.
      setBrushSource(tip, (
        width: 12,
        height: 12,
        coverage: Uint8List.fromList([
          for (int y = 0; y < 12; y++)
            for (int x = 0; x < 12; x++)
              if (x >= 3 && x < 9 && y >= 3 && y < 9)
                0
              else if (x < 6)
                255
              else
                128,
        ]),
      ), grain: false);
      final doc = Sketch(width: 180, height: 80)
        ..tool = DrawingTool.pen
        ..inkMode = InkMode.stamps
        ..libraryBrush = tip
        ..size = 32
        ..start(_start, 1, 0, 0, colorSeed: 2);
      final original = pixels(doc);
      final waiting = [_sample(116, 1)];
      final alpha = await _render(t, guide, doc, waiting);
      for (final x in [64, 112]) {
        expect(alpha(x, 40), 0);
        expect(alpha(x + 12, 40), greaterThan(0));
        expect(alpha(x - 12, 40), greaterThan(alpha(x + 12, 40)));
      }
      expect(alpha(88, 40), 0);
      expect(alpha(160, 40), 0);
      expect(pixels(doc), original);
      expect(doc.undoCount, 0);
      doc.cancel();
      tip.angle = math.pi / 2;
      doc.start(_start, 1, 0, 0);
      final rotated = await _render(t, guide, doc, waiting);
      expect(rotated(64, 28), greaterThan(rotated(64, 52)));
      doc.cancel();
      tip.shapePixels = Uint8List(144)..fillRange(0, 144, 255);
      doc.start(_start, 1, 0, 0);
      final filled = await _render(t, guide, doc, waiting);
      expect(filled(64, 40), greaterThan(0));
      doc.cancel();
      final cancelled = await _render(t, guide, doc, waiting, drawn: false);
      expect(cancelled(64, 40), 0);
      expect(pixels(doc).every((value) => value == 0), isTrue);
    },
  );
  testWidgets('queued pressure, selection and fallback are transient', (
    t,
  ) async {
    final guide = StampGuide();
    addTearDown(guide.clear);
    final tip = (await t.runAsync(() => roundStamp(32, 1.5)))!
      ..minWidth = .1
      ..minOpacity = .1
      ..widthExponent = 1
      ..opacityExponent = 1;
    final doc = Sketch(width: 180, height: 80)
      ..tool = DrawingTool.pen
      ..inkMode = InkMode.stamps
      ..libraryBrush = tip
      ..size = 32
      ..selection = const ui.Rect.fromLTWH(0, 0, 116, 80)
      ..start(_start, .25, 0, 0);
    final waiting = [_sample(64, .25), _sample(112, 1)];
    final alpha = await _render(t, guide, doc, waiting);
    expect(alpha(64, 40), greaterThan(0));
    expect(alpha(64, 40), lessThan(alpha(112, 40)));
    expect(alpha(64, 49), 0);
    expect(alpha(112, 49), greaterThan(0));
    expect(alpha(120, 40), 0);
    await _render(t, guide, doc, [_sample(20000, 1)], drawn: false);
    await _render(t, guide, doc, [], drawn: false);
    expect(doc.read(112, 40), 0);
    doc.cancel();
    guide.clear();
    doc
      ..setAlphaLocked(0, true)
      ..start(_start, 1, 0, 0);
    await _render(t, guide, doc, waiting, drawn: false);
    doc.cancel();
  });
}
