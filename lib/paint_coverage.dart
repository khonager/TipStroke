import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'sketch.dart' show Sketch;

/// The last coat on mixed paint, attached to its copy-on-write tile version.
/// Same-colour pixels on transparency already carry their own coverage.
class PaintCoverage {
  static const side = 16, columns = Sketch.tileSize ~/ side, area = side * side;
  static const _count = columns * columns;
  static const _size = 1 + area * 8;
  static const byteLimit = _count * _size + 1024;
  static String pngKey(int x, int y) => 'TipStroke.coverage.1.$x.$y';

  static Expando<PaintCoverage>? _tiles;
  static bool get hasData => _tiles != null;
  static PaintCoverage? lookup(Object tile) => _tiles?[tile];
  void attach(Object tile) =>
      (_tiles ??= Expando<PaintCoverage>())[tile] = this;

  PaintCoverage(PaintCoverage? prior)
    : _blocks =
          prior?.blocks.toList(growable: false) ??
          List<Uint32List?>.filled(_count, null),
      packed = null;

  // Keep dormant cels compressed. Only touching a mixed pixel needs the blocks.
  PaintCoverage.read(Uint8List bytes) : _blocks = null, packed = bytes {
    _unpack(bytes, validateOnly: true);
  }

  final Uint8List? packed;
  List<Uint32List?>? _blocks;
  List<Uint32List?> get blocks => _blocks ??= _unpack(packed!);

  void put(int block, int offset, Uint32List? prior, int base, int ink) {
    var values = blocks[block];
    if (values == null || identical(values, prior)) {
      blocks[block] = values = prior == null
          ? Uint32List(area * 2)
          : Uint32List.fromList(prior);
    }
    values[offset] = base;
    values[offset + area] = ink;
  }

  // Group channels in byte planes so flat colours and repeating pressure
  // values compress well. Discard entries superseded by erasing or repainting.
  Uint8List encode(Uint32List pixels) {
    final raw = BytesBuilder(copy: false);
    for (int b = 0; b < _count; b++) {
      final values = blocks[b];
      if (values == null) continue;
      final data = Uint8List(_size)..[0] = b;
      final origin = b ~/ columns * side * Sketch.tileSize + b % columns * side;
      bool used = false;
      for (int p = 0; p < area; p++) {
        final ink = values[p + area];
        if (ink == 0 || ink >>> 24 == 255) continue;
        final base = values[p];
        final pixel = pixels[origin + p ~/ side * Sketch.tileSize + p % side];
        final expected = Sketch.blend(base, ink, 1);
        // Alpha lock and Paint inside retain the original alpha.
        if (pixel == 0 ||
            (pixel & 0xffffff) != (expected & 0xffffff) ||
            (pixel & 0xffffff) == (ink & 0xffffff)) {
          continue;
        }
        used = true;
        for (int shift = 0; shift < 4; shift++) {
          data[1 + shift * area + p] = base >>> (shift * 8);
          data[1 + (shift + 4) * area + p] = ink >>> (shift * 8);
        }
      }
      if (used) raw.add(data);
    }
    return raw.isEmpty
        ? Uint8List(0)
        : Uint8List.fromList(zlib.encode(raw.takeBytes()));
  }

  static List<Uint32List?> _unpack(
    Uint8List bytes, {
    bool validateOnly = false,
  }) {
    if (bytes.isEmpty || bytes.length > byteLimit)
      throw const FormatException('Invalid paint coverage size');
    final output = _BoundedPaint();
    try {
      zlib.decoder.startChunkedConversion(output)
        ..add(bytes)
        ..close();
    } on Exception {
      throw const FormatException('Invalid compressed paint coverage');
    }
    final raw = output.buffer.takeBytes();
    if (raw.isEmpty || raw.length % _size != 0)
      throw const FormatException('Invalid paint coverage blocks');
    final result = List<Uint32List?>.filled(_count, null);
    int last = -1;
    for (int i = 0; i < raw.length; i += _size) {
      final b = raw[i];
      if (b <= last || b >= _count)
        throw const FormatException('Invalid paint block index');
      last = b;
      if (validateOnly) continue;
      final values = Uint32List(area * 2);
      for (int plane = 0; plane < 8; plane++) {
        final shift = (plane % 4) * 8;
        final start = plane < 4 ? 0 : area;
        for (int p = 0; p < area; p++) {
          values[start + p] |= raw[i + 1 + plane * area + p] << shift;
        }
      }
      result[b] = values;
    }
    return result;
  }

  static Map<String, String>? serialized(Map<int, Uint32List> pixels) {
    if (!hasData) return null;
    final entries = <String, String>{};
    for (final e in pixels.entries) {
      final mask = lookup(e.value);
      if (mask == null) continue;
      final data = mask.encode(e.value);
      if (data.isNotEmpty) entries[e.key.toString()] = base64Encode(data);
    }
    return entries.isEmpty ? null : entries;
  }

  static Map<int, PaintCoverage> parse(
    Object? entries,
    Map<int, Uint32List> tiles,
  ) {
    if (entries == null) return {};
    if (entries is! Map || entries.length > tiles.length) {
      throw const FormatException('Invalid paint coverage map');
    }
    final result = <int, PaintCoverage>{};
    for (final e in entries.entries) {
      final k = int.tryParse(e.key.toString()), value = e.value;
      if (k == null ||
          !tiles.containsKey(k) ||
          result.containsKey(k) ||
          value is! String ||
          value.length > ((byteLimit + 2) ~/ 3) * 4) {
        throw const FormatException('Invalid paint coverage tile');
      }
      result[k] = PaintCoverage.read(base64Decode(value));
    }
    return result;
  }
}

class _BoundedPaint implements Sink<List<int>> {
  final buffer = BytesBuilder(copy: false);
  @override
  void add(List<int> data) {
    if (buffer.length + data.length >
        PaintCoverage._count * PaintCoverage._size) {
      throw const FormatException('Oversized paint coverage');
    }
    buffer.add(data);
  }

  @override
  void close() {}
}
