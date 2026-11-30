import 'package:flutter/material.dart';

import 'sketch.dart';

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
    update(doc.resizeCanvas(width, height));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('Canvas and layers', style: theme.titleLarge),
        const SizedBox(height: 12),
        Text('${doc.width} × ${doc.height} px', style: theme.titleMedium),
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
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(
                'Layers (${doc.layerCount})',
                style: theme.titleMedium,
              ),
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
            selected: doc.activeLayer == i,
            leading: Icon(
              doc.activeLayer == i
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off,
            ),
            title: Text(doc.layerName(i)),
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
                  onPressed: () =>
                      update(doc.setLayerVisible(i, !doc.isLayerVisible(i))),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Options for ${doc.layerName(i)}',
                  onSelected: (action) async {
                    switch (action) {
                      case 'settings':
                        await showDialog<void>(
                          context: context,
                          builder: (_) => _LayerSettings(
                            doc: doc,
                            index: i,
                            onChanged: () => update(true),
                          ),
                        );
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
                      enabled: doc.layerCount < Sketch.maxLayers,
                      child: const Text('Duplicate'),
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
                changed = doc.setAlphaLocked(index, locked) || changed;
                if (changed) widget.onChanged();
                Navigator.pop(context);
              },
        child: const Text('Apply'),
      ),
    ],
  );
}
