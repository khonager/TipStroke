import 'package:flutter/material.dart';
import 'display_rotation.dart';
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
    required this.onTransformPhoto,
    required this.onMove,
    required this.onShape,
    required this.onOperation,
    required this.redraw,
    required this.edited,
  });
  final Future<void> Function() onTransformPhoto;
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

    void restore() => change(doc.restoreSelection);
    final layers = List.generate(doc.layerCount, (i) => i);
    final reference = layers.where(doc.isReferenceLayer).firstOrNull;
    final canTransform = doc.canTransformSelection();

    Widget button(
      String label,
      IconData icon,
      VoidCallback? action, {
      bool? selected,
      VoidCallback? onHold,
    }) => IconButton(
      tooltip: label,
      icon: UprightControl(child: Icon(icon)),
      isSelected: selected,
      style: selected == true
          ? IconButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
              foregroundColor: Theme.of(
                context,
              ).colorScheme.onSecondaryContainer,
            )
          : null,
      onPressed: action == null
          ? null
          : () {
              closeDraft();
              action();
            },
      onLongPress: onHold,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final (shape, icon, name) in const [
              (
                SelectionShape.polygon,
                Icons.polyline_outlined,
                'Polygon selection',
              ),
              (SelectionShape.freehand, Icons.gesture, 'Lasso selection'),
              (
                SelectionShape.rectangle,
                Icons.crop_square,
                'Rectangle selection',
              ),
              (
                SelectionShape.ellipse,
                Icons.panorama_fish_eye,
                'Ellipse selection',
              ),
            ])
              button(
                name,
                icon,
                () => onShape(shape),
                selected: selectionShape == shape,
                onHold:
                    shape != SelectionShape.polygon && doc.canRestoreSelection
                    ? restore
                    : null,
              ),
            for (final (operation, icon, name) in const [
              (SelectionOperation.replace, Icons.select_all, 'New selection'),
              (SelectionOperation.add, Icons.add, 'Add to selection'),
              (
                SelectionOperation.subtract,
                Icons.remove,
                'Subtract from selection',
              ),
              (
                SelectionOperation.intersect,
                Icons.join_inner,
                'Intersect selection',
              ),
            ])
              button(
                name,
                icon,
                () => onOperation(operation),
                selected: selectionOperation == operation,
              ),
          ],
        ),
        if (selectionShape == SelectionShape.polygon)
          const Text('Tap corners, then tap the first dot to close.'),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            if (doc.layerPhoto(doc.activeLayer) != null) ...[
              button(
                'Crop image',
                Icons.crop,
                doc.region == null || doc.isLayerLocked(doc.activeLayer)
                    ? null
                    : () async {
                        if (await doc.cropPhotoToSelection() &&
                            context.mounted) {
                          edited();
                          await onTransformPhoto();
                        }
                      },
              ),
              button(
                'Transform image',
                Icons.photo_size_select_large,
                doc.isLayerLocked(doc.activeLayer) ? null : onTransformPhoto,
              ),
            ],
            button(
              'Select all',
              Icons.select_all,
              () => change(doc.selectAllPixels),
              onHold: doc.canRestoreSelection ? restore : null,
            ),
            button(
              'Reselect previous area',
              Icons.history,
              doc.canRestoreSelection ? restore : null,
            ),
            button(
              'Invert selection',
              Icons.flip_to_back,
              () => change(doc.invertSelection),
            ),
            button(
              'Deselect',
              Icons.deselect,
              doc.region == null
                  ? null
                  : () => change(() => doc.selection = null),
            ),
            button(
              'Move selection',
              Icons.open_with,
              doc.canMoveSelection ? onMove : null,
            ),
            button(
              'Transform selection',
              Icons.transform,
              canTransform
                  ? () async {
                      if (await editSelectionTransform(context, doc, () {
                            if (context.mounted) redraw();
                          }) &&
                          context.mounted)
                        edited();
                    }
                  : null,
            ),
            button(
              'Shadow pull',
              Icons.blur_linear,
              canTransform ? onShadow : null,
            ),
            button(
              'Erase selected pixels',
              Icons.delete_outline,
              canTransform
                  ? () {
                      if (doc.eraseSelectedPixels()) edited();
                    }
                  : null,
            ),
            button(
              'Copy to layer',
              Icons.content_copy,
              doc.canCopySelection
                  ? () {
                      if (doc.copySelectionToLayer()) edited();
                    }
                  : null,
            ),
            button(
              'Cut to layer',
              Icons.content_cut,
              doc.canCopySelection && canTransform
                  ? () {
                      if (doc.copySelectionToLayer(cut: true)) edited();
                    }
                  : null,
            ),
            PopupMenuButton<int>(
              tooltip: 'Reference strokes',
              icon: Icon(
                reference == null ? Icons.layers_outlined : Icons.layers,
              ),
              initialValue: reference ?? -1,
              onSelected: (value) {
                closeDraft();
                final index = value < 0 ? reference : value;
                if (index != null && doc.setReferenceLayer(index, value >= 0))
                  edited();
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: -1,
                  checked: reference == null,
                  child: const Text('Off'),
                ),
                for (final i in layers)
                  if (doc.layerPhoto(i) == null)
                    CheckedPopupMenuItem(
                      value: i,
                      checked: reference == i,
                      child: Text(doc.layerName(i)),
                    ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
