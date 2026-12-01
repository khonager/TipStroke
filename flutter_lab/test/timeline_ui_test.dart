import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';

void main() {
  testWidgets('open timeline in editor, duplicate a cel, play and pause', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('timeline-screen');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/canvas'))),
    );
    for (
      var i = 0;
      i < 120 &&
          find.byKey(const ValueKey('drawing-surface')).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('drawing-surface')), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Animation timeline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byTooltip('Duplicate frame'));
    await tester.pump();
    expect(find.widgetWithText(ChoiceChip, '2'), findsOneWidget);
    await tester.tap(find.byTooltip('Play animation'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byTooltip('Pause animation'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause animation'));
    await tester.pump();
    expect(find.byTooltip('Play animation'), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  });
}
