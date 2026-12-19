import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'editor_chrome.dart';
import 'export_destination.dart';
import 'tip_icon.dart';

typedef ExportWriter = Future<void> Function(
  File output,
  void Function(int done, int total) progress,
);

/// One encoder at a time. The app overlay owns the job independently of
/// the replay and export routes, both of which close when rendering starts.
class BackgroundExport {
  BackgroundExport._(this.destination, this.name, this.mime, this.private);

  static BackgroundExport? _active;
  final ExportDestination destination;
  final String name, mime;
  final bool private;
  late final OverlayEntry _entry;
  Directory? _scratch;
  File? _ready;
  bool _cancelled = false, _writing = true, _saving = false;
  int _percent = 0;
  String? _error;

  static void cancelPrivate() {
    if (_active?.private == true) _active!._cancel();
  }

  static void start(
    BuildContext context, {
    required ExportDestination destination,
    required String name,
    required String mime,
    required bool private,
    required ExportWriter write,
    required Future<void> Function() release,
  }) {
    if (_active != null) {
      throw StateError('Finish or dismiss the current export first.');
    }
    final job = BackgroundExport._(destination, name, mime, private);
    job._entry = OverlayEntry(maintainState: true, builder: job._build);
    Overlay.of(context, rootOverlay: true).insert(job._entry);
    _active = job;
    unawaited(job._run(write, release));
  }

  void _cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _entry.remove();
    _entry.dispose();
    if (!_writing && !_saving) unawaited(_cleanup());
  }

  Future<void> _cleanup() async {
    if (_active == this) _active = null;
    try {
      await _scratch?.delete(recursive: true);
    } on FileSystemException {
      // The OS may already have reclaimed temporary storage.
    }
  }

  void _progress(int done, int total) {
    if (_cancelled) throw const _Cancelled();
    final percent = (done * 100 ~/ total).clamp(0, 100);
    if (_percent == percent) return;
    _percent = percent;
    _entry.markNeedsBuild();
  }

  Future<void> _run(ExportWriter write, Future<void> Function() release) async {
    try {
      _scratch = await Directory.systemTemp.createTemp('tipstroke-progress-');
      if (_cancelled) return;
      final file = File('${_scratch!.path}/$name');
      await write(file, _progress);
      _ready = file;
    } catch (e) {
      if (!_cancelled) _error = 'Export failed. $e';
    } finally {
      try {
        await release();
      } on Exception {
        // A reader cleanup failure cannot invalidate an encoded file.
      }
      _writing = false;
      if (_cancelled) {
        await _cleanup();
      } else {
        _entry.markNeedsBuild();
      }
    }
  }

  Future<void> _deliver(BuildContext context) async {
    if (_saving || _cancelled || _ready == null) return;
    _saving = true;
    _error = null;
    _entry.markNeedsBuild();
    try {
      if (await deliverExportFile(context, destination, _ready!, name, mime)) {
        _cancel();
      } else {
        _error = 'Export ready';
      }
    } catch (e) {
      _error = 'Could not save. $e';
    } finally {
      _saving = false;
      if (_cancelled) {
        await _cleanup();
      } else {
        _entry.markNeedsBuild();
      }
    }
  }

  Widget _build(BuildContext context) {
    final ready = _ready != null && !_writing;
    if (ready &&
        destination == ExportDestination.library &&
        !_saving &&
        _error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && !_cancelled) unawaited(_deliver(context));
      });
    }
    final label = _writing
        ? (_percent == 100 ? 'Finishing export…' : 'Exporting $_percent%')
        : _saving
        ? 'Saving…'
        : _error ?? 'Export ready';
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 64,
      left: 8,
      right: 8,
      child: Center(
        child: ChromeIsland(
          child: Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_writing || _saving) ...[
                  SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: _writing && _percent < 100 ? _percent / 100 : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (ready && !_saving)
                  TextButton(
                    onPressed: () => _deliver(context),
                    child: Text(
                      destination == ExportDestination.share ? 'Share' : 'Save',
                    ),
                  ),
                if (!_saving)
                  IconButton(
                    tooltip: _writing ? 'Cancel export' : 'Dismiss export',
                    onPressed: _cancel,
                    icon: const TipIcon(Icons.close),
                  ),
                if (_saving) const SizedBox(width: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
