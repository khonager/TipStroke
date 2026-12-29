part of 'brush_library_panel.dart';

class _DualControls extends StatelessWidget {
  const _DualControls({
    required this.brush,
    required this.shelf,
    required this.update,
    required this.edit,
  });
  final LibraryBrush brush;
  final BrushPreferences shelf;
  final ValueChanged<VoidCallback> update;
  final Future<bool> Function(LibraryBrush) edit;

  @override
  Widget build(BuildContext context) {
    final second = brush.secondary;
    return ExpansionTile(
      key: const PageStorageKey('dual-controls'),
      tilePadding: EdgeInsets.zero,
      title: const Text('Dual brush', key: ValueKey('dual-brush')),
      subtitle: second == null
          ? null
          : Text(second.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          brush.style != TipStyle.stamp || !brush.usesStamps
              ? 'Combining converts this draft to stamps. Line and shading effects may change.'
              : 'The primary tip paints the color. The second tip controls coverage. Both settings are saved with this tip.',
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: () async {
                final source = await pickBrushTemplate(
                  context,
                  shelf,
                  secondary: true,
                );
                if (source == null || !context.mounted) return;
                final mask = source.stampCopy();
                update(() {
                  if (brush.style != TipStyle.stamp)
                    brush.restore(brush.stampCopy().preferences());
                  brush.separateStamps = true;
                  brush.secondary = mask;
                  if (second == null) {
                    brush.combineMode = 1;
                    brush.independentMask = true;
                  }
                });
              },
              child: Text(
                second == null ? 'Add second tip' : 'Replace second tip',
              ),
            ),
            if (second != null) ...[
              TextButton(
                onPressed: () async {
                  final draft = LibraryBrush.fromPackage(second.package());
                  if (await edit(draft) && context.mounted)
                    update(() => brush.secondary = draft);
                },
                child: const Text('Edit secondary stamp'),
              ),
              TextButton(
                onPressed: () => update(() => brush.secondary = null),
                child: const Text('Remove second tip'),
              ),
            ],
          ],
        ),
        if (second != null) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Independent spacing'),
            subtitle: const Text('Use the second tip’s own stamp intervals.'),
            value: brush.independentMask,
            onChanged: (v) => update(() => brush.independentMask = v),
          ),
          const Text('Combine masks'),
          Wrap(
            spacing: 6,
            children: [
              for (final e in maskModes.entries)
                ChoiceChip(
                  key: ValueKey('combineMode-${e.value}'),
                  label: Text(e.value),
                  showCheckmark: false,
                  selected: brush.combineMode == e.key,
                  onSelected: (_) => update(() => brush.combineMode = e.key),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
