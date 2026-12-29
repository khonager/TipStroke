// Run from the repository root with: flutter test tool/capacity_benchmark_test.dart -r expanded
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void stroke(Sketch sketch, Offset start, Offset end) {
  sketch.start(start, 1, 0, 0);
  sketch.extend(end, 1, 0, 0);
  expect(sketch.finish(), isTrue);
}

// Compare the full document after cycling every retained change, then after
// compressing to a real file and opening it in a new document instance.
Map<String, Object> verifyHistoryAndSave(Sketch sketch, Directory dir) {
  final expected = sketch.encode();
  final history = sketch.undoCount;
  final cycle = Stopwatch()..start();
  for (var i = 0; i < history; i++) {
    sketch.undo();
  }
  expect(sketch.canUndo, isFalse);
  expect(sketch.redoCount, history);
  for (var i = 0; i < history; i++) {
    sketch.redo();
  }
  cycle.stop();
  expect(sketch.redoCount, 0);
  expect(listEquals(sketch.encode(), expected), isTrue);
  final file = File('${dir.path}/sketch.bin');
  final save = Stopwatch()..start();
  file.writeAsBytesSync(zlib.encode(sketch.encode()), flush: true);
  save.stop();
  final reopen = Stopwatch()..start();
  final restored = Sketch()
    ..load(Uint8List.fromList(zlib.decode(file.readAsBytesSync())));
  reopen.stop();
  expect(listEquals(restored.encode(), expected), isTrue);
  return {
    'retainedUndoRedo': history,
    'cycleMs': cycle.elapsedMilliseconds,
    'tileCount': sketch.allocatedTileCount,
    'rawBytes': expected.length,
    'fileBytes': file.lengthSync(),
    'saveMs': save.elapsedMilliseconds,
    'reopenMs': reopen.elapsedMilliseconds,
  };
}

Map<String, Object> layeredDocument(
  int edge,
  int layers,
  Directory dir, {
  bool dense = false,
}) {
  final sketch = Sketch(width: edge, height: edge)..tool = DrawingTool.pen;
  final paint = Stopwatch()..start();
  for (var layer = 0; layer < layers; layer++) {
    if (layer > 0) expect(sketch.addLayer(), isTrue);
    expect(sketch.activeLayer, layer);
    sketch.color = 0xff000000 | ((layer + 23) * 237419 & 0xffffff);
    if (dense) {
      // Multiple overlapping horizontal passes reach every tile of every layer.
      sketch.size = 72;
      for (var y = 0; y <= edge; y += 48) {
        stroke(
          sketch,
          Offset(0, y.toDouble()),
          Offset(edge - 1.0, y.toDouble()),
        );
      }
    } else {
      sketch.size = 14;
      final x = ((layer * 937 + 20) % (edge - 320)).toDouble();
      final y = ((layer * 617 + 20) % (edge - 200)).toDouble();
      stroke(sketch, Offset(x, y), Offset(x + 300, y + 160));
    }
  }
  // One additional edge-to-edge 72 px stroke and a smudge on the top layer.
  sketch.size = 72;
  sketch.color = 0xff158a8a;
  final middle = edge / 2;
  stroke(sketch, Offset(0, middle), Offset(edge - 1.0, middle));
  sketch.tool = DrawingTool.smudge;
  stroke(sketch, Offset(middle, middle), Offset(middle + 40, middle + 90));
  paint.stop();
  expect(sketch.layerCount, layers);
  final composite = Stopwatch()..start();
  var visibleTileCount = 0;
  for (int index = 0; index < sketch.tileCount; index++) {
    if (sketch.compositeTile(index) != null) visibleTileCount++;
  }
  composite.stop();
  expect(visibleTileCount, greaterThan(0));
  return {
    'kind': dense ? 'dense painted layers' : 'sparse painted layers',
    'edge': edge,
    'layers': layers,
    'paintMs': paint.elapsedMilliseconds,
    'compositeAllMs': composite.elapsedMilliseconds,
    'visibleTiles': visibleTileCount,
    ...verifyHistoryAndSave(sketch, dir),
  };
}

Map<String, Object> historyDocument({
  required bool wide,
  required Directory dir,
}) {
  const edge = 4096;
  final sketch = Sketch(width: edge, height: edge)
    ..tool = DrawingTool.pen
    ..size = wide ? 24 : 6;
  final count = wide ? 40 : 400;
  final times = <int>[];
  for (var i = 0; i < count; i++) {
    final start = wide ? const Offset(0, 64) : const Offset(64, 64);
    final end = wide ? const Offset(edge - 1, 64) : start;
    sketch.color = i.isEven ? 0xffb52c30 : 0xff193c7c;
    final clock = Stopwatch()..start();
    stroke(sketch, start, end);
    times.add(clock.elapsedMicroseconds);
  }
  times.sort();
  return {
    'kind': wide ? 'full-width 24px line' : '6px tap',
    'edge': edge,
    'edits': count,
    'medianStrokeUs': times[times.length ~/ 2],
    'p95StrokeUs': times[math.max(0, (times.length * .95).ceil() - 1)],
    ...verifyHistoryAndSave(sketch, dir),
  };
}

void main() {
  test(
    'large sparse canvas retains and replays strokes with a mobile memory allowance',
    () {
      final dir = Directory.systemTemp.createTempSync('tipstroke-sparse-undo-');
      addTearDown(() => dir.deleteSync(recursive: true));
      for (final allowance in [null, 32 * 1024 * 1024]) {
        final doc = Sketch(width: 8192, height: 8192)
          ..layerMemoryAllowance = allowance
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..size = 24;
        for (var i = 0; i < 32; i++) {
          doc.color = i.isEven ? 0xffb52c30 : 0xff193c7c;
          stroke(doc, const Offset(128, 64), const Offset(4095, 64));
        }
        final result = verifyHistoryAndSave(doc, dir);
        print(
          jsonEncode({
            'canvas': 8192,
            'mobileLayerAllowanceBytes': allowance,
            ...result,
          }),
        );
        if (allowance != null) expect(doc.undoCount, 32);
      }
    },
  );

  test('lab canvas, layer, history and disk round trips under load', () {
    final dir = Directory.systemTemp.createTempSync('tipstroke-capacity-');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final (edge, layers) in [
      (1024, 1),
      (2048, 4),
      (4096, 16),
      (8192, 64),
    ]) {
      print(jsonEncode(layeredDocument(edge, layers, dir)));
    }
    for (final (edge, layers) in [(1024, 4), (2048, 8)]) {
      print(jsonEncode(layeredDocument(edge, layers, dir, dense: true)));
    }
    for (final wide in [false, true]) {
      print(jsonEncode(historyDocument(wide: wide, dir: dir)));
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
