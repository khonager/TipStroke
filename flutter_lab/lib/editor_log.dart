import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('dev.tipstroke/media');

Future<void> recordEditorError(
  String action,
  Object error,
  StackTrace stack,
) async {
  final event = '$action: $error\n$stack';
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
      if (clear)
        await _channel
            .invokeMethod<void>('clearEditorLog')
            .timeout(const Duration(seconds: 12));
      final text = await _channel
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
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Clear log',
                onPressed: busy || !readable
                    ? null
                    : () => _refresh(clear: true),
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
              IconButton(
                tooltip: 'Copy log',
                onPressed: busy || !readable
                    ? null
                    : () => Clipboard.setData(ClipboardData(text: report)),
                icon: const Icon(Icons.copy_outlined),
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
