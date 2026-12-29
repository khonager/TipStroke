import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/paint_patch.dart';
import 'package:ink_lab/world/world_export_file.dart';

import 'world_logo_fixture.dart';

final wash = paintPresets().singleWhere((b) => b.id == 'paint-wash-v1');
WorldStroke stroke(
  int j, {
  Offset near = Offset.zero,
  double len = 240,
  double width = 39,
  int n = 30,
}) => WorldStroke(
  brush: wash,
  seed: 521 + j,
  color: j.isEven ? 0xff06808f : 0xfff7793a,
  width: width,
  samples: [
    for (int i = 0; i <= n; i++)
      (
        point:
            near +
            (j.isEven
                ? Offset((i / n - .5) * len, 12 * math.sin(i * math.pi / n))
                : Offset(4 * math.cos(i * math.pi / n), (i / n - .5) * len)),
        pressure: .6 + .28 * math.cos(i * .42),
        tilt: .12,
        direction: .33,
        speed: 7.0,
        micros: i * 8193,
      ),
  ],
);
Future<Directory> temp() async {
  final d = await Directory.systemTemp.createTemp('book-test-');
  addTearDown(() async {
    if (await d.exists()) await d.delete(recursive: true);
  });
  return d;
}

Future<String> picture(WorldBook b, Rect r, [double d = 1]) async {
  final p = await b.view(r, d);
  try {
    final im = await p.toImage((r.width * d).ceil(), (r.height * d).ceil());
    try {
      return sha256
          .convert(Uint8List.sublistView((await im.toByteData())!))
          .toString();
    } finally {
      im.dispose();
    }
  } finally {
    p.dispose();
  }
}

Future<String> pigment(WorldBook b, {int size = 2}) async {
  final out = BytesBuilder(copy: false);
  for (int i = -size; i < size; i++) {
    for (int j = -size; j < size; j++) {
      final t = await b.readTile(i, j);
      if (t != null) {
        out.add(utf8.encode('$i,$j;'));
        out.add(Uint8List.sublistView(t));
      }
    }
  }
  return sha256.convert(out.takeBytes()).toString();
}

Directory private(Directory d) => Directory('${d.path}/tip-world-lab-1');
File head(Directory d, int slot) => File('${private(d).path}/head-$slot.json');
File object(Directory d, String hash) => File('${private(d).path}/$hash.obj');
Map top(Directory d, int slot) =>
    jsonDecode(jsonDecode(head(d, slot).readAsStringSync())[0]);
File lastTile(Directory d, int slot) => object(
  d,
  jsonDecode(object(d, top(d, slot)['tip']).readAsStringSync())['tiles'][0][3],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('disk view retains all pigment and editable curves after crossing, eviction and cold undo', () async {
    final folder = await temp();
    final mem = WorldBook();
    addTearDown(mem.dispose);
    var disk = await WorldBook.open(folder, tileCapacity: 1);
    addTearDown(() => disk.close());
    await expectLater(WorldBook.open(folder), throwsStateError);
    for (final b in [mem, disk]) {
      await addLogo(b);
      await b.wash(stroke(0));
      await b.wash(stroke(1));
      await b.pen(stroke(2).samples, color: 0xff300d55, width: 2);
      await b.editLogo(
        logoId,
        MovePathNode((await b.readLogo(logoId))!, 0, 1, const Offset(5, 2)),
      );
    }
    final stored = (await disk.readLogo(logoId))!.metadata;
    final expected = await pigment(mem);
    final complete = await picture(mem, crop);
    expect(await pigment(disk), expected);
    expect(stored, mem.logo(logoId)!.metadata);
    expect(disk.length, 5);
    expect(await picture(disk, crop), complete);
    expect(disk.sampleCachePeak, 1);
    expect(disk.residentCommands, 0);
    final tile = (await disk.readTile(0, 0))!;
    tile.fillRange(0, tile.length, 0);
    expect(await pigment(disk), expected);
    for (int i = 0; i < 3; i++) {
      await disk.undo();
      await mem.undo();
    }
    expect(await pigment(disk), await pigment(mem));
    expect(await pigment(disk), isNot(expected));
    await disk.close();
    disk = await WorldBook.open(folder, tileCapacity: 2);
    expect(disk.length, 2);
    expect(disk.revisionCount, 5);
    expect(disk.paintBytes, 0);
    expect(disk.canRedo, isTrue);
    expect(await picture(disk, crop), await picture(mem, crop));
    for (int i = 0; i < 3; i++) {
      await disk.redo();
      await mem.redo();
    }
    expect((await disk.readLogo(logoId))!.metadata, stored);
    expect(await pigment(disk), expected);
    expect(await picture(disk, crop), complete);
    for (final mode in WorldExportMode.values) {
      final a = await disk.exportRegion(folder, crop, 4, mode: mode);
      final b = await mem.exportRegion(folder, crop, 4, mode: mode);
      expect(
        sha256.convert(await a.readAsBytes()),
        sha256.convert(await b.readAsBytes()),
      );
    }
    await disk.undo();
    await disk.pen(stroke(1).samples, color: 0xffaa2255, width: 3);
    await disk.close();
    disk = await WorldBook.open(folder);
    expect(disk.canRedo, isFalse);
    expect(disk.length, 5);
    expect((await disk.readLogo(logoId))!.metadata, isNot(stored));
    expect(await pigment(disk), expected);
  });
  test('a zoomed-out picture of 64 or more native cells agrees with direct drawing', () async {
    final d = await temp();
    final b = await WorldBook.open(d, tileCapacity: 3);
    addTearDown(b.close);
    final direct = WorldBook();
    addTearDown(direct.dispose);
    for (int j = 0; j < 6; j++) {
      final contact = stroke(
        j * 2,
        near: Offset(0.0, (j - 3) * 176.0),
        len: 2336,
        width: 90,
        n: 24,
      );
      for (final x in [b, direct]) await x.wash(contact);
    }
    expect(b.paintedCells, greaterThan(64));
    for (final scale in [.25, .5, .375]) {
      const r = Rect.fromLTWH(-1280, -640, 2560, 1280);
      expect(await picture(b, r, scale), await picture(direct, r, scale));
    }
    expect(b.sampleCachePeak, 3);
    expect(b.cacheBytes, lessThanOrEqualTo(32 * 65536));
  });
  test('snapshot interrupted after flush cannot publish staging, cancel invalidates queued work only', () async {
    final d = await temp(), killed = await temp();
    String? fault;
    late WorldBook b;
    b = await WorldBook.open(
      d,
      onStage: (stage) {
        if (stage != fault) return;
        fault = null;
        if (stage == 'headFlushed') {
          final to = private(killed)..createSync();
          for (final f in private(d).listSync().whereType<File>()) {
            if (f.path.endsWith('writer.lock')) continue;
            f.copySync('${to.path}/${f.uri.pathSegments.last}');
          }
          throw const FileSystemException('Simulated interruption after flush');
        }
        b.cancelPending();
      },
    );
    addTearDown(() => b.close());
    await b.wash(stroke(0));
    final original = await pigment(b);
    final gen = b.generation;
    final beforeFiles = private(d).listSync().length;
    fault = 'headFlushed';
    await expectLater(b.wash(stroke(1)), throwsA(isA<FileSystemException>()));
    expect(b.generation, gen);
    expect(private(d).listSync(), hasLength(beforeFiles));
    expect(await pigment(b), original);
    expect(File('${private(killed).path}/write.part').existsSync(), isTrue);
    final recovered = await WorldBook.open(killed);
    addTearDown(() => recovered.close());
    expect(await pigment(recovered), original);
    expect(recovered.length, 1);
    fault = 'tileStaged';
    await Future.wait([
      expectLater(b.wash(stroke(1)), throwsA(isA<WorldCancelled>())),
      expectLater(b.undo(), throwsA(isA<WorldCancelled>())),
      expectLater(b.wash(stroke(3)), throwsA(isA<WorldCancelled>())),
    ]);
    expect(b.generation, gen);
    expect(private(d).listSync(), hasLength(beforeFiles));
    await b.close();
    b = await WorldBook.open(d);
    expect(await pigment(b), original);
    await b.wash(stroke(1));
    expect(await pigment(b), isNot(original));
    expect(b.length, 2);
  });
  test('missing or damaged derived pigment recovers from deterministic ordered replay, including redo', () async {
    final dir = await temp();
    var doc = await WorldBook.open(dir, tileCapacity: 2);
    addTearDown(() => doc.close());
    await doc.wash(stroke(0));
    final first = await pigment(doc);
    await doc.wash(stroke(1));
    final crossing = await pigment(doc);
    final old = lastTile(dir, 1), last = lastTile(dir, 0);
    await doc.undo();
    await doc.close();
    await old.delete();
    await last.writeAsBytes([8, 12, 4], flush: true);
    doc = await WorldBook.open(dir, tileCapacity: 1);
    await expectLater(pigment(doc), throwsA(isA<FileSystemException>()));
    final g = doc.generation;
    await doc.repairPigment();
    expect(doc.generation, g);
    expect(await pigment(doc), first);
    await doc.redo();
    expect(await pigment(doc), crossing);
    expect(doc.sampleCachePeak, 1);
  });
  test('a damaged command selects the last intact checkpoint and a close drains queued ink', () async {
    final dir = await temp();
    final doc = await WorldBook.open(dir);
    final strokeA = doc.wash(stroke(0));
    final strokeB = doc.wash(stroke(1));
    await Future.wait([strokeA, strokeB, doc.close()]);
    final reopen = await WorldBook.open(dir);
    expect(reopen.length, 2);
    await reopen.close();
    final node = jsonDecode(object(dir, top(dir, 0)['tip']).readAsStringSync());
    await object(dir, node['src']).writeAsString('interrupted');
    final previous = await WorldBook.open(dir);
    expect(previous.recoveredFrom, isNotNull);
    expect(previous.length, 1);
    final reference = WorldBook();
    await reference.wash(stroke(0));
    expect(await pigment(previous), await pigment(reference));
    reference.dispose();
    await previous.close();
  });
  test('invalid latest header falls back, two bad roots fail closed', () async {
    final d = await temp();
    var b = await WorldBook.open(d);
    await b.wash(stroke(0));
    final first = await pigment(b);
    await b.wash(stroke(1));
    await b.close();
    await head(d, 0).writeAsString('{cut');
    b = await WorldBook.open(d);
    expect(b.recoveredFrom, isNotNull);
    expect(b.length, 1);
    expect(await pigment(b), first);
    await b.close();
    await head(d, 1).writeAsString('{cut too');
    await expectLater(WorldBook.open(d), throwsFormatException);
    expect(await head(d, 0).readAsString(), '{cut');
    expect(await head(d, 1).readAsString(), '{cut too');
  });
  test('twenty widely separated surfaces and dense center survive cache churn', () async {
    final folder = await temp();
    var b = await WorldBook.open(folder, tileCapacity: 4);
    addTearDown(() => b.close());
    final centers = [
      for (int i = 0; i < 20; i++)
        Offset((i - 10) * 4294967296.0, (i - 10) * -8589934592.0),
    ];
    final watch = Stopwatch()..start();
    final peaks = <int>[];
    for (int j = 0; j < 20; j++) {
      final center = centers[j];
      for (final i in [0, 1]) await b.wash(stroke(i, near: center));
      await b.pen(
        stroke(2, near: center).samples,
        color: 0xff663d70,
        width: 2.4,
      );
      peaks.add(ProcessInfo.currentRss);
    }
    final spread = watch.elapsedMilliseconds;
    final hashes = <String>{};
    for (final c in centers.reversed) {
      hashes.add(await picture(b, crop.shift(c)));
    }
    expect(hashes.length, 1);
    expect(b.paintedCells, greaterThanOrEqualTo(80));
    final timings = <int>[];
    for (int i = 0; i < 20; i++) {
      final timer = Stopwatch()..start();
      await b.wash(stroke(i, near: Offset(i.toDouble(), i / 3)));
      timings.add(timer.elapsedMicroseconds);
      peaks.add(ProcessInfo.currentRss);
    }
    final dense = await picture(b, crop);
    expect(dense, isNot(hashes.single));
    expect(b.residentCommands, 0);
    final cells = b.paintedCells;
    expect(b.sampleCachePeak, 4);
    expect(b.paintBytes, lessThanOrEqualTo(4 * 65536));
    await b.close();
    final cold = Stopwatch()..start();
    b = await WorldBook.open(folder, tileCapacity: 4);
    cold.stop();
    expect(b.paintBytes, 0);
    expect(await picture(b, crop), dense);
    expect(await picture(b, crop.shift(centers.first)), hashes.single);
    expect(b.length, 80);
    final size = private(folder)
        .listSync()
        .whereType<File>()
        .fold<int>(0, (n, f) => n + f.lengthSync());
    print(
      'PAGING ${jsonEncode({'regions': 20, 'commands': b.length, 'nativeCells': cells, 'paintPeak': b.sampleCachePeak * 65536, 'spreadMs': spread, 'reopenUs': cold.elapsedMicroseconds, 'diskBytes': size, 'denseCommitUs': timings, 'sampledMaxRss': peaks.reduce(math.max)})}',
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('one continuous 32K contact spills, can cancel, undo, close and redo with exact tail and crossing', () async {
    final dir = await temp();
    int staged = 0;
    bool interrupt = false;
    var b = await WorldBook.open(
      dir,
      tileCapacity: 4,
      onStage: (stage) {
        if (stage == 'tileStaged' && interrupt && ++staged == 18) bump();
      },
    );
    addTearDown(() => b.close());
    await b.wash(stroke(1));
    await b.wash(stroke(1, near: const Offset(15740, 0)));
    final original = await pigment(b);
    expect(
      await b.readPixel(15770, 0),
      0,
    ); // clear before the original wet tail
    final long = stroke(0, len: 32000, width: 55, n: 201);
    expect(long.fitsPatch, isFalse);
    interrupt = true;
    await expectLater(b.wash(long), throwsA(isA<WorldCancelled>()));
    expect(await pigment(b), original);
    interrupt = false;
    final timer = Stopwatch()..start();
    await b.wash(long);
    timer.stop();
    expect(b.length, 3);
    final cells = b.paintedCells;
    expect(cells, greaterThan(200));
    final crossing = await pigment(b);
    expect(crossing, isNot(original));
    final tail = await picture(b, crop.shift(const Offset(15870, 0)));
    print(
      'TAIL ${[
        for (final x in [15740, 15760, 15770, 15780, 15800]) (await b.readPixel(x, 0)) >>> 24,
      ]}',
    );
    expect(await b.readPixel(15770, 0) >>> 24, greaterThan(0));
    await b.undo();
    expect(await pigment(b), original);
    await b.close();
    b = await WorldBook.open(dir, tileCapacity: 4);
    await b.redo();
    expect(await pigment(b), crossing);
    expect(await picture(b, crop.shift(const Offset(15870, 0))), tail);
    await b.repairPigment();
    expect(b.sampleCachePeak, 4);
    print(
      'LONG ${jsonEncode({'contactMs': timer.elapsedMilliseconds, 'tiles': cells, 'digest': crossing, 'cache': b.paintBytes})}',
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}

Never bump() => throw const WorldCancelled();
