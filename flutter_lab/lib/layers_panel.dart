part of 'document_settings.dart';

/// Open alongside the tapped toolbar control in root-overlay coordinates.
/// The transparent barrier lets artists compare their layers against the paper.
Future<void> showLayersPanel(
  BuildContext context,
  Sketch doc,
  VoidCallback onChanged, {
  Rect? anchor,
}) {
  final overlay = Navigator.of(
    context,
    rootNavigator: true,
  ).overlay?.context.findRenderObject();
  final point = anchor == null || overlay is! RenderBox
      ? anchor
      : Rect.fromPoints(
          overlay.globalToLocal(anchor.topLeft),
          overlay.globalToLocal(anchor.bottomRight),
        );
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: const Duration(milliseconds: 130),
    pageBuilder: (context, _, _) => LayoutBuilder(
      builder: (context, box) {
        final media = MediaQuery.of(context);
        const gap = 8.0;
        final safe = Rect.fromLTRB(
          media.padding.left + gap,
          media.padding.top + gap,
          box.maxWidth - media.padding.right - gap,
          box.maxHeight -
              math.max(media.padding.bottom, media.viewInsets.bottom) -
              gap,
        );
        if (safe.isEmpty) return const SizedBox.shrink();
        final width = math.min(
          safe.width,
          (safe.width * .84).clamp(280.0, 360.0),
        );
        final hasAnchor =
            point != null &&
            point.overlaps(Rect.fromLTWH(0, 0, box.maxWidth, box.maxHeight));
        final below = hasAnchor
            ? (point.bottom + gap).clamp(safe.top, safe.bottom)
            : safe.top;
        final above = hasAnchor
            ? (point.top - gap).clamp(safe.top, safe.bottom)
            : safe.top;
        final opensUp =
            hasAnchor &&
            safe.bottom - below < math.min(safe.height * .58, 280) &&
            above - safe.top > safe.bottom - below;
        final available = opensUp ? above - safe.top : safe.bottom - below;
        final maxHeight = math.min(
          available,
          math.min(560.0, safe.height * .84),
        );
        final left = ((hasAnchor ? point.right : safe.right) - width).clamp(
          safe.left,
          safe.right - width,
        );
        return Stack(
          children: [
            Positioned(
              left: left,
              width: width,
              top: opensUp ? null : below,
              bottom: opensUp ? box.maxHeight - above : null,
              child: Material(
                key: const ValueKey('layers-palette'),
                elevation: 12,
                shadowColor: const Color(0xaa000000),
                clipBehavior: Clip.antiAlias,
                color: const Color(0xff202126),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: Color(0xff45464c)),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: _LayerControls(
                    doc: doc,
                    onChanged: onChanged,
                    floating: true,
                    height: maxHeight,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _LayerControls extends StatefulWidget {
  const _LayerControls({
    required this.doc,
    required this.onChanged,
    this.onImporting,
    this.floating = false,
    this.height = double.infinity,
  });
  final Sketch doc;
  final VoidCallback onChanged;
  final ValueChanged<bool>? onImporting;
  final bool floating;
  final double height;

  @override
  State<_LayerControls> createState() => _LayerControlsState();
}

class _LayerControlsState extends State<_LayerControls> {
  static const accent = Color(0xffff836d);
  static const rowHeight = 58.0;
  Sketch get doc => widget.doc;
  late final scroll = ScrollController(
    initialScrollOffset: (doc.layerCount - 1 - doc.activeLayer) * rowHeight,
  );
  double? draftOpacity;
  bool importing = false;
  String? importError;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void update(bool changed) {
    if (!changed) return;
    widget.onChanged();
    if (mounted) setState(() {});
  }

  void revealActive() {
    if (!widget.floating) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final top = (doc.layerCount - 1 - doc.activeLayer) * rowHeight;
      final extent = scroll.position.viewportDimension;
      final offset = top < scroll.offset
          ? top
          : math.max(scroll.offset, top + rowHeight - extent);
      scroll.jumpTo(offset.clamp(0, scroll.position.maxScrollExtent));
    });
  }

  void add() {
    update(doc.addLayer());
    revealActive();
  }

  Future<void> importPhoto() async {
    if (importing) return;
    final changed = widget.onChanged;
    final onImporting = widget.onImporting;
    onImporting?.call(true);
    setState(() {
      importing = true;
      importError = null;
    });
    try {
      if (await importLayerPhoto(doc)) {
        changed();
        if (mounted) revealActive();
      }
    } catch (error) {
      if (mounted)
        setState(
          () => importError = error is FormatException
              ? error.message
              : 'Could not import the photo. $error',
        );
    } finally {
      onImporting?.call(false);
      if (mounted) setState(() => importing = false);
    }
  }

  void toggleSelection(int index) {
    final prior = doc.activeLayer;
    if (!doc.toggleLayerSelection(index)) return;
    if (doc.activeLayer != prior) widget.onChanged();
    setState(() {});
  }

  Widget actionIcon(
    String label,
    IconData icon,
    VoidCallback? action, {
    Color? color,
  }) => IconButton(
    tooltip: label,
    onPressed: action,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    padding: EdgeInsets.zero,
    icon: Icon(icon, size: 19, color: color),
  );

  Future<void> settings(int i) => showDialog<void>(
    context: context,
    builder: (_) =>
        _LayerSettings(doc: doc, index: i, onChanged: () => update(true)),
  );

  Widget row(int i) {
    final floating = widget.floating;
    final active = i == doc.activeLayer, selected = doc.isLayerSelected(i);
    final scheme = Theme.of(context).colorScheme;
    final textColor = floating ? const Color(0xfff5f2ee) : scheme.onSurface;
    final secondary = floating
        ? const Color(0xffbdbbc1)
        : scheme.onSurfaceVariant;
    final marker = floating ? accent : scheme.primary;
    final percent = (doc.layerOpacity(i) * 100).round();
    final kind = doc.layerPhoto(i) == null ? 'Paint' : 'Image';
    final mode = doc.layerBlendMode(i);
    final indented = doc.layerGroup(i) != null;
    final selectionLabel =
        '${selected ? 'Remove' : 'Add'} ${doc.layerName(i)} ${selected ? 'from' : 'to'} selection';
    return Padding(
      key: ValueKey(doc.layerId(i)),
      padding: EdgeInsets.fromLTRB(indented ? 16 : 6, 2, 6, 2),
      child: Material(
        color: selected
            ? (floating ? const Color(0xff392c2b) : scheme.secondaryContainer)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
          side: BorderSide(
            color: active ? marker.withValues(alpha: .87) : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => update(doc.selectLayer(i)),
          onLongPress: () => toggleSelection(i),
          child: Row(
            children: [
              actionIcon(
                '${doc.isLayerVisible(i) ? 'Hide' : 'Show'} layer ${i + 1}',
                doc.isLayerVisible(i)
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                () => update(doc.setLayerVisible(i, !doc.isLayerVisible(i))),
                color: doc.isLayerVisible(i) ? textColor : secondary,
              ),
              Tooltip(
                message: selectionLabel,
                child: Semantics(
                  button: true,
                  label: selectionLabel,
                  child: InkWell(
                    onTap: () => toggleSelection(i),
                    child: SizedBox(
                      width: 46,
                      height: 48,
                      child: Center(
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LayerArtworkThumbnail(
                                doc: doc,
                                index: i,
                                size: 39,
                              ),
                            ),
                            if (selected && doc.selectedLayerCount > 1)
                              Positioned(
                                right: -3,
                                bottom: -3,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: marker,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check,
                                    size: 13,
                                    color: Color(0xff201c1b),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doc.layerName(i),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    Text(
                      [
                        if (active) 'Active',
                        kind,
                        if (mode != LayerBlendMode.normal) mode.label,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: secondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (doc.isLayerLocked(i))
                Icon(Icons.lock_outline, size: 13, color: secondary),
              Text(
                '$percent%',
                style: TextStyle(color: secondary, fontSize: 11),
              ),
              menu(i),
            ],
          ),
        ),
      ),
    );
  }

  Widget menu(int i) => PopupMenuButton<String>(
    tooltip: 'Options for ${doc.layerName(i)}',
    constraints: const BoxConstraints(minWidth: 180),
    icon: const Icon(Icons.more_vert, size: 18),
    iconSize: 18,
    padding: EdgeInsets.zero,
    onSelected: (action) async {
      switch (action) {
        case 'filter':
          if (await editFilter(context, doc, i) && mounted) update(true);
        case 'colorize':
          if (await editColorize(context, doc, i) && mounted) update(true);
        case 'photo':
          if (await editPhotoTransform(context, doc, i) && mounted)
            update(true);
        case 'settings':
          await settings(i);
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
      const PopupMenuItem(value: 'filter', child: Text('Raster adjustment')),
      const PopupMenuItem(
        value: 'colorize',
        child: Text('Colorize from hints'),
      ),
      if (doc.layerPhoto(i) != null)
        const PopupMenuItem(value: 'photo', child: Text('Transform image')),
      if (i > 0 &&
          (doc.layerGroup(i) == null ||
              doc.layerGroup(i) != doc.layerGroup(i - 1)))
        const PopupMenuItem(
          value: 'group',
          child: Text('Group with layer below'),
        ),
      if (doc.layerGroup(i) != null) ...[
        const PopupMenuItem(value: 'ungroup', child: Text('Ungroup')),
        PopupMenuItem(
          value: 'group-up',
          enabled: doc.layerGroup(i) != doc.layerGroup(doc.layerCount - 1),
          child: const Text('Move group up'),
        ),
        PopupMenuItem(
          value: 'group-down',
          enabled: doc.layerGroup(i) != doc.layerGroup(0),
          child: const Text('Move group down'),
        ),
      ],
      const PopupMenuItem(value: 'settings', child: Text('Layer settings')),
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
                (doc.isLayerSelected(i) ? doc.selectedLayerCount : 1) <=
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
  );

  @override
  Widget build(BuildContext context) {
    final floating = widget.floating;
    final canAdd = !importing && doc.layerCount < Sketch.maxLayers;
    final canImport = canAdd && doc.mediaDrawingActive;
    final title = Text(
      'Layers (${doc.layerCount})',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: floating
          ? const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Color(0xfff7f5f2),
            )
          : Theme.of(context).textTheme.titleMedium,
    );
    final header = Padding(
      padding: EdgeInsets.fromLTRB(floating ? 14 : 0, 3, floating ? 4 : 0, 0),
      child: Row(
        children: [
          Expanded(child: title),
          if (doc.selectedLayerCount > 1)
            actionIcon(
              'Duplicate ${doc.selectedLayerCount} selected layers',
              Icons.copy_all,
              doc.layerCount + doc.selectedLayerCount <= Sketch.maxLayers
                  ? () => update(doc.duplicateLayer(doc.activeLayer))
                  : null,
            ),
          if (floating)
            actionIcon(
              'Close layers',
              Icons.close,
              () => Navigator.pop(context),
            ),
          if (!floating) ...[
            actionIcon(
              'Import photo',
              Icons.add_photo_alternate_outlined,
              canImport ? importPhoto : null,
            ),
            TextButton.icon(
              onPressed: canAdd ? add : null,
              icon: const Icon(Icons.add),
              label: const Text('Add layer'),
            ),
          ],
        ],
      ),
    );
    final actions = Padding(
      padding: const EdgeInsets.fromLTRB(12, 1, 12, 7),
      child: Row(
        children: [
          Expanded(
            child: TextButton.icon(
              onPressed: canAdd ? add : null,
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add layer'),
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xff34343b),
                foregroundColor: const Color(0xfff6f3f0),
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextButton.icon(
              onPressed: canImport ? importPhoto : null,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
              label: const Text('Import photo'),
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xff34343b),
                foregroundColor: const Color(0xfff6f3f0),
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
          ),
        ],
      ),
    );
    final active = doc.activeLayer;
    final opacity = draftOpacity ?? doc.layerOpacity(active);
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1, color: Color(0xff3d3c41)),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 3, 7, 0),
          child: Row(
            children: [
              Text(
                'Opacity ${(opacity * 100).round()}%',
                style: const TextStyle(fontSize: 12, color: Color(0xffd5d3d5)),
              ),
              Expanded(
                child: Semantics(
                  label: 'Active layer opacity',
                  child: Slider(
                    value: opacity,
                    activeColor: accent,
                    inactiveColor: const Color(0xff49484e),
                    onChanged: (v) => setState(() => draftOpacity = v),
                    onChangeEnd: (v) {
                      setState(() => draftOpacity = null);
                      update(doc.setLayerOpacity(active, v));
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7),
          child: Row(
            children: [
              actionIcon(
                'Move active layer up',
                Icons.arrow_upward,
                active + 1 < doc.layerCount
                    ? () {
                        update(doc.moveLayer(active, active + 1));
                        revealActive();
                      }
                    : null,
              ),
              actionIcon(
                'Move active layer down',
                Icons.arrow_downward,
                active > 0
                    ? () {
                        update(doc.moveLayer(active, active - 1));
                        revealActive();
                      }
                    : null,
              ),
              const Spacer(),
              actionIcon(
                'Active layer settings',
                Icons.tune,
                () => settings(active),
              ),
              actionIcon(
                'Delete active layer',
                Icons.delete_outline,
                doc.layerCount > 1
                    ? () {
                        update(doc.deleteLayer(active));
                        revealActive();
                      }
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
    final feedback = [
      if (importing) const LinearProgressIndicator(minHeight: 2),
      if (importError != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              importError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
    ];
    if (!floating)
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: header),
          for (final message in feedback) SliverToBoxAdapter(child: message),
          SliverFixedExtentList.builder(
            itemExtent: rowHeight,
            itemCount: doc.layerCount,
            itemBuilder: (_, index) => row(doc.layerCount - 1 - index),
          ),
        ],
      );
    final cramped =
        widget.height < 270 * MediaQuery.textScalerOf(context).scale(1);
    final contents = cramped
        ? ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              header,
              actions,
              ...feedback,
              for (int i = doc.layerCount - 1; i >= 0; i--)
                SizedBox(height: rowHeight, child: row(i)),
              footer,
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              header,
              actions,
              ...feedback,
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  controller: scroll,
                  padding: EdgeInsets.zero,
                  itemExtent: rowHeight,
                  itemCount: doc.layerCount,
                  itemBuilder: (_, index) => row(doc.layerCount - 1 - index),
                ),
              ),
              footer,
            ],
          );
    return Theme(
      data: Theme.of(context).copyWith(
        brightness: Brightness.dark,
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: const Color(0xffdedce0),
            disabledForegroundColor: const Color(0xff59595f),
          ),
        ),
      ),
      child: PopScope(
        canPop: !importing,
        child: AbsorbPointer(absorbing: importing, child: contents),
      ),
    );
  }
}
