import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;

import 'sketch.dart';

/// Limits on this in-memory interchange, independent of the editor's canvas.
/// Small frames also cost a whole paint tile per cel, even at just 1 × 1 px.
const int spriteSheetByteLimit = 24 * 1024 * 1024;
const _pixelLimit = 4 * 1024 * 1024;
const _tileLimit = 512; // 32 MiB of editable ARGB paint.
const _metadataLimit = 64 * 1024;

void _checkSize(int width, int height) {
  if (width < 1 ||
      height < 1 ||
      width > Sketch.maxDimension ||
      height > Sketch.maxDimension ||
      width * height > _pixelLimit) {
    throw const FormatException(
      'Use a sheet up to 4,194,304 pixels and 8,192 pixels per side.',
    );
  }
}

/// Cells are row-major, with transparent gutters only *between* cells.
/// When a cell is larger than the original frame, odd spare pixels go to
/// the right and bottom. Positions refer to the frame, not the cell boundary.
final class SpriteGrid {
  const SpriteGrid({
    required this.cellWidth,
    required this.cellHeight,
    required this.columns,
    required this.count,
    this.padding = 0,
    int? frameWidth,
    int? frameHeight,
  }) : frameWidth = frameWidth ?? cellWidth,
       frameHeight = frameHeight ?? cellHeight;

  final int cellWidth, cellHeight, columns, count, padding;
  final int frameWidth, frameHeight;

  int get rows => (count + columns - 1) ~/ columns;
  int get width => columns * cellWidth + (columns - 1) * padding;
  int get height => rows * cellHeight + (rows - 1) * padding;
  int x(int i) =>
      i % columns * (cellWidth + padding) + (cellWidth - frameWidth) ~/ 2;
  int y(int i) =>
      i ~/ columns * (cellHeight + padding) + (cellHeight - frameHeight) ~/ 2;

  void validate() {
    // Check inputs before computing dimensions or multiplying untrusted ints.
    if (count < 1 ||
        count > 10000 ||
        columns < 1 ||
        columns > Sketch.maxDimension ||
        cellWidth < 1 ||
        cellWidth > Sketch.maxDimension ||
        cellHeight < 1 ||
        cellHeight > Sketch.maxDimension ||
        padding < 0 ||
        padding > Sketch.maxDimension) {
      throw const FormatException(
        'Invalid sprite grid, padding or frame count.',
      );
    }
    if (frameWidth < 1 ||
        frameHeight < 1 ||
        frameWidth > cellWidth ||
        frameHeight > cellHeight) {
      throw const FormatException('Each cell must fit the entire frame.');
    }
    _checkSize(width, height);
    int tiles(int n) => (n + Sketch.tileSize - 1) ~/ Sketch.tileSize;
    if (tiles(frameWidth) * tiles(frameHeight) * count > _tileLimit) {
      throw const FormatException(
        'This sheet needs too much editable paint memory. Split it into shorter clips.',
      );
    }
  }

  Map<String, int> get _geometry => {
    'columns': columns,
    'rows': rows,
    'frameCount': count,
    'padding': padding,
    'cellWidth': cellWidth,
    'cellHeight': cellHeight,
    'frameWidth': frameWidth,
    'frameHeight': frameHeight,
  };
}

typedef SpriteRepeat = ({int first, int last, int passes});

final class SpriteTiming {
  SpriteTiming({
    required this.name,
    required this.fps,
    required this.mode,
    required List<int> exposures,
    List<SpriteRepeat> repeats = const [],
  }) : exposures = List.unmodifiable(exposures),
       repeats = List.unmodifiable(repeats);

  final String name;
  final int fps;
  final PlaybackMode mode;
  final List<int> exposures;

  /// Inclusive zero-based ranges in forward cel order, before playback.
  final List<SpriteRepeat> repeats;

  void _validate(int count) {
    if (name.length > 256 || name.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw const FormatException('Invalid clip name.');
    }
    if (fps < 1 ||
        fps > 60 ||
        exposures.length != count ||
        exposures.any((ticks) => ticks < 1 || ticks > 600)) {
      throw const FormatException(
        'Use 1–60 fps and one hold of 1–600 ticks per frame.',
      );
    }
    var previous = -1;
    for (final r in repeats) {
      if (r.first <= previous ||
          r.last <= r.first ||
          r.last >= count ||
          r.passes < 2 ||
          r.passes > 99) {
        throw const FormatException(
          'Invalid or overlapping sprite repeat ranges.',
        );
      }
      previous = r.last;
    }
  }

  Map<String, Object> _metadata(SpriteGrid grid) => {
    'format': 'TipStrokeSpriteSheet',
    'version': 1,
    if (name.isNotEmpty) 'name': name,
    'order': 'row-major',
    ...grid._geometry,
    'fps': fps,
    'playbackMode': switch (mode) {
      PlaybackMode.once => 'ONCE',
      PlaybackMode.loop => 'LOOP',
      PlaybackMode.pingPong => 'PING_PONG',
    },
    'exposures': exposures,
    if (repeats.isNotEmpty)
      'repeats': [
        for (final r in repeats)
          {'first': r.first, 'last': r.last, 'passes': r.passes},
      ],
  };
}

final class SpriteSheetData {
  const SpriteSheetData._(
    this.png,
    this.width,
    this.height,
    this.grid,
    this.timing,
  );
  final Uint8List png;
  final int width, height;
  final SpriteGrid? grid;
  final SpriteTiming? timing;
}

/// Each input is one straight, tightly packed RGBA frame. Timeline holds
/// never duplicate PNG cells, including on the return leg of ping-pong.
Uint8List encodeSpriteSheet(
  SpriteGrid grid,
  List<Uint8List> frames,
  SpriteTiming? timing,
) {
  grid.validate();
  timing?._validate(grid.count);
  final stride = grid.frameWidth * 4;
  if (frames.length != grid.count ||
      frames.any((pixels) => pixels.length != stride * grid.frameHeight)) {
    throw const FormatException('Frame count or RGBA dimensions do not match.');
  }
  final sheet = img.Image(
    width: grid.width,
    height: grid.height,
    numChannels: 4,
  );
  final bytes = sheet.toUint8List();
  for (var i = 0; i < grid.count; i++) {
    var offset = (grid.y(i) * grid.width + grid.x(i)) * 4;
    for (var y = 0; y < grid.frameHeight; y++, offset += grid.width * 4) {
      bytes.setRange(offset, offset + stride, frames[i], y * stride);
    }
  }
  final png = img.encodePng(sheet);
  return timing == null ? png : packSpriteSheet(png, grid, timing);
}

/// Wrap an already rendered preview without decoding and re-encoding its pixels.
Uint8List packSpriteSheet(Uint8List png, SpriteGrid grid, SpriteTiming timing) {
  grid.validate();
  timing._validate(grid.count);
  if (_inspectPng(png) != (grid.width, grid.height)) {
    throw const FormatException('The PNG size does not match the grid.');
  }
  final zip = Archive()
    ..addFile(
      ArchiveFile.bytes('sheet.png', png)..compression = CompressionType.none,
    )
    ..addFile(
      ArchiveFile.string('timing.json', jsonEncode(timing._metadata(grid))),
    );
  final result = ZipEncoder().encodeBytes(zip);
  if (result.length > spriteSheetByteLimit) {
    throw const FormatException('The sprite ZIP exceeds 24 MiB.');
  }
  return result;
}

// Read the IHDR before permitting pixel allocation. Check chunk boundaries,
// checksums and IEND before preview. Pixel decoding stays in the import
// worker until the user confirms the layout.
(int, int) _inspectPng(Uint8List bytes) {
  const invalid = FormatException(
    'Expected a complete, single PNG sprite sheet.',
  );
  if (bytes.length > spriteSheetByteLimit || bytes.length < 45) throw invalid;
  final d = ByteData.sublistView(bytes);
  if (d.getUint64(0) != 0x89504e470d0a1a0a ||
      d.getUint32(8) != 13 ||
      d.getUint32(12) != 0x49484452) {
    throw invalid;
  }
  final w = d.getUint32(16), h = d.getUint32(20);
  _checkSize(w, h);
  final depth = bytes[24];
  final validDepth = switch (bytes[25]) {
    0 => const [1, 2, 4, 8, 16].contains(depth), // grayscale
    3 => const [1, 2, 4, 8].contains(depth), // palette
    2 || 4 || 6 => depth == 8 || depth == 16,
    _ => false,
  };
  if (!validDepth || bytes[26] != 0 || bytes[27] != 0 || bytes[28] > 1) {
    throw invalid;
  }
  var hasPixels = false, chunks = 0, otherBytes = 0;
  for (var p = 8; p + 12 <= bytes.length;) {
    final length = d.getUint32(p), type = d.getUint32(p + 4);
    final end = p + 8 + length;
    if (++chunks > 32768 ||
        end + 4 > bytes.length ||
        getCrc32(Uint8List.sublistView(bytes, p + 4, end)) !=
            d.getUint32(end)) {
      throw invalid;
    }
    switch (type) {
      case 0x49484452: // IHDR
        if (p != 8) throw invalid;
      case 0x49444154: // IDAT
        if (length > 0) hasPixels = true;
      case 0x49454e44: // IEND
        if (!hasPixels || length != 0 || end + 4 != bytes.length) throw invalid;
        return (w, h);
      case 0x6163544c: // acTL
      case 0x6663544c: // fcTL
      case 0x66644154: // fdAT
        throw invalid;
      default:
        otherBytes += length;
        if (otherBytes > 1024 * 1024) {
          throw const FormatException('PNG ancillary data exceeds 1 MiB.');
        }
    }
    p = end + 4;
  }
  throw invalid;
}

// Header iteration keeps duplicate names visible. Accept only our two regular,
// contiguous members. No extraction, path normalization or nested archives.
Map<String, Uint8List> _readZip(Uint8List bytes) {
  const invalid = FormatException(
    'Expected only sheet.png and timing.json in the ZIP.',
  );
  final index = ZipDirectory();
  final entries = index
      .headers(InputMemoryStream(bytes), files: false, verify: true)
      .take(3)
      .toList();
  if (entries.length != 2 ||
      index.totalCentralDirectoryEntries != 2 ||
      index.totalCentralDirectoryEntriesOnThisDisk != 2 ||
      index.numberOfThisDisk != 0 ||
      index.diskWithTheStartOfTheCentralDirectory != 0 ||
      index.filePosition + 22 != bytes.length ||
      index.centralDirectoryOffset + index.centralDirectorySize !=
          index.filePosition) {
    throw invalid;
  }
  entries.sort((a, b) => a.localHeaderOffset.compareTo(b.localHeaderOffset));
  final d = ByteData.sublistView(bytes);
  int u16(int p) => d.getUint16(p, Endian.little);
  int u32(int p) => d.getUint32(p, Endian.little);
  final files = <String, Uint8List>{};
  var cursor = 0;
  for (final e in entries) {
    final name = e.filename;
    final limit = switch (name) {
      'sheet.png' => spriteSheetByteLimit,
      'timing.json' => _metadataLimit,
      _ => throw invalid,
    };
    final p = e.localHeaderOffset;
    final type = (e.externalFileAttributes >>> 16) & 0xf000;
    if (files.containsKey(name) ||
        p != cursor ||
        p + 30 > index.centralDirectoryOffset ||
        type != 0 && type != 0x8000 ||
        e.externalFileAttributes & 0x10 != 0 ||
        e.diskNumberStart != 0 ||
        e.generalPurposeBitFlag & ~0x806 != 0 ||
        e.compressionMethod != 0 && e.compressionMethod != 8 ||
        e.uncompressedSize < 1 ||
        e.uncompressedSize > limit ||
        e.compressedSize < 1 ||
        u32(p) != ZipFile.zipSignature ||
        u16(p + 6) != e.generalPurposeBitFlag ||
        u16(p + 8) != e.compressionMethod ||
        u32(p + 14) != e.crc32 ||
        u32(p + 18) != e.compressedSize ||
        u32(p + 22) != e.uncompressedSize ||
        u16(p + 26) != name.length) {
      throw invalid;
    }
    final start = p + 30 + name.length + u16(p + 28);
    cursor = start + e.compressedSize;
    if (cursor > index.centralDirectoryOffset ||
        ascii.decoder.convert(bytes, p + 30, p + 30 + name.length) != name) {
      throw invalid;
    }
    final packed = Uint8List.sublistView(bytes, start, cursor);
    final content = e.compressionMethod == 0
        ? packed
        : const ZLibDecoder().decodeBytes(
            packed,
            raw: true,
            verify: true,
            maxOutputSize: e.uncompressedSize,
          );
    if (content.length != e.uncompressedSize || getCrc32(content) != e.crc32) {
      throw const FormatException('Damaged sprite ZIP.');
    }
    files[name] = content;
  }
  if (cursor != index.centralDirectoryOffset) throw invalid;
  return files;
}

(SpriteGrid, SpriteTiming) _readTiming(Uint8List bytes) {
  const invalid = FormatException('Invalid sprite layout or timing metadata.');
  final metadata = jsonDecode(utf8.decode(bytes));
  if (metadata is! Map<String, dynamic> ||
      metadata['format'] != 'TipStrokeSpriteSheet' ||
      metadata['version'] is! int ||
      metadata['version'] != 1 ||
      metadata['order'] != 'row-major') {
    throw invalid;
  }
  int number(String key) => switch (metadata[key]) {
    final int n => n,
    _ => throw invalid,
  };
  final grid = SpriteGrid(
    cellWidth: number('cellWidth'),
    cellHeight: number('cellHeight'),
    frameWidth: number('frameWidth'),
    frameHeight: number('frameHeight'),
    columns: number('columns'),
    count: number('frameCount'),
    padding: number('padding'),
  )..validate();
  final name = metadata['name'] ?? '';
  final ticks = metadata['exposures'];
  final ranges = metadata['repeats'] ?? const [];
  if (number('rows') != grid.rows ||
      name is! String ||
      ticks is! List ||
      ticks.length != grid.count ||
      ticks.any((v) => v is! int) ||
      ranges is! List ||
      ranges.length > grid.count ~/ 2) {
    throw invalid;
  }
  final timing = SpriteTiming(
    name: name,
    fps: number('fps'),
    mode: switch (metadata['playbackMode']) {
      'LOOP' => PlaybackMode.loop,
      'ONCE' => PlaybackMode.once,
      'PING_PONG' => PlaybackMode.pingPong,
      _ => throw invalid,
    },
    exposures: ticks.cast<int>(),
    repeats: [
      for (final r in ranges)
        switch (r) {
          {'first': int first, 'last': int last, 'passes': int passes} => (
            first: first,
            last: last,
            passes: passes,
          ),
          _ => throw invalid,
        },
    ],
  ).._validate(grid.count);
  return (grid, timing);
}

SpriteSheetData decodeSpriteSheet(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > spriteSheetByteLimit) {
    throw const FormatException(
      'Choose a nonempty sprite PNG or ZIP up to 24 MiB.',
    );
  }
  var png = bytes;
  SpriteGrid? grid;
  SpriteTiming? timing;
  if (bytes.length >= 4 &&
      ByteData.sublistView(bytes).getUint32(0, Endian.little) ==
          ZipFile.zipSignature) {
    try {
      final files = _readZip(bytes);
      (grid, timing) = _readTiming(files['timing.json']!);
      png = files['sheet.png']!;
    } on RangeError {
      throw const FormatException('Truncated sprite ZIP.');
    }
  }
  final (width, height) = _inspectPng(png);
  if (grid != null && (grid.width != width || grid.height != height)) {
    throw const FormatException('The PNG size does not match timing.json.');
  }
  return SpriteSheetData._(
    png.asUnmodifiableView(),
    width,
    height,
    grid,
    timing,
  );
}

ByteData _pixels(SpriteSheetData data) {
  try {
    final image = img.PngDecoder(maxPixels: _pixelLimit)
        .decode(data.png, frame: 0);
    if (image == null ||
        image.width != data.width ||
        image.height != data.height) {
      throw const FormatException('Invalid PNG pixels.');
    }
    final rgba =
        image.format == img.Format.uint8 &&
            !image.hasPalette &&
            image.numChannels == 4
        ? image
        : image.convert(format: img.Format.uint8, numChannels: 4);
    return ByteData.sublistView(rgba.toUint8List());
  } on img.ImageException {
    throw const FormatException('Could not decode the PNG sprite sheet.');
  }
}

/// Create editable paint, not image planes. Convert straight RGBA to native
/// ARGB directly, preserving edge pigment even for very low nonzero alpha.
Sketch importSpriteSheet(
  SpriteSheetData data,
  SpriteGrid grid,
  SpriteTiming timing,
) {
  grid.validate();
  timing._validate(grid.count);
  if (grid.width != data.width || grid.height != data.height) {
    throw const FormatException(
      'The grid must exactly fit the sheet, including its last row.',
    );
  }
  if (data.grid case final original?) {
    final layout = grid._geometry;
    if (original._geometry.entries.any((e) => layout[e.key] != e.value)) {
      throw const FormatException('Use the cell layout from timing.json.');
    }
  }
  final pixels = _pixels(data);
  String id(int index) => 'sprite-${index + 1}';
  final sketch = Sketch(width: grid.frameWidth, height: grid.frameHeight)
    ..setBackground(0xffffffff, 0)
    ..configureImportedTimeline(
      [
        for (var i = 0; i < grid.count; i++)
          (id: id(i), exposure: timing.exposures[i]),
      ],
      fps: timing.fps,
      mode: timing.mode,
      selected: 0,
      repeats: [
        for (final r in timing.repeats)
          {'first': id(r.first), 'last': id(r.last), 'passes': r.passes},
      ],
    );
  const side = Sketch.tileSize;
  for (var i = 0; i < grid.count; i++) {
    sketch.selectFrame(i);
    final tiles = <int, Uint32List>{};
    final origin = grid.y(i) * data.width + grid.x(i);
    for (var y = 0; y < grid.frameHeight; y++) {
      var offset = 4 * (origin + y * data.width);
      final row = (y ~/ side) * sketch.columns;
      for (var x = 0; x < grid.frameWidth; x++, offset += 4) {
        final rgba = pixels.getUint32(offset);
        if (rgba & 255 == 0) continue;
        final tile = tiles[row + x ~/ side] ??= Uint32List(Sketch.tilePixels);
        tile[y % side * side + x % side] = (rgba >>> 8) | ((rgba & 255) << 24);
      }
    }
    sketch.addImportedTiles(0, tiles);
  }
  return sketch
    ..selectFrame(0)
    ..resetHistory();
}
