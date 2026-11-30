// flutter test tool/incremental_save_benchmark_test.dart -r expanded
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

List<int> pack(Uint8List raw) => zlib.encode(raw);

void main() {
  test('8K sparse canvas successive one-tile autosaves', () async {
    final dir = Directory.systemTemp.createTempSync('autosave-benchmark');
    addTearDown(() => dir.deleteSync(recursive: true));
    final old = File('${dir.path}/old.bin');
    final current = File('${dir.path}/project/sketch.bin');
    final store = SketchStore(current);
    final doc = Sketch(width: 8192, height: 8192)
      ..tool = DrawingTool.pen
      ..size = 8;
    void dab(int x, int y) {
      doc.start(Offset(x.toDouble(), y.toDouble()), 1, 0, 0);
      doc.finish();
    }

    for (var i = 0; i < 368; i++) {
      dab((i % 32) * 256 + 15, (i ~/ 32) * 256 + 15);
    }
    Future<void> oldSave() async {
      final encoded = await compute(pack, doc.encode());
      final tmp = File('${old.path}.tmp');
      await tmp.writeAsBytes(encoded, flush: true);
      await tmp.rename(old.path);
    }

    Map<String, int> summarize(List<int> us) {
      us.sort();
      return {'medianUs': us[us.length ~/ 2], 'maxUs': us.last};
    }

    Future<int> measure(Future<void> Function() op) async {
      final watch = Stopwatch()..start();
      await op();
      return watch.elapsedMicroseconds;
    }

    await store.save(doc);
    await oldSave();
    final classic = <int>[], incremental = <int>[];
    for (var i = 0; i < 12; i++) {
      doc.color = i.isEven ? 0xff335599 : 0xff443355;
      dab(22 + i, 34);
      if (i.isEven) {
        classic.add(await measure(oldSave));
        incremental.add(await measure(() => store.save(doc)));
      } else {
        incremental.add(await measure(() => store.save(doc)));
        classic.add(await measure(oldSave));
      }
    }
    final reopened = Sketch();
    await SketchStore(current).open(reopened);
    expect(reopened.encode(), doc.encode());
    print(
      jsonEncode({
        'canvas': 8192,
        'layers': 1,
        'paintedTiles': doc.allocatedTileCount,
        'editedTilesPerSave': 1,
        'samples': 12,
        'legacy': summarize(classic),
        'incremental': summarize(incremental),
      }),
    );
  });
}
