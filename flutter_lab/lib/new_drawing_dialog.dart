import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

import 'sketch.dart';

typedef DrawingPreset = ({int width, int height});
typedef NewDrawing = ({String name, int width, int height});

Future<NewDrawing?> showNewDrawingDialog(
  BuildContext context,
  Directory root,
) async {
  final file = File('${root.path}/canvas-presets.json');
  final presets = <DrawingPreset>[];
  if (await file.exists()) {
    for (final pair in jsonDecode(await file.readAsString()) as List) {
      if (pair is List &&
          pair.length == 2 &&
          pair.every((n) => n is int && n > 0 && n <= Sketch.maxDimension)) {
        presets.add((width: pair[0] as int, height: pair[1] as int));
      }
    }
  }
  if (!context.mounted) return null;
  return showDialog<NewDrawing>(
    context: context,
    builder: (_) => _NewDrawingDialog(file, presets),
  );
}

class _NewDrawingDialog extends StatefulWidget {
  const _NewDrawingDialog(this.file, this.presets);
  final File file;
  final List<DrawingPreset> presets;
  @override
  State<_NewDrawingDialog> createState() => _NewDrawingState();
}

class _NewDrawingState extends State<_NewDrawingDialog> {
  final name = TextEditingController(text: 'Untitled')
    ..selection = const TextSelection(baseOffset: 0, extentOffset: 8);
  final width = TextEditingController(text: '768'),
      height = TextEditingController(text: '1024');
  String? error;
  bool saving = false;
  DrawingPreset? get size {
    final w = int.tryParse(width.text), h = int.tryParse(height.text);
    if (w == null ||
        h == null ||
        w < 1 ||
        h < 1 ||
        w > Sketch.maxDimension ||
        h > Sketch.maxDimension)
      return null;
    return (width: w, height: h);
  }

  Future<void> changePresets(DrawingPreset value, bool remove) async {
    final next = [...widget.presets];
    if (remove) {
      next.remove(value);
    } else if (!next.contains(value)) {
      next.add(value);
    }
    setState(() => saving = true);
    try {
      final temp = File('${widget.file.path}.tmp');
      await temp.writeAsString(
        jsonEncode(next.map((p) => [p.width, p.height]).toList()),
        flush: true,
      );
      await temp.rename(widget.file.path);
      widget.presets
        ..clear()
        ..addAll(next);
      error = null;
    } on FileSystemException catch (e) {
      error = e.message;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    width.dispose();
    height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dims = size;
    const defaults = [
      (width: 768, height: 1024),
      (width: 1024, height: 1024),
      (width: 2048, height: 2048),
      (width: 4096, height: 4096),
    ];
    return AlertDialog(
      title: const Text('New drawing'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'Drawing name'),
              onChanged: (_) => setState(() {}),
            ),
            Row(
              children: [
                for (final field in [('Width', width), ('Height', height)])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: TextField(
                        controller: field.$2,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: field.$1,
                          suffixText: 'px',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ),
              ],
            ),
            if (dims == null)
              Text('Choose 1–${Sketch.maxDimension} pixels per side.'),
            Wrap(
              spacing: 4,
              children: [
                for (final preset in {...defaults, ...widget.presets})
                  InputChip(
                    label: Text('${preset.width} × ${preset.height}'),
                    selected: dims == preset,
                    onSelected: (_) => setState(() {
                      width.text = '${preset.width}';
                      height.text = '${preset.height}';
                    }),
                    onDeleted: !saving && widget.presets.contains(preset)
                        ? () => changePresets(preset, true)
                        : null,
                  ),
              ],
            ),
            if (dims != null &&
                !defaults.contains(dims) &&
                !widget.presets.contains(dims))
              TextButton(
                onPressed: saving
                    ? null
                    : () {
                        final current = size;
                        if (current != null) changePresets(current, false);
                      },
                child: const Text('Save as preset'),
              ),
            if (error != null) Text(error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving || dims == null || name.text.trim().isEmpty
              ? null
              : () {
                  final current = size;
                  if (current != null && name.text.trim().isNotEmpty)
                    Navigator.pop(context, (
                      name: name.text.trim(),
                      width: current.width,
                      height: current.height,
                    ));
                },
          child: const Text('Create'),
        ),
      ],
    );
  }
}
