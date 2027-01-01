import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/drawing_palette.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('tab uses the visible canvas, independent of palette slots', () async {
    final doc = Sketch(width: 4, height: 1);
    final tile = Uint32List(Sketch.tilePixels);
    tile.setAll(0, [0xffff0000, 0xff000000, 0xffffffff, 0]);
    doc.addImportedTiles(0, {0: tile});
    for (final count in [0, 1, 3, 5, maxAverageColors]) {
      int? tint;
      final colors = drawingPalette(doc,count,onMean:(v)=>tint=v);
      expect(tint,0xffbf8080);
      expect(colors,drawingPalette(doc,count));
      tint=null;
      await backgroundDrawingPalette(doc,count,
        originalImageColors:true,cancelled:()=>false,onMean:(v)=>tint=v);
      expect(tint,0xffbf8080);
    }
    int mean(){
      int? sample;
      drawingPalette(doc,5,onMean:(v)=>sample=v);
      return sample!;
    }
    doc.setBackground(0xffffffff,0);
    expect(mean(),0xffa06060);
    doc.undo();
    expect(mean(),0xffbf8080);
    doc.redo();
    expect(mean(),0xffa06060);
    await backgroundDrawingPalette(doc,5,originalImageColors:false,
      cancelled:()=>true,onMean:(_)=>fail('stale tint published'));
  });
}
