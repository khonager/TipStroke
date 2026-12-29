import 'dart:convert';
import 'dart:io';

/// A null limit follows the app setting, zero keeps every step, and positive
/// limits pause after a complete step. Never remove previously recorded work.
class ProgressSettings {
  const ProgressSettings({this.limitMB, this.warnMB, this.remindAt = 0});

  static const mb = 1000000;
  static const defaultWarning = 100;
  static const off = -1;
  static const sizes = [50, 100, 250, 500, 1000, 2000];
  final int? limitMB, warnMB;
  final int remindAt;

  static File _file(Directory root) =>
      File('${root.path}/progress-settings.json');

  static Future<ProgressSettings> read(
    Directory root, {
    bool drawing = false,
  }) async {
    final file = _file(root);
    if (!await file.exists()) {
      if (drawing && await File('${root.path}/unlimited').exists()) {
        return const ProgressSettings(limitMB: 0);
      }
      return const ProgressSettings();
    }
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map) {
        final limit = data['limitMB'],
            warn = data['warnMB'],
            next = data['remindAt'];
        return ProgressSettings(
          limitMB: limit is int && [off, 0, ...sizes].contains(limit)
              ? limit
              : null,
          warnMB: warn is int && sizes.contains(warn) ? warn : null,
          remindAt: next is int && next > 0 ? next : 0,
        );
      }
    } on FormatException {
      // A damaged preference must not prevent replay of saved steps.
    }
    return const ProgressSettings();
  }

  Future<void> save(Directory root) async {
    await root.create(recursive: true);
    final file = _file(root);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({'limitMB': limitMB, 'warnMB': warnMB, 'remindAt': remindAt}),
      flush: true,
    );
    await temp.rename(file.path);
  }
}
