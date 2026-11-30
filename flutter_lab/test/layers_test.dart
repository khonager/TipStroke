import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void dot(Sketch s, int x, int y, int color) {
  s.tool = DrawingTool.pen;
  s.color = color;
  s.start(Offset(x.toDouble(), y.toDouble()), 1, 0, 0);
  s.finish();
}

void main() {
  test(
    'layers composite in order, hide independently, and undo on the right layer',
    () {
      final s = Sketch(width: 512, height: 300);
      const red = 0xffe03030, blue = 0xff345ac0;
      dot(s, 80, 60, red);
      expect(s.addLayer(), isTrue);
      expect(s.read(80, 60), 0);
      dot(s, 80, 60, blue);
      int flattened() => s.compositeTile(0)![60 * Sketch.tileSize + 80];
      expect(flattened(), blue);
      expect(s.setLayerVisible(1, false), isTrue);
      expect(flattened(), red);
      dot(s, 50, 50, red);
      expect(s.read(50, 50), 0);
      s.selectLayer(0);
      s.undo(); // visibility, irrespective of current layer
      expect(flattened(), blue);
      s.undo(); // top layer stroke
      expect(flattened(), red);
      s.undo(); // top layer creation
      expect(s.layerCount, 1);
      s.redo();
      s.redo();
      s.redo();
      final other = Sketch()..load(s.encode());
      expect(other.width, 512);
      expect(other.height, 300);
      expect(other.layerCount, 2);
      expect(other.activeLayer, 1);
      expect(other.isLayerVisible(1), isFalse);
      expect(other.read(80, 60), blue);
      expect(other.compositeTile(0)![60 * Sketch.tileSize + 80], red);
    },
  );

  test(
    'partial-tile crop is undoable and growing cannot reveal discarded pixels',
    () {
      final s = Sketch(width: 590, height: 401);
      for (final x in [50, 159, 200, 522]) {
        dot(s, x, 142, 0xff00c020);
      }
      final before = s.encode();
      expect(s.resizeCanvas(160, 145), isTrue);
      expect(s.read(159, 142), 0xff00c020);
      dot(s, 50, 142, 0xff332211);
      s.undo();
      s.undo();
      expect(s.encode(), before);
      s.redo();
      s.resizeCanvas(590, 401);
      expect(s.read(200, 142), 0);
      expect(s.read(522, 142), 0);
      expect(s.read(159, 147), 0);
    },
  );

  test('8K paper with 64 layers and large selection stays sparse', () {
    final s = Sketch(width: 8192, height: 8192);
    while (s.layerCount < Sketch.maxLayers) {
      expect(s.addLayer(), isTrue);
    }
    expect(s.addLayer(), isFalse);
    expect(s.allocatedTileCount, 0);
    dot(s, 4020, 4460, 0xffa73344);
    s.selection = const Rect.fromLTWH(0, 0, 8100, 8100);
    expect(s.moveSelection(32, 66), isTrue);
    expect(s.read(4052, 4526), 0xffa73344);
    expect(s.read(4020, 4460), 0);
    expect(s.allocatedTileCount, lessThanOrEqualTo(2));
    expect(s.encode().length, lessThan(140000));
    s.undo();
    expect(s.read(4020, 4460), 0xffa73344);
  });

  test(
    'loads original dense sketch and rejects malformed data without altering current work',
    () {
      final original = Uint8List(8 + 48 * Sketch.tilePixels * 4);
      original.setAll(0, [84, 83, 76, 65, 66, 1, 0, 0]);
      ByteData.sublistView(original).setUint32(
        8 + (7 * Sketch.tilePixels + 8) * 4,
        0xff804060,
        Endian.little,
      );
      final s = Sketch()..load(original);
      expect(s.read(136, 128), 0xff804060);
      expect(s.allocatedTileCount, 1);
      final saved = s.encode();
      expect(
        () => s.load(Uint8List.sublistView(saved, 0, saved.length - 1)),
        throwsFormatException,
      );
      expect(s.encode(), saved);
    },
  );
}
