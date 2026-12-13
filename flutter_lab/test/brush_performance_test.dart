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
        final ms = await compute(
          measureBrush,
          BrushProbe.library(brush, pixel: fresh.pixelTool(brush)),
        );
        expect(ms, greaterThanOrEqualTo(0));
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
              measure: (_) async => 21.3,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Likely to lag'), findsOneWidget);
    expect(find.textContaining('9 px'), findsOneWidget);
    await tester.tap(find.text('Copy report'));
    await tester.pump();
    expect(copied, contains('Sketch pencil [sketch-pencil]'));
    expect(copied, contains(' ms'));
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
      expect(probe.size, 37);
      expect((await compute(measureBrush, probe)).isFinite, isTrue);
      expect(imported.source['size'], source);
      expect(imported.size, 37);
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
            measure: (probe) async => switch (probe.name) {
              'Quick' => 1,
              'Slow' => 10,
              'Huge' => double.infinity,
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
    expect(find.textContaining('Test failed'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Slow')).dy,
      lessThan(tester.getTopLeft(find.text('Quick')).dy),
    );
  });
}
