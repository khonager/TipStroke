import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/world/png_writer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late File file;
  late IOSink out;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('world-png-');
    file = File('${dir.path}/region.png');
    out = file.openWrite();
  });
  tearDown(() async {
    await out.close();
    await file.parent.delete(recursive: true);
  });

  test(
    'Flutter decodes straight RGBA across IDAT and short final bands',
    () async {
      const width = 1031, height = 73, stride = width * 4;
      final random = Random(34);
      final expected = Uint8List(stride * height);
      for (var i = 0; i < expected.length; i += 4) {
        expected[i] = random.nextInt(256);
        expected[i + 1] = random.nextInt(256);
        expected[i + 2] = random.nextInt(256);
        expected[i + 3] = 255;
      }
      // Exact even after Flutter's premultiply / unpremultiply round trip.
      for (final row in [0, 31, 32, 63, 64, height - 1]) {
        final start = row * stride;
        expected.setRange(start, start + 8, [255, 0, 255, 85, 0, 0, 0, 0]);
      }

      final calls = <(int, int)>[];
      final buffer = Uint8List(32 * stride + 5);
      var lastSize = 0;
      await writeWorldPng(
        out,
        width: width,
        height: height,
        rgba: (y, count) async {
          // Incompressible rows reach the file before the next band is drawn.
          if (y > 0) {
            final written = await file.length();
            expect(written, greaterThan(lastSize + stride));
            lastSize = written;
          }
          calls.add((y, count));
          final band = Uint8List.sublistView(buffer, 5, 5 + count * stride);
          band.setRange(0, band.length, expected, y * stride);
          return band;
        },
      );
      expect(calls, [(0, 32), (32, 32), (64, 9)]);
      final bytes = await file.readAsBytes();
      final types = <String>[];
      for (var i = 8; i < bytes.length;) {
        final length = ByteData.sublistView(bytes).getUint32(i);
        types.add(String.fromCharCodes(bytes, i + 4, i + 8));
        i += 12 + length;
      }
      expect(types.first, 'IHDR');
      expect(types.last, 'IEND');
      expect(types.where((t) => t == 'IDAT').length, greaterThan(1));
      final codec = await ui.instantiateImageCodec(bytes);
      addTearDown(codec.dispose);
      final image = (await codec.getNextFrame()).image;
      addTearDown(image.dispose);
      expect((image.width, image.height), (width, height));
      final raw = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      expect(listEquals(Uint8List.sublistView(raw!), expected), isTrue);

      // The writer flushed its trailer without closing the caller's sink.
      out.add([42]);
      await out.flush();
      expect(await file.length(), bytes.length + 1);
    },
  );

  test(
    'straight RGB survives zero alpha before display premultiplication',
    () async {
      await writeWorldPng(
        out,
        width: 1,
        height: 2,
        rowsPerBand: 1,
        rgba: (y, rows) async => Uint8List.fromList([17, 63, 249, y]),
      );
      final png = await file.readAsBytes();
      final data = ByteData.sublistView(png);
      final idat = BytesBuilder(copy: false);
      for (var i = 8; i < png.length;) {
        final end = i + 8 + data.getUint32(i);
        if (String.fromCharCodes(png, i + 4, i + 8) == 'IDAT') {
          idat.add(Uint8List.sublistView(png, i + 8, end));
        }
        i = end + 4;
      }
      expect(zlib.decode(idat.takeBytes()), [
        0,
        17,
        63,
        249,
        0,
        0,
        17,
        63,
        249,
        1,
      ]);
    },
  );

  test(
    'invalid dimensions and band size fail before writing or rendering',
    () async {
      for (final (w, h, rows) in [
        (0, 2, 1),
        (1, -1, 1),
        (1 << 31, 1, 1),
        (3, 1, 0),
      ]) {
        await expectLater(
          writeWorldPng(
            out,
            width: w,
            height: h,
            rowsPerBand: rows,
            rgba: (_, _) async => fail('Invalid request reached renderer'),
          ),
          throwsRangeError,
        );
      }
      await out.flush();
      expect(await file.length(), 0);
    },
  );

  test(
    'bad band fails promptly and never finalizes a truncated image',
    () async {
      final calls = <int>[];
      await expectLater(
        writeWorldPng(
          out,
          width: 17,
          height: 12,
          rowsPerBand: 4,
          rgba: (y, rows) async {
            calls.add(y);
            return Uint8List(17 * rows * 4 - (y == 0 ? 0 : 1));
          },
        ),
        throwsArgumentError,
      );
      expect(calls, [0, 4]);
      await out.flush();
      expect(
        String.fromCharCodes(await file.readAsBytes()),
        isNot(contains('IEND')),
      );
    },
  );

  test('wide requests bound band memory and propagate cancellation', () async {
    final cancelled = StateError('cancelled');
    await expectLater(
      writeWorldPng(
        out,
        width: 65536,
        height: 50000,
        rowsPerBand: 50000,
        rgba: (y, count) async {
          expect((y, count), (0, 16));
          throw cancelled;
        },
      ),
      throwsA(same(cancelled)),
    );
    await out.flush();
    expect(
      String.fromCharCodes(await file.readAsBytes()),
      isNot(contains('IEND')),
    );
  });
}
