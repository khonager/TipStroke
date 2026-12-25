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
  final initial = recording?.settings ?? await ProgressSettings.read(root!);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _ProgressControls(
      initial: initial,
      root: root,
      recording: recording,
      done: () => Navigator.pop(ctx),
    ),
  );
}

class ProgressDefaults extends StatefulWidget {
  const ProgressDefaults({super.key, required this.root, required this.done});
  final Directory root;
  final VoidCallback done;
  @override
  State<ProgressDefaults> createState() => _ProgressDefaultsState();
}

class _ProgressDefaultsState extends State<ProgressDefaults> {
  late final initial = ProgressSettings.read(widget.root);
  @override
  Widget build(BuildContext context) => FutureBuilder<ProgressSettings>(
    future: initial,
    builder: (context, result) {
      if (result.hasError)
        return const Text('Could not read recording settings.');
      if (!result.hasData) return const LinearProgressIndicator();
      return _ProgressControls(
        root: widget.root,
        initial: result.requireData,
        done: widget.done,
        inline: true,
      );
    },
  );
}

class _ProgressControls extends StatefulWidget {
  const _ProgressControls({
    required this.initial,
    this.root,
    this.recording,
    required this.done,
    this.inline = false,
  });
  final ProgressSettings initial;
  final Directory? root;
  final ProgressRecording? recording;
  final VoidCallback done;
  final bool inline;
  @override
  State<_ProgressControls> createState() => _ProgressControlsState();
}

class _ProgressControlsState extends State<_ProgressControls> {
  bool get drawing => widget.recording != null;
  ProgressSettings get initial => widget.initial;
  static const inherit = -2;
  late int limit = initial.limitMB ?? (drawing ? inherit : 0);
  late int warn =
      initial.warnMB ?? (drawing ? inherit : ProgressSettings.defaultWarning);
  bool available(int size) {
    final mb = size == inherit
        ? widget.recording?.defaults.warnMB ?? ProgressSettings.defaultWarning
        : size;
    return mb * ProgressSettings.mb > (widget.recording?.replayBytes ?? 0);
  }

  var saving = false;
  String? error;

  @override
  Widget build(BuildContext context) {
    if (!drawing) return controls(context);
    return ListenableBuilder(
      listenable: widget.recording!.persistedSize,
      builder: (context, _) => controls(context),
    );
  }

  Widget controls(BuildContext context) {
    final recording = widget.recording;
    final hasHigher = ProgressSettings.sizes.any(available);
    final root = widget.root;
    final update = setState;
    final defaults = recording?.defaults;
    final effective = limit == inherit ? defaults?.limitMB ?? 0 : limit;
    final content = Column(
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
            value: available(warn) ? warn : null,
            hint: Text(
              hasHigher
                  ? 'Choose a higher warning'
                  : 'No higher warning available',
              overflow: TextOverflow.ellipsis,
            ),
            items: [
              if (drawing && available(inherit))
                DropdownMenuItem(
                  value: inherit,
                  child: Text(
                    'Default · ${defaults?.warnMB ?? ProgressSettings.defaultWarning} MB',
                  ),
                ),
              for (final n in ProgressSettings.sizes.where(available))
                DropdownMenuItem(value: n, child: Text('$n MB')),
            ],
            onChanged: saving || !hasHigher
                ? null
                : (v) => update(() => warn = v!),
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
    );
    final actions = <Widget>[
      TextButton(
        onPressed: saving ? null : widget.done,
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: saving
            ? null
            : () async {
                update(() => saving = true);
                try {
                  final chosen = !available(warn)
                      ? initial.warnMB
                      : warn == inherit
                      ? null
                      : warn;
                  final settings = ProgressSettings(
                    limitMB: limit == inherit ? null : limit,
                    warnMB: chosen,
                    remindAt: chosen == initial.warnMB ? initial.remindAt : 0,
                  );
                  if (recording != null) {
                    await recording.configure(settings);
                  } else {
                    await settings.save(root!);
                  }
                  if (context.mounted) widget.done();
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
    ];
    if (widget.inline)
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            content,
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
          ],
        ),
      );
    return AlertDialog(
      scrollable: true,
      title: Text(drawing ? 'This drawing' : 'Drawing progress defaults'),
      content: content,
      actions: actions,
    );
  }
}
