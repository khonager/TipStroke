import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;

import 'sketch.dart';
import 'sprite_sheet.dart';
import 'sprite_sheet_preview.dart';

typedef _Plan = ({SpriteGrid grid, SpriteTiming timing});

/// Native file providers can report an unknown or stale length. Enforce the
/// same bound on the stream before sending compressed data to the decoder.
Future<Uint8List> _readSheet(PlatformFile file) async {
  const tooLarge = FormatException(
    'Choose a sprite sheet up to ${spriteSheetByteLimit ~/ (1024 * 1024)} MiB.',
  );
  if ((await file.length() ?? 0) > spriteSheetByteLimit) throw tooLarge;
  final buffer = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (chunk.length > spriteSheetByteLimit - buffer.length) throw tooLarge;
    buffer.add(chunk);
  }
  return buffer.takeBytes();
}

Sketch _slice((SpriteSheetData, _Plan) request) =>
    importSpriteSheet(request.$1, request.$2.grid, request.$2.timing);

Future<({String name, Sketch sketch})?> chooseSpriteSheet(
  BuildContext context,
) async {
  final file = await FilePicker.pickFile(
    dialogTitle: 'Import sprite sheet',
    type: FileType.custom,
    allowedExtensions: const ['png', 'zip'],
  );
  if (file == null || !context.mounted) return null;
  final data = await compute(decodeSpriteSheet, await _readSheet(file));
  if (!context.mounted) return null;
  var title = data.timing?.name.trim() ?? '';
  if (title.isEmpty)
    title = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '').trim();
  if (title.isEmpty) title = 'Sprite sheet';
  if (title.length > 120) title = title.substring(0, 120);
  final plan = await showDialog<_Plan>(
    context: context,
    builder: (_) => _SheetDialog(data, title),
  );
  if (plan == null || !context.mounted) return null;
  final sketch = await compute(_slice, (data, plan));
  return (name: data.timing == null ? plan.timing.name : title, sketch: sketch);
}

class _SheetDialog extends StatefulWidget {
  const _SheetDialog(this.data, this.name);
  final SpriteSheetData data;
  final String name;

  @override
  State<_SheetDialog> createState() => _SheetDialogState();
}

class _SheetDialogState extends State<_SheetDialog> {
  SpriteSheetData get data => widget.data;
  late String name = widget.name;
  late int width, height;
  int gap = 0, fps = 12;
  int? count;

  @override
  void initState() {
    super.initState();
    // A single strip of square frames is a useful starting point. Arbitrary
    // atlases carry no grid metadata, so the user confirms the boundaries.
    final side = math.min(data.width, data.height);
    width = data.width % side == 0 ? side : data.width;
    height = data.height % side == 0 ? side : data.height;
  }

  (SpriteGrid?, String?) _layout() {
    if (data.grid case final saved?) return (saved, null);
    if (width < 1 || height < 1) return (null, 'Enter a positive cell size.');
    if ((data.width + gap) % (width + gap) != 0 ||
        (data.height + gap) % (height + gap) != 0) {
      return (
        null,
        'Cells and gaps must fit the sheet exactly, with no outer margin.',
      );
    }
    final columns = (data.width + gap) ~/ (width + gap);
    final rows = (data.height + gap) ~/ (height + gap);
    final slots = rows * columns;
    final frames = count ?? slots;
    if (frames <= slots - columns || frames > slots) {
      return (
        null,
        'Use ${slots - columns + 1}–$slots frames. Only the last row can have unused cells.',
      );
    }
    final grid = SpriteGrid(
      cellWidth: width,
      cellHeight: height,
      columns: columns,
      count: frames,
      padding: gap,
    );
    try {
      grid.validate();
    } on FormatException catch (e) {
      return (null, e.message);
    }
    if (fps < 1 || fps > 60) return (grid, 'Use 1–60 FPS.');
    if (name.trim().isEmpty || name.trim().length > 120) {
      return (grid, 'Use a title between 1 and 120 characters.');
    }
    return (grid, null);
  }

  void _import(SpriteGrid grid) {
    final timing =
        data.timing ??
        SpriteTiming(
          name: name.trim(),
          fps: fps,
          mode: PlaybackMode.loop,
          exposures: List.filled(grid.count, 1),
        );
    Navigator.pop<_Plan>(context, (grid: grid, timing: timing));
  }

  Widget _number(
    String label,
    int? value,
    ValueChanged<int?> apply, {
    String? hint,
  }) => TextFormField(
    key: ValueKey('sheet-$label'),
    initialValue: value?.toString() ?? '',
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      border: const OutlineInputBorder(),
    ),
    textInputAction: TextInputAction.next,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    maxLength: 6,
    buildCounter: (
      _, {
      required currentLength,
      required isFocused,
      maxLength,
    }) => null,
    onChanged: (s) => setState(() => apply(int.tryParse(s))),
  );

  Widget _fields(SpriteGrid? grid) => LayoutBuilder(
    builder: (context, box) {
      final columns =
          (box.maxWidth / MediaQuery.textScalerOf(context).scale(110))
              .floor()
              .clamp(1, 3);
      final fieldWidth = (box.maxWidth - 12 * (columns - 1)) / columns;
      return Column(
        children: [
          TextFormField(
            key: const ValueKey('sheet-title'),
            initialValue: name,
            decoration: const InputDecoration(labelText: 'Title'),
            textInputAction: TextInputAction.next,
            onChanged: (s) => setState(() => name = s),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 16,
            children: [
              for (final field in [
                _number('Cell width', width, (v) => width = v ?? 0),
                _number('Cell height', height, (v) => height = v ?? 0),
                _number('Gap', gap, (v) => gap = v ?? 0, hint: '0'),
                _number(
                  'Frames',
                  count,
                  (v) => count = v,
                  hint: grid == null ? 'All' : '${grid.columns * grid.rows}',
                ),
                _number('FPS', fps, (v) => fps = v ?? 0),
              ])
                SizedBox(width: fieldWidth, child: field),
            ],
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final (grid, error) = _layout();
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      constraints: const BoxConstraints(maxWidth: 460),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Import sprite sheet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              '${data.width} × ${data.height} px'
              "${grid == null ? '' : '  ·  ${grid.columns} columns × ${grid.rows} rows'}",
            ),
            const SizedBox(height: 12),
            SpriteSheetPreview(
              png: data.png,
              width: data.width,
              height: data.height,
              grid: grid,
              maxHeight: 170,
            ),
            const SizedBox(height: 12),
            if (data.timing case final timing?) ...[
              Text(name, style: theme.textTheme.titleMedium),
              Text(
                '${grid!.count} frames  ·  ${grid.frameWidth} × ${grid.frameHeight} px'
                '  ·  ${timing.fps} FPS  ·  ${switch (timing.mode) {
                  PlaybackMode.loop => 'Loop',
                  PlaybackMode.once => 'Once',
                  PlaybackMode.pingPong => 'Ping-pong',
                }}',
              ),
              const SizedBox(height: 6),
              Text(
                timing.repeats.isEmpty
                    ? 'Frame durations from the ZIP will be preserved.'
                    : 'Frame durations and repeat sections from the ZIP will be preserved.',
              ),
            ] else ...[
              Text(
                'Enter sizes in pixels. Leave Frames blank to use all cells, from left to right and top to bottom.',
                style: theme.textTheme.bodySmall,
              ),
              _fields(grid),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const ValueKey('sheet-import'),
                  onPressed: grid != null && error == null
                      ? () => _import(grid)
                      : null,
                  child: const Text('Import'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
