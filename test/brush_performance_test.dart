import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_performance.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/brush_performance_dialog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/editor_chrome.dart';

void main() {
  test('tilted sweeps count toward worst time, missed marks and timeouts', () {
    const slow = BrushTiming(1, 2, 32, side: 24);
    expect(slow.limitingPath, 'side');
    expect(slow.worst, 24);
    expect(const BrushTiming(1, 2, 4, side: double.nan).empty, isTrue);
    expect(const BrushTiming(1, double.infinity, 32, side: double.infinity).timeouts, 2);
    expect(BrushProbe.builtIn('Shader', InkNib.tiltShading).testSide, isTrue);
    expect(BrushProbe.builtIn('Round', InkNib.direct).testSide, isFalse);
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  test('warnings start at half and full frame budgets', () {
    expect(BrushRating.at(8), BrushRating.smooth);
    expect(BrushRating.at(1000 / 120), BrushRating.moderate);
    expect(BrushRating.at(1000 / 60), BrushRating.heavy);
  });

  test(
    'factory tests ignore tuning and cover pixel and textured tips',
    () async {
      final shelf = await BrushPreferences(File('unused'), []).factoryShelf();
      shelf.brushes.first.size = 50;
      final fresh = await shelf.factoryShelf();
      expect(fresh.brushes.first.size, isNot(50));
      expect(
        fresh.brushes.where((b) => fresh.pixelTool(b) != null),
        hasLength(3),
      );
      for (final brush in fresh.brushes) {
        final probe = BrushProbe.library(brush, pixel: fresh.pixelTool(brush));
        final size = probe.pixel == null ? 16 : 32;
        final result = await compute(measureBrush, (
          probe: probe,
          diameter: size,
        ));
        expect(result.worst, greaterThanOrEqualTo(0));
        expect(result.side != null, probe.testSide);
      }
      expect(shelf.brushes.first.size, 50);
    },
  );

  testWidgets('meter fits a narrow screen and copies measured results', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Scaffold(
            backgroundColor: Colors.white,
            body: BrushPerformanceDialog(
              [BrushProbe.builtIn('Sketch pencil', null)],
              'Factory defaults',
              measure: (trial) async =>
                  BrushTiming(1, trial.diameter == 4096 ? 21.3 : 2, 24, side: 3),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Likely to lag'), findsOneWidget);
    expect(find.textContaining('4096 px sweep'), findsOneWidget);
    await tester.tap(find.text('Copy report'));
    await tester.pump();
    expect(copied, contains('Sketch pencil [sketch-pencil]'));
    expect(copied, contains('65536 px'));
    expect(copied, contains('side 3.00 ms'));
    expect(copied, contains('peak 24.00 ms'));
  });

  test(
    'imported tips use unsaved settings without mutating their source',
    () async {
      final shelf = await BrushPreferences(File('unused'), []).factoryShelf();
      final imported = LibraryBrush.fromPackage({
        ...shelf.brushes.last.package(),
        'id': 'imported',
        'name': 'My brush',
      });
      final source = imported.source['size'];
      imported.size = 37;
      final probe = BrushProbe.library(imported, title: 'Edited');
      expect(probe.name, 'Edited');
      expect(probe.sizes, [16, 96, 512, 1024, 4096, 65536]);
      imported.size = 1;
      expect(BrushProbe.library(imported).sizes, probe.sizes);
      expect(BrushProbe.library(imported, pixel: PixelTip.line).sizes, [
        1,
        8,
        32,
      ]);
      imported.size = 37;
      final measured = await compute(measureBrush, (
        probe: probe,
        diameter: 96,
      ));
      expect(measured.worst, greaterThanOrEqualTo(0));
      expect(imported.source['size'], source);
      expect(imported.size, 37);
    },
  );

  testWidgets('isolated peaks and missing sizes prevent a smooth rating', (
    tester,
  ) async {
    final probes = [
      BrushProbe.builtIn('Spiky', InkNib.pressure),
      BrushProbe.builtIn('Partial', InkNib.direct),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: Scaffold(
          body: BrushPerformanceDialog(
            probes,
            'Factory defaults',
            measure: (trial) async {
              if (trial.diameter == 512 && trial.probe == probes.last)
                throw StateError('failed');
              return BrushTiming(1, 2, trial.diameter == 4096 ? 30 : 4);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Frame spike'), findsOneWidget);
    expect(find.textContaining('Incomplete'), findsOneWidget);
    expect(find.textContaining('Smooth'), findsNothing);
    await tester.tap(find.text('Spiky'));
    await tester.pumpAndSettle();
    expect(find.text('65536'), findsOneWidget);
    expect(find.text('30.00'), findsOneWidget);
  });

  test('oversized scattered stamps that miss the canvas have no p95', () async {
    final factory = await BrushPreferences(File('unused'), []).factoryShelf();
    final tip = factory.brushes.singleWhere(
      (b) => b.id == 'experimental-embers-v1',
    );
    final timing = await compute(measureBrush, (
      probe: BrushProbe.library(tip),
      diameter: 65536,
    ));
    expect(timing.empty, isTrue);
    expect(timing.worst, lessThan(0));
  });

  testWidgets(
    'empty passes never earn Smooth and incomplete paths show counts',
    (tester) async {
      final probes = [
        BrushProbe.builtIn('Blank', InkNib.direct),
        BrushProbe.builtIn('Timed', InkNib.pressure),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushPerformanceDialog(
              probes,
              'Factory defaults',
              measure: (trial) async => trial.probe == probes.first
                  ? const BrushTiming(double.nan, double.nan, .01)
                  : const BrushTiming(double.infinity, 1, 39, curveFrames: 17),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No mark on canvas'), findsOneWidget);
      expect(find.textContaining('Smooth'), findsNothing);
      await tester.tap(find.text('Timed'));
      await tester.pumpAndSettle();
      expect(find.text('limit 17/48'), findsWidgets);
    },
  );

  testWidgets('a batch sorts by cost and continues past failed tests', (
    tester,
  ) async {
    final probes = [
      BrushProbe.builtIn('Quick', InkNib.direct),
      BrushProbe.builtIn('Broken', InkNib.chisel),
      BrushProbe.builtIn('Slow', InkNib.pressure),
      BrushProbe.builtIn('Huge', InkNib.tiltShading),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: Scaffold(
          body: BrushPerformanceDialog(
            probes,
            'Visible brushes',
            measure: (probe) async => switch (probe.probe.name) {
              'Quick' => const BrushTiming(1, 1, 1),
              'Slow' => const BrushTiming(10, 2, 12),
              'Huge' =>
                probe.diameter == 65536
                    ? const BrushTiming(double.infinity, 1, 1)
                    : const BrushTiming(1, 1, 1),
              _ => throw StateError('unavailable'),
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Smooth'), findsOneWidget);
    expect(find.textContaining('May lag'), findsOneWidget);
    expect(find.textContaining('Test exceeded'), findsOneWidget);

    expect(
      tester.getTopLeft(find.text('Slow')).dy,
      lessThan(tester.getTopLeft(find.text('Quick')).dy),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.textContaining('Test failed'), findsOneWidget);
  });
}
