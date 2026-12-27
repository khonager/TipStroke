import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/paint_coverage.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';

const mib = 1024 * 1024;
final blank = Uint32List(Sketch.tilePixels);

class _Hash implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest d) => value = d;
  @override
  void close() {}
}

String hashTiles(Sketch doc) {
  final out = _Hash();
  final sink = sha256.startChunkedConversion(out);
  for (int k = 0; k < doc.tileCount; k++) {
    sink.add(Uint8List.sublistView(doc.rawPaintTile(k, 0) ?? blank));
  }
  sink.close();
  return out.value.toString();
}

RevealPoint sample(double x, double y, int i) => (
  point: Offset(x, y),
  pressure: 1.0,
  tilt: 0.0,
  direction: 0.0,
  speed: i == 0 ? 0.0 : 1200.0,
  micros: i * 16000,
);

Sketch makePaper(int w, int h, double size, {int? allowance = 96 * mib}) {
  final tip = paintPresets().first;
  return Sketch(width: w, height: h)
    ..layerMemoryAllowance = allowance
    ..retainLastStroke = true
    ..inkMode = InkMode.viewport
    ..tool = DrawingTool.pen
    ..libraryBrush = LibraryBrush.fromPackage(tip.package())
    ..size = size
    ..color = 0xffaa532b
    ..tipOpacity = .87;
}

void begin(Sketch doc, List<RevealPoint> points, int seed) {
  final first = points.first;
  doc.strokeSpeed = first.speed;
  doc.start(
    first.point,
    first.pressure,
    first.tilt,
    first.direction,
    colorSeed: seed,
    deadline: doc.inkMode == InkMode.baseline ? null : () => true,
  );
  if (doc.inkMode != InkMode.baseline)
    expect(doc.hasPendingStamps || doc.awaitingBearing, isTrue);
}

Future<bool> submit(OrderedInk worker, Sketch doc, List<RevealPoint> points) {
  final result = Completer<bool>();
  expect(worker.submit(doc, points, result.complete), isTrue);
  return result.future;
}

void serial(Sketch doc, List<RevealPoint> points) {
  if (doc.hasPendingStamps) doc.resumeStamps();
  for (final p in points.skip(1)) {
    doc.strokeSpeed = p.speed;
    doc.extend(p.point, p.pressure, p.tilt, p.direction);
  }
  expect(doc.finish(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('98 tiles: opt-in admission and denial are atomic', () async {
    final points = [sample(18, 124, 0)];
    final control = makePaper(6145, 129, 65536)..inkMode = InkMode.baseline;
    final refBefore = hashTiles(control);
    begin(control, points, 7);
    serial(control, points);
    final ref = hashTiles(control);
    expect(control.tiles.length, 98);

    final worker = OrderedInk()..experimentalLeaseCap = 320;
    addTearDown(worker.stop);
    final doc = makePaper(6145, 129, 65536);
    begin(doc, points, 7);
    expect(await submit(worker, doc, points), isTrue);
    expect(worker.peakTiles, 98);
    expect(worker.expandedLeases, 1);
    expect(doc.undoCount, 0); // staged and swapped, not finished yet
    expect(doc.finish(), isTrue);
    expect(doc.undoCount, 1);
    expect(hashTiles(doc), ref);
    doc.undo();
    expect(hashTiles(doc), refBefore);
    doc.redo();
    expect(hashTiles(doc), ref);

    for (final allowance in <int?>[null, 0, 256 * 1024]) {
      final denied = makePaper(6145, 129, 65536, allowance: allowance);
      final rejected = OrderedInk()..experimentalLeaseCap = 320;
      addTearDown(rejected.stop);
      begin(denied, points, 7);
      expect(await submit(rejected, denied, points), isFalse);
      expect(rejected.deniedExpandedLeases, 1);
      expect(rejected.received, 0);
      expect(denied.undoCount, 0);
      expect(denied.tiles, isEmpty);
      expect(denied.hasPendingStamps, isTrue);
      serial(denied, points);
      expect(hashTiles(denied), ref);
    }
  });

  test(
    'over 320 tiles retains unrestricted brush and cooperative fallback',
    () async {
      final points = [sample(3800, 320, 0)];
      final doc = makePaper(8192, 641, 65536);
      final worker = OrderedInk()..experimentalLeaseCap = 320;
      addTearDown(worker.stop);
      begin(doc, points, 7);
      expect(await submit(worker, doc, points), isFalse);
      expect(worker.received, 0);
      expect(doc.tiles, isEmpty);
      expect(doc.undoCount, 0);
      expect(doc.hasPendingStamps, isTrue);
      // The limit is a worker admission limit, never a brush-size cap.
      serial(doc, points);
      expect(doc.tiles.length, greaterThan(320));
      expect(doc.undoCount, 1);
      expect(doc.size, 65536);
      doc.undo();
      expect(doc.tiles, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'expanded lease refuses mixed coverage and interrupted memory pressure',
    () async {
      final points = [sample(18, 124, 0)];
      final doc = makePaper(6145, 129, 65536);
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)..[0] = 0xffddbbaa,
      });
      final before = hashTiles(doc);
      PaintCoverage(null).attach(doc.rawPaintTile(0, 0)!);
      final worker = OrderedInk()..experimentalLeaseCap = 320;
      addTearDown(worker.stop);
      begin(doc, points, 7);
      expect(await submit(worker, doc, points), isFalse);
      expect(worker.deniedExpandedLeases, 1);
      expect(worker.received, 0);
      expect(hashTiles(doc), before);
      expect(doc.undoCount, 0);
      doc.cancel();

      final pressure = makePaper(6145, 129, 65536);
      begin(pressure, points, 7);
      final result = submit(worker, pressure, points);
      pressure.reportMemoryPressure();
      expect(await result, isFalse);
      expect(pressure.tiles, isEmpty);
      expect(pressure.undoCount, 0);
    },
  );

  test(
    '4K 2048px full stamp is not clipped to the old 96 tile limit',
    () async {
      final points = [sample(2112, 2112, 0), sample(2144, 2130, 1)];
      final ref = makePaper(4096, 4096, 2048)..inkMode = InkMode.baseline;
      final doc = makePaper(4096, 4096, 2048);
      final worker = OrderedInk()..experimentalLeaseCap = 320;
      addTearDown(worker.stop);
      begin(ref, points, 7);
      serial(ref, points);
      begin(doc, points, 7);
      expect(await submit(worker, doc, points), isTrue);
      expect(worker.peakTiles, greaterThanOrEqualTo(256));
      expect(worker.peakTiles, lessThanOrEqualTo(320));
      expect(doc.finish(), isTrue);
      expect(hashTiles(doc), hashTiles(ref));
      doc.undo();
      expect(doc.tiles, isEmpty);
      doc.redo();
      expect(hashTiles(doc), hashTiles(ref));
      print('LEASE_2048 peak=${worker.peakTiles} rasterUs=${worker.rasterUs}');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('4K actual wet contacts preserve two colors, undo and redo', () async {
    final points = [
      sample(1856, 2048, 0),
      sample(1992, 2048, 1),
      sample(2128, 2078, 2),
      sample(2256, 2112, 3),
    ];
    // Full interior pressure and 1536px span on a 4K document,
    // not the old 768x512 benchmark that clips all large brushes.
    final ref = makePaper(4096, 4096, 1536)..inkMode = InkMode.baseline;
    final doc = makePaper(4096, 4096, 1536);
    final worker = OrderedInk()..experimentalLeaseCap = 320;
    addTearDown(worker.stop);
    final initial = hashTiles(doc);
    final stages = <String>[];
    for (final (i, color) in [0xffaa532b, 0xff174fc0].indexed) {
      ref.color = doc.color = color;
      begin(ref, points, 7 + i);
      serial(ref, points);
      stages.add(hashTiles(ref));
      begin(doc, points, 7 + i);
      expect(await submit(worker, doc, points), isTrue);
      expect(worker.peakTiles, greaterThan(96));
      expect(doc.finish(), isTrue);
      expect(doc.undoCount, i + 1);
      expect(hashTiles(doc), stages.last);
    }
    expect(worker.expandedLeases, 2);
    expect(worker.fallbacks, 0);
    doc.undo();
    expect(hashTiles(doc), stages.first);
    doc.undo();
    expect(hashTiles(doc), initial);
    doc.redo();
    expect(hashTiles(doc), stages.first);
    doc.redo();
    expect(hashTiles(doc), stages.last);
    print(
      'LEASE_4K peak=${worker.peakTiles} expanded=${worker.expandedLeases} rasterUs=${worker.rasterUs} turnaroundUs=${worker.turnaroundUs} changed=${worker.received}',
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
