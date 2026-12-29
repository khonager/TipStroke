import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

import 'support/canvas_snapshot.dart';
import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;

Future<LibraryBrush> texturedTip() async {
  final tip = await roundStamp(78, .035)
    ..dynamics = StampDynamics({
      'rotationJitter': 28,
      'grainOffset': 1,
      'grainSlip': .65,
      'opacityJitter': .3,
      'leanGradation': 1,
      'pull': .5,
    })
    ..flow = .32
    ..minWidth = .16
    ..minOpacity = .17
    ..tiltSize = .4
    ..grainScale = 41.8
    ..grainDepth = 1
    ..transfer = 'Intense blending';
  for (final grain in [false, true]) {
    setBrushSource(tip, (
      width: 7,
      height: 5,
      coverage: Uint8List.fromList(
        List.generate(35, (i) => i % 4 == 0 ? 0 : (i * 37) % 256),
      ),
    ), grain: grain);
  }
  tip.smoothShape = tip.smoothGrain = true;
  return tip;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('editor pen applies smooth textured ink and preserves undo', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512));
    final Sketch doc = view.paper.widget.doc;
    final tip = await t.runAsync(texturedTip);
    doc
      ..tool = DrawingTool.pen
      ..libraryBrush = tip!
      ..size = 96;
    final pen = await t.startGesture(view.screen(140, 220), kind: PointerDeviceKind.stylus);
    for (int x = 164; x <= 332; x += 24) {
      await pen.moveTo(view.screen(x.toDouble(), 230));
      await t.pump(const Duration(milliseconds: 16));
    }
    await pen.up();
    await t.pump();
    expect(doc.libraryBrush, same(tip));
    final painted = pixels(doc);
    expect(painted.any((v) => v != 0), isTrue);
    doc.undo();
    expect(doc.tiles, isEmpty);
    doc.redo();
    expect(pixels(doc), painted);
    await view.close();
  });

  test('cached coordinates agree with scalar sampling when placement and grain change', () async {
    final tip = await texturedTip();
    final a = Sketch(width: 215, height: 155), b = Sketch(width: 215, height: 155);
    b.region = PixelSelection.rectangle(const Rect.fromLTWH(0, 0, 215, 155));
    for (final canvas in [false, true]) {
      tip.grainOnCanvas = canvas;
      for (final turn in [0.0, .6]) {
        tip.dynamics!.values['grainTurn'] = turn;
        for (final mode in [1, 11, 27]) {
          tip.smoothGrain = mode != 11;
          tip.grainMode = mode;
          tip.grainScale = mode + 5.75;
          for (final doc in [a, b]) {
            doc
              ..tool = DrawingTool.pen
              ..libraryBrush = tip
              ..color = canvas ? 0xff45ab31 : 0xff3b47a2
              ..size = 98
              ..start(const Offset(3.5, 60.2), .8, .4, 0, colorSeed: mode)
              ..extend(const Offset(142.4, 112.5), .6, .5, .1)
              ..finish();
          }
          expect(pixels(a), pixels(b));
        }
      }
    }
  });

  test('textured stamps match the general path across clipped tiles, undo and replay', () async {
    final tip = await texturedTip();
    expect(tip.shape, 'IMAGE');
    expect(tip.grainType, 'IMAGE');
    for (final size in [16, 96, 512, 1024, 4096, 65536]) {
      Sketch draw(bool reference) {
        final s = Sketch(width: 213, height: 141)
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = size.toDouble()
          ..retainLastStroke = true;
        if (reference)
          s.region = PixelSelection.rectangle(
            const Rect.fromLTWH(0, 0, 213, 141),
          );
        for (final ink in [0xff334471, 0xffce7653]) {
          s.color = ink;
          s.start(const Offset(5, 7), 1, .3, 0, colorSeed: 13);
          s.extend(const Offset(184, 130), .55, .8, .2);
          s.extend(const Offset(40, 25), .8, .4, .5);
          s.finish();
        }
        return s;
      }

      final fast = draw(false), expected = pixels(draw(true));
      expect(expected.any((v) => v != 0), isTrue);
      expect(pixels(fast), expected, reason: '$size px');
      final edit = fast.editLastStroke()!;
      expect(await edit.preview(), true);
      expect(pixels(fast), expected);
      edit.cancel();
      fast.undo();
      fast.redo();
      expect(pixels(fast), expected);
    }
  });
}
