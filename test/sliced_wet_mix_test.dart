import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';

import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'first Viewport Hard Mix contact matches eager paint through row breaks',
    () async {
      final tip = paintPresets().first
        ..hardness = 1
        ..minWidth = 1
        ..aspect = .78
        ..angle = .47
        ..spacing = .095
        ..independentMask = true
        ..combineMode = 20
        ..secondary = await roundStamp(18, .06);
      tip.secondary!.dynamics!.values.addAll({
        'scatter': .13,
        'opacityJitter': .23,
      });
      tip.secondary!.opacity = .24;

      final ref = Sketch(width: 400, height: 264);
      final doc = Sketch(width: 400, height: 264)..inkMode = InkMode.viewport;
      final stages = [pixels(ref)];
      int pauses = 0;
      for (final (size, color) in [
        (136.0, 0xff1254a4),
        (512.0, 0xffe6341f),
        (294.0, 0xb34a1966),
        (65536.0, 0xff019372),
      ]) {
        if (size == 512) {
          tip
            ..grainType = 'IMAGE'
            ..smoothGrain = false
            ..maskWidth = 2
            ..maskHeight = 2
            ..mask = Uint8List.fromList([153, 181, 204, 255])
            ..grainDepth = .83;
          tip.dynamics!.values['grainBrightness'] = .5;
        }
        if (size == 294) tip.smoothGrain = true;
        if (size == 65536) tip.grainType = 'NONE';
        final encoded = encodeBrushFile([tip]);
        for (final s in [ref, doc]) {
          final LibraryBrush brush = decodeBrushFile(encoded).brushes.single;
          s
            ..tool = DrawingTool.pen
            ..libraryBrush = brush
            ..size = size
            ..tipOpacity = .83
            ..color = color;
          final deadline = s == doc ? () => true : null;
          void drain() {
            while (s.hasPendingStamps) {
              pauses++;
              if (pauses <= 3) {
                s.resumeStamps(deadline);
              } else {
                s.catchUpInk(() => s.resumeStamps(deadline));
              }
            }
          }

          s.start(
            const Offset(-5, 128),
            .76,
            .1,
            .2,
            colorSeed: 212,
            deadline: deadline,
          );
          drain();
          for (final (i, x) in [87.0, 274.0, 402.0, 63.0].indexed) {
            // A once-neutral grain may become visible during the same contact.
            if (size == 512 && i == 2) {
              brush.dynamics!.values['grainBrightness'] = .1;
            }
            if (size == 512 && i == 3) {
              brush.dynamics!.values['grainBrightness'] = .5;
              brush.mask = Uint8List.fromList([0, 181, 204, 255]);
            }
            s.strokeSpeed = 112 + 27.0 * i;
            s.extend(
              Offset(x, 56.0 + i * 45),
              .4 + .16 * i,
              .3,
              .1,
              deadline: deadline,
            );
            drain();
          }
          expect(s.finish(), isTrue);
        }
        stages.add(pixels(ref));
        expect(pixels(doc), stages.last);
      }
      expect(pauses, greaterThan(4));
      for (final stage in stages.reversed.skip(1)) {
        doc.undo();
        expect(pixels(doc), stage);
      }
      for (final stage in stages.skip(1)) {
        doc.redo();
        expect(pixels(doc), stage);
      }
    },
  );
}
