import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/studio_activity.dart';
import 'package:ink_lab/year_review.dart';

void main() {
  testWidgets('review separates tool totals by year on a narrow phone', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(340, 620));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final dir = Directory.systemTemp.createTempSync('review');
    addTearDown(() => dir.deleteSync(recursive: true));
    final activity = StudioActivity(File('${dir.path}/review'));
    await t.runAsync(() async {
      activity.record(['tool:Brush', 'draw:a'], at: DateTime(2020));
      activity.record(['tool:Smudge'], at: DateTime(2019));
      await activity.drained;
    });
    await t.pumpWidget(
      MaterialApp(
        home: YearReview(
          projects: const {},
          activity: activity,
          names: const {'draw:a': 'Dry ink'},
        ),
      ),
    );
    await t.tap(find.byTooltip('Choose year'));
    await t.pumpAndSettle();
    await t.tap(find.text('2020'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tools'));
    await t.pumpAndSettle();
    expect(find.text('Dry ink'), findsOneWidget);
    expect(find.text('Smudge'), findsNothing);
    expect(find.text('tip stroke'), findsOneWidget);
  });
}
