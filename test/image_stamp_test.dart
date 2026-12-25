import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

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
