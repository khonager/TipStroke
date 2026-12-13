part of 'gallery_page.dart';

class _GalleryCardId extends ValueKey<String> {
  const _GalleryCardId(super.value);
}

extension _GalleryGrid on _GalleryPageState {
  void _togglePreviewSize() => setState(() {
    _previewSizeOpen = !_previewSizeOpen;
    _previewSizeDraft = null;
  });

  Future<void> _savePreviewSize(double size) async {
    setState(() => _previewSizeDraft = null);
    if (layout.previewSize == size) return;
    await _perform(() async {
      layout.previewSize = size;
      await layout.save();
    }, reloadGallery: false);
  }

  Widget _previewSizeSlider(double size) => Row(
    children: [
      IconButton(
        tooltip: 'Fit all previews',
        icon: const Icon(Icons.apps),
        onPressed: busy ? null : () => _savePreviewSize(0),
      ),
      Expanded(
        child: Semantics(
          label: 'Preview size',
          child: Slider(
            value: size,
            semanticFormatterCallback: (value) => switch (value) {
              0 => 'Fit all previews',
              1 => 'Full width',
              _ => '${(value * 100).round()}%',
            },
            onChanged: busy
                ? null
                : (value) => setState(() => _previewSizeDraft = value),
            onChangeEnd: _savePreviewSize,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Full width',
        icon: const Icon(Icons.crop_landscape_outlined),
        onPressed: busy ? null : () => _savePreviewSize(1),
      ),
      IconButton(
        tooltip: 'Close preview size',
        icon: const Icon(Icons.close),
        onPressed: _togglePreviewSize,
      ),
    ],
  );

  Future<void> _moveCard(List<String> ids, int from, int to) async {
    if (from == to || from < 0 || to < 0 || to >= ids.length) return;
    await _perform(() async {
      layout.reorder(ids, from, to);
      await layout.save();
    });
  }

  Future<void> _dropCard(
    List<String> ids,
    int from,
    int to,
    bool group,
    bool after,
  ) async {
    if (from == to || from < 0 || to < 0) return;
    final source = ids[from], target = ids[to];
    if (group && stack == null && !layout.stacks.containsKey(source)) {
      await _perform(() async {
        final targetIsStack = layout.stacks.containsKey(target);
        final children = targetIsStack
            ? layout.visibleIds(projects, target)
            : [target];
        final dest = targetIsStack ? target : layout.addStack('Stack');
        if (!targetIsStack) {
          layout.move(target, dest);
          layout.order.remove(dest);
          final top = ids.indexOf(target);
          final ordered = List.of(ids)..[top] = dest;
          layout.order.removeWhere(ids.contains);
          layout.order.addAll(ordered.where((id) => id != source));
        }
        children.add(source);
        layout.order.removeWhere(children.contains);
        layout.order.addAll(children);
        layout.move(source, dest);
        await layout.save();
      });
    } else {
      await _moveCard(
        ids,
        from,
        (to + (after ? 1 : 0) - (from < to ? 1 : 0)).clamp(0, ids.length - 1),
      );
    }
  }

  ({String id, bool group, bool after})? _cardAt(Offset global, String source) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, global, View.of(context).viewId);
    for (final entry in hit.path.whereType<BoxHitTestEntry>()) {
      if (entry.target case final RenderMetaData box) {
        if (box.metaData case final _GalleryCardId key) {
          final p = entry.localPosition, size = box.size;
          final group = Rect.fromLTRB(
            size.width * .22,
            size.height * .18,
            size.width * .78,
            size.height * .82,
          );
          return (
            id: key.value,
            group: stack == null && !layout.stacks.containsKey(source) && group.contains(p),
            after: p.dy > size.height / 2 || p.dx > size.width / 2,
          );
        }
      }
    }
    return null;
  }

  void _updateDragTarget(String source) {
    final point = _dragPoint, scroller = dragScroller;
    if (!mounted || point == null || scroller == null) return;
    final target = _cardAt(point, source);
    _dropHighlight.value = target == null || target.id == source ? null : target;
    final box = scroller.scrollable.context.findRenderObject()! as RenderBox;
    scroller.startAutoScrollIfNecessary(
      Rect.fromCenter(
        center: point,
        width: 1,
        height: math.min(100.0, box.size.height),
      ),
    );
  }

  Widget _grid(
    List<String> ids,
    Map<String, GalleryProject> byId,
  ) => LayoutBuilder(
    builder: (context, c) {
      final showSlider = _previewSizeOpen && !trash && !selecting && !reordering;
      final sliderHeight = showSlider ? math.min(48.0, c.maxHeight) : 0.0;
      final masonry = GalleryMasonryDelegate.forViewport(
        c.deflate(EdgeInsets.only(top: sliderHeight)),
        preferredWidth: layout.cardWidth,
        scaledCaption: MediaQuery.textScalerOf(context).scale(36),
        artworkRatios: ids.map((id) => byId[id]?.aspectRatio ?? 1.4),
        previewSize: _previewSizeDraft ?? layout.previewSize,
        requireCaption: selecting || trash || reordering,
        extraCaption: reordering ? 40 : 0,
      );
      final showCaption = masonry.caption > 0;
      final pixelWidth = masonry.widestCard * View.of(context).devicePixelRatio;
      final grid = GridView.builder(
        key: PageStorageKey('drawings-${trash ? 'trash' : stack ?? 'home'}'),
        padding: EdgeInsets.symmetric(vertical: masonry.gap),
        gridDelegate: masonry,
        itemCount: ids.length,
        itemBuilder: (context, index) {
          final id = ids[index],
              project = byId[id],
              name = project?.name ?? layout.stacks[id]!;
          final members = project == null
              ? layout
                    .visibleIds(projects, id)
                    .map((child) => byId[child]!)
                    .toList()
              : <GalleryProject>[];
          final group = project != null
              ? [id]
              : members.map((p) => p.id).toList();
          final checked = group.isNotEmpty && group.every(selected.contains);
          void toggle() => _toggleGroup(group, checked);
          void inspect() {
            if (project != null)
              inspectDrawing(this.context, project, inspectionCache);
          }

          void open() {
            if (busy || trash || reordering) return;
            if (selecting) {
              toggle();
              return;
            }
            if (project == null) {
              _openStack(id);
            } else {
              _perform(() async {
                await _open(project);
                await galleryThumbnail(project).evict();
              });
            }
          }

          final opts = project == null
              ? [('rename', 'Rename stack'), ('unstack', 'Unstack')]
              : [
                  ('inspect', 'Inspect drawing'),
                  ('export', 'Export'),
                  ('rename', 'Rename'),
                  ('duplicate', 'Duplicate'),
                  ('move', 'Move to stack'),
                  if (stack != null) ('moveOut', 'Move out of stack'),
                  if (VaultShield.of(context) != null) ('vault', 'Move to vault'),
                  ('delete', 'Move to Trash'),
                ];
          Widget face;
          // Small overview cards can share decoded thumbnails at a few sizes.
          final pixelEdge = pixelWidth / math.min(1, masonry.ratios[index]);
          final thumbnailEdge = !showCaption && pixelEdge <= 64
              ? (pixelEdge <= 32 ? 32 : 64)
              : null;
          if (project != null && !selecting && !trash && !reordering) {
            face = PinchArtwork(
              key: ValueKey('thumbnail-$id'),
              project: project,
              open: open,
              cache: inspectionCache,
              enabled: !busy,
              thumbnailEdge: thumbnailEdge,
            );
          } else if (project != null) {
            face = artworkImage(galleryThumbnail(project), fit: BoxFit.cover);
          } else {
            face = _StackCover(members, thumbnailEdge);
          }
          if (project != null &&
              showCaption &&
              !trash &&
              !selecting &&
              !reordering &&
              (project.aspectRatio < .5 || project.aspectRatio > 3.2)) {
            face = Stack(
              fit: StackFit.expand,
              children: [
                face,
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: IconButton.filledTonal(
                    tooltip: 'View full drawing',
                    onPressed: busy ? null : inspect,
                    icon: const Icon(Icons.open_in_full, size: 18),
                  ),
                ),
              ],
            );
          }
          final card = Material(
            key: ValueKey(id),
            color: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(3),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ColoredBox(
                    color: const Color(0xff292b30),
                    child:
                        project != null && !trash && !reordering && !selecting
                        ? face
                        : trash || reordering
                            ? ExcludeSemantics(child: face)
                            : Semantics(
                                button: true,
                                enabled: !busy,
                                selected: selecting ? checked : null,
                                label: selecting ? 'Select $name' : 'Open stack $name',
                                onTap: busy ? null : open,
                                excludeSemantics: true,
                                child: InkWell(onTap: busy ? null : open, child: face),
                              ),
                  ),
                ),
                if (showCaption) SizedBox(
                  height: masonry.caption - (reordering ? 40 : 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: busy || trash || reordering ? null : open,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  project == null
                                      ? '${members.length} drawings'
                                      : MaterialLocalizations.of(
                                          context,
                                        ).formatCompactDate(
                                          project.modified.toLocal(),
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (selecting)
                        Checkbox(
                          value: checked,
                          onChanged: busy ? null : (_) => toggle(),
                        )
                      else if (trash && project != null)
                        IconButton(
                          tooltip: 'Restore $name',
                          icon: const Icon(Icons.restore_from_trash),
                          onPressed: busy
                              ? null
                              : () => _action(project, 'restore'),
                        )
                      else if (!reordering)
                        PopupMenuButton<String>(
                          tooltip: 'Options for $name',
                          enabled: !busy,
                          onSelected: (v) {
                            if (v == 'inspect') {
                              inspect();
                            } else if (project == null) {
                              _stackAction(id, v);
                            } else {
                              _action(project, v);
                            }
                          },
                          itemBuilder: (_) => [
                            for (final (value, label) in opts)
                              PopupMenuItem(value: value, child: Text(label)),
                          ],
                        ),
                    ],
                  ),
                ),
                if (reordering)
                  SizedBox(
                    height: 40,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        for (final (offset, title, icon) in [
                          (-1, 'Earlier', Icons.arrow_back),
                          (1, 'Later', Icons.arrow_forward),
                        ])
                          IconButton(
                            tooltip: '$title $name',
                            icon: Icon(icon),
                            onPressed:
                                busy ||
                                    index + offset < 0 ||
                                    index + offset >= ids.length
                                ? null
                                : () => _moveCard(ids, index, index + offset),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
          if (busy || trash || selecting) return card;
          late Size dragSize;
          late Offset grabPoint;
          return MetaData(
            key: ValueKey('drop-$id'),
            metaData: _GalleryCardId(id),
            behavior: HitTestBehavior.opaque,
            child: LongPressDraggable<String>(
              data: id,
              maxSimultaneousDrags: 1,
              onDragStarted: () {
                _stopDragScroll();
                dragScroller = EdgeDraggingAutoScroller(
                  Scrollable.of(context),
                  velocityScalar: 9,
                  onScrollViewScrolled: () => _updateDragTarget(id),
                );
              },
              onDragEnd: (_) {
                if (mounted) _stopDragScroll();
              },
              onDraggableCanceled: (_, _) {
                if (mounted) _stopDragScroll();
              },
              dragAnchorStrategy: (_, context, position) {
                final box = context.findRenderObject()! as RenderBox;
                dragSize = box.size;
                grabPoint = box.globalToLocal(position);
                // The grid uses the finger position to distinguish an edge drop
                // from stacking. Offset the overlay artwork independently.
                return Offset.zero;
              },
              feedback: Builder(
                builder: (_) => Transform.translate(
                  offset: -grabPoint,
                  child: SizedBox.fromSize(
                    key: const ValueKey('gallery-drag-preview'),
                    size: dragSize,
                    child: Opacity(opacity: .72, child: card),
                  ),
                ),
              ),
              childWhenDragging: Opacity(opacity: .4, child: card),
              child: ValueListenableBuilder(
                valueListenable: _dropHighlight,
                child: card,
                builder: (_, target, child) {
                  Border? border;
                  if (target != null && target.id == id) {
                    final side = BorderSide(
                      width: 3,
                      color: Theme.of(context).colorScheme.primary,
                    );
                    border = target.group
                        ? Border.fromBorderSide(side)
                        : target.after ? Border(bottom: side) : Border(top: side);
                  }
                  return DecoratedBox(
                    key: ValueKey('drop-indicator-$id'),
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(border: border),
                    child: child,
                  );
                },
              ),
            ),
          );
        },
      );
      final dropTarget = DragTarget<String>(
        onWillAcceptWithDetails: (d) =>
            !busy && !trash && !selecting && ids.contains(d.data),
        onMove: (d) {
          _dragPoint = d.offset;
          _updateDragTarget(d.data);
        },
        onLeave: (_) {
          _dragPoint = null;
          dragScroller?.stopAutoScroll();
          _dropHighlight.value = null;
        },
        onAcceptWithDetails: (d) {
          // The card underneath a stationary finger can change as the grid scrolls.
          final target = _cardAt(d.offset, d.data);
          _stopDragScroll();
          if (target != null) {
            _dropCard(
              ids,
              ids.indexOf(d.data),
              ids.indexOf(target.id),
              target.group,
              target.after,
            );
          }
        },
        builder: (_, _, _) => grid,
      );
      return Column(
        children: [
          if (showSlider)
            SizedBox(
              height: sliderHeight,
              child: _previewSizeSlider(masonry.previewSize),
            ),
          Expanded(child: dropTarget),
        ],
      );
    },
  );
}

/// Show the first drawing on top, in the same order as the open stack.
class _StackCover extends StatelessWidget {
  const _StackCover(this.members, this.thumbnailEdge);

  final List<GalleryProject> members;
  final int? thumbnailEdge;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (var i = members.length.clamp(2, 3) - 1; i >= 0; i--)
        FractionallySizedBox(
          key: ValueKey('stack-sheet-$i'),
          widthFactor: .76,
          heightFactor: .76,
          alignment: const [
            Alignment.center,
            Alignment(-.54, -.28),
            Alignment(.54, -.28),
          ][i],
          child: Transform.rotate(
            angle: const [0.0, -.13, .13][i],
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0xffd9d5cb),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 5,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  color: const [null, Color(0x29000000), Color(0x48000000)][i],
                  border: Border.all(color: Colors.white54),
                ),
                child: i < members.length
                    ? artworkImage(
                        galleryThumbnail(members[i], maxEdge: thumbnailEdge),
                        fit: BoxFit.cover,
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),
        ),
    ],
  );
}
