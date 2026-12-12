import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets('lab exposes the drawing dock and draws through pointer input', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('ink-lab-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/lab'))),
    );
    for (
      var i = 0;
      i < 70 &&
          find.byKey(const ValueKey('drawing-surface')).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('drawing-surface')), findsOneWidget);
    for (final name in ['Eraser', 'Select', 'Tools']) {
      expect(find.byKey(ValueKey('dock-${name.toLowerCase()}')), findsOneWidget);
    }
    expect(find.bySemanticsIdentifier('editor-current-tip'), findsOneWidget);
    await tester.pumpAndSettle();
    final center = tester.getCenter(
      find.byKey(const ValueKey('drawing-surface')),
    );
    await tester.dragFrom(center, const Offset(30, 0));
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo))
          .onPressed,
      isNotNull,
    );
    final cache = File('${dir.path}/lab');
    for (int i = 0; i < 50 && !cache.existsSync(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
    }
    expect(cache.existsSync(), true);
    final restored = Sketch();
    // Tile-store reads share the pending atomic write lock. Pump the UI isolate
    // while real filesystem events and the completed writer release that lock.
    var reopened = false;
    final read = SketchStore(cache).open(restored).then((_) => reopened = true);
    for (int i = 0; i < 100 && !reopened; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(reopened, true);
    await read;
    expect(restored.tiles.any((t) => t.any((v) => v != 0)), true);
  });
}
