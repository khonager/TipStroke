import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets('lab exposes five tools and draws through pointer input', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('ink-lab-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/lab'))),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pumpAndSettle();
    for (final name in ['Pencil', 'Pen', 'Eraser', 'Smudge', 'Select']) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(find.text('Pen'));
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
    await tester.runAsync(() => SketchStore(cache).open(restored));
    expect(restored.tiles.any((t) => t.any((v) => v != 0)), true);
  });
}
