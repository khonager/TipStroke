import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_lab.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_performance.dart';

void main() {
  testWidgets('Lab fits a phone, handles clear and exits during rendering', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tips = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
    final soft = BrushProbe.library(
      tips.firstWhere((b) => b.id == 'jetpack-soft-v1'),
      title: 'Soft · Original',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BrushLab(
          soft: soft,
          tips: [for (final b in tips) BrushProbe.library(b)],
        ),
      ),
    );
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Replay'))
          .onPressed,
      isNull,
    );
    for (final image in tester.widgetList<RawImage>(find.byType(RawImage))) {
      expect(image.image, isNull);
    }
    await tester.tap(find.byTooltip('Switch paper and ink'));
    await tester.pump();
    await tester.drag(find.byType(Slider), const Offset(100, 0));
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, greaterThan(.5));
    await tester.tap(find.text('Original'));
    await tester.pump();
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Soft Spray · Original'), findsOneWidget);
    await tester.ensureVisible(find.text('Sweep'));
    await tester.pump();
    await tester.tap(find.text('Sweep'));
    await tester.pump();
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pump();
    await tester.tap(find.text('CPU coverage'));
    await tester.pump();
    expect(find.text('Soft Spray · CPU coverage'), findsOneWidget);
    TextButton replay() =>
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Replay'));
    expect(replay().onPressed, isNull);
    await tester.tap(find.text('Original'));
    await tester.pump();
    expect(replay().onPressed, isNotNull);
    await tester.tap(find.text('Shader'));
    await tester.pump();
    expect(find.text('Soft Spray · Shader'), findsOneWidget);
    expect(replay().onPressed, isNull);
    await tester.tap(find.text('A/B'));
    await tester.pump();
    expect(find.byType(Slider), findsOneWidget);
    await tester.ensureVisible(find.text('Sweep'));
    await tester.pump();
    await tester.tap(find.text('Sweep'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 20));
  });
}
