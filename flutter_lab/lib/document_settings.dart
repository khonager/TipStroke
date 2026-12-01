import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'sketch.dart';
import 'photo_controls.dart';
import 'filter_dialogs.dart';
import 'canvas_resize_panel.dart';

Future<void> showDocumentSettings(
  BuildContext context,
  Sketch doc,
  VoidCallback onChanged,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (context) => FractionallySizedBox(
    heightFactor: .82,
    child: _DocumentSettings(doc: doc, onChanged: onChanged),
  ),
);

class _DocumentSettings extends StatefulWidget {
  const _DocumentSettings({required this.doc, required this.onChanged});
  final Sketch doc;
  final VoidCallback onChanged;
  @override
  State<_DocumentSettings> createState() => _DocumentSettingsState();
}

class _DocumentSettingsState extends State<_DocumentSettings> {
  Sketch get doc => widget.doc;
  void update(bool changed) {
    if (changed) {
      widget.onChanged();
      setState(() {});
    }
  }

  void toggleSelection(int index) {
    final prior = doc.activeLayer;
    if (!doc.toggleLayerSelection(index)) return;
    if (doc.activeLayer != prior) widget.onChanged();
    setState(() {});
  }

  Future<void> reduce() async {
    int divisor = doc.canReduceResolution(2) ? 2 : 4;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Reduce resolution'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<int>(
                segments: [
                  for (final d in [2, 4])
                    ButtonSegment(
                      value: d,
                      label: Text('${100 ~/ d}%'),
                      enabled: doc.canReduceResolution(d),
                    ),
                ],
                selected: {divisor},
                onSelectionChanged: (v) => change(() => divisor = v.single),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  '${doc.width} × ${doc.height} → ${(doc.width + divisor - 1) ~/ divisor} × ${(doc.height + divisor - 1) ~/ divisor} px',
                ),
              ),
              const Text(
                'Resamples all layers and frames and clears undo history.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Reduce'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || accepted != true) return;
    setState(() => reducing = true);
    try {
      final changed = await doc.reduceResolution(divisor);
      if (mounted) update(changed);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not reduce resolution. $e')),
        );
    } finally {
      if (mounted) setState(() => reducing = false);
    }
  }

  bool reducing = false;

  Future<void> resize(int width, int height) async {
    if (width < doc.width || height < doc.height) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Crop the canvas?'),
          content: Text(
            'Pixels outside the top-left $width × $height area will be cropped on every layer. You can undo this change.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Crop'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }
    final changed = await doc.resizeArtwork(width, height);
    if (mounted) update(changed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return PopScope(
      canPop: !reducing,
      child: AbsorbPointer(
        absorbing: reducing,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text('Canvas and layers', style: theme.titleLarge),
            const SizedBox(height: 12),
            Text('${doc.width} × ${doc.height} px', style: theme.titleMedium),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final changed = await showCanvasResize(context, doc);
                  if (mounted) update(changed);
                },
                icon: const Icon(Icons.crop),
                label: const Text('Resize canvas'),
              ),
            ),
            if (reducing) const LinearProgressIndicator(),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: doc.canReduceResolution(2) ? reduce : null,
                icon: const Icon(Icons.photo_size_select_small),
                label: const Text('Reduce resolution'),
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final (w, h) in [
                  (768, 1024),
                  (1024, 1024),
                  (2048, 2048),
                  (4096, 4096),
                  (8192, 8192),
                ])
                  ChoiceChip(
                    label: Text(w == h ? '$w square' : '$w × $h'),
                    selected: doc.width == w && doc.height == h,
                    onSelected: (selected) {
                      if (selected) resize(w, h);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${doc.undoCount} undo · ${doc.redoCount} redo · ${doc.allocatedTileCount} allocated layer tiles',
            ),
            TextButton.icon(
              onPressed: () async {
                final result = await showDialog<(int, double)>(
                  context: context,
                  builder: (_) => _PaperSettings(doc: doc),
                );
                if (result != null && mounted)
                  update(doc.setBackground(result.$1, result.$2));
              },
              icon: Icon(Icons.circle, color: Color(doc.effectiveBackground)),
              label: const Text('Canvas background'),
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Layers (${doc.layerCount})',
                    style: theme.titleMedium,
                  ),
                ),
                if (doc.selectedLayerCount > 1)
                  IconButton(
                    tooltip:
                        'Duplicate ${doc.selectedLayerCount} selected layers',
                    icon: const Icon(Icons.copy_all),
                    onPressed:
                        doc.layerCount + doc.selectedLayerCount <=
                            Sketch.maxLayers
                        ? () => update(doc.duplicateLayer(doc.activeLayer))
                        : null,
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add layer'),
                  onPressed: doc.layerCount < Sketch.maxLayers
                      ? () => update(doc.addLayer())
                      : null,
                ),
              ],
            ),
            for (int i = doc.layerCount - 1; i >= 0; i--)
              ListTile(
                selected: doc.isLayerSelected(i),
                onLongPress: () => toggleSelection(i),
                leading: Tooltip(
                  message:
                      '${doc.isLayerSelected(i) ? 'Remove' : 'Add'} ${doc.layerName(i)} ${doc.isLayerSelected(i) ? 'from' : 'to'} selection',
                  child: IconButton(
                    onPressed: () => toggleSelection(i),
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CustomPaint(
                          size: const Size.square(32),
                          painter: _LayerThumbnail(doc, i),
                        ),
                        if (doc.isLayerSelected(i))
                          Positioned(
                            right: -4,
                            bottom: -4,
                            child: Icon(
                              doc.activeLayer == i
                                  ? Icons.check_circle
                                  : Icons.check_box,
                              color: Theme.of(context).colorScheme.primary,
                              size: 16,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                title: Text(doc.layerName(i)),
                contentPadding: EdgeInsets.only(
                  left: doc.layerGroup(i) == null ? 0 : 16,
                ),
                subtitle:
                    (doc.layerOpacity(i) != 1 ||
                        doc.layerBlendMode(i) != LayerBlendMode.normal)
                    ? Text(
                        '${(doc.layerOpacity(i) * 100).round()}% · ${doc.layerBlendMode(i).label}',
                      )
                    : null,
                onTap: () => update(doc.selectLayer(i)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip:
                          '${doc.isLayerVisible(i) ? "Hide" : "Show"} layer ${i + 1}',
                      icon: Icon(
                        doc.isLayerVisible(i)
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () => update(
                        doc.setLayerVisible(i, !doc.isLayerVisible(i)),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Options for ${doc.layerName(i)}',
                      onSelected: (action) async {
                        switch (action) {
                          case 'filter':
                            if (await editFilter(context, doc, i) && mounted)
                              update(true);
                          case 'colorize':
                            if (await editColorize(context, doc, i) && mounted)
                              update(true);
                          case 'photo':
                            if (await editPhotoTransform(context, doc, i) &&
                                mounted)
                              update(true);
                          case 'settings':
                            await showDialog<void>(
                              context: context,
                              builder: (_) => _LayerSettings(
                                doc: doc,
                                index: i,
                                onChanged: () => update(true),
                              ),
                            );
                          case 'group':
                            update(doc.groupWithBelow(i));
                          case 'ungroup':
                            update(doc.ungroup(i));
                          case 'group-up':
                            update(doc.moveGroup(i, 1));
                          case 'group-down':
                            update(doc.moveGroup(i, -1));
                          case 'up':
                            update(doc.moveLayer(i, i + 1));
                          case 'down':
                            update(doc.moveLayer(i, i - 1));
                          case 'copy':
                            update(doc.duplicateLayer(i));
                          case 'delete':
                            update(doc.deleteLayer(i));
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'filter',
                          child: Text('Raster adjustment'),
                        ),
                        const PopupMenuItem(
                          value: 'colorize',
                          child: Text('Colorize from hints'),
                        ),
                        if (doc.layerPhoto(i) != null)
                          const PopupMenuItem(
                            value: 'photo',
                            child: Text('Transform image'),
                          ),
                        if (i > 0 &&
                            (doc.layerGroup(i) == null ||
                                doc.layerGroup(i) != doc.layerGroup(i - 1)))
                          const PopupMenuItem(
                            value: 'group',
                            child: Text('Group with layer below'),
                          ),
                        if (doc.layerGroup(i) != null) ...[
                          const PopupMenuItem(
                            value: 'ungroup',
                            child: Text('Ungroup'),
                          ),
                          PopupMenuItem(
                            value: 'group-up',
                            enabled:
                                doc.layerGroup(i) !=
                                doc.layerGroup(doc.layerCount - 1),
                            child: const Text('Move group up'),
                          ),
                          PopupMenuItem(
                            value: 'group-down',
                            enabled: doc.layerGroup(i) != doc.layerGroup(0),
                            child: const Text('Move group down'),
                          ),
                        ],
                        const PopupMenuItem(
                          value: 'settings',
                          child: Text('Layer settings'),
                        ),
                        PopupMenuItem(
                          value: 'up',
                          enabled: i + 1 < doc.layerCount,
                          child: const Text('Move up'),
                        ),
                        PopupMenuItem(
                          value: 'down',
                          enabled: i > 0,
                          child: const Text('Move down'),
                        ),
                        PopupMenuItem(
                          value: 'copy',
                          enabled:
                              doc.layerCount +
                                  (doc.isLayerSelected(i)
                                      ? doc.selectedLayerCount
                                      : 1) <=
                              Sketch.maxLayers,
                          child: Text(
                            doc.isLayerSelected(i) && doc.selectedLayerCount > 1
                                ? 'Duplicate selected layers'
                                : 'Duplicate',
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          enabled: doc.layerCount > 1,
                          child: const Text('Delete layer'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LayerSettings extends StatefulWidget {
  const _LayerSettings({
    required this.doc,
    required this.index,
    required this.onChanged,
  });
  final Sketch doc;
  final int index;
  final VoidCallback onChanged;
  @override
  State<_LayerSettings> createState() => _LayerSettingsState();
}

class _LayerSettingsState extends State<_LayerSettings> {
  late final name = TextEditingController(
    text: widget.doc.layerName(widget.index),
  );
  late double opacity = widget.doc.layerOpacity(widget.index);
  late bool locked = widget.doc.isAlphaLocked(widget.index);
  late bool editLock = widget.doc.isLayerLocked(widget.index);
  late bool reference = widget.doc.isReferenceLayer(widget.index);
  late int clip = widget.doc.layerClip(widget.index) ?? -1;
  late LayerBlendMode mode = widget.doc.layerBlendMode(widget.index);
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Layer settings'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Layer name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Text('Opacity ${(opacity * 100).round()}%'),
          Slider(
            value: opacity,
            onChanged: (v) => setState(() => opacity = v),
            semanticFormatterCallback: (v) => '${(v * 100).round()}%',
          ),
          DropdownButton<LayerBlendMode>(
            value: mode,
            isExpanded: true,
            menuMaxHeight: 320,
            items: [
              for (final value in LayerBlendMode.values)
                DropdownMenuItem(value: value, child: Text(value.label)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => mode = v);
            },
          ),
          DropdownButtonFormField<int>(
            initialValue: clip,
            decoration: const InputDecoration(labelText: 'Clip to layer'),
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: -1, child: Text('None')),
              for (int i = 0; i < widget.doc.layerCount; i++)
                if (widget.doc.canClipLayer(widget.index, i))
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      widget.doc.layerName(i),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => clip = value);
            },
          ),
          SwitchListTile(
            title: const Text('Lock layer'),
            contentPadding: EdgeInsets.zero,
            value: editLock,
            onChanged: (v) => setState(() => editLock = v),
          ),
          SwitchListTile(
            title: const Text('Use as reference strokes'),
            contentPadding: EdgeInsets.zero,
            value: reference,
            onChanged: (v) => setState(() => reference = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock alpha'),
            value: locked,
            onChanged: (v) => setState(() => locked = v),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: name.text.trim().isEmpty
            ? null
            : () {
                final doc = widget.doc, index = widget.index;
                var changed = doc.renameLayer(index, name.text);
                changed = doc.setLayerOpacity(index, opacity) || changed;
                changed = doc.setLayerBlendMode(index, mode) || changed;
                changed = doc.setLayerLocked(index, editLock) || changed;
                changed = doc.setReferenceLayer(index, reference) || changed;
                changed = doc.setAlphaLocked(index, locked) || changed;
                changed =
                    doc.setLayerClip(index, clip < 0 ? null : clip) || changed;
                if (changed) widget.onChanged();
                Navigator.pop(context);
              },
        child: const Text('Apply'),
      ),
    ],
  );
}

class _PaperSettings extends StatefulWidget {
  const _PaperSettings({required this.doc});
  final Sketch doc;
  @override
  State<_PaperSettings> createState() => _PaperSettingsState();
}

class _PaperSettingsState extends State<_PaperSettings> {
  late final hex = TextEditingController(
    text: widget.doc.backgroundColor
        .toRadixString(16)
        .padLeft(8, '0')
        .toUpperCase(),
  );
  late double opacity = widget.doc.backgroundOpacity;
  int? get argb {
    final trimmed = hex.text.trim().replaceFirst('#', '');
    if (!RegExp(r'^(?:[a-fA-F0-9]{6}|[a-fA-F0-9]{8})$').hasMatch(trimmed))
      return null;
    return int.tryParse(
      trimmed.length == 6 ? 'ff$trimmed' : trimmed,
      radix: 16,
    );
  }

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Canvas background'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: hex,
            decoration: InputDecoration(
              labelText: 'Hex color',
              helperText: 'RRGGBB or AARRGGBB',
              prefixIcon: Icon(Icons.circle, color: Color(argb ?? 0)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Text('Background opacity ${(opacity * 100).round()}%'),
          Slider(value: opacity, onChanged: (v) => setState(() => opacity = v)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: argb == null
            ? null
            : () => Navigator.pop(context, (argb!, opacity)),
        child: const Text('Apply'),
      ),
    ],
  );
}

class _LayerThumbnail extends CustomPainter {
  const _LayerThumbnail(this.doc, this.index);
  final Sketch doc;
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    final width = math.max(
      1,
      (size.width * math.min(1, doc.width / doc.height)).round(),
    );
    final height = math.max(
      1,
      (size.height * math.min(1, doc.height / doc.width)).round(),
    );
    canvas.save();
    canvas.translate((size.width - width) / 2, (size.height - height) / 2);
    final paint = Paint()..isAntiAlias = false;
    for (var y = 0; y < height; y++) {
      final sy = ((y + .5) * doc.height / height).floor();
      int colorAt(int x) {
        final paper = ((x ~/ 4 + y ~/ 4).isEven ? 0xffc7c7c7 : 0xffeeeeee);
        return Sketch.blend(
          paper,
          doc.layerPixel(index, ((x + .5) * doc.width / width).floor(), sy),
          1,
        );
      }

      var start = 0, color = colorAt(0);
      for (var x = 1; x <= width; x++) {
        final next = x == width ? 0 : colorAt(x);
        if (next == color) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            start.toDouble(),
            y.toDouble(),
            (x - start).toDouble(),
            1,
          ),
          paint..color = Color(color),
        );
        start = x;
        color = next;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LayerThumbnail old) => true;
}
