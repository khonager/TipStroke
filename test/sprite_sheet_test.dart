import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sprite_sheet.dart';

const _grid = SpriteGrid(
  cellWidth: 5,
  cellHeight: 4,
  frameWidth: 2,
  frameHeight: 2,
  columns: 2,
  count: 3,
  padding: 2,
);

final _timing = SpriteTiming(
  name: 'Stab ⚔',
  fps: 24,
  mode: PlaybackMode.once,
  exposures: [2, 1, 4],
  repeats: const [(first: 0, last: 1, passes: 3)],
);

List<Uint8List> _cells() => [
  Uint8List.fromList([13, 171, 2, 1, 2, 3, 4, 127, 0, 0, 0, 0, 4, 5, 6, 255]),
  Uint8List(16),
  Uint8List.fromList([5, 6, 7, 128, 2, 3, 4, 200, 1, 2, 3, 255, 0, 0, 0, 0]),
];

Uint8List _png() => encodeSpriteSheet(_grid, _cells(), null);

Sketch _slice(SpriteSheetData data) =>
    importSpriteSheet(data, data.grid!, data.timing!);

Uint8List _zip(String json, {String name = 'sheet.png', bool extra = false}) {
  final archive = Archive()
    ..addFile(ArchiveFile.bytes(name, _png()))
    ..addFile(ArchiveFile.string('timing.json', json));
  if (extra) archive.addFile(ArchiveFile.string('extra', 'unexpected'));
  return ZipEncoder().encodeBytes(archive);
}

Map<String, dynamic> _metadata() {
  final zip = ZipDecoder().decodeBytes(
    encodeSpriteSheet(_grid, _cells(), _timing),
    verify: true,
  );
  return jsonDecode(utf8.decode(zip.findFile('timing.json')!.content))
      as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'cells are centered, not scaled, with transparent gutters and unused slots',
    () {
      expect((_grid.rows, _grid.width, _grid.height), (2, 12, 10));
      expect((_grid.x(0), _grid.y(0)), (1, 1));
      expect((_grid.x(1), _grid.y(1)), (8, 1));
      expect((_grid.x(2), _grid.y(2)), (1, 7));
      final sheet = decodeSpriteSheet(_png());
      expect(sheet.grid, isNull);
      expect(sheet.timing, isNull);
      expect((sheet.width, sheet.height), (12, 10));
      final pixels = img.decodePng(sheet.png)!.toUint8List();
      final expected = Uint8List(12 * 10 * 4);
      for (final (i, x, y) in [(0, 1, 1), (1, 8, 1), (2, 1, 7)]) {
        for (var row = 0; row < 2; row++) {
          expected.setRange(
            ((y + row) * 12 + x) * 4,
            ((y + row) * 12 + x) * 4 + 8,
            _cells()[i],
            row * 8,
          );
        }
      }
      expect(pixels, orderedEquals(expected));
    },
  );

  test(
    'ZIP reuses preview PNG unchanged and exposes row-major holds and repeats',
    () {
      final png = _png();
      final zip = packSpriteSheet(png, _grid, _timing);
      final entries = ZipDecoder().decodeBytes(zip, verify: true);
      expect(entries.files.map((e) => e.name), ['sheet.png', 'timing.json']);
      expect(entries.findFile('sheet.png')!.content, png);
      final meta = jsonDecode(
        utf8.decode(entries.findFile('timing.json')!.content),
      );
      expect(meta['frameCount'], 3);
      expect(meta['name'], _timing.name);
      expect(meta['order'], 'row-major');
      expect(meta['playbackMode'], 'ONCE');
      expect(meta['fps'], 24);
      expect(meta['exposures'], [2, 1, 4]);
      expect(meta['repeats'], [
        {'first': 0, 'last': 1, 'passes': 3},
      ]);
      final decoded = decodeSpriteSheet(zip);
      expect(decoded.png, png);
      expect(decoded.timing!.name, _timing.name);
      expect(decoded.timing!.repeats, _timing.repeats);
      expect((decoded.grid!.frameWidth, decoded.grid!.frameHeight), (2, 2));
    },
  );

  test('compute imports one editable transparent layer and preserves timing through restore', () async {
    final bytes = encodeSpriteSheet(_grid, _cells(), _timing);
    final data = await compute(decodeSpriteSheet, bytes);
    final doc = await compute(_slice, data);
    void check(Sketch s) {
      expect(
        (s.width, s.height, s.layerCount, s.frameCount, s.selectedFrame),
        (2, 2, 1, 3, 0),
      );
      expect(s.isTimelineBackground(0), isFalse);
      expect(s.hasAnimationTimeline, isTrue);
      expect(s.layerPhoto(0), isNull);
      expect(s.backgroundOpacity, 0);
      expect(s.canUndo, isFalse);
      expect(s.canRedo, isFalse);
      expect((s.fps, s.playbackMode), (24, PlaybackMode.once));
      expect(s.totalTicks, 13);
      expect(s.playbackFrames, [0, 1, 0, 1, 0, 1, 2]);
      expect(List.generate(3, s.frameExposure), [2, 1, 4]);
      expect(List.generate(14, s.frameAtPlaybackTick), [
        0,
        0,
        1,
        0,
        0,
        1,
        0,
        0,
        1,
        2,
        2,
        2,
        2,
        2,
      ]);
      expect(s.read(0, 0), 0x010dab02);
      expect(s.read(1, 0), 0x7f020304);
      expect(s.read(1, 1), 0xff040506);
      s.selectFrame(1);
      expect(s.read(0, 0), 0);
      // Transparent white paper retains hidden RGB in display composites.
      expect(s.compositePixel(0, 0) >>> 24, 0);
      expect(s.compositePixel(0, 0, includeBackground: false), 0);
      s.selectFrame(2);
      expect(s.read(0, 0), 0x80050607);
      expect(s.read(0, 1), 0xff010203);
      s.selectFrame(0);
    }

    check(doc);
    check(Sketch()..restoreFromDisk(doc.snapshotForDisk()));
    doc.selectFrame(1);
    doc
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 4
      ..color = 0xff112233;
    doc.start(const Offset(1, 1), 1, 0, 0);
    doc.finish();
    expect(doc.read(0, 0), isNot(0));
    doc.undo();
    expect(doc.read(0, 0), 0);
    doc.redo();
    expect(doc.read(0, 0), isNot(0));
    doc.selectFrame(0);
    expect(doc.read(0, 0), 0x010dab02);
  });

  test(
    'bare PNG accepts a partially occupied final row and exact tile boundaries',
    () {
      const g = SpriteGrid(
        cellWidth: 129,
        cellHeight: 130,
        columns: 2,
        count: 3,
      );
      final image = img.Image(width: 258, height: 260, numChannels: 4)
        ..setPixelRgba(128, 129, 255, 128, 9, 253)
        ..setPixelRgba(129, 0, 3, 2, 1, 7)
        ..setPixelRgba(0, 130, 22, 5, 3, 177)
        ..setPixelRgba(129, 130, 255, 0, 0, 255);
      final raw = decodeSpriteSheet(img.encodePng(image));
      final doc = importSpriteSheet(raw, g, _timing);
      expect(doc.read(128, 129), 0xfdff8009);
      doc.selectFrame(1);
      expect(doc.read(0, 0), 0x07030201);
      doc.selectFrame(2);
      expect(doc.read(0, 0), 0xb1160503);
      expect(doc.frameCount, 3);
      const wrong = SpriteGrid(
        cellWidth: 128,
        cellHeight: 130,
        columns: 2,
        count: 3,
      );
      expect(
        () => importSpriteSheet(raw, wrong, _timing),
        throwsFormatException,
      );
      expect(
        () => packSpriteSheet(raw.png, wrong, _timing),
        throwsFormatException,
      );
    },
  );

  test(
    'one-cell timeline, RGB input, all playback modes, timing snapshots',
    () {
      const grid = SpriteGrid(
        cellWidth: 1,
        cellHeight: 1,
        columns: 1,
        count: 1,
      );
      final raw = img.encodePng(
        img.Image(width: 1, height: 1)..setPixelRgb(0, 0, 2, 5, 9),
      );
      for (final mode in PlaybackMode.values) {
        final ticks = [1];
        final timing = SpriteTiming(
          name: '',
          fps: 12,
          mode: mode,
          exposures: ticks,
        );
        ticks[0] = 0;
        final sheet = decodeSpriteSheet(packSpriteSheet(raw, grid, timing));
        final doc = _slice(sheet);
        expect(doc.playbackMode, mode);
        expect(doc.hasAnimationTimeline, isTrue);
        expect(doc.frameExposure(0), 1);
        expect(doc.read(0, 0), 0xff020509);
      }
    },
  );

  test(
    'indexed PNG palette and transparency are converted to straight paint',
    () {
      const g = SpriteGrid(cellWidth: 1, cellHeight: 1, columns: 2, count: 2);
      final palette = img.PaletteUint8(2, 4)
        ..setRgba(0, 23, 44, 55, 0)
        ..setRgba(1, 12, 0, 200, 1);
      final image = img.Image(width: 2, height: 1, palette: palette)
        ..setPixelIndex(1, 0, 1);
      final sheet = decodeSpriteSheet(img.encodePng(image));
      final timing = SpriteTiming(
        name: '',
        fps: 12,
        mode: PlaybackMode.once,
        exposures: [1, 1],
      );
      final doc = importSpriteSheet(sheet, g, timing);
      expect(doc.read(0, 0), 0);
      doc.selectFrame(1);
      expect(doc.read(0, 0), 0x010c00c8);
    },
  );

  test(
    'invalid grid rejected before multiplication, allocation or cropping',
    () {
      for (final grid in const [
        SpriteGrid(cellWidth: 0, cellHeight: 1, columns: 1, count: 1),
        SpriteGrid(cellWidth: 1, cellHeight: -1, columns: 1, count: 1),
        SpriteGrid(cellWidth: 1, cellHeight: 1, columns: 0, count: 1),
        SpriteGrid(cellWidth: 1, cellHeight: 1, columns: 1, count: 0),
        SpriteGrid(cellWidth: 1, cellHeight: 1, columns: 1, count: 10001),
        SpriteGrid(cellWidth: 1, cellHeight: 1, columns: 1, count: 513),
        SpriteGrid(
          cellWidth: 1,
          cellHeight: 1,
          columns: 1,
          count: 2,
          padding: -1,
        ),
        SpriteGrid(
          cellWidth: 1,
          cellHeight: 1,
          columns: 1,
          count: 1,
          frameWidth: 2,
        ),
        SpriteGrid(
          cellWidth: 2,
          cellHeight: 2,
          columns: 1,
          count: 1,
          frameHeight: 0,
        ),
        SpriteGrid(cellWidth: 4096, cellHeight: 1025, columns: 1, count: 1),
        SpriteGrid(cellWidth: 8193, cellHeight: 1, columns: 1, count: 1),
        SpriteGrid(
          cellWidth: 1,
          cellHeight: 1,
          columns: 0x7fffffffffffffff,
          count: 1,
        ),
      ]) {
        expect(grid.validate, throwsFormatException);
      }
      expect(
        () => encodeSpriteSheet(_grid, _cells()..removeLast(), null),
        throwsFormatException,
      );
      expect(
        () => encodeSpriteSheet(_grid, _cells()..[2] = Uint8List(8), null),
        throwsFormatException,
      );
    },
  );

  test(
    'rejects oversized, truncated, damaged or animated PNG before import',
    () {
      final png = _png();
      final badSize = Uint8List.fromList(png);
      final header = ByteData.sublistView(badSize);
      header.setUint32(16, 8193);
      header.setUint32(29, getCrc32(Uint8List.sublistView(badSize, 12, 29)));
      final chunk = Uint8List(20)..setAll(4, ascii.encode('acTL'));
      final anim = ByteData.sublistView(chunk);
      anim.setUint32(0, 8);
      anim.setUint32(8, 2);
      anim.setUint32(16, getCrc32(Uint8List.sublistView(chunk, 4, 16)));
      for (final bytes in [
        Uint8List(0),
        Uint8List(spriteSheetByteLimit + 1),
        badSize,
        png.sublist(0, png.length - 4),
        Uint8List.fromList(png)..[38] ^= 1,
        Uint8List.fromList([...png.take(33), ...chunk, ...png.skip(33)]),
      ]) {
        expect(() => decodeSpriteSheet(bytes), throwsFormatException);
      }
    },
  );

  test(
    'ZIP rejects traversal, extra members, damaged CRC and forged local header',
    () {
      final json = jsonEncode(_metadata());
      expect(decodeSpriteSheet(_zip(json)).timing!.fps, 24);
      // Mutate a stored byte, not a deflate padding bit.
      final zip = packSpriteSheet(_png(), _grid, _timing);
      final payload =
          30 +
          'sheet.png'.length +
          ByteData.sublistView(zip).getUint16(28, Endian.little);
      final cases = {
        'traversal': _zip(json, name: '../sheet.png'),
        'extra member': _zip(json, extra: true),
        'oversize metadata': _zip(' ' * 65537),
        'truncated ZIP': zip.sublist(0, zip.length - 10),
        'local filename mismatch': Uint8List.fromList(zip)..[30] ^= 1,
        'CRC mismatch': Uint8List.fromList(zip)..[payload] ^= 17,
        'encryption': Uint8List.fromList(zip)..[6] |= 1,
      };
      for (final entry in cases.entries) {
        expect(
          () => decodeSpriteSheet(entry.value),
          throwsFormatException,
          reason: entry.key,
        );
      }
    },
  );

  test(
    'ZIP rejects inconsistent layout, playback metadata and repeat spans',
    () {
      final valid = _metadata();
      for (final change in <Map<String, Object>>[
        {'version': 2},
        {'order': 'column-major'},
        {'rows': 1},
        {'cellWidth': 4},
        {'frameCount': 2},
        {'padding': 0},
        {'frameHeight': 5},
        {'columns': 1.0},
        {'playbackMode': 'unknown'},
        {'fps': 0},
        {'fps': 61},
        {
          'exposures': [1, 1],
        },
        {
          'exposures': [1, 0, 1],
        },
        {
          'exposures': [1, 601, 1],
        },
        {
          'exposures': [1, 1.5, 1],
        },
        {
          'repeats': [
            {'first': 0, 'last': 3, 'passes': 2},
          ],
        },
        {
          'repeats': [
            {'first': 0, 'last': 1, 'passes': 100},
          ],
        },
        {
          'repeats': [
            {'first': 0, 'last': 0, 'passes': 2},
          ],
        },
        {
          'repeats': [
            {'first': 0, 'last': 1, 'passes': 2},
            {'first': 1, 'last': 2, 'passes': 2},
          ],
        },
      ]) {
        expect(
          () => decodeSpriteSheet(_zip(jsonEncode({...valid, ...change}))),
          throwsFormatException,
          reason: change.toString(),
        );
      }
      final bad = SpriteTiming(
        name: 'x',
        mode: PlaybackMode.loop,
        fps: 12,
        exposures: [1, 1],
      );
      expect(
        () => encodeSpriteSheet(_grid, _cells(), bad),
        throwsFormatException,
      );
      final data = decodeSpriteSheet(_zip(jsonEncode(valid)));
      const altered = SpriteGrid(
        cellWidth: 5,
        cellHeight: 4,
        columns: 2,
        count: 3,
        padding: 2,
      );
      expect(
        () => importSpriteSheet(data, altered, _timing),
        throwsFormatException,
      );
    },
  );
}
