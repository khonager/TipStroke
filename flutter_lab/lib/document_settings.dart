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
            title: Text('Layer ${i + 1}'),
            onTap: () => update(doc.selectLayer(i)),
            trailing: IconButton(
              tooltip:
                  '${doc.isLayerVisible(i) ? "Hide" : "Show"} layer ${i + 1}',
              icon: Icon(
                doc.isLayerVisible(i) ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed: () =>
                  update(doc.setLayerVisible(i, !doc.isLayerVisible(i))),
            ),
          ),
      ],
    );
  }
}
