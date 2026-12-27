import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'package:ink_lab/drawing_time.dart';

import 'support/canvas_snapshot.dart';
import 'support/pending_io.dart';

void main() {
  testWidgets('draw, cancel and push using the shipped drawing tool controls', (
    t,
  ) async {
    rootBundle.evict('assets/brushes/android_presets.json');
    final d = Directory.systemTemp.createTempSync('tipstroke-pixel-tools');
    addTearDown(() => d.deleteSync(recursive: true));
    final file = File('${d.path}/art');
    final clock = DrawingTime(d);
    await t.pumpWidget(
      MaterialApp(
        home: DrawingPage(sketchFile: file, brushDirectory: d, drawingTime: clock),
      ),
    );
    final surface = find.byKey(const ValueKey('drawing-surface'));
    Future<void> cycle() async {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }

    for (int i = 0; i < 100 && surface.evaluate().isEmpty; i++) {
      await cycle();
    }
    await t.tap(find.byKey(const ValueKey('dock-tools')));
    await t.pumpAndSettle();
    await t.tap(find.text('Lasso fill'));
    await t.pumpAndSettle();
    final c = t.getCenter(surface), area = t.getSize(surface);
    final scale = math.min(area.width / 768, area.height / 1024);
    Offset screen(int x, int y) =>
        c + Offset((x - 384) * scale, (y - 512) * scale);
    Future<void> trace(bool cancelled) async {
      final g = await t.startGesture(screen(376, 496));
      await g.moveTo(screen(392, 496));
      await g.moveTo(screen(392, 528));
      await g.moveTo(screen(376, 528));
      if (cancelled) {
        await g.cancel();
      } else {
        await g.up();
      }
      await t.pump();
    }

    bool canUndo() =>
        t
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo))
            .onPressed !=
        null;
    await trace(true);
    expect(canUndo(), false);
    await trace(false);
    expect(canUndo(), true);
    Future<Sketch> read() async {
      final dynamic editor = t.state(find.byType(DrawingPage));
      if (editor.writing case final Future<void> save) await finishIO(t, save);
      final s = Sketch();
      await t.runAsync(() async {
        expect(await SketchStore(file).open(s), isTrue);
      });
      return s;
    }

    final before = await read();
    expect(before.read(384, 512) >>> 24, 255);
    expect(find.byKey(const ValueKey('dock-eraser')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('dock-tools')));
    await t.pumpAndSettle();
    await t.tap(find.text('Color push'));
    await t.pumpAndSettle();
    final g = await t.startGesture(screen(387, 510));
    await g.moveTo(screen(399, 510));
    await t.pump();
    await g.up();
    await t.pump();
    final pushed = await read();
    expect(pushed.read(396, 510) >>> 24, greaterThan(0));
    expect(before.read(396, 510), 0);
    await t.tap(find.byTooltip('Undo'));
    await t.pump();
    expect((await read()).encode(), orderedEquals(before.encode()));
    // Windows requires the final editor and timer writes to close first.
    await CanvasSnapshot(t).close();
    await finishIO(t, clock.pause());
  });
}
