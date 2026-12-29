import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart' show RevealPoint;
import 'package:ink_lab/world/paint_patch.dart';
import 'package:ink_lab/world/world_book.dart';

RevealPoint p(double x, double y, [int time = 0]) => (
  point: Offset(x, y),
  pressure: 1,
  tilt: 0,
  direction: 0,
  micros: time,
  speed: .2,
);

Future<Uint8List> pixels(WorldBook b, Rect world, double zoom) async {
  final pic = await b.view(world, zoom);
  final image = await pic.toImage(
    (world.width * zoom).round(),
    (world.height * zoom).round(),
  );
  try {
    return Uint8List.sublistView(
      (await image.toByteData(format: ImageByteFormat.rawStraightRgba))!,
    );
  } finally {
    pic.dispose();
    image.dispose();
  }
}

final wash = paintPresets().singleWhere((t) => t.id == 'paint-wash-v1');
WorldStroke wet(int color, {double x = 0}) => WorldStroke(
  brush: wash,
  samples: [
    for (int i = 0; i <= 9; i++) p(x - 60 + i * 12, 15 - i * 5, i * 9200),
  ],
  width: 53,
  seed: 137,
  color: color,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('orders native chemistry independently from scalable lines and restores without a backing image', () async {
    final doc = WorldBook();
    addTearDown(doc.dispose);
    expect(gradeOf(null), WorldGrade.scalable);
    expect(gradeOf(wash), WorldGrade.hybrid);
    final user = paintPresets().singleWhere((b) => b.id == wash.id)
      ..opacity = .87
      ..size = 73;
    expect(gradeOf(user), WorldGrade.hybrid);
    user.hardness = .95;
    expect(gradeOf(user), WorldGrade.rasterOnly);
    expect(gradeOf(paintPresets().first), WorldGrade.rasterOnly);
    final a = wet(0xff5181de), b = wet(0xfff87c2c);
    final first = a.bake(backdrop: (x, y) => 0),
        second = b.bake(backdrop: first.pixel);
    final contact1 = doc.wash(a);
    final pen = doc.pen([p(1, -55), p(1, 57)], color: 0xff131313, width: 2);
    final contact2 = doc.wash(b);
    await Future.wait([contact1, pen, contact2]);
    expect(doc.length, 3);
    void checkPixels(bool both) {
      var mismatches = 0;
      for (var y = -80; y < 80; y++)
        for (var x = -128; x < 128; x++) {
          final expected =
              both && second.bounds.contains(Offset(x.toDouble(), y.toDouble()))
              ? second.pixel(x, y)
              : first.pixel(x, y);
          if (doc.nativePixel(x, y) != expected) mismatches++;
        }
      expect(mismatches, 0);
    }

    checkPixels(true);
    const r = Rect.fromLTWH(-128, -128, 256, 256);
    final original = await pixels(doc, r, 1);
    expect(original.any((p) => p != 0), isTrue);
    expect(original[(128 * 256 + 129) * 4], 0x13);
    await doc.undo();
    checkPixels(false);
    expect(await pixels(doc, r, 1), isNot(orderedEquals(original)));
    await doc.redo();
    checkPixels(true);
    expect(await pixels(doc, r, 1), orderedEquals(original));
    final json = doc.checkpoint();
    expect((jsonDecode(json)['recipes'] as List), hasLength(1));
    final other = await WorldBook.restore(json);
    addTearDown(other.dispose);
    expect(other.checkpoint(), json);
    expect(await pixels(other, r, 1), orderedEquals(original));
    expect(await pixels(other, r, 4), orderedEquals(await pixels(doc, r, 4)));
    await doc.undo();
    await doc.pen([p(40, 10)], color: 0xffaa8800, width: 5);
    await doc.redo();
    expect(doc.length, 3);
    checkPixels(false);
  });
  test(
    'far coordinates, local invalidation and bounded zoom tile residency',
    () async {
      final book = WorldBook();
      addTearDown(book.dispose);
      const d = 1073741824.0;
      Future<void> line(double x) =>
          book.pen([p(12 + x, 42), p(74 + x, 43)], color: 0xff82a941, width: 3);
      const r = Rect.fromLTWH(0, 0, 128, 128);
      await line(0);
      final near = await pixels(book, r, 2);
      final count = book.preparedTiles;
      await line(-d);
      expect(await pixels(book, r, 2), orderedEquals(near));
      expect(book.preparedTiles, count);
      expect(await pixels(book, r.translate(-d, 0), 2), orderedEquals(near));
      await book.undo();
      expect(
        (await pixels(book, r.translate(-d, 0), 2)).any((p) => p != 0),
        false,
      );
      await book.redo();
      for (int i = 0; i < 40; i++) {
        final x = i * 512.0;
        await line(x);
        final pic = await book.view(r.translate(x, 0), i.isEven ? 1.41 : 3.5);
        pic.dispose();
        expect(book.cachedTiles, lessThanOrEqualTo(worldTileLimit));
      }
      expect(book.cacheBytes, lessThan(9 << 20));
      expect(book.paintBytes, 0);
      expect(await pixels(book, r.translate(-d, 0), 2), orderedEquals(near));
    },
  );
  test(
    'subpixel strokes resolve at export scale across chunk boundaries',
    () async {
      final doc = WorldBook();
      addTearDown(doc.dispose);
      await doc.pen(
        [p(-40, 2.125), p(45, 2.125)],
        color: 0xff040804,
        width: .25,
      );
      await doc.pen(
        [p(-40, 2.875), p(45, 2.875)],
        color: 0xff040804,
        width: .25,
      );
      const rect = Rect.fromLTWH(-45, -17, 91, 48);
      final small = await pixels(doc, rect, 1);
      final full = await pixels(doc, rect, 8);
      expect(small[((19 * 91) + 25) * 4 + 3], lessThan(250));
      int alpha(int offset) => full[(((19 * 8 + offset) * 728) + 200) * 4 + 3];
      expect(alpha(1), 255);
      expect(alpha(4), 0);
      expect(alpha(7), 255);
      final folder = await Directory.systemTemp.createTemp('world-png');
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/world.png');
      final output = file.openWrite();
      await doc.export(output, rect, 8);
      await output.close();
      final codec = await instantiateImageCodec(await file.readAsBytes());
      final image = (await codec.getNextFrame()).image;
      try {
        expect([image.width, image.height], [728, 384]);
        final decoded = Uint8List.sublistView(
          (await image.toByteData(format: ImageByteFormat.rawStraightRgba))!,
        );
        expect(decoded, orderedEquals(full));
      } finally {
        image.dispose();
        codec.dispose();
      }
    },
  );
}
