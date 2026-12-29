import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Local, per-project elapsed milliseconds. A book shares one clock across pages.
/// No drawing samples, wall-clock timestamps, paths or names go into the file.
class DrawingTime {
  DrawingTime(
    this.directory, {
    Duration Function()? elapsed,
    DateTime Function()? now,
  }) : _elapsed = elapsed ?? _stopwatch(),
       _now = now ?? DateTime.now;

  static Duration Function() _stopwatch() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  static const filename = 'active-time.json';
  static const idle = Duration(minutes: 2);
  final Directory directory;
  final Duration Function() _elapsed;
  final DateTime Function() _now;
  final seconds = ValueNotifier<int?>(null);
  int _baseline = 0, _session = 0;
  int _ticks = 0;
  Timer? _timer;

  Future<void> restore() async {
    _baseline = (await read(directory)).values.fold<int>(0, (a, b) => a + b);
    _publish();
  }

  void _publish() {
    final start = _start;
    final t = _elapsed();
    final live = start == null
        ? 0
        : ((t < _last + idle ? t : _last + idle) - start).inMilliseconds;
    seconds.value = (_baseline + _session + live) ~/ 1000;
  }

  Duration? _start;
  late Duration _last;
  late DateTime _anchor;
  final _unsaved = <int, int>{};

  void interact() {
    final t = _elapsed();
    if (_start != null && t - _last >= idle) {
      _collect(t);
      unawaited(_save());
    }
    if (_start == null) {
      _start = t;
      _anchor = _now();
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (++_ticks % 30 == 0 || _elapsed() - _last >= idle) {
          unawaited(checkpoint());
        }
        _publish();
      });
    }
    _last = t;
  }

  void _collect(Duration t) {
    final start = _start;
    if (start == null) return;
    final limit = _last + idle;
    final end = t < limit ? t : limit;
    var remaining = (end - start).inMilliseconds;
    _session += remaining;
    // Wall time labels the interval. Only the monotonic clock sets its length.
    while (remaining > 0) {
      final year = _anchor.year;
      final boundary = _anchor.isUtc
          ? DateTime.utc(year + 1)
          : DateTime(year + 1);
      final span = boundary
          .difference(_anchor)
          .inMilliseconds
          .clamp(1, remaining);
      _unsaved[year] = (_unsaved[year] ?? 0) + span;
      _anchor = _anchor.add(Duration(milliseconds: span));
      remaining -= span;
    }
    _start = end;
    if (t >= limit) _stop();
  }

  void _stop() {
    _start = null;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> checkpoint() {
    _collect(_elapsed());
    return _save();
  }

  Future<void> pause() {
    _collect(_elapsed());
    _stop();
    _publish();
    return _save();
  }

  // Serialize checkpoints and hand-offs between two pages of the same book.
  static final _writes = <String, Future<void>>{};
  static File _file(Directory d) => File('${d.absolute.path}/$filename');
  static Future<Map<int, int>> _read(File file) async {
    if (!await file.exists()) return {};
    if (await file.length() > 65536)
      throw const FormatException('Invalid time metadata');
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, dynamic> ||
        value['version'] != 1 ||
        value['years'] is! Map) {
      throw const FormatException('Unsupported time metadata');
    }
    final result = <int, int>{};
    for (final entry in (value['years'] as Map<String, dynamic>).entries) {
      final year = int.tryParse(entry.key);
      final ms = entry.value;
      if (year == null || year < 1 || year > 9999 || ms is! int || ms < 0) {
        throw const FormatException('Invalid time bucket');
      }
      result[year] = ms;
    }
    return result;
  }

  static Future<Map<int, int>> read(Directory d) async {
    final file = _file(d);
    await _writes[file.path];
    try {
      return await _read(file);
    } on Exception {
      return {};
    }
  }

  Future<void> _save() {
    final file = _file(directory);
    final path = file.path;
    final prior = _writes[path] ?? Future<void>.value();
    if (_unsaved.isEmpty) return prior;
    final delta = Map.of(_unsaved);
    _unsaved.clear();
    late final Future<void> write;
    write = prior
        .then((_) async {
          try {
            final totals = await _read(file);
            for (final e in delta.entries) {
              totals[e.key] = (totals[e.key] ?? 0) + e.value;
            }
            final tmp = File('$path.tmp');
            await tmp.writeAsString(
              jsonEncode({
                'version': 1,
                'years': {for (final e in totals.entries) '${e.key}': e.value},
              }),
              flush: true,
            );
            await tmp.rename(path);
          } on Exception catch (error) {
            // Keep artwork saves independent. Retry a failed checkpoint while open.
            for (final e in delta.entries) {
              _unsaved[e.key] = (_unsaved[e.key] ?? 0) + e.value;
            }
            debugPrint('Could not save active time: ${error.runtimeType}');
          }
        })
        .whenComplete(() {
          if (identical(_writes[path], write)) _writes.remove(path);
        });
    return _writes[path] = write;
  }
}

String activeDuration(int ms) {
  final d = Duration(milliseconds: ms);
  return [
    if (d.inHours > 0) '${d.inHours}h',
    if (d.inMinutes > 0) '${d.inMinutes.remainder(60)}m',
    '${d.inSeconds.remainder(60)}s',
  ].join(' ');
}
