import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Disposing the board can leave thumbnail reads awaiting an I/O completion.
// A single long runAsync sleep cannot run their fake-clock continuations.
// Drain those between real I/O turns. Windows rejects deletion of open files.
Future<void> disposePrototypeFixture(WidgetTester t, Directory support) async {
  await t.pumpWidget(const SizedBox.shrink());
  for (var attempt = 0; ; attempt++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await t.pump(const Duration(milliseconds: 16));
    try {
      support.deleteSync(recursive: true);
      break;
    } on FileSystemException catch (error) {
      if (!Platform.isWindows ||
          error.osError?.errorCode != 32 ||
          attempt >= 79) {
        rethrow;
      }
    }
  }
  expect(support.existsSync(), isFalse);
}
