import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

// TrueType tables are big endian and aligned to four bytes.
class _Buffer {
  final bytes = BytesBuilder();
  void u16(int v) {
    bytes.addByte(v >> 8);
    bytes.addByte(v);
  }

  void u32(int v) {
    u16(v >> 16);
    u16(v);
  }

  void words(Iterable<int> values) => values.forEach(u16);
  void pad() {
    while (bytes.length % 4 != 0) {
      bytes.addByte(0);
    }
  }

  Uint8List take() => bytes.takeBytes();
}

int _sum(Uint8List data) {
  final words = ByteData.sublistView(data);
  int result = 0;
  for (int i = 0; i < data.length; i += 4) {
    result = (result + words.getUint32(i)) & 0xffffffff;
  }
  return result;
}

typedef _Point = (int, int);

/// Follow the boundary of ink pixels clockwise, keeping holes in the opposite
/// direction. Only corner points are needed for a straight segment.
List<List<_Point>> _trace(Uint8List png) {
  final image = img.decodePng(png);
  if (image == null || image.width != 240 || image.height != 240) {
    throw const FormatException('Expected a 240 × 240 character drawing.');
  }
  bool ink(int x, int y) =>
      x >= 0 && x < 240 && y >= 0 && y < 240 && image.getPixel(x, y).a >= 64;
  const stride = 241;
  final edges = <int, List<int>>{};
  void edge(int a, int b) => (edges[a] ??= []).add(b);
  for (int y = 0; y < 240; y++) {
    for (int x = 0; x < 240; x++) {
      if (!ink(x, y)) continue;
      final p = y * stride + x;
      if (!ink(x, y - 1)) edge(p, p + 1);
      if (!ink(x + 1, y)) edge(p + 1, p + 1 + stride);
      if (!ink(x, y + 1)) edge(p + 1 + stride, p + stride);
      if (!ink(x - 1, y)) edge(p + stride, p);
    }
  }
  final contours = <List<_Point>>[];
  int count = 0;
  while (edges.isNotEmpty) {
    final start = edges.keys.first;
    var current = start, delta = 0;
    final path = <_Point>[];
    do {
      final choices = edges[current]!;
      final next = choices.removeLast();
      if (choices.isEmpty) edges.remove(current);
      if (next - current != delta)
        path.add(((current % stride) * 4, (192 - current ~/ stride) * 4));
      delta = next - current;
      current = next;
    } while (current != start);
    count += path.length;
    if (count > 24000 || contours.length >= 4096)
      throw const FormatException(
        'Too many edges in a character. Simplify the drawing.',
      );
    contours.add(path);
  }
  if (contours.isEmpty)
    throw const FormatException('Draw the character with darker ink.');
  return contours;
}

Uint8List _cmap(List<int> codes) {
  // Format 4 for BMP-only readers, format 12 for all Unicode scalars.
  final bmp = codes.where((v) => v < 65535).toList();
  final n = bmp.length + 1, p = n.bitLength - 1;
  final len = 16 + n * 8;
  final t = _Buffer()
    ..words([0, 2, 3, 1])
    ..u32(20)
    ..words([3, 10])
    ..u32(20 + len)
    ..words([4, len, 0, n * 2, 2 << p, p, n * 2 - (2 << p)])
    ..words([...bmp, 65535, 0, ...bmp, 65535])
    ..words([
      for (int i = 0; i < bmp.length; i++) i + 1 - bmp[i],
      1,
      ...List.filled(n, 0),
    ])
    ..words([12, 0])
    ..u32(16 + 12 * codes.length)
    ..u32(0)
    ..u32(codes.length);
  for (final (i, cp) in codes.indexed) {
    t
      ..u32(cp)
      ..u32(cp)
      ..u32(i + 1);
  }
  return t.take();
}

Uint8List _names(String family) {
  var ps = family.replaceAll(RegExp('[^a-zA-Z0-9]'), '');
  if (ps.isEmpty) ps = 'TipStrokeHand';
  final names = {
    1: family,
    2: 'Regular',
    3: 'TipStroke $family Regular',
    4: '$family Regular',
    5: 'Version 1.0',
    6: '$ps-Regular',
  };
  final out = _Buffer()..words([0, names.length, 6 + names.length * 12]);
  final data = _Buffer();
  for (final entry in names.entries) {
    out.words([
      3,
      1,
      0x409,
      entry.key,
      entry.value.length * 2,
      data.bytes.length,
    ]);
    data.words(entry.value.codeUnits);
  }
  out.bytes.add(data.take());
  return out.take();
}

/// Build a standalone, monochrome TrueType font from the artist's own masks.
/// The glyph origin is at 80% of the square, leaving room for descenders.
Uint8List buildHandwritingFont((String, Map<int, Uint8List>) input) {
  final (family, drawings) = input;
  if (family.trim().isEmpty ||
      family.length > 48 ||
      drawings.isEmpty ||
      drawings.length > 2048) {
    throw const FormatException(
      'Give your font a name and draw 1–2048 characters.',
    );
  }
  if (drawings.keys.any(
    (c) => c <= 32 || c > 0x10ffff || c >= 0xd800 && c <= 0xdfff,
  )) {
    throw const FormatException('Invalid character.');
  }
  final codes = [32, ...drawings.keys]..sort();
  final glyf = _Buffer(), loca = _Buffer(), hmtx = _Buffer();
  int maxPoints = 0, maxContours = 0, maxWidth = 0;
  // Glyph 0 is .notdef and glyph 1 is the built-in word space.
  loca
    ..u32(0)
    ..u32(0);
  hmtx.words([500, 0, 320, 0]);
  for (final code in codes.skip(1)) {
    final paths = _trace(drawings[code]!);
    final points = paths.expand((p) => p).toList();
    maxPoints = math.max(maxPoints, points.length);
    maxContours = math.max(maxContours, paths.length);
    final xs = points.map((p) => p.$1), ys = points.map((p) => p.$2);
    final left = xs.reduce(math.min), width = xs.reduce(math.max) - left;
    maxWidth = math.max(maxWidth, width);
    loca.u32(glyf.bytes.length);
    hmtx.words([width + 80, 40]);
    glyf.words([
      paths.length,
      40,
      ys.reduce(math.min),
      40 + width,
      ys.reduce(math.max),
    ]);
    int end = -1;
    for (final path in paths) {
      end += path.length;
      glyf.u16(end);
    }
    glyf.u16(0);
    glyf.bytes.add(Uint8List(points.length)..fillRange(0, points.length, 1));
    for (final axis in [xs.map((x) => x - left + 40), ys]) {
      int old = 0;
      for (final v in axis) {
        glyf.u16(v - old);
        old = v;
      }
    }
    glyf.pad();
    if (glyf.bytes.length > 16 * 1024 * 1024)
      throw const FormatException('Font is too large. Simplify the drawings.');
  }
  loca.u32(glyf.bytes.length);
  final numGlyphs = codes.length + 1;
  final os = _Buffer()
    ..words([4, 560, 400, 5, 0, 650, 600, 0, 75, 650, 600, 0, 320, 50, 300, 0])
    ..bytes.add(Uint8List(10))
    ..u32(1)
    ..u32(codes.last > 65535 ? 1 << 25 : 0)
    ..u32(0)
    ..u32(0)
    ..bytes.add('TIPS'.codeUnits)
    ..words([64, 32, math.min(65535, codes.last), 800, -200, 0, 800, 200])
    ..u32(1)
    ..u32(0)
    ..words([500, 700, 0, 32, 1]);
  final tables = <String, Uint8List>{
    'OS/2': os.take(),
    'cmap': _cmap(codes),
    'glyf': glyf.take(),
    'head':
        (_Buffer()
              ..u32(65536)
              ..u32(65536)
              ..u32(0)
              ..u32(0x5f0f3cf5)
              ..words([3, 1000])
              ..u32(0)
              ..u32(3800000000)
              ..u32(0)
              ..u32(3800000000)
              ..words([40, -192, maxWidth + 40, 768, 0, 8, 2, 1, 0]))
            .take(),
    'hhea':
        (_Buffer()
              ..u32(65536)
              ..words([
                800,
                -200,
                0,
                math.max(500, maxWidth + 80),
                0,
                40,
                maxWidth + 40,
                1,
                0,
                0,
                0,
                0,
                0,
                0,
                0,
                numGlyphs,
              ]))
            .take(),
    'hmtx': hmtx.take(),
    'loca': loca.take(),
    'maxp':
        (_Buffer()
              ..u32(65536)
              ..words([
                numGlyphs,
                maxPoints,
                maxContours,
                0,
                0,
                1,
                0,
                0,
                0,
                0,
                0,
                0,
                0,
                0,
              ]))
            .take(),
    'name': _names(family),
    'post':
        (_Buffer()
              ..u32(3 << 16)
              ..u32(0)
              ..words([-100, 50])
              ..bytes.add(Uint8List(20)))
            .take(),
  };
  final directory = _Buffer()
    ..u32(65536)
    ..words([10, 128, 3, 32]);
  final content = _Buffer();
  int head = 0;
  for (final entry in tables.entries) {
    final offset = 172 + content.bytes.length;
    if (entry.key == 'head') head = offset;
    final padded =
        (_Buffer()
              ..bytes.add(entry.value)
              ..pad())
            .take();
    directory
      ..bytes.add(entry.key.codeUnits)
      ..u32(_sum(padded))
      ..u32(offset)
      ..u32(entry.value.length);
    content.bytes.add(padded);
  }
  directory.bytes.add(content.take());
  final result = directory.take();
  ByteData.sublistView(result).setUint32(head + 8, 0xb1b0afba - _sum(result));
  return result;
}
