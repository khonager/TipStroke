import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/world/paint_patch.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/world_export_file.dart';

import 'world_export_test.dart' as native;
import 'world_storage_test.dart' as fixture;

const crop = Rect.fromLTWH(0, 0, 256, 256);

WorldStroke scaled(WorldStroke s, double scale, Offset offset) => WorldStroke(
  brush: s.brush,
  seed: s.seed,
  color: s.color,
  width: s.width * scale,
  opacity: s.opacity,
  samples: [
    for (final p in s.samples)
      (
        point: p.point * scale + offset,
        pressure: p.pressure,
        tilt: p.tilt,
        direction: p.direction,
        speed: p.speed * scale,
        micros: p.micros,
      ),
  ],
);

Future<String> export(
  WorldBook b,
  Rect region,
  double density, {
  int factor = 1,
}) async {
  final out = await b.exportRegion(
    await fixture.temp(),
    region,
    factor,
    pixelDensity: density,
  );
  final bytes = await out.readAsBytes();
  final codec = await instantiateImageCodec(bytes);
  final im = (await codec.getNextFrame()).image;
  expect(im.width, (region.width * (factor * density)).ceil());
  expect(im.height, (region.height * (factor * density)).ceil());
  final rgba = Uint8List.sublistView((await im.toByteData())!);
  expect(rgba[3], 0);
  expect(rgba.any((v) => v > 0), true);
  im.dispose();
  codec.dispose();
  return sha256.convert(rgba).toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('working grid matches Pixel ARGB across world sizes and negative anchored positions', () async {
    final original = native.native(1);
    String? first;
    for (final scale in [.5, 1.0, 8.0, 128.0, 1024.0]) {
      final folder = await fixture.temp();
      final book = await WorldBook.open(
        folder,
        adaptive: true,
        tileCapacity: 4,
      );
      addTearDown(book.close);
      final delta = Offset(-1024 * scale, 512 * scale);
      final region = delta & Size(256 * scale, 256 * scale);
      final w = AdaptiveWindow.fit(region, 1 / scale, 48 * scale);
      expect(w.pitch, scale);
      expect(w.grid.count, lessThanOrEqualTo(64));
      for (final s in native.strokes) {
        await book.wash(scaled(s, scale, delta), window: w);
      }
      final raw = (await book.prepareWash(w, () => false))!.base;
      int mismatch = 0;
      for (int y = 0; y < 256; y++)
        for (int x = 0; x < 256; x++) {
          final p = w.grid.project(
            delta / scale + Offset(x.toDouble(), y.toDouble()),
          );
          final k = p.dy ~/ 128 * w.grid.columns + p.dx ~/ 128;
          final v = raw[k]?[(y % 128) * 128 + x % 128] ?? 0;
          if (original.layerPixel(0, x, y) != v) mismatch++;
        }
      expect(mismatch, 0, reason: 'Scale $scale');
      final digest = await export(book, region, 1 / scale);
      first ??= digest;
      expect(digest, first);
      await book.close();
      await expectLater(WorldBook.open(folder), throwsFormatException);
    }
  });

  test('mixed density paint survives panning, interleaved history, repair and restart', () async {
    final folder = await fixture.temp();
    var book = await WorldBook.open(folder, adaptive: true, tileCapacity: 3);
    addTearDown(() => book.close());
    Future<void> paintAt(int j, double density, Offset origin) async {
      final item = fixture.stroke(
        j,
        near: origin,
        width: j == 1 ? 15 : 51,
        len: 108,
      );
      final area = Rect.fromCenter(center: origin, width: 170, height: 170);
      await book.wash(
        item,
        window: AdaptiveWindow.fit(area, density, item.width),
      );
    }

    await paintAt(0, 1, const Offset(105, 132));
    await paintAt(1, 4, const Offset(128, 108));
    final fine = await fixture.picture(book, crop, 4);
    final mixed = AdaptiveWindow.fit(crop, .5, 51);
    final pre = (await book.prepareWash(mixed, () => false))!.base;
    expect(pre.values.expand((v) => v).any((p) => p != 0), true);
    await paintAt(2, .5, const Offset(128, 118));
    final three = await export(book, crop, 1, factor: 4);
    expect(three, isNot(fine));
    final clear = await fixture.picture(
      book,
      const Rect.fromLTWH(-600000, -600000, 128, 128),
      2,
    );
    await paintAt(3, .5, const Offset(-600000, -600000));
    expect(
      await fixture.picture(
        book,
        const Rect.fromLTWH(-600000, -600000, 128, 128),
        2,
      ),
      isNot(clear),
    );
    expect(await export(book, crop, 1, factor: 4), three);
    await book.undo();
    await book.undo();
    expect(await fixture.picture(book, crop, 4), fine);
    await book.redo();
    expect(await export(book, crop, 1, factor: 4), three);
    await book.close();
    book = await WorldBook.open(folder, adaptive: true, tileCapacity: 3);
    expect(book.length, 3);
    expect(book.canRedo, true);
    expect(await export(book, crop, 1, factor: 4), three);
    await book.repairPigment();
    expect(await export(book, crop, 1, factor: 4), three);
    await book.redo();
    await book.undo();
    await book.pen(native.strokes.first.samples, color: 0xff000000, width: 3);
    expect(book.canRedo, false);
    final pen = await export(book, crop, 1, factor: 4);
    expect(pen, isNot(three));
    await book.undo();
    expect(await export(book, crop, 1, factor: 4), three);
    await book.redo();
    expect(await export(book, crop, 1, factor: 4), pen);
    expect(book.adaptiveCacheBytes, lessThanOrEqualTo(96 * 65536));
    expect(book.sampleCachePeak, lessThanOrEqualTo(3));
    await expectLater(
      book.exportRegion(
        await fixture.temp(),
        crop,
        1,
        mode: WorldExportMode.recomputeWatercolor,
      ),
      throwsUnsupportedError,
    );
  });

  test(
    'cancelled source, tiles, export or head do not damage prior contacts',
    () async {
      final folder = await fixture.temp();
      String? failAt;
      late WorldBook book;
      book = await WorldBook.open(
        folder,
        adaptive: true,
        onStage: (phase) {
          if (phase == failAt) book.cancelPending();
        },
      );
      addTearDown(() => book.close());
      await book.wash(native.strokes.first);
      final hash = await export(book, crop, 1);
      for (final stage in ['sourceStaged', 'tileStaged', 'headFlushed']) {
        failAt = stage;
        await expectLater(
          book.wash(native.strokes.last),
          throwsA(isA<WorldCancelled>()),
        );
        expect(book.length, 1);
        expect(await export(book, crop, 1), hash);
      }
      failAt = null;
      final scratch = await fixture.temp();
      int calls = 0;
      await expectLater(
        book.exportRegion(
          scratch,
          crop,
          4,
          check: () {
            if (++calls > 3) throw const WorldCancelled();
          },
        ),
        throwsA(isA<WorldCancelled>()),
      );
      expect(scratch.listSync(), isEmpty);
      await book.close();
      book = await WorldBook.open(folder, adaptive: true);
      expect(await export(book, crop, 1), hash);
      await book.wash(native.strokes.last);
      expect(book.length, 2);
      await book.close();
      final root = Directory('${folder.path}/tip-world-adaptive-1');
      final head = File('${root.path}/head-0.json');
      final body = jsonDecode(jsonDecode(await head.readAsString())[0]);
      expect(body['format'], 2);
      final latest = [
        for (final slot in [0, 1]) File('${root.path}/head-$slot.json'),
      ];
      int seq(File file) =>
          jsonDecode(jsonDecode(file.readAsStringSync())[0])['seq'];
      latest.sort((a, b) => seq(b).compareTo(seq(a)));
      await latest.first.writeAsString('interrupted');
      book = await WorldBook.open(folder, adaptive: true);
      expect(book.recoveredFrom, isNotNull);
      expect(book.length, 1);
      expect(await export(book, crop, 1), hash);
    },
  );
  test('a cancelled predecessor cannot donate the next contact at the same revision', () async {
    final folder = await fixture.temp();
    bool fail = false;
    late WorldBook b;
    b = await WorldBook.open(
      folder,
      adaptive: true,
      onStage: (stage) {
        if (fail && stage == 'headFlushed') b.cancelPending();
      },
    );
    addTearDown(b.close);
    final w = AdaptiveWindow.fit(crop, 1, 48);
    final predecessor = (await b.prepareWash(w, () => false))!;
    expect(predecessor.follow(w), isNull);
    predecessor.finish({
      0: Uint32List(128 * 128)..fillRange(0, 128 * 128, 0xff112233),
    });
    expect(predecessor.follow(AdaptiveWindow.fit(crop, .5, 48)), isNull);
    final successor = predecessor.follow(w)!;
    successor.finish({});
    fail = true;
    await expectLater(
      b.wash(native.strokes.first, window: w, handoff: predecessor),
      throwsA(isA<WorldCancelled>()),
    );
    expect(b.length, 0);
    fail = false;
    await b.wash(native.strokes.first, window: w);
    expect(b.revision, successor.revision);
    final a = await fixture.picture(b, crop);
    await b.wash(native.strokes.last, window: w, handoff: successor);
    final both = await fixture.picture(b, crop);
    expect(
      both,
      isNot(a),
      reason: 'Reject the stale empty plane even at an equal revision',
    );
    await b.repairPigment();
    await b.undo();
    expect(await fixture.picture(b, crop), a);
    await b.redo();
    expect(await fixture.picture(b, crop), both);
  });

  test('zoom smooths settled native and fine washes but preserves the original PNG samples', () async {
    for (final pitch in [1.0, .5]) {
      final area = Rect.fromLTWH(0, 0, 256 * pitch, 256 * pitch);
      final book = await WorldBook.open(await fixture.temp(), adaptive: true);
      addTearDown(book.close);
      for(final s in native.strokes) {
        final stroke = scaled(s,pitch,Offset.zero);
        await book.wash(stroke,window:AdaptiveWindow.fit(area, 1 / pitch, stroke.width));
      }
      final p = await book.view(area, 1 / pitch);
      final raw = await p.toImage(256,256);
      p.dispose();
      addTearDown(raw.dispose);
      final inset = area.deflate(64 * pitch);
      Future<String> reference(FilterQuality filter) async {
        final r = PictureRecorder();
        Canvas(r)..scale(4)..drawImage(raw,const Offset(-64,-64),
          Paint()..isAntiAlias=false..filterQuality=filter);
        final source = r.endRecording();
        final enlarged = await source.toImage(512,512);
        source.dispose();
        final bytes = Uint8List.sublistView((await enlarged.toByteData())!);
        enlarged.dispose();
        return sha256.convert(bytes).toString();
      }
      final nearest=await reference(FilterQuality.none);
      final smooth=await reference(FilterQuality.low);
      expect(nearest,isNot(smooth));
      expect(await fixture.picture(book,inset,4 / pitch),smooth);
      expect(await export(book,inset,1 / pitch,factor:4),nearest);
      await book.undo();
      await book.redo();
      expect(await fixture.picture(book,inset,4 / pitch),smooth);
    }
  });

  test('signed magnified watercolor matches a single filtered plane through PNG strips', () async {
    const pitch = 8.0;
    const region = Rect.fromLTWH(-1024, -1024, 2048, 2048);
    final folder = await fixture.temp();
    final book = await WorldBook.open(folder, adaptive: true, tileCapacity: 3);
    addTearDown(book.close);
    for (final contact in native.strokes) {
      final ink = scaled(contact, pitch, region.topLeft);
      await book.wash(
        ink,
        window: AdaptiveWindow.fit(region, 1 / pitch, ink.width),
      );
    }
    final work = await book.view(region, 1 / pitch);
    final original = await work.toImage(256, 256);
    work.dispose();
    addTearDown(original.dispose);
    final recorder = PictureRecorder();
    Canvas(recorder)
      ..scale(4)
      ..drawImage(
        original,
        Offset.zero,
        Paint()
          ..isAntiAlias = false
          ..filterQuality = FilterQuality.low,
      );
    final source = recorder.endRecording();
    final reference = await source.toImage(1024, 1024);
    source.dispose();
    final bytes = Uint8List.sublistView((await reference.toByteData())!);
    reference.dispose();
    final expected = sha256.convert(bytes).toString();
    // Four pigment cells touch at world (0,0). A clamped texture per cell
    // produces a seam there. The 254-sample chunks have different joins.
    expect(await fixture.picture(book, region, 4 / pitch), expected);
    expect(await export(book, region, 1 / pitch, factor: 4), expected);
    // A smaller crop fits the shared pigment picture used across PNG strips.
    final inset = region.deflate(64);
    expect(
      await export(book, inset, 1 / pitch, factor: 4),
      await fixture.picture(book, inset, 4 / pitch),
    );
    await book.repairPigment();
    expect(await fixture.picture(book, region, 4 / pitch), expected);
  });

  test(
    'overscreen Wash includes offscreen pigment and no native-area bake',
    () async {
      const screen = Rect.fromLTWH(-320, -192, 640, 384);
      for (final diameter in [4418.0, 65536.0]) {
        final folder = await fixture.temp();
        var book = await WorldBook.open(folder, adaptive: true);
        addTearDown(() => book.close());
        final grid = AdaptiveWindow.fit(screen, 1, diameter);
        expect(grid.grid.count, lessThanOrEqualTo(64));
        final first = fixture.stroke(0, width: diameter, len: 232, n: 8);
        expect(grid.contains(first), isTrue);
        await book.wash(first, window: grid);
        expect(book.paintedCells, inInclusiveRange(1, grid.grid.count));
        final far = (diameter * .12).floor();
        final sample = await book.readPixel(far, 0);
        expect(sample >>> 24, greaterThan(0), reason: 'No clipping to screen');
        final frame = await fixture.picture(book, screen);
        await book.undo();
        expect(await book.readPixel(far, 0), 0);
        await book.redo();
        expect(await fixture.picture(book, screen), frame);
        await book.close();
        book = await WorldBook.open(folder, adaptive: true);
        expect(await book.readPixel(far, 0), sample);
        expect(await fixture.picture(book, screen), frame);
        await book.repairPigment();
        expect(await fixture.picture(book, screen), frame);
      }
    },
  );
}
