import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'large smudge keeps translucent pixels and sparse edges through repeated and varying contact',
    () {
      final doc = Sketch(width: 512, height: 512);
      final tiles = <int, Uint32List>{};
      final stride = doc.width ~/ Sketch.tileSize;
      for (var key = 0; key < stride * stride; key += 2) {
        tiles[key] = Uint32List.fromList(
          List.generate(
            Sketch.tilePixels,
            (i) => (i * 0x83c41be3 + key * 0x02135d72) & 0xffffffff,
          ),
        );
      }
      doc.addImportedTiles(0, tiles);
      doc.tool = DrawingTool.smudge;
      doc.size = 256;
      int digest() {
        var hash = 0;
        for (var y = 0; y < doc.height; y++) {
          for (var x = 0; x < doc.width; x++) {
            hash = ((hash * 16777619) ^ doc.read(x, y)) & 0xffffffff;
          }
        }
        return hash;
      }

      final before = digest();
      var p = const Offset(243.125, 199.75);
      doc.start(p, 1, .4, .7);
      for (int i = 0; i < 30; i++) {
        p += const Offset(7, 0);
        doc.extend(p, 1, .4, .7);
      }
      for (int i = 0; i < 30; i++) {
        p += const Offset(-2.17, 3.11);
        doc.extend(p, .6 + i / 100, .45, -.63);
      }
      doc.finish();
      final after = digest();
      // Recorded using the original per-pixel falloff calculation.
      expect(before, 608960512);
      expect(after, 3505163178);
      doc.undo();
      expect(digest(), before);
      doc.redo();
      expect(digest(), after);
    },
  );
}
