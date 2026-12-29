import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/vector_art.dart';
import 'package:ink_lab/vector_editor.dart' show renderVector;
import 'package:ink_lab/vector_source.dart';

const _drawing =
    '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="5 -10 96 48">
<rect x="5" y="-10" width="26" height="32" fill="#0080ae"/>
<path d="M22.5 4 C46.5 42 64 -7 101 26" fill="none" stroke="#e23" stroke-width="1.5"/>
</svg>''';

int _pixel(Map<int, Uint32List> tiles, int w, int x, int y) {
  const s = Sketch.tileSize;
  final key = y ~/ s * ((w + s - 1) ~/ s) + x ~/ s;
  return tiles[key]?[y % s * s + x % s] ?? 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'canvas fit, shape bounds and read preserve immutable cubic geometry',
    () {
      final source = VectorSource.importSvg(_drawing, const Size(192, 160));
      final edit = source.frame();
      expect(edit.size, const Size(192, 160));
      expect(edit.marks.first.points.first, const Offset(0, 32));
      expect(edit.marks.last.commands, ['M', 'C']);
      expect(edit.marks.last.width, 3);
      expect(source.bounds.right, 193.5);
      expect(source.metadata, isNot(contains('<image')));
      final copy = VectorSource.fromFrame(edit);
      edit.marks.last.points.clear();
      edit.marks.clear();
      expect(source.frame().marks.last.points, hasLength(4));
      expect(copy.frame().marks.last.points, hasLength(4));
      expect(
        VectorSource.read(source.metadata)!.frame().svg(),
        source.metadata,
      );
      expect(VectorSource.read(null), isNull);
    },
  );

  test(
    'fractional points and cubic controls survive mirror, turn and save',
    () {
      const size = Size(512, 640);
      final p = VectorMark(stroke: const Color(0xffef0000), width: 2.35)
        ..moveTo(.3, 1.01)
        ..cubicTo(35.013, 85.012, 1e-8, 70, 99.91879, 20);
      final source = VectorSource.fromFrame(VectorFrame(size, [p]));
      expect(source.frame().marks.single.points, p.points);
      Offset turn(Offset pos) =>
          Offset(512 - pos.dy * 1.25, 640 - pos.dx * 1.25);
      final next = source.transformed(turn, 1.25, const Size(640, 512));
      final reopened = VectorSource.read(next.metadata)!;
      expect(reopened.size, const Size(640, 512));
      expect(reopened.frame().marks.single.points, p.points.map(turn).toList());
      expect(reopened.frame().marks.single.width, 2.35 * 1.25);
      expect(reopened.frame().svg(), next.metadata);
      expect(source.size, size);
    },
  );

  test(
    'tiles match the SVG renderer at document resolution, including edge alpha',
    () async {
      const w = 288, h = 144;
      final source = VectorSource.importSvg(_drawing, const Size(288, 144));
      final tiles = await source.rasterize(maxTiles: 6);
      final expected = await renderVector(
        source.frame(),
        w,
        ImageByteFormat.rawStraightRgba,
      );
      var differences = 0, antialiased = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final rgba = expected.getUint32(4 * (y * w + x));
          final argb = (rgba >>> 8) | ((rgba & 255) << 24);
          final actual = _pixel(tiles, w, x, y);
          if (actual != argb) differences++;
          if (actual >>> 24 > 0 && actual >>> 24 < 255) antialiased++;
        }
      }
      expect(differences, 0);
      expect(antialiased, greaterThan(20));
      expect(_pixel(tiles, w, 3, 3), 0xff0080ae);
      expect(_pixel(tiles, w, 3, 123), 0);
    },
  );

  test('proof joins both strip axes and leaves edge padding clear', () async {
    const width = 1033, height = 523;
    final image = VectorSource.importSvg(
      '<svg viewBox="0 0 1033 523"><rect width="1033" height="523" fill="#482"/></svg>',
      const Size(1033, 523),
    );
    final tiles = await image.rasterize(maxTiles: 45);
    expect(tiles.length, 45);
    for (final x in [0, 127, 128, 1022, 1023, 1024, 1025, width - 1]) {
      for (final y in [0, 127, 128, 510, 511, 512, 513, height - 1]) {
        expect(_pixel(tiles, width, x, y), 0xff448822);
      }
    }
    expect(_pixel(tiles, width, width, height - 1), 0);
    expect(_pixel(tiles, width, width - 1, height), 0);
  });

  test(
    '8K sparse budgeting counts occupied tiles and keeps off-page shapes',
    () async {
      const size = Size.square(8192);
      final source = VectorSource.importSvg(
        '<svg viewBox="0 0 8192 8192"><rect width="8" height="8"/>'
        '<rect x="8182" y="8182" width="8" height="8"/></svg>',
        size,
      );
      await expectLater(source.rasterize(maxTiles: 1), throwsFormatException);
      final proof = await source.rasterize(maxTiles: 2);
      expect(proof.keys, unorderedEquals([0, 4095]));
      const offset = Offset(8192, 0);
      final moved = source.transformed((p) => p + offset, 1, size);
      expect(await moved.rasterize(maxTiles: 0), isEmpty);
      final back = VectorSource.read(moved.metadata)!
          .transformed((p) => p - offset, 1, size);
      expect((await back.rasterize(maxTiles: 2)), proof);
    },
  );

  test('unsupported inputs never become an editable partial layer', () {
    const size = Size.square(256);
    for (final svg in [
      '<svg/>',
      '<svg><path d="M1"/></svg>',
      '<svg><image href="file:///unsupported"/></svg>',
      '<!DOCTYPE svg><svg/>',
      '<svg><script/></svg>',
      '<svg><rect width="9" height="9" onload="bad()"/></svg>',
      '<svg><rect width="9" height="9" class="invisible"/></svg>',
      '<svg><rect width="9" height="9" style="fill:red"/></svg>',
      '<svg><rect width="9" height="9" transform="rotate(15)"/></svg>',
      '<svg><rect width="9" height="9" opacity=".2"/></svg>',
      '<svg><rect width="9" height="9" display="none"/></svg>',
      '<svg><g fill="url(#x)"><rect width="9" height="9"/></g></svg>',
      '<svg><svg viewBox="0 0 30 30"><circle r="3"/></svg></svg>',
    ]) {
      expect(
        () => VectorSource.importSvg(svg, size),
        throwsFormatException,
        reason: svg,
      );
    }
    expect(() => VectorSource.read(1), throwsFormatException);
    expect(() => VectorSource.read(_drawing), throwsFormatException);
    expect(
      () => VectorSource.importSvg(_drawing, Size.zero),
      throwsFormatException,
    );
    final alpha = VectorFrame.parse(_drawing, fit: size);
    alpha.marks.first.fill = const Color(0x80003344);
    final translucent = VectorSource.fromFrame(alpha);
    expect(
      VectorSource.read(translucent.metadata)!
          .frame()
          .marks
          .first
          .fill!
          .toARGB32(),
      0x80003344,
    );
    expect(
      VectorSource.importSvg(
        translucent.metadata,
        size,
      ).frame().marks.first.fill!.toARGB32(),
      0x80003344,
    );
    expect(
      () => VectorSource.importSvg(
        '<svg><path d="M0 0L4 5" fill-opacity="1.1"/></svg>',
        size,
      ),
      throwsFormatException,
    );
  });
}
