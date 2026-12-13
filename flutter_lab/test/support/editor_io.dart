import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';

/// Let real filesystem operations and the widget test clock both progress.
/// Windows keeps the test directory locked until the last writer closes.
Future<void> pumpUntilSaved(WidgetTester tester, Future<void> pending) async {
  var done = false;
  pending.then((_) => done = true);
  final elapsed = Stopwatch()..start();
  while (!done && elapsed.elapsed < const Duration(seconds: 20)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue, reason: 'Editor writes did not complete');
}

Future<void> closeTestEditor(WidgetTester tester) async {
  final dynamic editor = tester.state(find.byType(DrawingPage));
  await pumpUntilSaved(tester, Future.wait<void>([
    if (editor.writing != null) editor.writing as Future<void>,
    editor.preferenceWrite as Future<void>,
    if (editor.recording != null) editor.recording.drained as Future<void>,
  ]).then<void>((_) {}));
  await tester.pumpWidget(const SizedBox.shrink());
}
