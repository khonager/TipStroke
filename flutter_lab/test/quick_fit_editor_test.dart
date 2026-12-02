import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/tip_controls.dart';

void main() {
  testWidgets('a quick inward pinch fits and a held pinch keeps its zoom', (
    tester,
  ) async {
    rootBundle.evict('assets/brushes/android_presets.json');
    tester.view.physicalSize = const Size(760, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final dir = Directory.systemTemp.createTempSync('tipstroke-quick-fit');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(
        home: DrawingPage(
          sketchFile: File('${dir.path}/sketch'),
          brushDirectory: dir,
        ),
      ),
    );
    final surface = find.byKey(const ValueKey('drawing-surface'));
    final library = find.widgetWithIcon(IconButton, Icons.brush_outlined);
    for (var i = 0; i < 100; i++) {
      if (surface.evaluate().isNotEmpty &&
          library.evaluate().isNotEmpty &&
          tester.widget<IconButton>(library).onPressed != null) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final center = tester.getCenter(surface), area = tester.getSize(surface);
    final doc = tester.widget<TipControls>(find.byType(TipControls)).doc;
    final fit = math.min(
      (area.width - 16) / doc.width,
      (area.height - 16) / doc.height,
    );

    Future<void> pinch(double from, double to, int releaseMs) async {
      final a = await tester.startGesture(center - Offset(from, 0));
      final b = await tester.startGesture(center + Offset(from, 0));
      await a.moveTo(
        center - Offset(to, 0),
        timeStamp: const Duration(milliseconds: 50),
      );
      await b.moveTo(
        center + Offset(to, 0),
        timeStamp: const Duration(milliseconds: 60),
      );
      await a.up(timeStamp: Duration(milliseconds: releaseMs));
      await b.up(timeStamp: Duration(milliseconds: releaseMs + 1));
      await tester.pumpAndSettle();
    }

    await pinch(100, 50, 450);
    await tester.tapAt(center + Offset(100 * fit, 0));
    await tester.pumpAndSettle();
    expect(doc.read(doc.width ~/ 2 + 200, doc.height ~/ 2), isNot(0));
    expect(doc.read(doc.width ~/ 2 + 100, doc.height ~/ 2), 0);

    await pinch(100, 50, 100);
    await tester.tapAt(center + Offset(100 * fit, 0));
    await tester.pumpAndSettle();
    expect(doc.read(doc.width ~/ 2 + 100, doc.height ~/ 2), isNot(0));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
