// Opt in with --dart-define=TIPSTROKE_WORKER_PROBE=true. No editor path
// changes. Only single, axis-aligned, opaque-color dry stamps qualify here.
import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_cases.dart';
import 'package:ink_lab/sketch.dart';

const side = Sketch.tileSize, cols = 8, rows = 6;
const center = Offset(450.625, 320.75);
typedef _Request = ({Offset at, int size, List<Uint32List> old});
typedef _Result = ({List<Uint32List?> pixels, int micros});

Sketch _surface(int w, int h, List<Uint32List> old) =>
    Sketch(width: w * side, height: h * side)..addImportedTiles(0, old.asMap());

void _dab(Sketch s, LibraryBrush brush, Offset at, int size) {
  s
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..size = size.toDouble()
    ..color = 0xff19c95b
    ..start(at, .92, .32, .1, colorSeed: 0x54a13)
    ..finish();
}

void _worker((SendPort, LibraryBrush) start) {
  final (out, brush) = start;
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  inbox.listen((dynamic input) {
    final watch = Stopwatch()..start();
    final request = input as _Request;
    final old = request.old;
    final doc = _surface(old.length, 1, old);
    _dab(doc, brush, request.at, request.size);
    final pixels = <Uint32List?>[];
    for (int i = 0; i < old.length; i++) {
      final tile = doc.rawPaintTile(i, 0);
      pixels.add(identical(tile, old[i]) ? null : tile);
    }
    out.send((pixels: pixels, micros: watch.elapsedMicroseconds));
  });
}

void _compare(Sketch original, Sketch other) {
  for (int k = 0; k < cols * rows; k++) {
    final a = original.rawPaintTile(k, 0)!, b = other.rawPaintTile(k, 0)!;
    if (identical(a, b)) continue;
    for (int j = 0; j < a.length; j++) {
      if (a[j] != b[j]) fail('Tile $k, pixel $j: ${a[j]} vs ${b[j]}');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'bounded isolate strips vs inline Sketch dry impression',
    () async {
      // Local grain phase is independent of the strip origin. Copy no document,
      // UI closures or history to the isolate. Each side uses the real sampler.
      final brush = inkCases(
        [],
        stress: false,
      ).firstWhere((c) => c.id == 'texture-512').brush..grainOnCanvas = false;
      final old = List.generate(
        cols * rows,
        (k) => Uint32List.fromList([
          for (int j = 0; j < Sketch.tilePixels; j++)
            (j % 3 == 0 ? 0xff000000 : 0x8c000000) |
                ((j * 13 + k * 23) & 0xffffff),
        ]),
      );
      final port = ReceivePort();
      final replies = StreamIterator<dynamic>(port);
      final launch = Stopwatch()..start();
      final isolate = await Isolate.spawn(_worker, (
        port.sendPort,
        brush,
      ), onError: port.sendPort);
      addTearDown(() {
        isolate.kill(priority: Isolate.immediate);
        port.close();
      });
      expect(await replies.moveNext(), true);
      final requests = replies.current as SendPort;
      print('Dry worker startup ${launch.elapsedMicroseconds} us');
      print(
        'Medians in us: size, tiles/batch (0=inline), requests, sent KiB, returned KiB, elapsed, worker, host, longest host burst',
      );
      for (final size in [96, 512, 1024, 65536]) {
        // This recipe only shrinks with pressure and jitter.
        final r = size / 2 + 1;
        final left = math.max(0, ((center.dx - r) / side).floor());
        final top = math.max(0, ((center.dy - r) / side).floor());
        final right = math.min(cols, ((center.dx + r) / side).ceil());
        final bottom = math.min(rows, ((center.dy + r) / side).ceil());
        final expected = _surface(cols, rows, old);
        _dab(expected, brush, center, size);
        expect(expected.undoCount, 1);
        final samples = {
          for (final n in [0, 2, 4]) n: <List<int>>[],
        };
        for (int pass = -2; pass < 7; pass++) {
          for (int step = 0; step < 3; step++) {
            final batch = const [0, 2, 4][(pass + step + 3) % 3];
            final target = _surface(cols, rows, old);
            int host = 0, peak = 0, work = 0, count = 0, sent = 0, returned = 0;
            final timer = Stopwatch()..start();
            if (batch == 0) {
              _dab(target, brush, center, size);
              host = peak = timer.elapsedMicroseconds;
            } else {
              // Time synchronous host code between consecutive await points.
              // Transport itself and isolate scheduling are in elapsed time.
              int resumed = 0;
              void account() {
                final burst = timer.elapsedMicroseconds - resumed;
                host += burst;
                peak = math.max(peak, burst);
              }

              for (int y = top; y < bottom; y++) {
                for (int x = left; x < right; x += batch) {
                  final index = y * cols + x;
                  final n = math.min(batch, right - x);
                  final input = [
                    for (int i = 0; i < n; i++)
                      target.rawPaintTile(index + i, 0)!,
                  ];
                  requests.send((
                    at:
                        center -
                        Offset(x * side.toDouble(), y * side.toDouble()),
                    size: size,
                    old: input,
                  ));
                  account();
                  if (!await replies.moveNext()) fail('Worker stopped');
                  resumed = timer.elapsedMicroseconds;
                  final result = replies.current as _Result;
                  work += result.micros;
                  count++;
                  sent += n * Sketch.tilePixels * 4 ~/ 1024;
                  // Include a host copy and dirty tile publication. These
                  // private surfaces deliberately do not install editor undo.
                  target.addImportedTiles(0, {
                    for (int i = 0; i < n; i++)
                      if (result.pixels[i] case final tile?)
                        index + i: Uint32List.fromList(tile),
                  });
                  for (final tile in result.pixels) {
                    if (tile != null) returned += tile.lengthInBytes ~/ 1024;
                  }
                }
              }
              account();
            }
            timer.stop();
            _compare(expected, target);
            if (pass >= 0) {
              samples[batch]!.add([
                count,
                sent,
                returned,
                timer.elapsedMicroseconds,
                work,
                host,
                peak,
              ]);
            }
          }
        }
        for (final sample in samples.entries) {
          final values = sample.value;
          final medians = [
            for (int k = 0; k < 7; k++)
              (values.map((v) => v[k]).toList()..sort())[3],
          ];
          print('DRY $size ${sample.key} ${medians.join(' ')}');
        }
      }
    },
    skip: !const bool.fromEnvironment('TIPSTROKE_WORKER_PROBE'),
    timeout: Timeout(Duration(minutes: 2)),
  );
}
