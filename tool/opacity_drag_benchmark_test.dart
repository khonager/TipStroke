// flutter test tool/opacity_drag_benchmark_test.dart -r expanded
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_diagnostics.dart';
import 'package:ink_lab/sketch.dart';

import '../test/support/canvas_snapshot.dart';

void main() {
  testWidgets('drag layer opacity over 16 overlapping paint tiles', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final sketch = Sketch(width: 512, height: 512);
    const layers = int.fromEnvironment(
      'TIPSTROKE_BENCHMARK_LAYERS',
      defaultValue: 2,
    );
    final adjusted = layers ~/ 2;
    for (var layer = 0; layer < layers; layer++) {
      if (layer > 0) sketch.addLayer();
      final tiles = <int, Uint32List>{};
      for (var index = 0; index < sketch.tileCount; index++) {
        final pixels = Uint32List(Sketch.tilePixels);
        for (var i = 0; i < pixels.length; i++) {
          final alpha = (i * 3 + index * 19) & 255;
          pixels[i] =
              alpha << 24 |
              ((i * 1981 + index * 17 + layer * 38133) & 0xffffff);
        }
        tiles[index] = pixels;
      }
      sketch.addImportedTiles(layer, tiles);
    }

    sketch.selectLayer(adjusted);
    final view = CanvasSnapshot(tester);
    await view.open(sketch);
    await tester.tap(find.byTooltip('Canvas actions'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Diagnostics'));
    await tester.tap(find.text('Diagnostics'));
    await tester.pumpAndSettle();
    final diagnostics = tester.widget<CanvasDiagnostics>(
      find.byType(CanvasDiagnostics),
    );
    await tester.tap(find.byTooltip('Layers'));
    await tester.pumpAndSettle();
    final slider = find
        .descendant(
          of: find.byKey(const ValueKey('layers-palette')),
          matching: find.byType(Slider),
        )
        .first;
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    expect(slider.hitTestable(), findsOneWidget);
    final track = tester.getRect(slider);
    // A user opens Layers, finds the slider, then starts the first drag.
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
    }
    final initialUploads = diagnostics.measurements.textures;
    final gesture = await tester.startGesture(track.center);
    Future<void> move(double fraction) async {
      await gesture.moveTo(
        Offset(track.left + track.width * fraction, track.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 16));
      for (var i = 0; i < 80 && view.paper.pending.isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump();
      }
      expect(view.paper.pending, isEmpty);
    }

    for (var i = 0; i < 20; i++) {
      await move(.15 + i / 30);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
    }
    print(
      'First 20 slider moves: ${diagnostics.measurements.textures - initialUploads} texture uploads',
    );
    expect(diagnostics.doc.previewingLayerOpacity, isTrue);
    final before = diagnostics.measurements.textures;
    final times = <int>[];
    for (var pass = 0; pass < 4; pass++) {
      final clock = Stopwatch()..start();
      for (var i = 0; i < 32; i++) {
        final fraction = .15 + i * .7 / 31;
        await move(pass.isEven ? fraction : 1 - fraction);
      }
      times.add(clock.elapsedMicroseconds);
    }
    print(
      '128 slider moves: ${diagnostics.measurements.textures - before} texture uploads, '
      '32 moves per batch in microseconds: $times',
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(diagnostics.doc.previewingLayerOpacity, isFalse);
    expect(diagnostics.doc.layerOpacity(adjusted), lessThan(.5));
    await tester.pumpWidget(const SizedBox());
    await view.cycle();
  });
}
