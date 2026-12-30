import 'dart:io';

// Only retry Windows sharing violations on test-owned temporary directories.
Future<void> removeWindowsScratch(Directory directory) async {
  for (int attempt = 0; ; attempt++) {
    try {
      await directory.delete(recursive: true);
      return;
    } on FileSystemException catch (e) {
      if (!Platform.isWindows || e.osError?.errorCode != 32 || attempt >= 10) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
}
