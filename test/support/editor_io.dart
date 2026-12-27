import 'package:flutter_test/flutter_test.dart';

// Keep the fake frame clock advancing while real exit writes drain.
Future<void> pumpUntilSaved(WidgetTester tester, Future<void> pending) async {
  var done = false;
  final writes = pending.whenComplete(() => done = true);
  final elapsed = Stopwatch()..start();
  while (!done && elapsed.elapsed < const Duration(seconds: 30)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue, reason: 'Editor writes did not complete');
  await writes;
}
