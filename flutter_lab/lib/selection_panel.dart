import 'package:flutter/material.dart';
import 'selection_geometry.dart';
import 'sketch.dart';

import 'selection_transform_editor.dart';

class SelectionControls extends StatelessWidget {
  const SelectionControls({
    super.key,
    required this.doc,
    required this.selectionShape,
    required this.selectionOperation,
    required this.closeDraft,
    required this.onShadow,
    required this.onMove,
    required this.onShape,
    required this.onOperation,
    required this.redraw,
    required this.edited,
  });
  final Sketch doc;
  final SelectionShape selectionShape;
  final SelectionOperation selectionOperation;
  final VoidCallback closeDraft, onShadow, onMove, redraw, edited;
  final ValueChanged<SelectionShape> onShape;
  final ValueChanged<SelectionOperation> onOperation;
  @override
  Widget build(BuildContext context) {
    void change(VoidCallback action) {
      action();
      redraw();
    }

    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        PopupMenuButton<SelectionShape>(
          tooltip: 'Selection shape',
          initialValue: selectionShape,
          onSelected: (value) {
            closeDraft();
            onShape(value);
          },
          itemBuilder: (_) => [
            for (final shape in SelectionShape.values)
              CheckedPopupMenuItem(
                value: shape,
                checked: shape == selectionShape,
                child: Text(shape.label),
              ),
          ],
          child: GestureDetector(
            onLongPress: doc.canRestoreSelection
                ? () => change(doc.restoreSelection)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text('${selectionShape.label} ▾'),
            ),
          ),
        ),
        PopupMenuButton<SelectionOperation>(
          tooltip: 'Selection operation',
          initialValue: selectionOperation,
          onSelected: (value) {
            closeDraft();
            onOperation(value);
          },
          itemBuilder: (_) => [
            for (final op in SelectionOperation.values)
              CheckedPopupMenuItem(
                value: op,
                checked: op == selectionOperation,
                child: Text(op.label),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text('${selectionOperation.label} ▾'),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Selection actions',
          icon: const Icon(Icons.more_horiz),
          onSelected: (action) {
            closeDraft();
            switch (action) {
              case 'move':
                onMove();
              case 'all':
                change(doc.selectAllPixels);
              case 'invert':
                change(doc.invertSelection);
              case 'restore':
                change(doc.restoreSelection);
              case 'erase':
                if (doc.eraseSelectedPixels()) edited();
              case 'copy':
                if (doc.copySelectionToLayer()) edited();
              case 'cut':
                if (doc.copySelectionToLayer(cut: true)) edited();
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'move',
              enabled: doc.canTransformSelection(),
              child: const Text('Move selection'),
            ),
            const PopupMenuItem(value: 'all', child: Text('Select all')),
            const PopupMenuItem(
              value: 'invert',
              child: Text('Invert selection'),
            ),
            PopupMenuItem(
              value: 'restore',
              enabled: doc.canRestoreSelection,
              child: const Text('Reselect previous area'),
            ),
            PopupMenuItem(
              value: 'copy',
              enabled: doc.canCopySelection,
              child: const Text('Copy to layer'),
            ),
            PopupMenuItem(
              value: 'cut',
              enabled: doc.canCopySelection && doc.canTransformSelection(),
              child: const Text('Cut to layer'),
            ),
            PopupMenuItem(
              value: 'erase',
              enabled: doc.canTransformSelection(),
              child: const Text('Erase selected pixels'),
            ),
          ],
        ),
        IconButton(
          tooltip: 'Shadow pull',
          onPressed: doc.canTransformSelection() ? onShadow : null,
          icon: const Icon(Icons.blur_linear),
        ),
        IconButton(
          tooltip: 'Transform selection',
          onPressed: doc.canTransformSelection()
              ? () async {
                  if (await editSelectionTransform(context, doc, () {
                        if (context.mounted) redraw();
                      }) &&
                      context.mounted)
                    edited();
                }
              : null,
          icon: const Icon(Icons.transform),
        ),
        IconButton(
          tooltip: 'Deselect',
          onPressed: doc.region == null
              ? null
              : () => change(() => doc.selection = null),
          icon: const Icon(Icons.deselect),
        ),
      ],
    );
  }
}
