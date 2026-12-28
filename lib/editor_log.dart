import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('dev.tipstroke/media');

bool get _usesLocalLog =>
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

Future<File> _desktopLog() async =>
    File('${(await getApplicationSupportDirectory()).path}/editor.log');
Future<void> _pendingLog = Future.value();

Future<String> _readDesktopLog(bool clear) async {
  await _pendingLog;
  final file = await _desktopLog();
  if (!await file.exists()) return 'No events recorded.';
  if (clear) {
    await file.delete();
    return 'No events recorded.';
  }
  return file.readAsString();
}

Future<void> recordEditorError(
  String action,
  Object error,
  StackTrace stack,
) async {
  final event = '$action: $error\n$stack';
  if (_usesLocalLog) {
    _pendingLog = _pendingLog
        .then((_) async {
          final file = await _desktopLog();
          final append =
              await file.exists() && await file.length() < 128 * 1024;
          final message = event.length > 8192
              ? event.substring(0, 8192)
              : event;
          await file.writeAsString(
            '${DateTime.now().toIso8601String()} $message\n',
            mode: append ? FileMode.append : FileMode.write,
          );
        })
        .catchError((Object _) {
          /* The original error remains visible. */
        });
    await _pendingLog;
    return;
  }
  try {
    await _channel.invokeMethod<void>('recordEditorError', {
      'event': event.length <= 8192 ? event : event.substring(0, 8192),
    });
  } on MissingPluginException {
    // A standalone test editor has no native log.
  } on PlatformException {
    // The original error remains visible even if diagnostics are unavailable.
  }
}

class EditorLogDialog extends StatefulWidget {
  const EditorLogDialog({super.key});
  @override
  State<EditorLogDialog> createState() => _EditorLogDialogState();
}

class _EditorLogDialogState extends State<EditorLogDialog> {
  String report = '';
  bool busy = true;
  bool readable = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh({bool clear = false}) async {
    setState(() => busy = true);
    try {
      if (clear && !_usesLocalLog)
        await _channel
            .invokeMethod<void>('clearEditorLog')
            .timeout(const Duration(seconds: 12));
      final text = _usesLocalLog
          ? await _readDesktopLog(clear)
          : await _channel
                .invokeMethod<String>('readEditorLog')
                .timeout(const Duration(seconds: 12));
      if (mounted)
        setState(() {
          report = text ?? 'No events recorded.';
          readable = true;
        });
    } catch (error) {
      if (mounted)
        setState(() {
          report = error is MissingPluginException
              ? 'The device log is unavailable in this build.'
              : 'Could not read the device log. $error';
          readable = false;
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Crash and debug log'),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Stored on this device. Copy the log to include it in a bug report.',
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Refresh',
                onPressed: busy ? null : _refresh,
                icon: const TipIcon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Clear log',
                onPressed: busy || !readable
                    ? null
                    : () => _refresh(clear: true),
                icon: const TipIcon(Icons.delete_sweep_outlined),
              ),
              IconButton(
                tooltip: 'Copy log',
                onPressed: busy || !readable
                    ? null
                    : () => Clipboard.setData(ClipboardData(text: report)),
                icon: const TipIcon(Icons.copy_outlined),
              ),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          Flexible(
            child: SingleChildScrollView(
              child: SelectableText(
                report,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
