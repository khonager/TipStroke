import 'dart:io';

import 'package:flutter/foundation.dart';

/// Windows ships the tools in the app bundle. Never search the working
/// directory or PATH there, even when the installed bundle is incomplete.
enum DesktopTool {
  ffmpeg,
  ffprobe,
  ffplay;

  // The Flutter test host lives outside the staged Windows release.
  @visibleForTesting
  static File? debugExecutable;

  Future<String> resolve() async {
    if (!Platform.isWindows) return name;
    final app =
        (kDebugMode ? debugExecutable : null) ??
        File(Platform.resolvedExecutable);
    final tool = File.fromUri(
      app.absolute.parent.uri.resolve('media/$name.exe'),
    );
    if (!await tool.exists()) {
      throw StateError(
        'TipStroke is missing media/$name.exe. '
        'Reinstall the complete Windows app, including its media folder.',
      );
    }
    return tool.path;
  }
}
