import 'package:flutter/material.dart';
import 'fine_slider.dart';

import 'tip_icon.dart';

import 'selection_geometry.dart';
import 'sketch.dart';

enum _Extra {
  selectAll,
  restore,
  invert,
  cut,
  erase,
  shadow,
  photo,
  crop,
  reference,
}

class SelectionControls extends StatelessWidget {
  const SelectionControls({
    super.key,
    required this.doc,
    required this.selectionShape,
    this.wandControls,
    required this.selectionOperation,
    required this.modifying,
    required this.onModify,
    required this.closeDraft,
    required this.onShadow,
    required this.onTransformPhoto,
    required this.onTransform,
    required this.onShape,
    required this.onOperation,
    required this.redraw,
    required this.edited,
  });
  final Future<void> Function() onTransformPhoto;
  final VoidCallback onTransform;
  final Sketch doc;
  final SelectionShape selectionShape;
  final Widget? wandControls;
  final SelectionOperation selectionOperation;
  final bool modifying;
  final VoidCallback closeDraft, onShadow, redraw, edited, onModify;
  final ValueChanged<SelectionShape> onShape;
  final ValueChanged<SelectionOperation> onOperation;

  Future<void> _reference(BuildContext anchor) async {
    final layers = List.generate(doc.layerCount, (i) => i);
    final reference = layers.where(doc.isReferenceLayer).firstOrNull;
    final overlay =
        Navigator.of(anchor).overlay!.context.findRenderObject()! as RenderBox;
    final box = anchor.findRenderObject()! as RenderBox;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(overlay),
      Offset.zero & box.size,
    );
    final value = await showMenu<int>(
      context: anchor,
      semanticLabel: 'Reference strokes',
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      initialValue: reference ?? -1,
      items: [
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
    );
    if (!anchor.mounted || value == null) return;
    final index = value < 0 ? reference : value;
    if (index != null && doc.setReferenceLayer(index, value >= 0)) edited();
  }

  @override
  Widget build(BuildContext context) {
    final selected = doc.region != null;
    final photo = doc.layerPhoto(doc.activeLayer) != null;
    final canTransform = doc.canTransformSelection();
    final unlocked = !doc.isLayerLocked(doc.activeLayer);
    void change(VoidCallback action) {
      closeDraft();
      action();
      redraw();
    }

    Future<void> transform() async {
      closeDraft();
      if (photo) return onTransformPhoto();
      onTransform();
    }

    final more = Builder(
      builder: (anchor) => PopupMenuButton<_Extra>(
        tooltip: 'More selection actions',
        icon: const TipIcon(Icons.more_horiz),
        onSelected: (choice) async {
          closeDraft();
          switch (choice) {
            case _Extra.selectAll:
              doc.selectAllPixels();
              redraw();
            case _Extra.restore:
              doc.restoreSelection();
              redraw();
            case _Extra.invert:
              doc.invertSelection();
              redraw();
            case _Extra.cut:
              if (doc.copySelectionToLayer(cut: true)) edited();
            case _Extra.erase:
              if (doc.eraseSelectedPixels()) edited();
            case _Extra.shadow:
              onShadow();
            case _Extra.photo:
              await onTransformPhoto();
            case _Extra.crop:
              if (await doc.cropPhotoToSelection() && context.mounted) {
                edited();
                await onTransformPhoto();
              }
            case _Extra.reference:
              await _reference(anchor);
          }
        },
        itemBuilder: (_) => [
          if (selected)
            const PopupMenuItem(
              value: _Extra.selectAll,
              child: Text('Select all'),
            ),
          if (!selected && doc.canRestoreSelection)
            const PopupMenuItem(
              value: _Extra.restore,
              child: Text('Reselect previous area'),
            ),
          if (selected)
            const PopupMenuItem(
              value: _Extra.invert,
              child: Text('Invert selection'),
            ),
          if (photo && !selected)
            PopupMenuItem(
              value: _Extra.photo,
              enabled: unlocked,
              child: const Text('Transform image'),
            ),
          if (photo && selected)
            PopupMenuItem(
              value: _Extra.crop,
              enabled: unlocked,
              child: const Text('Crop image'),
            ),
          if (canTransform) ...[
            PopupMenuItem(
              value: _Extra.cut,
              enabled: doc.canCopySelection,
              child: const Text('Cut to layer'),
            ),
            const PopupMenuItem(
              value: _Extra.shadow,
              child: Text('Shadow pull'),
            ),
          ],
          PopupMenuItem(
            value: _Extra.reference,
            child: Row(
              children: [
                const Flexible(child: Text('Reference strokes')),
                if (doc.hasReferenceLayer) const TipIcon(Icons.check, size: 16),
                const TipIcon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
          if (canTransform) ...[
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: _Extra.erase,
              child: Text('Erase selected pixels'),
            ),
          ],
        ],
      ),
    );

    Widget action(
      String label,
      String tooltip,
      VoidCallback? tap, {
      bool chevron = false,
    }) => TextButton(
      onPressed: tap,
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        textStyle: Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      child: Tooltip(
        message: tooltip,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text(label, textAlign: TextAlign.center)),
            if (chevron) const TipIcon(Icons.expand_more, size: 16),
          ],
        ),
      ),
    );

    final picking = !selected || modifying;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (picking) ...[
              _Picker<SelectionShape>(
                tooltip: 'Selection shape',
                values: SelectionShape.values,
                selected: selectionShape,
                label: (shape) =>
                    shape == SelectionShape.freehand ? 'Lasso' : shape.label,
                choose: (shape) {
                  closeDraft();
                  onShape(shape);
                },
              ),
              _Picker<SelectionOperation>(
                tooltip: 'Selection operation',
                values: SelectionOperation.values,
                selected: selectionOperation,
                label: (op) =>
                    op == SelectionOperation.replace ? 'New' : op.label,
                choose: (op) {
                  closeDraft();
                  onOperation(op);
                },
              ),
              if (selected)
                action('Done', 'Finish modifying selection', () {
                  closeDraft();
                  onModify();
                })
              else
                action(
                  'Select all',
                  'Select all',
                  () => change(doc.selectAllPixels),
                ),
            ] else ...[
              action('Modify', 'Modify selection', () {
                closeDraft();
                onModify();
              }, chevron: true),
              action(
                'Transform',
                photo ? 'Transform image' : 'Transform selection',
                (photo ? unlocked : canTransform) ? transform : null,
              ),
              if (!photo)
                action(
                  'Copy',
                  'Copy to layer',
                  doc.canCopySelection
                      ? () {
                          closeDraft();
                          if (doc.copySelectionToLayer()) edited();
                        }
                      : null,
                ),
            ],
            if (picking)
              more
            else
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  action(
                    'Deselect',
                    'Deselect',
                    () => change(() => doc.selection = null),
                  ),
                  more,
                ],
              ),
          ],
        ),
        if (wandControls != null) wandControls!,
        if (picking && selectionShape == SelectionShape.polygon)
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Text(
              'Tap corners, then tap the first dot to close.',
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

class _Picker<T> extends StatelessWidget {
  const _Picker({
    required this.tooltip,
    required this.values,
    required this.selected,
    required this.label,
    required this.choose,
  });
  final String tooltip;
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> choose;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    initialValue: selected,
    onSelected: choose,
    itemBuilder: (_) => [
      for (final value in values)
        CheckedPopupMenuItem(
          value: value,
          checked: selected == value,
          child: Text(label(value)),
        ),
    ],
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label(selected),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const TipIcon(Icons.expand_more, size: 16),
          ],
        ),
      ),
    ),
  );
}

const gapWidths = [0, 1, 2, 3, 4, 8, 12, 16, 24, 32, 48, maxFillGap];

class WandControls extends StatelessWidget {
  const WandControls({
    super.key,
    required this.tolerance,
    required this.gap,
    required this.onTolerance,
    required this.onGap,
  });
  final int tolerance, gap;
  final ValueChanged<int> onTolerance, onGap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            Text('Tolerance $tolerance'),
            PopupMenuButton<int>(
              tooltip: 'Wand gap closing',
              onSelected: onGap,
              itemBuilder: (_) => [
                for (final width in gapWidths)
                  CheckedPopupMenuItem(
                    value: width,
                    checked: gap == width,
                    child: Text(width == 0 ? 'Off' : 'Close up to $width px'),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(gap == 0 ? 'Gaps off' : 'Gaps $gap px'),
                    ),
                    const TipIcon(Icons.expand_more, size: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
        FineSlider(
          sliderKey: const ValueKey('wand-tolerance'),
          value: tolerance.toDouble(),
          max: 255,
          divisions: 255,
          label: 'Tolerance $tolerance',
          onChanged: (v) => onTolerance(v.round()),
        ),
      ],
    ),
  );
}
