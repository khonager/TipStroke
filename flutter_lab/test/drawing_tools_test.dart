import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets('draw, cancel and push using the shipped drawing tool controls', (
    t,
  ) async {
    rootBundle.evict('assets/brushes/android_presets.json');
    final d = Directory.systemTemp.createTempSync('tipstroke-pixel-tools');
    addTearDown(() => d.deleteSync(recursive: true));
    final file = File('${d.path}/art');
    await t.pumpWidget(
      MaterialApp(
        home: DrawingPage(sketchFile: file, brushDirectory: d),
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
    await t.tap(find.byTooltip('Canvas actions'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Drawing tools'));
    await t.tap(find.text('Drawing tools'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lasso fill'));
    await t.pumpAndSettle();
    final c = t.getCenter(surface), area = t.getSize(surface);
    final scale = math.min((area.width - 16) / 768, (area.height - 16) / 1024);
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
      for (int i = 0; i < 20; i++) {
        await cycle();
      }
      final s = Sketch();
      var done = false;
      final f = SketchStore(file).open(s).then((_) => done = true);
      for (int i = 0; i < 100 && !done; i++) {
        await cycle();
      }
      expect(done, true);
      await f;
      return s;
    }

    final before = await read();
    expect(before.read(384, 512) >>> 24, 255);
    await t.longPress(find.text('Lasso fill'));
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
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
  });
}
