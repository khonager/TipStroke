import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final variant in ['linear', 'screen', 'glaze', 'darken', 'wet']) {
    test(
      'exact grain columns and scalar sampling agree for $variant',
      () async {
        final tip = await texturedTip()
          ..spacing = .16
          ..minWidth = .87;
        switch (variant) {
          case 'linear':
          case 'screen':
            tip
              ..aspect = .57
              ..angle = variant == 'screen' ? 1.17 : -.83
              ..linearEmission = true
              ..stampBlend = variant == 'screen'
                  ? LayerBlendMode.screen
                  : LayerBlendMode.add;
            tip.studio.buildUp = true;
            expect(tip.emitsLinearLight, true);
          case 'glaze':
            tip.transfer = 'Uniform glaze';
          case 'darken':
          case 'wet':
            tip
              ..secondary = await roundStamp(26, .75)
              ..independentMask = true
              ..combineMode = 19;
            tip.studio.buildUp = true;
            tip.dynamics!.wetPaint = variant == 'wet';
        }
        for (final canvas in [true, false]) {
          tip
            ..grainOnCanvas = canvas
            ..grainMode = canvas ? 10 : 1;
          tip.dynamics!.values['grainTurn'] = 0;
          final a = Sketch(width: 248, height: 192)..inkMode = InkMode.sliced;
          final ref = Sketch(width: 248, height: 192)
            ..region = PixelSelection.rectangle(
              const Rect.fromLTWH(0, 0, 248, 192),
            );
          int resumed = 0;
          for (final doc in [ref, a]) {
            doc
              ..tool = DrawingTool.pen
              ..libraryBrush = tip
              ..size = 320
              ..retainLastStroke = true;
            bool deadline() => true;
            final limit = doc == a ? deadline : null;
            void drain() {
              while (doc.hasPendingStamps) {
                resumed++;
                doc.resumeStamps(limit);
              }
            }

            for (final c in [0xff22c84b, 0xffaa3062]) {
              doc.color = c;
              doc.start(
                const Offset(36.4, 27.1),
                .91,
                .38,
                .3,
                colorSeed: 39,
                deadline: limit,
              );
              drain();
              doc.extend(
                const Offset(212.4, 158.1),
                .59,
                .45,
                .16,
                deadline: limit,
              );
              drain();
              doc.finish();
            }
          }
          expect(resumed, greaterThan(2));
          final expected = pixels(ref);
          expect(expected.any((v) => v != 0), true);
          expect(pixels(a), expected);
          final edit = a.editLastStroke()!;
          expect(await edit.preview(), true);
          expect(pixels(a), expected);
          edit.cancel();
          a.undo();
          a.redo();
          expect(pixels(a), expected);
        }
      },
    );
  }
}
