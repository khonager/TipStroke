import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/procreate_archive.dart';
import 'package:ink_lab/procreate_audit.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/sketch.dart';

// Five 24 px round dabs, each exactly three periods farther along the stripe.
Sketch _draw(LibraryBrush brush) {
  final paper = Sketch(width: 128, height: 32)
    ..retainLastStroke = true
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..size = 24
    ..color = 0xffff0000;
  paper.start(const Offset(16, 16), 1, 0, 0, colorSeed: 17);
  paper.extend(const Offset(112, 16), 1, 0, 0);
  paper.finish();
  return paper;
}

List<int> _darkStripe(LibraryBrush brush) {
  final paper = _draw(brush);
  return [for (var i = 0; i < 5; i++) paper.read(17 + 24 * i, 16) >>> 24];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'only explicit Texturized imports discard moving depth controls',
    () async {
      final bytes = File('test/fixtures/procreate/DepthModes.brushset')
          .readAsBytesSync();
      final imported = await convertProcreate('DepthModes.brushset', bytes);
      final tips = {for (final b in imported.pack.brushes) b.name: b};
      void checkDepth(LibraryBrush b, bool active) {
        expect(b.dynamics!.value('grainVariation'), active ? 1 : 0);
        expect(b.dynamics!.value('grainFloor'), active ? .2 : 0);
        expect(b.grainDepth, .8);
        expect(b.grainScale, 8);
      }

      final fixed = tips['Texturized']!, moving = tips['Moving']!;
      expect(fixed.grainOnCanvas, isTrue);
      expect(moving.grainOnCanvas, isFalse);
      checkDepth(fixed, false);
      checkDepth(moving, true);
      checkDepth(tips['Pair']!, true);
      checkDepth(tips['Pair']!.secondary!, false);
      for (final name in ['Absent', 'Unknown', 'Invalid']) {
        checkDepth(tips[name]!, true);
        expect(tips[name]!.grainOnCanvas, name != 'Unknown');
      }
      for (final r in readProcreateArchive(bytes)) {
        for (final part in r.parts) {
          final rules = auditBrush(part, secondary: part != r);
          final mode = part.settings['textureApplication'];
          if (mode == '1' || mode == 7) {
            expect(rules['textureApplication']!.status, 'unverified');
          }
          for (final key in ['grainDepthJitter', 'grainDepthMinimum']) {
            expect(
              rules[key]!.status,
              part.settings['textureApplication'] == 1
                  ? 'inactive'
                  : 'estimate',
            );
          }
        }
      }

      final stable = _darkStripe(fixed), varied = _darkStripe(moving);
      expect(stable, List.filled(5, 51));
      expect(varied, [100, 83, 78, 180, 158]);
      final copy = decodeBrushFile(encodeBrushFile([fixed, moving])).brushes;
      checkDepth(copy.first, false);
      checkDepth(copy.last, true);
      expect(_darkStripe(copy.first), stable);
      expect(_darkStripe(copy.last), varied);

      // Explicit edits on canvas grain and earlier saved settings stay valid.
      fixed.dynamics!.values.addAll({'grainVariation': 1, 'grainFloor': .2});
      final edited = decodeBrushFile(encodeBrushFile([fixed])).brushes.single;
      checkDepth(edited, true);
      expect(_darkStripe(edited), varied);
      fixed.reset();
      expect(_darkStripe(fixed), stable);
    },
  );

  test('saved grain packages retain pixels, replay, undo and export', () async {
    // Frozen native exports of the synthetic DepthModes set on e515fa1.
    final bytes = Uint8List.fromList(
      gzip.decode(
        File('test/fixtures/procreate/DepthModes-e515fa1.json.gz')
            .readAsBytesSync(),
      ),
    );
    final saved = decodeBrushFile(bytes).brushes;
    expect(saved, hasLength(6));
    expect(encodeBrushFile(saved), bytes);
    const canvas =
        '40d2d5028b74317cd4c3b8ed0fce5ca45d94c1e92a82e5e70e933e3f8f17698f';
    const path =
        'a447a36c7ed67d221e5f6b740084ee0103a9d300ca04b9e5cbb938aecdea96db';
    const pair =
        '1c25f1d53068b07276b103df95ae29a715b3b251f95f473f44b3bf4267ad6b53';
    for (final b in saved) {
      final paper = _draw(b);
      Uint8List pixels() => Uint8List.fromList([
        for (var y = 0; y < paper.height; y++)
          for (var x = 0; x < paper.width; x++)
            for (final shift in const [24, 16, 8, 0])
              (paper.read(x, y) >>> shift) & 255,
      ]);
      final before = pixels();
      expect(
        sha256.convert(before).toString(),
        b.secondary != null
            ? pair
            : b.grainOnCanvas
            ? canvas
            : path,
        reason: b.name,
      );
      final edit = paper.editLastStroke()!;
      expect(await edit.preview(), isTrue);
      expect(pixels(), before);
      edit.cancel();
      paper.undo();
      expect(pixels(), everyElement(0));
      paper.redo();
      expect(pixels(), before);
    }
    expect(encodeBrushFile(saved), bytes);
  });
}
