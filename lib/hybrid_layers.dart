part of 'hybrid_editor.dart';

/// Session-local undo for presentation edits. Stroke undo/redo remains owned
/// by WorldBook. Only an accepted layer draft is published to disk.
class _PlanePanel extends StatefulWidget {
  const _PlanePanel(this.initial, this.active, this.surface, this.preview);
  final WorldLayers initial;
  final WorldPlane active;
  final WorldPadState surface;
  final ValueChanged<WorldLayers> preview;
  @override
  State<_PlanePanel> createState() => _PlanePanelState();
}

class _PlanePanelState extends State<_PlanePanel> {
  late WorldPlane active = widget.active;
  late final history = [widget.initial];
  int cursor = 0;
  WorldLayers get layers => history[cursor];
  void seek(int position) {
    setState(() => cursor = position);
    widget.preview(layers);
  }

  void change(WorldPlane plane, PlaneStyle style) {
    history.removeRange(cursor + 1, history.length);
    history.add(layers.withPlane(plane, style));
    seek(cursor + 1);
  }

  Widget row(WorldPlane plane) {
    final style = layers[plane];
    return PlaneLayerRow(
      key: ValueKey('plane-${plane.name}'),
      index: plane.index,
      name: style.name,
      kind: plane == WorldPlane.paths ? 'Scalable' : 'Paint',
      thumbnail: widget.surface.layerThumbnail(plane),
      active: active == plane,
      visible: style.visible,
      opacity: style.opacity,
      select: () => setState(() => active = plane),
      rename: (name) => change(plane, layers[plane].copyWith(name: name)),
      visibility: (v) => change(plane, layers[plane].copyWith(visible: v)),
      preview: (v) => widget.preview(
        layers.withPlane(plane, layers[plane].copyWith(opacity: v)),
      ),
      commit: (v) => change(plane, layers[plane].copyWith(opacity: v)),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(6),
    children: [
      Row(
        children: [
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Layers',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Undo layer change',
            onPressed: cursor > 0 ? () => seek(cursor - 1) : null,
            icon: const TipIcon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Redo layer change',
            onPressed: cursor + 1 < history.length
                ? () => seek(cursor + 1)
                : null,
            icon: const TipIcon(Icons.redo),
          ),
          CloseButton(onPressed: () => Navigator.pop(context)),
        ],
      ),
      row(WorldPlane.paths),
      row(WorldPlane.pigment),
      const Padding(
        padding: EdgeInsets.all(10),
        child: Text(
          'Hybrid has two fixed layers. Round pen and rectangles draw above brushes and watercolor.',
          style: TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('apply-planes'),
            onPressed: () {
              FocusScope.of(context).unfocus();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && ModalRoute.isCurrentOf(context) == true)
                  Navigator.pop(context, (active, layers));
              });
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    ],
  );
}
