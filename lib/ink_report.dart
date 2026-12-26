import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import 'export_destination.dart';

/// Device class and app build from the existing diagnostics channel. No
/// serial numbers, system user names, drawing paths or persistent IDs.
Future<Map<String, dynamic>> inkDevice(BuildContext context) async {
  final view = View.of(context);
  final info = <String, dynamic>{
    'platform': defaultTargetPlatform.name,
    'buildMode': kReleaseMode
        ? 'release'
        : kProfileMode
        ? 'profile'
        : 'debug',
    'cpuCount': Platform.numberOfProcessors,
    'refreshHz': view.display.refreshRate,
    'pixelRatio': view.devicePixelRatio,
    'displayWidthPx': view.display.size.width.round(),
    'displayHeightPx': view.display.size.height.round(),
    'widthPx': view.physicalSize.width.round(),
    'heightPx': view.physicalSize.height.round(),
  };
  String? device;
  try {
    device = await const MethodChannel('dev.tipstroke/media')
        .invokeMethod<String>('diagnosticDevice')
        .timeout(const Duration(seconds: 2));
  } on PlatformException {
    // Keep benchmarking if the package manager cannot resolve this build.
  } on MissingPluginException {
    // Non-mobile hosts need not implement the mobile channel.
  } on TimeoutException {
    // A busy diagnostics channel must not block a run indefinitely.
  }
  info['device'] = device?.trim().isNotEmpty == true
      ? device!.trim()
      : defaultTargetPlatform.name;
  return info;
}

/// A single local result, independent of document history and brush packs.
class InkReportStore {
  InkReportStore(this.directory);
  final Directory directory;
  static const _name = 'TipStroke-brush-benchmark.json';
  static const _mime = 'application/json';
  static const _limit = 16 * 1024 * 1024;
  File get _latest => File('${directory.absolute.path}/$_name');

  // A run can outlive its dialog. Serialize publications across instances,
  // so a late write cannot replace the latest result with an older run.
  static final _pending = <String, Future<void>>{};

  static bool _valid(dynamic value) =>
      value is Map<String, dynamic> &&
      value['version'] == 1 &&
      value['summary'] is String &&
      value['rows'] is List &&
      (value['rows'] as List).every((row) => row is Map<String, dynamic>);

  static Uint8List _encode(Map<String, dynamic> report) {
    if (!_valid(report)) throw const FormatException('Invalid brush report');
    final bytes = utf8.encode(jsonEncode(report));
    if (bytes.length > _limit) {
      throw const FormatException('Brush report exceeds 16 MiB');
    }
    return bytes;
  }

  static Future<void> _write(File file, Uint8List bytes) async {
    await file.writeAsBytes(bytes, flush: true);
    if (bytes.isEmpty ||
        await file.length() != bytes.length ||
        !listEquals(bytes, await file.readAsBytes())) {
      throw const FileSystemException('Could not verify brush report');
    }
  }

  Future<void> save(Map<String, dynamic> report) async {
    final bytes = _encode(report);
    final target = _latest;
    final previous = _pending[target.path] ?? Future<void>.value();
    final write = previous.then((_) async {
      await target.parent.create(recursive: true);
      final staged = File('${target.path}.tmp');
      try {
        await _write(staged, bytes);
        await staged.rename(target.path);
      } finally {
        if (await staged.exists()) await staged.delete();
      }
    });
    // Report a failure to this caller, but allow the next run and loads
    // to proceed against the last successfully published result.
    final drained = write.catchError((Object _) {});
    _pending[target.path] = drained;
    try {
      await write;
    } finally {
      if (identical(_pending[target.path], drained))
        _pending.remove(target.path);
    }
  }

  Future<Map<String, dynamic>?> load() async {
    final file = _latest;
    await _pending[file.path];
    try {
      if (!await file.exists() || await file.length() > _limit) return null;
      final data = jsonDecode(await file.readAsString());
      return _valid(data) ? data as Map<String, dynamic> : null;
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  Future<({String name, int bytes})> download(
    Map<String, dynamic> report,
  ) async {
    final bytes = _encode(report);
    final temp = await Directory.systemTemp.createTemp('tipstroke-report-');
    try {
      final file = File('${temp.path}/$_name');
      await _write(file, bytes);
      return await saveVerifiedDownload(file, _name, _mime, bytes.length);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  /// Export the selected run, even if a newer run has already replaced it.
  /// False means cancellation. A provider or verification error propagates.
  Future<bool> export(
    BuildContext context,
    Map<String, dynamic> report, {
    required bool share,
  }) async {
    if (!context.mounted) return false;
    final bytes = _encode(report);
    final temp = await Directory.systemTemp.createTemp('tipstroke-report-');
    try {
      final file = File('${temp.path}/$_name');
      await _write(file, bytes);
      if (!context.mounted) return false;
      if (!share || defaultTargetPlatform == TargetPlatform.linux) {
        return await deliverExportFile(
          context,
          share ? ExportDestination.share : ExportDestination.files,
          file,
          _name,
          _mime,
          verifyAndroidBytes: defaultTargetPlatform == TargetPlatform.android
              ? bytes.length
              : null,
        );
      }
      // Use the same native sheet and iPad popover anchor as artwork, but
      // sharing diagnostics must not count as sharing artwork in Rewind.
      final box = context.findRenderObject() as RenderBox;
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: _mime)],
          sharePositionOrigin: Rect.fromCenter(
            center: box.localToGlobal(box.size.center(Offset.zero)),
            width: 1,
            height: 1,
          ),
        ),
      );
      return result.status != ShareResultStatus.dismissed;
    } finally {
      await temp.delete(recursive: true);
    }
  }
}
