import 'dart:convert';
import 'dart:io';
import 'brush_catalog.dart';
import 'sketch.dart' show DrawingTool, InkNib, PixelTip;

const penNibLabels = {
  InkNib.direct: 'Direct round',
  InkNib.stabilized: 'Stabilized round',
  InkNib.pressure: 'Pressure pen',
  InkNib.chisel: 'Chisel',
  InkNib.tiltShading: 'Tilt shader',
};

String tipKey(Object tip, bool erasing) {
  final id = switch (tip) {
    LibraryBrush b => 'brush:${b.id}',
    PixelTip p => 'brush:${p.id}',
    InkNib n => 'nib:${n.name}',
    DrawingTool t => t.name,
    _ => throw ArgumentError.value(tip),
  };
  return '${erasing ? "erase" : "draw"}:$id';
}

/// Local totals. Within each year insertion order is last-use order.
/// No stroke samples, artwork or project paths are recorded.
class StudioActivity {
  StudioActivity(this.file);
  final File file;
  final _years = <int, Map<String, int>>{};
  static final _open = <String, Future<StudioActivity>>{};

  static Future<StudioActivity> open(Directory root) {
    final path = '${root.absolute.path}/studio-activity.json';
    return _open.putIfAbsent(path, () => read(File(path)));
  }

  static Future<StudioActivity> read(File file) async {
    final data = StudioActivity(file);
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is Map) {
        for (final entry in raw.entries) {
          final year = int.tryParse(entry.key);
          if (year == null || entry.value is! Map) continue;
          data._years[year] = {
            for (final e in (entry.value as Map).entries)
              if (e.value is int && e.value > 0)
                e.key as String: e.value as int,
          };
        }
      }
    } on FileSystemException {
      // First launch or unavailable storage.
    } on FormatException {
      // A damaged summary must not block opening the drawing.
    }
    return data;
  }

  Iterable<int> get years => _years.keys;
  Map<String, int> totals([int? year]) {
    final counts = <String, int>{};
    for (final y in years.toList()..sort()) {
      if (year != null && y != year) continue;
      for (final e in _years[y]!.entries) {
        counts[e.key] = (counts.remove(e.key) ?? 0) + e.value;
      }
    }
    return counts;
  }

  void record(Iterable<String> keys, {DateTime? at}) {
    final counts = _years.putIfAbsent((at ?? DateTime.now()).year, () => {});
    for (final key in keys) {
      counts[key] = (counts.remove(key) ?? 0) + 1;
    }
    _save();
  }

  void forgetRecipients(int year) {
    _years[year]?.removeWhere((k, _) => k.startsWith('person:'));
    _save();
  }

  void _save() {
    _dirty = true;
    _writing ??= _flush();
  }

  bool _dirty = false;
  Future<void>? _writing;
  Future<void> get drained => _writing ?? Future.value();
  Future<void> _flush() async {
    try {
      final temp = File('${file.path}.tmp');
      while (_dirty) {
        _dirty = false;
        await Future<void>.value();
        final data = jsonEncode({
          for (final e in _years.entries) e.key.toString(): e.value,
        });
        await temp.writeAsString(data);
        await temp.rename(file.path);
      }
    } on FileSystemException {
      // Keep totals in memory and retry with the next edit.
    } finally {
      _writing = null;
    }
  }
}
