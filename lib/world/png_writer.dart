import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

const worldPngRowBudget = 4 << 20;

int worldBandRows(int width, int limit) =>
    math.min(limit, math.max(1, worldPngRowBudget ~/ (width * 4)));

/// Stream a world region as an 8-bit, straight RGBA PNG. [rgba] provides
/// consecutive top-down bands, at most [rowsPerBand] rows each, without
/// padding. It may reuse its buffer on the next call. When a single row
/// exceeds the 4 MiB band budget, [rowSlice] supplies one horizontal
/// fragment at a time and [rgba] is never called.
///
/// [out] is flushed but remains caller-owned. On failure the destination
/// may contain an incomplete PNG. Only publish a staged file after success.
Future<void> writeWorldPng(
  IOSink out, {
  required int width,
  required int height,
  required Future<Uint8List> Function(int y, int rowCount) rgba,
  Future<Uint8List> Function(int x, int y, int columns)? rowSlice,
  int rowsPerBand = 32,
}) async {
  // PNG reserves the high bit of each dimension.
  RangeError.checkValueInInterval(width, 1, 0x7fffffff, 'width');
  RangeError.checkValueInInterval(height, 1, 0x7fffffff, 'height');
  if (rowsPerBand < 1) {
    throw RangeError.range(rowsPerBand, 1, null, 'rowsPerBand');
  }

  final stride = width * 4;
  const budget = worldPngRowBudget;
  if (stride > budget && rowSlice == null) {
    throw ArgumentError('A horizontal row reader is required for this width.');
  }
  final band = worldBandRows(width, rowsPerBand);
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  out.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  _chunk(out, 'IHDR', header.buffer.asUint8List());
  await out.flush();

  // All IDAT chunks form a single zlib stream, even across band boundaries.
  final chunks = _ImageData(out);
  final compressor = zlib.encoder.startChunkedConversion(chunks);
  try {
    for (var y = 0; y < height; y += band) {
      if (stride > budget) {
        compressor.add(const [0]);
        const step = budget ~/ 4;
        for (int x = 0; x < width; x += step) {
          final n = math.min(step, width - x);
          final slice = await rowSlice!(x, y, n);
          if (slice.length != n * 4) {
            throw ArgumentError('Short RGBA row fragment at ($x, $y).');
          }
          compressor.add(slice);
          await out.flush();
        }
        continue;
      }
      final count = math.min(band, height - y);
      final pixels = await rgba(y, count);
      if (pixels.length != count * stride) {
        throw ArgumentError(
          'Expected ${count * stride} RGBA bytes at row $y, got ${pixels.length}.',
        );
      }
      for (var offset = 0; offset < pixels.length; offset += stride) {
        compressor.add(const [0]); // PNG filter None. No scanline copy.
        compressor.addSlice(pixels, offset, offset + stride, false);
      }
      // Prevent a slow file or share destination buffering the whole image.
      await out.flush();
    }
  } catch (_) {
    chunks.discard = true;
    rethrow;
  } finally {
    compressor.close();
  }
  _chunk(out, 'IEND', const []);
  await out.flush();
}

void _chunk(IOSink out, String type, List<int> data) {
  // A file IOSink schedules one asynchronous write per add. Pack the type,
  // payload and CRC together so each zlib block requires only one write.
  final end = 8 + data.length;
  final bytes = Uint8List(end + 4)
    ..setRange(4, 8, type.codeUnits)
    ..setRange(8, end, data);
  ByteData.sublistView(bytes)
    ..setUint32(0, data.length)
    ..setUint32(end, getCrc32(Uint8List.sublistView(bytes, 4, end)));
  out.add(bytes);
}

final class _ImageData implements Sink<List<int>> {
  _ImageData(this.out);
  final IOSink out;
  bool discard = false;

  @override
  void add(List<int> data) {
    if (!discard) _chunk(out, 'IDAT', data);
  }

  @override
  void close() {} // The caller owns the destination, not the compressor.
}
