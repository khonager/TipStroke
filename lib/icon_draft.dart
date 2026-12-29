import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'export_destination.dart';
import 'icon_exchange.dart';

import 'display_rotation.dart';
import 'sketch.dart';
import 'sketch_store.dart';
import 'tip_icon.dart';

typedef IconEditorBuilder = Widget Function(File file, int number);

Future<void> showIconDraft(
  BuildContext context,
  IconLibrary library,
  ReplaceableIcon icon,
  int number,
  String label,
  IconEditorBuilder editor,
) => showDialog<void>(
  context: context,
  builder: (_) => _IconDraft(library, icon, number, label, editor),
);

class _IconDraft extends StatefulWidget {
  const _IconDraft(
    this.library,
    this.icon,
    this.number,
    this.label,
    this.editor,
  );
  final IconLibrary library;
  final ReplaceableIcon icon;
  final int number;
  final String label;
  final IconEditorBuilder editor;

  @override
  State<_IconDraft> createState() => _IconDraftState();
}

class _IconDraftState extends State<_IconDraft> {
  late final file = widget.library.draft(widget.icon.iconId);
  Uint8List? preview;
  String? error;
  bool busy = true;
  bool exists = false;

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> run(Future<void> Function() task) async {
    if (!busy)
      setState(() {
        busy = true;
        error = null;
      });
    try {
      await task();
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Could not finish this action. Your current icon is unchanged.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    preview = null;
    exists =
        await file.exists() || await File('${file.path}.previous').exists();
    if (exists) preview = await compute(iconMask, file.path);
  }

  Future<void> edit() async {
    if (!exists) {
      await file.parent.create(recursive: true);
      await SketchStore(file).save(Sketch(width: iconSide, height: iconSide));
    }
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(DrawingRoute(builder: (_) => widget.editor(file, widget.number)));
    if (mounted) await load();
  }

  Future<void> apply(Uint8List? bytes) async {
    await widget.library.apply(widget.icon.iconId, bytes);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final png = preview;
    final id = widget.icon.iconId;
    final library = widget.library;
    final entries = library.entries[id] ?? const <IconEntry>[];
    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      insetPadding: const EdgeInsets.all(16),
      title: Text('Icon #${widget.number}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                widget.icon,
                const SizedBox(width: 12),
                Expanded(child: Text(widget.label)),
              ],
            ),
            const SizedBox(height: 16),
            if (library.isFinal(id))
              const Text(
                'Final design selected for TipStroke. You can still draw a personal version.',
              ),
            if (entries.isNotEmpty) ...[
              Text(
                'Included in this update',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final entry in entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Image.memory(
                    entry.png,
                    width: 32,
                    height: 32,
                    filterQuality: FilterQuality.medium,
                  ),
                  title: Text(entry.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${library.selected(id, entry) ? "Final" : "Contender"} · ${entry.credit} · ${entry.update}',
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => run(() => apply(entry.png)),
                        child: const Text('Use locally'),
                      ),
                    ],
                  ),
                ),
              const Divider(),
            ],
            const Text('240 × 240 px · Stabilized round · 20 px'),
            const SizedBox(height: 8),
            const Text(
              'Leave about 20 px around the edges. Only the marks count. Their color follows the button.',
            ),
            const SizedBox(height: 8),
            const Text('Go back to save your draft and preview it here.'),
            if (busy)
              const LinearProgressIndicator()
            else if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (png != null) ...[
              const SizedBox(height: 16),
              const Text('Draft preview'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final side in [64.0, 24.0, 19.0])
                    Image.memory(
                      png,
                      width: side,
                      height: side,
                      filterQuality: FilterQuality.medium,
                    ),
                ],
              ),
            ] else if (exists)
              const Text('This draft is blank.'),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: busy ? null : () => run(edit),
              child: Text(exists ? 'Edit draft' : 'Draw icon'),
            ),
            if (png != null)
              Wrap(
                children: [
                  for (final (label, destination) in [
                    ('Save PNG', ExportDestination.files),
                    ('Share PNG', ExportDestination.share),
                  ])
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              await sendIcons(
                                context,
                                destination,
                                iconPng(widget.number, id, png),
                              );
                            }),
                      child: Text(label),
                    ),
                ],
              ),
            if (widget.library[widget.icon.iconId] != null)
              TextButton(
                onPressed: busy ? null : () => run(() => apply(null)),
                child: Text(
                  library.isFinal(id)
                      ? 'Use official design'
                      : 'Restore original',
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
        FilledButton(
          onPressed: busy || png == null ? null : () => run(() => apply(png)),
          child: const Text('Apply icon'),
        ),
      ],
    );
  }
}
