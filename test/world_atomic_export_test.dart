import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/world/png_writer.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/world_export_file.dart';

import 'world_export_test.dart' show strokes;
import 'world_logo_fixture.dart' show addLogo, logoId;

const area = Rect.fromLTWH(-18, -24, 224, 222);

Future<WorldBook> scene() async {
  final book = WorldBook();
  addTearDown(book.dispose);
  await addLogo(book);
  for (final stroke in strokes) {
    await book.wash(stroke);
  }
  return book;
}

Future<Uint8List> direct(
  WorldBook doc,
  Directory location,
  WorldExportMode mode,
) async {
  final output = File.fromUri(location.uri.resolve('reference.png'));
  final sink = output.openWrite();
  try {
    if (mode == WorldExportMode.keepPigment) {
      await doc.export(sink, area, 4);
    } else {
      await doc.exportProof(sink, area, 4);
    }
  } finally {
    await sink.close();
  }
  return output.readAsBytes();
}

File? staged(Directory directory) {
  for (final f in directory.listSync(recursive: true, followLinks: false)) {
    if (f is File && f.path.endsWith('.part')) return f;
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory location;
  setUp(() async {
    location = await Directory.systemTemp.createTemp('world export é ');
  });
  tearDown(() async => location.delete(recursive: true));

  test(
    'both 4x exports survive restart with the same visible source and geometry',
    () async {
      final source = await scene();
      final stored = await WorldBook.open(location, tileCapacity: 2);
      try {
        await addLogo(stored);
        for (final stroke in strokes) {
          await stored.wash(stroke);
        }
      } finally {
        await stored.close();
      }
      final original = File.fromUri(location.uri.resolve('region.png'));
      await original.writeAsString('existing png');
      // Simulate a process killed while writing. The next run never reuses an
      // incomplete output or deletes other files found in its parent directory.
      final oldFolder = await location.createTemp('world-');
      final orphan = File.fromUri(oldFolder.uri.resolve('.region.part'));
      await orphan.writeAsString('previous partial data');
      final reopened = await WorldBook.open(location, tileCapacity: 2);
      addTearDown(reopened.close);
      final before = reopened.generation;
      final results = <Uint8List>[];
      for (final mode in WorldExportMode.values) {
        final expected = await direct(source, location, mode);
        final file = await reopened.exportRegion(location, area, 4, mode: mode);
        expect(file.parent.parent.path, location.path);
        expect(file.parent.listSync().single.path, file.path);
        expect(await file.length(), greaterThan(256));
        final bytes = await file.readAsBytes();
        expect(listEquals(bytes, expected), isTrue);
        final codec = await instantiateImageCodec(bytes);
        final frame = (await codec.getNextFrame()).image;
        expect((frame.width, frame.height), (896, 888));
        codec.dispose();
        frame.dispose();
        results.add(bytes);
      }
      expect(listEquals(results.first, results.last), isFalse);
      expect(await original.readAsString(), 'existing png');
      expect(await orphan.readAsString(), 'previous partial data');
      expect(reopened.generation, before);
      expect(reopened.sampleCachePeak, lessThanOrEqualTo(2));
      expect(
        (await reopened.readLogo(logoId))!.metadata,
        source.logo(logoId)!.metadata,
      );
      expect(await reopened.readPixel(123, 132), source.nativePixel(123, 132));
    },
  );

  for (final mode in WorldExportMode.values) {
    test(
      'cancellation while rendering never publishes a partial file ($mode)',
      () async {
        final source = await Directory.systemTemp.createTemp('region-source-');
        addTearDown(() => source.delete(recursive: true));
        final doc = await WorldBook.open(source, tileCapacity: 2);
        addTearDown(doc.close);
        for (final s in strokes) {
          await doc.wash(s);
        }
        final before = doc.generation;
        final pigment = await doc.readPixel(123, 132);
        expect(pigment >>> 24, greaterThan(0));
        final abort = StateError('stop');
        await expectLater(
          doc.exportRegion(
            location,
            area,
            4,
            mode: mode,
            check: () {
              final part = staged(location);
              if (part != null && part.lengthSync() >= 33) throw abort;
            },
          ),
          throwsA(same(abort)),
        );
        expect(location.listSync(), isEmpty);
        expect(doc.generation, before);
        await doc.close();
        final again = await WorldBook.open(source, tileCapacity: 2);
        addTearDown(again.close);
        expect(again.generation, before);
        expect(await again.readPixel(123, 132), pigment);
      },
    );

    test('a new edit during $mode cannot publish a mixed revision', () async {
      final doc = await scene();
      Future<void>? editing;
      await expectLater(
        doc.exportRegion(
          location,
          area,
          4,
          mode: mode,
          check: () {
            if (staged(location) != null) editing ??= doc.undo();
          },
        ),
        throwsStateError,
      );
      expect(editing, isNotNull);
      await editing;
      expect(doc.length, 2);
      expect(location.listSync(), isEmpty);
    });
  }

  test(
    'a newly occupied destination is left alone and never truncated',
    () async {
      final doc = WorldBook();
      addTearDown(doc.dispose);
      File? existing;
      await expectLater(
        doc.exportRegion(
          location,
          area,
          1,
          check: () {
            final part = staged(location);
            if (part != null && existing == null) {
              existing = File.fromUri(part.parent.uri.resolve('region.png'));
              existing!.writeAsStringSync('unrelated data');
            }
          },
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(existing!.readAsStringSync(), 'unrelated data');
      expect(staged(location), isNull);
    },
  );

  test('damaged or short staged PNG cannot pass the re-open check', () async {
    final doc = WorldBook();
    addTearDown(doc.dispose);
    for (final truncate in [false, true]) {
      var damaged = false;
      await expectLater(
        doc.exportRegion(
          location,
          area,
          1,
          check: () {
            final part = staged(location);
            if (damaged || part == null || part.lengthSync() < 58) return;
            final bytes = part.readAsBytesSync();
            if (String.fromCharCodes(
                  bytes,
                  bytes.length - 8,
                  bytes.length - 4,
                ) !=
                'IEND')
              return;
            if (truncate) {
              part.writeAsBytesSync(bytes.sublist(0, bytes.length - 3));
            } else {
              bytes[41] ^= 1;
              part.writeAsBytesSync(bytes);
            }
            damaged = true;
          },
        ),
        throwsFormatException,
      );
      expect(damaged, isTrue);
      expect(location.listSync(), isEmpty);
    }
  });

  test(
    'invalid PNG dimensions and failed preflight leave no published file',
    () async {
      final doc = await scene();
      await expectLater(
        doc.exportRegion(location, area, 1 << 31),
        throwsRangeError,
      );
      await expectLater(
        doc.exportRegion(location, Rect.zero, 4),
        throwsArgumentError,
      );
      await expectLater(
        doc.exportRegion(
          location,
          area,
          128,
          mode: WorldExportMode.recomputeWatercolor,
        ),
        throwsUnsupportedError,
      );
      expect(location.listSync(), isEmpty);
    },
  );

  test(
    'wider than one band uses fragments and one filter byte per row',
    () async {
      final file = File.fromUri(location.uri.resolve('very-wide.png'));
      final out = file.openWrite();
      const step = 1 << 20, width = step + 17;
      final parts = <(int, int, int)>[];
      try {
        await writeWorldPng(
          out,
          width: width,
          height: 2,
          rgba: (_, _) => fail('an entire row was allocated'),
          rowSlice: (x, y, n) async {
            expect(n * 4, lessThanOrEqualTo(4 << 20));
            parts.add((x, y, n));
            return Uint8List(n * 4)
              ..fillRange(0, n * 4, (x == 0 ? 1 : 2) + y * 2);
          },
        );
      } finally {
        await out.close();
      }
      expect(parts, [(0, 0, step), (step, 0, 17), (0, 1, step), (step, 1, 17)]);
      final png = await file.readAsBytes();
      final bytes = ByteData.sublistView(png);
      final chunks = BytesBuilder(copy: false);
      for (int i = 8; i < png.length;) {
        final n = bytes.getUint32(i);
        if (bytes.getUint32(i + 4) == 0x49444154) {
          chunks.add(Uint8List.sublistView(png, i + 8, i + 8 + n));
        }
        i += n + 12;
      }
      final data = zlib.decode(chunks.takeBytes());
      const stride = 1 + 4 * width;
      expect(data.length, 2 * stride);
      for (int i = 0; i < 2; i++) {
        final start = i * stride;
        expect(data[start], 0);
        expect(data[start + step * 4], i * 2 + 1);
        expect(data[start + step * 4 + 1], i * 2 + 2);
        expect(data[start + stride - 1], i * 2 + 2);
      }
    },
  );
}
