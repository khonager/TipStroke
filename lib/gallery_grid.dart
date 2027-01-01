part of 'gallery_page.dart';

class _GalleryCardId extends ValueKey<String> {
  const _GalleryCardId(super.value, {this.end = false});
  final bool end;
}

String _drawingCount(int count) => count == 1 ? '1 drawing' : '$count drawings';

// These are view-only cells. They cannot be passed to GalleryLayout, the
// vault, drawing selection, drag targets, or single-drawing export.
const _prototypeGroup = 'gallery-prototypes';
const _boardPrefix = 'gallery-prototype:';
const _hybridGroup = 'gallery-hybrid';
const _hybridPrefix = 'gallery-hybrid:';
bool _isHybridCell(String id) => id == _hybridGroup || id.startsWith(_hybridPrefix);
bool _isSpecialCell(String id) =>
    id == _prototypeGroup || id.startsWith(_boardPrefix) || _isHybridCell(id);

extension _GalleryGrid on _GalleryPageState {
  void _openPrototypes() => _perform(_showPrototypes, reloadGallery: false);

  List<PrototypeSummary> _sortedBoards() {
    final sort = _shownView.sort;
    if (sort != GallerySort.name && sort != GallerySort.edited &&
        sort != GallerySort.ratio && sort != GallerySort.resolution) {
      // Catalog order is most recently edited first. A board has no single
      // timeline, layer count or dominant colour.
      return _boards;
    }
    return List.of(_boards)..sort((a, b) {
      final order = switch (sort) {
        GallerySort.name => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        GallerySort.ratio => a.ratio.compareTo(b.ratio),
        GallerySort.resolution => (a.width * a.height).compareTo(b.width * b.height),
        _ => a.modified.compareTo(b.modified),
      };
      if (order == 0) return a.id.compareTo(b.id);
      return _shownView.descending ? -order : order;
    });
  }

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
    if (from == to || from < 0 || to < 0 || busy || trash || selecting) return;
    if (reordering) {
      _moveDraft(from, to, after);
      return;
    }
    final source = ids[from], target = ids[to];
    if (group && stack == null && !layout.stacks.containsKey(source)) {
      await _perform(() => layout.stackDrawings(projects, [source], target));
    } else {
      await _moveCard(
        ids,
        from,
        (to + (after ? 1 : 0) - (from < to ? 1 : 0)).clamp(0, ids.length - 1),
      );
    }
  }

  ({String id, bool group, bool after})? _cardAt(Offset global, String source) {
    // Use the slots from lift-off as targets. When a tall image moves,
    // the preview must not change its own hit target under a still finger.
    if (_dragLayout case final original?) {
      final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !_gridScroll.hasClients) return null;
      final point = box.globalToLocal(global);
      final scroll = _gridScroll.position.pixels;
      final anchor = original.grid.anchorAt(point, scroll);
      if (anchor == null) return null;
      final slot = original.grid.tileBounds(anchor.index, scroll);
      if (!slot.inflate(original.grid.gap / 2).contains(point)) return null;
      final id = original.cells[anchor.index];
      if (id.isEmpty || _isSpecialCell(id)) return null;
      if (id == SampleLibrary.stackId) {
        if (!reordering && layout.view.sort != GallerySort.manual) return null;
        final last = original.cells.lastWhere((v) => v.isNotEmpty && v != id && !_isSpecialCell(v));
        if (layout.view.grouped && _index.category(last) != _index.category(source)) return null;
        return (id: last, group: false, after: true);
      }
      return _slotTarget(source, id, point - slot.topLeft, slot.size);
    }
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, global, View.of(context).viewId);
    for (final entry in hit.path.whereType<BoxHitTestEntry>()) {
      if (entry.target case final RenderMetaData box) {
        if (box.metaData case final _GalleryCardId key) {
          if (key.end) return (id: key.value, group: false, after: true);
          return _slotTarget(source, key.value, entry.localPosition, box.size);
        }
      }
    }
    return null;
  }

  ({String id, bool group, bool after})? _slotTarget(
    String source, String id, Offset p, Size size,
  ) {
    final group = Rect.fromLTRB(
      size.width * .22,
      size.height * .18,
      size.width * .78,
      size.height * .82,
    );
    final grouping = !reordering && stack == null && !layout.stacks.containsKey(source) && group.contains(p);
    if (_dragSelection case final batch?) {
      if (!grouping || selected.contains(id) ||
          (layout.stacks.containsKey(id) && batch.any((p) => layout.membership[p] == id))) {
        return null;
      }
    }
    if (!grouping && ((!reordering && layout.view.sort != GallerySort.manual) ||
        (layout.view.grouped && _index.category(source) != _index.category(id)))) return null;
    return (
      id: id,
      group: grouping,
      after: reordering && group.contains(p)
          ? _draftOrder!.indexOf(source) < _draftOrder!.indexOf(id)
          : p.dy > size.height / 2 || p.dx > size.width / 2,
    );
  }

  List<String> _previewOrder(List<String> ids) {
    final target = _dropHighlight.value;
    final source = _dragLayout?.source;
    if (source == null || target == null || target.group) return ids;
    final from = ids.indexOf(source), to = ids.indexOf(target.id);
    if (from < 0 || to < 0 || from == to) return ids;
    final next = List.of(ids);
    final slot = to + (target.after ? 1 : 0) - (from < to ? 1 : 0);
    next.insert(slot, next.removeAt(from));
    return next;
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
    DisplayEdges edges,
  ) => ListenableBuilder(
    listenable: Listenable.merge([_dropHighlight, _wheel]),
    builder: (context, _) => _drawingGrid(ids, byId, edges),
  );

  Widget _drawingGrid(
    List<String> ids,
    Map<String, GalleryProject> byId,
    DisplayEdges edges,
  ) => LayoutBuilder(
    builder: (context, c) {
      final headers = <int, GalleryCategory>{};
      final cells = <String>[];
      GalleryCategory? last;
      final order = _previewOrder(ids);
      final displayed = [...order, if (showSamples) SampleLibrary.stackId];
      final boards = <String, PrototypeSummary>{};
      final canvases = <String, HybridProject>{};
      if (_showBoards) {
        if (_shownView.grouped) {
          for (final board in _sortedBoards()) {
            boards['$_boardPrefix${board.id}'] = board;
          }
          // Don't interrupt populated drawing sections with an empty group.
          // Keep stacks (including Samples) at the end in both cases.
          final slot = displayed.indexWhere((id) {
            final category = _shownIndex.category(id);
            return boards.isEmpty
                ? category == GalleryCategory.stack
                : category.index > GalleryCategory.prototype.index;
          });
          displayed.insertAll(slot < 0 ? displayed.length : slot,
              boards.isEmpty ? [_prototypeGroup] : boards.keys);
          if (showInkExperiments) {
            for (final canvas in _sortedHybrids()) {
              canvases['$_hybridPrefix${canvas.id}'] = canvas;
            }
            final beforeStacks = displayed.indexWhere((id) =>
                !_isSpecialCell(id) && _shownIndex.category(id) == GalleryCategory.stack);
            // The optional entry must not push existing groups (including
            // Samples) out of the initial desktop view before the first canvas.
            if (canvases.isEmpty) {
              displayed.add(_hybridGroup);
            } else {
              displayed.insertAll(beforeStacks < 0 ? displayed.length : beforeStacks, canvases.keys);
            }
          }
        } else {
          // Keep the ordinary gallery order and its pinned Samples card.
          displayed.insert(order.length, _prototypeGroup);
          if (showInkExperiments) displayed.insert(order.length + 1, _hybridGroup);
        }
      }
      for (final id in displayed) {
        if (!trash && !inSamples && _shownView.grouped) {
          final category = _isSpecialCell(id)
              ? (_isHybridCell(id) ? GalleryCategory.hybrid : GalleryCategory.prototype)
              : _shownIndex.category(id);
          if (last != category) {
            last = category;
            headers[cells.length] = category;
            cells.add('');
          }
        }
        cells.add(id);
      }
      // Sort once in the same order used inside a stack, then group in a
      // single pass. Cover ratios must be known before laying out the grid.
      final piles = <String, List<GalleryProject>>{};
      if (!trash && stack == null && layout.stacks.isNotEmpty) {
        final remaining = byId.keys.toSet();
        final ordered = [
          for (final id in layout.order)
            if (remaining.remove(id)) id,
          ...remaining,
        ];
        for (final id in _shownIndex.arrange(
          ordered,
          _shownView,
          byId,
          layout.stacks,
          layout.membership,
        )) {
          final parent = layout.membership[id];
          if (parent != null) (piles[parent] ??= []).add(byId[id]!);
        }
      }
      final fields = inSamples ? defaultGalleryFields : _infoFields;
      final details = DrawingFactsLabel.lines(fields);
      final lines = details.length + fields.where(defaultGalleryFields.contains).length;
      final scaler = MediaQuery.textScalerOf(context);
      final masonry = GalleryMasonryDelegate.forViewport(
        c,
        preferredWidth: layout.cardWidth,
        scaledCaption: MediaQuery.textScalerOf(context).scale(36),
        headers: headers.keys.toSet(),
        requireCaption: inSamples,
        stackIndices: {
          for (var i = 0; i < cells.length; i++)
            if (layout.stacks.containsKey(cells[i]) ||
                cells[i] == SampleLibrary.stackId ||
                cells[i] == _prototypeGroup || cells[i] == _hybridGroup) i,
        },
        extraCaption: math.max(0, lines - 2) * scaler.scale(19),
        imagesOnly: fields.isEmpty,
        artworkRatios: cells.map((id) {
          if (id == _prototypeGroup || _isHybridCell(id)) return 1.35;
          if (boards[id] case final board?) return board.ratio;
          if (id == SampleLibrary.stackId) return samples.entries.values.first.ratio;
          if (inSamples) return samples.opened[id]?.aspectRatio ?? samples.entries[id]!.ratio;
          return byId[id]?.aspectRatio ?? piles[id]?.first.aspectRatio ?? 1.4;
        }),
        previewSize: _previewSizeDraft ?? (_wheelTarget != null ? _wheel.value : trash
            ? layout.trashPreviewSize
            : stack == null
                ? layout.previewSize ?? (showSamples && ids.isEmpty ? 0.0 : null)
                : layout.stackPreviewSizes[stack]),
      );
      final pixelWidth = masonry.widestCard * View.of(context).devicePixelRatio;
      if (_zoomAnchor != null) {
        final anchor = _zoomAnchor!;
        _gridScroll.resolveOffset = () => masonry.offsetFor(anchor);
        if (_previewSizeDraft == null && !_wheel.isAnimating) _zoomAnchor = null;
      }
      final grid = GridView.builder(
        controller: _gridScroll,
        key: PageStorageKey('drawings-${trash ? 'trash' : stack ?? 'home'}'),
        padding: EdgeInsets.only(
          top: masonry.gap,
          bottom: math.max(masonry.gap, edges.bottomSpace(masonry.gap)),
        ),
        gridDelegate: masonry,
        itemCount: cells.length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String> || !key.value.startsWith('drop-')) return null;
          final index = cells.indexOf(key.value.substring(5));
          return index < 0 ? null : index;
        },
        itemBuilder: (context, index) {
          if (headers[index] case final group?) {
            if (group == GalleryCategory.prototype || group == GalleryCategory.hybrid) {
              final hybrid = group == GalleryCategory.hybrid;
              return InkWell(
                key: ValueKey(hybrid ? _hybridGroup : _prototypeGroup),
                onTap: busy || editingView || selecting ? null : hybrid ? _openHybrids : _openPrototypes,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: masonry.gap),
                  child: Row(children: [
                    Flexible(child: Text(group.label,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium)),
                    const TipIcon(Icons.chevron_right, size: 19),
                  ]),
                ),
              );
            }
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: masonry.gap),
              child: Align(alignment: AlignmentDirectional.centerStart,
                child: Text(group.label, style: Theme.of(context).textTheme.titleMedium)),
            );
          }
          final id = cells[index];
          final captionHeight = masonry.captionAt(index);
          final captionLevel = masonry.captionLevelAt(index);
          final showCaption = captionHeight > 0;
          final fullCaption = captionLevel == GalleryCaptionLevel.full;
          final showSecondary = fullCaption || captionLevel == GalleryCaptionLevel.compact;
          final nameStyle = fullCaption ? null : const TextStyle(fontSize: 11, height: 1.15);
          final secondaryStyle = fullCaption ? Theme.of(context).textTheme.bodySmall
              : const TextStyle(fontSize: 10, height: 1.15);
          if (_isSpecialCell(id)) {
            final hybrid = _isHybridCell(id);
            final board = boards[id];
            final canvas = canvases[id];
            final empty = board == null && canvas == null && _shownView.grouped;
            final label = board?.title ?? canvas?.title ??
                (hybrid ? (empty ? 'New Hybrid' : GalleryCategory.hybrid.label)
                        : (empty ? 'New prototype' : GalleryCategory.prototype.label));
            final count = hybrid ? _canvases.length : _boards.length;
            final subtitle = hybrid
                ? canvas?.adaptive == true
                      ? 'Adaptive Hybrid'
                      : canvas != null || empty
                      ? 'Open canvas'
                      : count == 0
                      ? 'New Hybrid'
                      : count == 1
                      ? '1 canvas'
                      : '$count canvases'
                : board?.pageCount ??
                      (count == 0
                          ? (empty ? 'Link screens' : 'New prototype')
                          : count == 1
                          ? '1 prototype'
                          : '$count prototypes');
            final VoidCallback? open = busy || editingView || selecting
                ? null
                : canvas != null
                ? () => _openHybrid(canvas)
                : hybrid
                ? (empty ? _newHybrid : _openHybrids)
                : board != null
                ? () => _openBoard(board)
                : empty
                ? _newPrototype
                : _openPrototypes;
            final cover = hybrid
                ? _HybridCover(canvas ?? _canvases.firstOrNull)
                : board != null
                    ? _boardCover(board)
                    : count == 0
                        ? const ColoredBox(
                            color: Color(0xff292b30),
                            child: Center(child: FittedBox(child: TipIcon(Icons.account_tree_outlined, size: 38))),
                          )
                        : _StackCover(const [], null, _stackMotion, masonry, index, boards: _boards);
            return Semantics(
              key: ValueKey(empty ? (hybrid ? 'gallery-new-hybrid' : 'gallery-new-prototype') : id),
              label: empty ? label : '$label, $subtitle',
              button: true, enabled: open != null,
              excludeSemantics: true, onTap: open,
              child: InkWell(
                onTap: open,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cover),
                    if (showCaption && fields.isNotEmpty)
                      SizedBox(height: captionHeight, child: Padding(
                        padding: EdgeInsetsDirectional.only(start: fullCaption ? 8 : 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
                            if (showSecondary) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: secondaryStyle),
                          ],
                        ),
                      )),
                  ],
                ),
              ),
            );
          }
          final sampleStack = id == SampleLibrary.stackId,
              sample = inSamples ? samples.entries[id] : null,
              project = byId[id],
              name = sampleStack ? 'Samples' : sample?.title ?? project?.name ?? layout.stacks[id]!;
          final members = piles[id] ?? const <GalleryProject>[];
          final group = sampleStack
              ? samples.entries.keys.toList()
              : project != null || sample != null
              ? [id]
              : members.map((p) => p.id).toList();
          final checked = group.isNotEmpty && group.every(selected.contains);
          void toggle() => _toggleGroup(group, checked);
          void open() {
            if (busy || trash || reordering || editingView) return;
            if (selecting) {
              toggle();
              return;
            }
            if (sample != null) {
              _openSample(sample);
            } else if (project == null) {
              _openStack(id, masonry.tileBounds(index, Scrollable.of(context).position.pixels), captionHeight);
            } else {
              _perform(() async {
                await _open(project);
                await galleryThumbnail(project).evict();
              });
            }
          }

          final opts = sampleStack
              ? [('remove', 'Delete Samples')]
              : sample != null
              ? [('save', 'Save a copy')]
              : project == null
              ? [('rename', 'Rename stack'), ('unstack', 'Unstack')]
              : [
                  ('export', 'Export'),
                  ('rename', 'Rename'),
                  ('duplicate', 'Duplicate'),
                  ('move', 'Move to stack'),
                  if (stack != null) ('moveOut', 'Move out of stack'),
                  if (VaultShield.of(context) != null) ('vault', 'Move to vault'),
                  ('delete', 'Move to Trash'),
                ];
          final title = fields.contains(GalleryField.name);
          final date = fields.contains(GalleryField.modified);
          Widget face;
          // Small overview cards can share decoded thumbnails at a few sizes.
          final pixelEdge = pixelWidth / math.min(1, masonry.ratios[index]);
          final thumbnailEdge = !showCaption && pixelEdge <= 64
              ? (pixelEdge <= 32 ? 32 : 64)
              : null;
          if (sample != null) {
            final opened = samples.opened[id];
            face = artworkImage(opened == null ? sample.cover : galleryThumbnail(opened),
                fit: BoxFit.cover);
          } else if (project != null && !selecting && !trash && !reordering) {
            face = PinchArtwork(
              key: ValueKey('thumbnail-$id'),
              project: project,
              open: open,
              cache: inspectionCache,
              enabled: !busy && !editingView,
              thumbnailEdge: thumbnailEdge,
            );
          } else if (project != null) {
            face = artworkImage(
              galleryThumbnail(project, maxEdge: thumbnailEdge),
              fit: BoxFit.cover,
            );
          } else {
            face = _StackCover(members, thumbnailEdge, _stackMotion, masonry, index,
                samples: sampleStack ? samples : null);
          }
          if (trash && project != null && !fullCaption) {
            // Keep the entire thumbnail tappable when the restore row is hidden.
            face = PopupMenuButton<String>(
              enabled: !busy,
              tooltip: 'Restore $name',
              onSelected: (action) => _action(project, action),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'restore', child: Text('Restore $name')),
              ],
              child: ExcludeSemantics(child: face),
            );
          }
          if (selecting && !fullCaption && checked) {
            face = Stack(fit: StackFit.expand, children: [
              face,
              ColoredBox(
                color: Colors.black45,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: TipIcon(Icons.check_circle, color: Colors.white, size: 28),
                  ),
                ),
              ),
            ]);
          }
          final actions = <Widget>[
            if (selecting)
              Checkbox(
                value: checked,
                onChanged: busy ? null : (_) => toggle(),
              )
            else if (trash && project != null)
              IconButton(
                tooltip: 'Restore $name',
                icon: const TipIcon(Icons.restore_from_trash),
                onPressed: busy
                    ? null
                    : () => _action(project, 'restore'),
              )
            else if (!reordering && !editingView)
              PopupMenuButton<String>(
                tooltip: 'Options for $name',
                enabled: !busy,
                onSelected: (v) {
                  if (sampleStack) {
                    _deleteSamples();
                  } else if (sample != null) {
                    _saveSample(sample);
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
          ];
          final imageOnly = fields.isEmpty;
          if ((imageOnly || !fullCaption) && masonry.widestCard >= 112 && actions.isNotEmpty && !selecting && !trash) {
            face = Stack(fit: StackFit.expand, children: [
              face,
              Align(alignment: AlignmentDirectional.topEnd, child: Material(
                color: Colors.black54, shape: const CircleBorder(), child:actions.single,
              )),
            ]);
          }
          Widget card = Material(
            key: ValueKey(id),
            color: Colors.transparent,
            clipBehavior: project == null ? Clip.none : Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(3),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ColoredBox(
                    color: project == null ? Colors.transparent : const Color(0xff292b30),
                    child:
                        project != null && (!trash || !fullCaption) && !reordering && !selecting
                        ? face
                        : trash || reordering
                            ? ExcludeSemantics(child: face)
                            : Semantics(
                                button: true,
                                enabled: !busy,
                                selected: selecting ? checked : null,
                                label: selecting ? 'Select $name' : sample != null ? 'Open $name' : 'Open stack $name',
                                onTap: busy ? null : open,
                                excludeSemantics: true,
                                child: InkWell(onTap: busy ? null : open, child: face),
                              ),
                  ),
                ),
                if (showCaption && !imageOnly) SizedBox(
                  height: captionHeight,
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: busy || trash || reordering || editingView ? null : open,
                          child: Padding(
                            padding: EdgeInsets.only(left: fullCaption ? 8 : 2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (title || project == null) Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: nameStyle,
                                ),
                                if (showSecondary && (date || project == null)) Text(
                                  sampleStack
                                      ? _drawingCount(samples.entries.length)
                                      : sample != null
                                      ? sample.description
                                      : project == null
                                      ? _drawingCount(members.length)
                                      : MaterialLocalizations.of(
                                          context,
                                        ).formatCompactDate(
                                          project.modified.toLocal(),
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: secondaryStyle,
                                ),
                                if (fullCaption && project != null && details.isNotEmpty)
                                  DrawingFactsLabel(
                                    inspector: _cardInspector(fields),
                                    project: project,
                                    rows: details,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (fullCaption) ...actions,
                    ],
                  ),
                ),
              ],
            ),
          );
          if (_previous != null && stack != null) {
            final target = masonry.tileBounds(index, Scrollable.of(context).position.pixels);
            final sheet = index.clamp(0, 2);
            final start = _cover.center + Offset(
              const [0.0, -.065, .065][sheet] * _cover.width,
              sheet == 0 ? 0 : -.034 * _cover.height,
            );
            card = AnimatedBuilder(
              animation: _entrance, child: card,
              builder: (_, child) {
                final t = Curves.easeOutCubic.transform(_entrance.value);
                final k = 1 - t;
                return Transform.translate(
                  key: ValueKey('separate-$id'),
                  offset: (start - target.center) * k,
                  child: Transform.rotate(
                    angle: const [0.0, -.13, .13][sheet] * k,
                    child: Transform.scale(
                      scale: t + k * .84 * _cover.width / target.width,
                      child: Opacity(opacity: index < 3 ? t : t * t, child: child),
                    ),
                  ),
                );
              },
            );
          }
          if (editingView) return IgnorePointer(child: card);
          // A drag to the pinned last card still moves a drawing to the end
          // of the user's list. Samples can never receive a personal drawing.
          if (sampleStack || sample != null) {
            final last = sampleStack && !selecting && ids.isNotEmpty && layout.view == manualView;
            return MetaData(
              key: ValueKey('drop-$id'),
              metaData: _GalleryCardId(last ? ids.last : id, end: last),
              behavior: HitTestBehavior.opaque,
              child: card,
            );
          }
          Widget indicator(Widget child) => DecoratedBox(
            key: ValueKey('drop-indicator-$id'),
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: _dropHighlight.value?.id == id && _dropHighlight.value!.group
                  ? Border.all(width: 3, color: Theme.of(context).colorScheme.primary)
                  : null,
            ),
            child: child,
          );
          // A short sweep still selects a range. Only a held, checked drawing
          // in a multi-selection takes over the native single-file drag.
          final batch = selecting && project != null && checked && selected.length > 1 &&
              !selected.any(samples.entries.containsKey);
          if (busy || trash || (selecting && !batch)) {
            if (selecting && !trash && !busy) {
              if (project != null) card = FileDrag(project: project, child: card);
              card = indicator(card);
            }
            return MetaData(key: ValueKey('drop-$id'), metaData: _GalleryCardId(id),
              behavior: HitTestBehavior.opaque, child: card);
          }
          late Size dragSize;
          late Offset grabPoint;
          return MetaData(
            key: ValueKey('drop-$id'),
            metaData: _GalleryCardId(id),
            behavior: HitTestBehavior.opaque,
            child: LongPressDraggable<String>(
              key: ValueKey(reordering),
              delay: reordering ? const Duration(milliseconds: 120) : kLongPressTimeout,
              data: id,
              maxSimultaneousDrags: 1,
              onDragStarted: () {
                _stopDragScroll();
                _dragSelection = batch ? [
                  for (final item in ids) ...[
                    if (selected.contains(item)) item,
                    for (final member in piles[item] ?? const <GalleryProject>[])
                      if (selected.contains(member.id)) member.id,
                  ],
                ] : null;
                _dragLayout = (source: id, grid: masonry, cells: cells);
                dragScroller = EdgeDraggingAutoScroller(
                  Scrollable.of(context),
                  velocityScalar: 9,
                  onScrollViewScrolled: () => _updateDragTarget(id),
                );
              },
              onDragEnd: (_) {
                if (_heldDrawing?.id == id) _heldDrawing = null;
                _dragSelection = null;
                if (mounted) _stopDragScroll();
              },
              onDraggableCanceled: (_, _) {
                if (mounted) _cancelCarry(id);
              },
              dragAnchorStrategy: (_, context, position) {
                final box = context.findRenderObject()! as RenderBox;
                if (project != null && !reordering) {
                  _heldDrawing = (id: id, origin: position);
                }
                dragSize = box.size;
                grabPoint = box.globalToLocal(position);
                // The grid uses the finger position to distinguish an edge drop
                // from stacking. Offset the overlay artwork independently.
                return Offset.zero;
              },
              feedback: Builder(
                builder: (context) => Transform.translate(
                  offset: -grabPoint,
                  child: SizedBox.fromSize(
                    key: const ValueKey('gallery-drag-preview'),
                    size: dragSize,
                    child: Material(
                      elevation: 6,
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(4),
                      clipBehavior: Clip.antiAlias,
                      child: batch
                          ? Badge.count(count: selected.length, offset: const Offset(-22, 4), child: card)
                          : card,
                    ),
                  ),
                ),
              ),
              childWhenDragging: Opacity(
                key: const ValueKey('gallery-placement'),
                opacity: .48,
                child: card,
              ),
              child: indicator(reordering ? ArrangeWiggle(index: index, child: card) : card),
            ),
          );
        },
      );
      final dropTarget = DragTarget<String>(
        onWillAcceptWithDetails: (d) =>
            !busy && !trash && (!selecting || selected.contains(d.data)) &&
            (ids.contains(d.data) || d.data == _carried),
        onMove: (d) {
          // A stationary hold near an edge must not start auto-scrolling.
          final held = _heldDrawing;
          if (held != null && held.id == d.data) {
            if ((held.origin - d.offset).distance <= 8) return;
            _heldDrawing = null;
          }
          if (_carried == d.data && dragScroller == null) {
            dragScroller = EdgeDraggingAutoScroller(
              _gridScroll.position.context as ScrollableState,
              velocityScalar: 9, onScrollViewScrolled: () => _updateDragTarget(d.data),
            );
          }
          _dragPoint = d.offset;
          _updateDragTarget(d.data);
        },
        onLeave: (id) {
          if (_heldDrawing?.id == id) _heldDrawing = null;
          _dragPoint = null;
          dragScroller?.stopAutoScroll();
          _dropHighlight.value = null;
        },
        onAcceptWithDetails: (d) {
          final batch = _dragSelection;
          if (batch != null || selecting) {
            final target = _cardAt(d.offset, d.data);
            if (busy || trash || !selecting || batch == null || !batch.contains(d.data) ||
                selected.length != batch.length || !selected.containsAll(batch) ||
                target == null || !target.group || !ids.contains(target.id)) {
              _cancelCarry(d.data);
              return;
            }
            _dragSelection = null;
            _carried = null;
            _stopDragScroll();
            _perform(() async {
              await layout.stackDrawings(projects, batch, target.id);
              selected.clear();
              selecting = false;
            });
            return;
          }
          if (_heldDrawing?.id == d.data && _selectionAt(d.offset) == d.data) {
            _heldDrawing = null;
            _stopDragScroll();
            _selectDrawings(d.data);
            return;
          }
          // The card underneath a stationary finger can change as the grid scrolls.
          final target = _cardAt(d.offset, d.data);
          _stopDragScroll();
          if (_carried == d.data) {
            _placeCarried(d.data, ids, target);
          } else if (target != null) {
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
      final pinch = GalleryPinch(
        enabled: _canResizeGallery,
        allowInspection: !editingView,
        cache: inspectionCache,
        onStart: (focus) => _startZoom(masonry, focus),
        onScale: _scaleGrid,
        onEnd: _endZoom,
        child: _sweepSelection([for (final id in displayed) if (!_isSpecialCell(id)) id], dropTarget),
      );
      return RepaintBoundary(
        key: _gridKey,
        child: IgnorePointer(
          ignoring: _previous != null,
          child: Stack(fit: StackFit.expand, children: [
            if (_previous != null)
              AnimatedBuilder(
                animation: _entrance,
                child: RawImage(image: _previous, fit: BoxFit.fill),
                builder: (_, child) {
                  final t = Curves.easeOut.transform(_entrance.value);
                  return Transform.scale(
                    scale: 1 + .35 * t,
                    alignment: Alignment.topLeft,
                    origin: _cover.center,
                    child: Opacity(opacity: 1 - t, child: child),
                  );
                },
              ),
            NotificationListener<ScrollUpdateNotification>(
              onNotification: piles.isEmpty && !showSamples ? null : _scrollStacks,
              child: pinch,
            ),
            // Register before the GridView's Scrollable. A childless
            // translucent listener also hit-tests the cards below, so all
            // unclaimed signals and gestures retain their normal behavior.
            if (defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.linux ||
                defaultTargetPlatform == TargetPlatform.macOS)
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (e) {
                  _finishWheel(interrupted: true);
                  _gridContacts.add(e.pointer);
                },
                onPointerUp: (e) => _gridContacts.remove(e.pointer),
                onPointerCancel: (e) => _gridContacts.remove(e.pointer),
                onPointerSignal: (e) => _wheelSignal(masonry, e),
              ),
          ]),
        ),
      );
    },
  );
}

Widget _boardCover(PrototypeSummary board) => ColoredBox(
  color: const Color(0xff292b30),
  child: Stack(fit: StackFit.expand, children: [
    PrototypeThumbnail(
      // A page can be redrawn without changing the board index or its date.
      // Reload only when a fresh catalog replaces this summary.
      key: ObjectKey(board),
      artwork: board.startFile,
    ),
    Align(
      alignment: AlignmentDirectional.bottomStart,
      child: FittedBox(child: DecoratedBox(
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
        child: const Padding(padding: EdgeInsets.all(5),
          child: TipIcon(Icons.account_tree_outlined, size: 18, color: Colors.white)),
      )),
    ),
  ]),
);

/// The front sheet determines the layout. Back sheets may spill into the gaps,
/// but never across the artwork or captions of surrounding cards.
class _StackCover extends StatelessWidget {
  const _StackCover(
    this.members,
    this.thumbnailEdge,
    this.motion,
    this.grid,
    this.index, {
    this.samples,
    this.boards,
  });

  final SampleLibrary? samples;
  final List<PrototypeSummary>? boards;
  int get count => boards?.length ?? samples?.entries.length ?? members.length;
  final List<GalleryProject> members;
  final int? thumbnailEdge;
  final Animation<double> motion;
  final GalleryMasonryDelegate grid;
  final int index;

  Widget sheet(int i) => DecoratedBox(
    key: ValueKey(boards != null ? 'prototype-sheet-$i' : samples == null ? 'stack-sheet-$i' : 'sample-sheet-$i'),
    decoration: const BoxDecoration(
      color: Color(0xff292b30),
      boxShadow: [
        BoxShadow(color: Colors.black54, blurRadius: 5, offset: Offset(0, 2)),
      ],
    ),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: const [null, Color(0x29000000), Color(0x48000000)][i],
      ),
      child: boards != null && i < count
          ? _boardCover(boards![i])
          : samples != null && i < count
          ? artworkImage(samples!.entries.values.elementAt(i).cover, fit: BoxFit.cover)
          : i < members.length
          ? artworkImage(
              galleryThumbnail(members[i], maxEdge: thumbnailEdge),
              fit: BoxFit.cover,
            )
          : const SizedBox.expand(),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, bounds) {
      final size = bounds.biggest;
      final w = size.width, h = size.height;
      Widget back(int i) {
        final ratio = boards != null && i < count
            ? boards![i].ratio.clamp(.5, 3.2)
            : samples != null && i < count
            ? samples!.entries.values.elementAt(i).ratio
            : i < members.length
            ? members[i].aspectRatio.clamp(.5, 3.2)
            : w / h;
        final width = math.min(.87 * w, (h + .42 * w) * ratio);
        final side = i == 1 ? -1.0 : 1.0;
        final center = Offset(w * (.5 + side * .085), h * .46);
        return Positioned.fromRect(
          rect: Rect.fromCenter(
            center: center,
            width: width,
            height: width / ratio,
          ),
          child: AnimatedBuilder(
            animation: motion,
            child: sheet(i),
            builder: (_, child) {
              final lag =
                  stackDeflection(count, motion.value) *
                  (i == 1 ? .7 : 1);
              return Transform.translate(
                offset: Offset(side * lag * w * .025, lag * w * .14),
                child: Transform.rotate(
                  angle: side * (.13 + lag * .14),
                  child: child,
                ),
              );
            },
          ),
        );
      }

      return Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if (count > 1)
            ClipPath(
              clipper: _BehindDrawings(grid, index),
              clipBehavior: Clip.hardEdge,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (int i = math.min(count, 3) - 1; i >= 1; i--)
                    back(i),
                ],
              ),
            ),
          FractionallySizedBox(
            widthFactor: .84,
            heightFactor: .84,
            child: sheet(0),
          ),
        ],
      );
    },
  );
}

class _BehindDrawings extends CustomClipper<Path> {
  const _BehindDrawings(this.grid, this.index);
  final GalleryMasonryDelegate grid;
  final int index;

  @override
  Path getClip(Size size) {
    final area = (Offset.zero & size).inflate(size.width * .6);
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(area);
    for (final rect in grid.neighbors(index, area)) {
      path.addRect(area.intersect(rect));
    }
    if (grid.captionAt(index) > 0)
      path.addRect(
        Rect.fromLTWH(0, size.height, size.width, grid.captionAt(index)).intersect(area),
      );
    return path;
  }

  @override
  bool shouldReclip(_BehindDrawings old) =>
      grid != old.grid || index != old.index;
}

/// Resolve the focal card against the new grid before painting a zoom frame.
class _GalleryScroll extends ScrollController {
  double? Function()? resolveOffset;

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context,
      ScrollPosition? oldPosition) => _GalleryPosition(
        this, physics: physics, context: context, oldPosition: oldPosition,
      );
}

class _GalleryPosition extends ScrollPositionWithSingleContext {
  _GalleryPosition(this.owner, {required super.physics, required super.context,
      super.oldPosition});
  final _GalleryScroll owner;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final resolve = owner.resolveOffset;
    owner.resolveOffset = null;
    final offset = resolve?.call()?.clamp(minScrollExtent, maxScrollExtent);
    if (offset != null && (offset - pixels).abs() > .1) {
      correctPixels(offset);
      return false;
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}
