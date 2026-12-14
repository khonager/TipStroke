import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import '../test/support/canvas_snapshot.dart';

void main() {
  testWidgets('Select steady drag CPU', (t) async {
    final v = CanvasSnapshot(t);
    final seed = Sketch(width: 768, height: 768);
    seed.addImportedTiles(0, {
      for (int y = 1; y < 5; y++)
        for (int x = 1; x < 5; x++)
          y * 6 + x: Uint32List(Sketch.tilePixels)
            ..fillRange(0, Sketch.tilePixels, 0xff6699cc),
    });
    await v.open(seed);
    final doc = v.paper.widget.doc as Sketch;
    doc.selection = const Rect.fromLTWH(128, 128, 512, 512);
    await t.tap(find.byKey(const ValueKey('dock-select')));
    await t.pumpAndSettle();
    final g = await t.startGesture(v.screen(384, 384));
    await g.moveTo(v.screen(400, 384));
    await t.pump();
    for (var i = 0; i < 30; i++) await v.cycle();
    expect(doc.hasFloatingMove, isTrue);
    final points = [
      for (int i = 1; i <= 65; i++) v.screen(400 + i.toDouble(), 384),
    ];
    final times = <int>[];
    for (int i = 1; i <= 65; i++) {
      final time = Stopwatch()..start();
      await g.moveTo(points[i - 1]);
      await t.pump(const Duration(milliseconds: 16));
      if (i > 5) times.add(time.elapsedMicroseconds);
    }
    expect(doc.floatingMoveOffset.dx, closeTo(81, .001));
    times.sort();
    debugPrint(
      'Select drag (512 × 512), input and widget pump only, median ${times[30]} us p95 ${times[56]} us',
    );
    await g.cancel();
    await t.pump();
    await v.close();
  });
}
