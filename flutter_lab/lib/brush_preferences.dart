import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'brush_catalog.dart';

class BrushPreferences {
  BrushPreferences(this.file, this.brushes);
  final File file;
  final List<LibraryBrush> brushes;
  bool finger = true;
  Future<void> _lastWrite = Future.value();

  static Future<BrushPreferences> load(Directory directory) async {
    final source = await rootBundle.loadString(
      'assets/brushes/android_presets.json',
    );
    final result = BrushPreferences(
      File('${directory.path}/brushes.json'),
      LibraryBrush.parse(source),
    );
    if (await result.file.exists()) {
      final prefs =
          jsonDecode(await result.file.readAsString()) as Map<String, dynamic>;
      result.finger = prefs['finger'] as bool? ?? true;
      final saved = prefs['presets'] as Map<String, dynamic>? ?? {};
      for (final brush in result.brushes) {
        final values = saved[brush.id];
        if (values is Map<String, dynamic>) brush.restore(values);
      }
    }
    return result;
  }

  Future<void> save() {
    final json = jsonEncode({
      'finger': finger,
      'presets': {for (final brush in brushes) brush.id: brush.preferences()},
    });
    final write = _lastWrite.then((_) async {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(file.path);
    });
    _lastWrite = write.catchError((Object _) {});
    return write;
  }
}
