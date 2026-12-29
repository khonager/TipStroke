import 'package:flutter_test/flutter_test.dart';

/// Real filesystem callbacks need event-loop turns and widget microtask pumps.
Future<void> finishIO(WidgetTester tester, Future<void> operation) async {
  var done = false;
  final result = operation.whenComplete(() => done = true);
  final elapsed = Stopwatch()..start();
  while (!done && elapsed.elapsed < const Duration(seconds: 30)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  expect(done, isTrue, reason: 'Timed out waiting for file I/O');
  await result;
}
