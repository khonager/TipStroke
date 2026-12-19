import 'dart:io';

import 'package:flutter/material.dart';

import 'progress_settings.dart';
import 'progress_recording.dart';

String recordingLabel(int limit) => switch (limit) {
  ProgressSettings.off => 'Off',
  0 => 'Keep all steps',
  _ => 'Pause at $limit MB',
};

Future<void> showProgressSettings(
  BuildContext context, {
  Directory? root,
  ProgressRecording? recording,
}) async {
  final drawing = recording != null;
  final initial = recording?.settings ?? await ProgressSettings.read(root!);
  if (!context.mounted) return;
  const inherit = -2;
  var limit = initial.limitMB ?? (drawing ? inherit : 0);
  var warn =
      initial.warnMB ?? (drawing ? inherit : ProgressSettings.defaultWarning);
  var saving = false;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final defaults = recording?.defaults;
        final effective = limit == inherit ? defaults?.limitMB ?? 0 : limit;
        return AlertDialog(
          scrollable: true,
          title: Text(drawing ? 'This drawing' : 'Drawing progress defaults'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Recording'),
              DropdownButton<int>(
                isExpanded: true,
                value: limit,
                items: [
                  if (drawing)
                    DropdownMenuItem(
                      value: inherit,
                      child: Text(
                        'Default · ${recordingLabel(defaults?.limitMB ?? 0)}',
                      ),
                    ),
                  for (final n in [
                    0,
                    ...ProgressSettings.sizes,
                    ProgressSettings.off,
                  ])
                    DropdownMenuItem(value: n, child: Text(recordingLabel(n))),
                ],
                onChanged: saving ? null : (v) => update(() => limit = v!),
              ),
              if (effective != ProgressSettings.off) ...[
                const SizedBox(height: 12),
                const Text('Warn at'),
                DropdownButton<int>(
                  isExpanded: true,
                  value: warn,
                  items: [
                    if (drawing)
                      DropdownMenuItem(
                        value: inherit,
                        child: Text(
                          'Default · ${defaults?.warnMB ?? ProgressSettings.defaultWarning} MB',
                        ),
                      ),
                    for (final n in ProgressSettings.sizes)
                      DropdownMenuItem(value: n, child: Text('$n MB')),
                  ],
                  onChanged: saving ? null : (v) => update(() => warn = v!),
                ),
              ],
              const SizedBox(height: 12),
              Text(switch (effective) {
                ProgressSettings.off =>
                  'Existing steps stay saved. New edits won’t be recorded.',
                0 => 'Recording continues after a warning. Rapid edits may be combined if memory is low.',
                _ => 'Recording pauses after the step that reaches the limit. Existing steps stay saved.',
              }),
              if (error != null) Text(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      update(() => saving = true);
                      try {
                        final settings = ProgressSettings(
                          limitMB: limit == inherit ? null : limit,
                          warnMB: warn == inherit ? null : warn,
                        );
                        if (recording != null) {
                          await recording.configure(settings);
                        } else {
                          await settings.save(root!);
                        }
                        if (context.mounted) Navigator.pop(context);
                      } on Exception {
                        if (context.mounted)
                          update(() {
                            error = 'Could not save recording settings.';
                            saving = false;
                          });
                      }
                    },
              child: const Text('Save'),
            ),
          ],
        );
      },
    ),
  );
}
