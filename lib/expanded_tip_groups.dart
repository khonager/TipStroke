part of 'tip_group_picker.dart';

class TipGroupData {
  const TipGroupData({
    required this.rows,
    required this.erasing,
    required this.library,
    required this.activeRow,
    required this.visible,
    required this.names,
    required this.pages,
    required this.toggleNames,
    required this.select,
    required this.adjust,
    required this.rename,
    required this.move,
    required this.manage,
    required this.changed,
    required this.toggle,
  });
  final BrushPreferences library;
  // An empty key denotes visible tips with no group.
  final Map<String, Set<String>> rows;
  final String activeRow;
  final bool erasing;
  bool get named => library.categories.containsKey(activeRow);
  final Map<String, LibraryBrush> visible;
  final bool names;
  final Map<String, int> pages;
  final VoidCallback toggleNames, adjust, changed, toggle;
  final Widget Function(ValueChanged<TipLibraryEdit>) manage;
  final void Function(String, LibraryBrush) select;
  final void Function(String, String) rename;
  final void Function(String, String, String, String?) move;
}

typedef _MoveTip = ({String group, String id});

class ExpandedTipGroups extends StatefulWidget {
  const ExpandedTipGroups({
    required this.data,
    required this.active,
    required this.revision,
    this.blocked = const {},
    required this.navigation,
    required this.infoAbove,
    required this.viewport,
    required this.rowTop,
    required this.compact,
  });
  final TipGroupData data;
  final String active;
  final int revision;
  // Selection policy only. Incompatible tips still participate in management.
  final Map<String, String> blocked;
  final int navigation;
  final bool infoAbove;
  final double rowTop;
  final Size compact, viewport;
  @override
  State<ExpandedTipGroups> createState() => _ExpandedGroupsState();
}

class _ExpandedGroupsState extends State<ExpandedTipGroups> {
  final edit = _GroupEditor();
  TipGroupData get data => widget.data;
  bool shows(String id) => edit.mode != null || data.library.originVisible(id);

  void changeFilter(VoidCallback change, {bool resetScroll = true}) {
    setState(() {
      change();
      if (!resetScroll) return;
      opening = math.max(0, groups.indexOf(data.activeRow));
      initialPadding = 0;
    });
    if (resetScroll) {
      if (scroll.hasClients) scroll.jumpTo(0);
      for (final track in tracks.values) {
        if (track.hasClients) track.jumpTo(0);
      }
    }
    unawaited(
      data.library.save().catchError((Object _) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not save tip filters.')),
          );
      }),
    );
  }

  Widget originMenu() {
    final prefs = data.library;
    final hidden = prefs.hiddenOrigins;
    return MenuAnchor(
      consumeOutsideTap: true,
      style: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Color(0xff212126)),
        side: const WidgetStatePropertyAll(BorderSide(color: Colors.white24)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      builder: (_, controller, _) => IconButton(
        tooltip: 'Filter by origin',
        onPressed: controller.isOpen
            ? controller.close
            : () => controller.open(),
        icon: Badge(
          isLabelVisible: hidden.isNotEmpty,
          backgroundColor: canvasAccent,
          child: const Icon(Icons.filter_alt_outlined),
        ),
      ),
      menuChildren: [
        const Padding(
          padding: EdgeInsets.fromLTRB(14, 8, 14, 6),
          child: Text(
            'Filter by origin',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
        ),
        for (final origin in TipOrigin.values)
          if (origin != TipOrigin.unknown ||
              hidden.contains(origin) ||
              data.visible.keys.any((id) => prefs.originOf(id) == origin))
            MenuItemButton(
              key: ValueKey('origin-${origin.name}'),
              closeOnActivate: false,
              onPressed: () => changeFilter(() {
                if (!hidden.remove(origin)) hidden.add(origin);
              }),
              leadingIcon: Icon(
                _originIcon(origin),
                color: Colors.white,
                size: 18,
              ),
              trailingIcon: Icon(
                hidden.contains(origin)
                    ? Icons.check_box_outline_blank
                    : Icons.check_box,
                color: hidden.contains(origin) ? Colors.white60 : canvasAccent,
              ),
              child: Semantics(
                checked: !hidden.contains(origin),
                child: Text(
                  origin.label,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
        const Divider(height: 1, color: Colors.white24),
        MenuItemButton(
          closeOnActivate: false,
          onPressed: () => changeFilter(
            () => prefs.originMarks = !prefs.originMarks,
            resetScroll: false,
          ),
          trailingIcon: IgnorePointer(
            child: Switch(
              value: prefs.originMarks,
              activeTrackColor: canvasAccent,
              onChanged: (_) {},
            ),
          ),
          child: const Text(
            'Show origin marks',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ],
    );
  }

  IconData _originIcon(TipOrigin origin) => switch (origin) {
    TipOrigin.stock => Icons.circle_outlined,
    TipOrigin.imported => Icons.download_outlined,
    TipOrigin.mine => Icons.edit_outlined,
    TipOrigin.unknown => Icons.help_outline,
  };

  List<String> get groups {
    final all = edit.rows(data);
    if (edit.mode != null || data.library.hiddenOrigins.isEmpty) return all;
    return all
        .where(
          (n) => data.rows[n]!.any(
            (id) => data.visible.containsKey(id) && shows(id),
          ),
        )
        .toList();
  }

  late int opening = math.max(0, groups.indexOf(data.activeRow));
  late double initialTop = widget.rowTop;
  double get destination => opening * widget.compact.height - initialTop;
  late double initialPadding = math.max(0, -destination);
  late final scroll = ScrollController(
    initialScrollOffset: destination + initialPadding,
    keepScrollOffset: false,
  );

  @override
  void didUpdateWidget(ExpandedTipGroups oldWidget) {
    super.didUpdateWidget(oldWidget);
    _searchIndex = null;
    final navigate = widget.navigation != oldWidget.navigation;
    if (!navigate &&
        widget.infoAbove == oldWidget.infoAbove &&
        widget.compact == oldWidget.compact &&
        widget.viewport == oldWidget.viewport)
      return;
    if (navigate) {
      edit.reset();
      section = '';
      searching = false;
      query.clear();
    }
    opening = math.max(0, groups.indexOf(data.activeRow));
    initialTop = widget.rowTop;
    final previous = initialPadding;
    initialPadding = math.max(navigate ? previous : 0.0, -destination);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final target = (destination + initialPadding).clamp(
        0.0,
        scroll.position.maxScrollExtent,
      );
      if (!navigate) {
        scroll.jumpTo(target);
        return;
      }
      // Compensate for extra leading space when navigating to the first group.
      if (initialPadding > previous) {
        scroll.jumpTo(scroll.offset + initialPadding - previous);
      }
      scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  final flow = GlobalKey();
  TipSearch? _searchIndex;
  final query = TextEditingController();
  bool searching = false;
  String section = '';
  static const filters = {
    '': 'All tips',
    '/stars': 'Favorites',
    '/custom': 'Custom',
    BrushPreferences.experimentalSection: 'Experimental',
  };
  Timer? autoScroll;
  Offset? dragPoint;
  final tracks = <String, ScrollController>{};

  @override
  void dispose() {
    autoScroll?.cancel();
    scroll.dispose();
    for (final c in tracks.values) {
      c.dispose();
    }
    query.dispose();
    super.dispose();
  }

  void organize(TipLibraryEdit mode) {
    setState(() => edit.start(mode, data, widget.active));
  }

  void update(VoidCallback change) => setState(change);

  void stopScrolling() {
    autoScroll?.cancel();
    autoScroll = null;
  }

  void edgeScroll(DragUpdateDetails details) {
    dragPoint = details.globalPosition;
    autoScroll ??= Timer.periodic(const Duration(milliseconds: 20), (_) {
      final box = flow.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !scroll.hasClients) return;
      final p = box.globalToLocal(dragPoint!);
      void step(ScrollController c, double v, double extent) {
        if (!c.hasClients) return;
        final delta = v < 30
            ? -7.0
            : v > extent - 30
            ? 7.0
            : 0.0;
        if (delta == 0) return;
        final offset = (c.offset + delta).clamp(
          0.0,
          c.position.maxScrollExtent,
        );
        if (c.offset != offset) c.jumpTo(offset);
      }

      step(scroll, p.dy, box.size.height);
      final row =
          ((scroll.offset + p.dy - initialPadding) / widget.compact.height)
              .floor();
      if (row >= 0 && row < groups.length) {
        if (tracks[groups[row]] case final c?) step(c, p.dx, box.size.width);
      }
    });
  }

  void drop(_MoveTip tip, String name, String? before) {
    stopScrolling();
    if (tip.group == name && tip.id == before) return;
    try {
      data.move(tip.group, name, tip.id, before);
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Widget tile(String name, LibraryBrush brush, {String? location}) {
    final deleting = edit.mode == TipLibraryEdit.deleteTips;
    final picking = edit.choosingTips || deleting;
    final selected = picking
        ? edit.chosen.contains(brush.id)
        : data.activeRow == name && widget.active == brush.id;
    final labels = data.names || searching || picking;
    final sample = BrushSpecimen(
      brush: brush,
      height: labels ? 23 : 28,
      revision: widget.revision,
    );
    final reason = edit.mode == null ? widget.blocked[brush.id] : null;
    final content = Material(
      color: const Color(0xff212227),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: selected
            ? const BorderSide(color: canvasAccent, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        key: ValueKey('expanded-$name-${brush.id}'),
        onTap: reason != null
            ? null
            : () {
                if (edit.mode != null) {
                  setState(() => edit.toggle(data, name, brush.id));
                  return;
                }
                if (selected) {
                  data.adjust();
                  return;
                }
                final ids = data.rows[name]!
                    .where(data.visible.containsKey)
                    .toList();
                data.pages[BrushPreferences.categorySection(name)] =
                    ids.indexOf(brush.id) ~/ 6;
                data.select(name, brush);
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: location != null
              ? Row(
                  children: [
                    SizedBox(width: 64, child: sample),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              brush.name,
                              style: const TextStyle(color: Colors.white),
                            ),
                            if (reason != null)
                              Text(
                                'Pixel only · $reason',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: canvasAccent,
                                ),
                              ),
                            Text(
                              location,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(child: sample),
                    if (labels)
                      SizedBox(
                        height: 18,
                        child: _RunningLabel(brush.name, selected),
                      ),
                    if (reason != null)
                      const Icon(
                        Icons.lock_outline,
                        size: 12,
                        color: canvasAccent,
                        semanticLabel: 'Pixel only',
                      ),
                  ],
                ),
        ),
      ),
    );
    final child = Tooltip(
      message: reason == null ? brush.name : '${brush.name} · Pixel only · $reason',
      excludeFromSemantics: true,
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        label: reason == null ? brush.name : '${brush.name} · Pixel only · $reason',
        enabled: reason == null,
        selected: selected,
        button: true,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: !data.library.originMarks
              ? content
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    content,
                    Positioned(
                      top: 4,
                      right: 5,
                      child: IgnorePointer(
                        child: Icon(
                          _originIcon(data.library.originOf(brush.id)),
                          size: 13,
                          semanticLabel: data.library.originOf(brush.id).label,
                          color: Colors.white,
                          shadows: const [Shadow(blurRadius: 3)],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
    if (edit.mode != null ||
        searching ||
        !data.library.categories.containsKey(name))
      return child;
    // In the same group the destination tile denotes its final index, so
    // adjacent tips can trade places in either direction.
    bool forward(_MoveTip move) {
      if (move.group != name) return false;
      final ids = data.rows[name]!.toList();
      return ids.indexOf(move.id) < ids.indexOf(brush.id);
    }

    return DragTarget<_MoveTip>(
      onAcceptWithDetails: (d) {
        final next = forward(d.data)
            ? data.rows[name]!
                  .skipWhile((id) => id != brush.id)
                  .skip(1)
                  .firstOrNull
            : brush.id;
        drop(d.data, name, next);
      },
      builder: (context, hover, _) => DecoratedBox(
        decoration: BoxDecoration(
          border: hover.isEmpty
              ? null
              : forward(hover.first!)
              ? const Border(right: BorderSide(color: canvasAccent, width: 2))
              : const Border(left: BorderSide(color: canvasAccent, width: 2)),
        ),
        child: LongPressDraggable<_MoveTip>(
          data: (group: name, id: brush.id),
          delay: const Duration(milliseconds: 350),
          maxSimultaneousDrags: 1,
          onDragUpdate: edgeScroll,
          onDragEnd: (_) => stopScrolling(),
          onDraggableCanceled: (_, _) => stopScrolling(),
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: FractionalTranslation(
            translation: const Offset(-.5, -1.2),
            child: Material(
              color: const Color(0xff212227),
              elevation: 10,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 90,
                height: 48,
                child: Center(
                  child: BrushSpecimen(
                    brush: brush,
                    height: 28,
                    revision: widget.revision,
                  ),
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: .25, child: child),
          child: child,
        ),
      ),
    );
  }

  Widget row(int index, String name, double width) {
    final ids = edit.tips(data, name).where(shows);
    final origins = data.library.originMarks
        ? edit.tips(data, name).map(data.library.originOf).toSet()
        : const <TipOrigin>{};
    final tips = ids.map((id) => data.visible[id]).nonNulls.toList();
    final cell = (widget.compact.width - 14) / 3;
    final int cols = tips.isEmpty
        ? 0
        : ((tips.length - 1) ~/ 6) * 3 + math.min(3, (tips.length - 1) % 6 + 1);
    final page = math.min(
      data.pages[BrushPreferences.categorySection(name)] ?? 0,
      math.max(0, (tips.length - 1) ~/ 6),
    );
    final track = tracks.putIfAbsent(
      name,
      () => ScrollController(
        initialScrollOffset: page * 3 * cell,
        keepScrollOffset: false,
      ),
    );
    final viewport = width - 14;
    final length = math.max(cols * cell, viewport + page * 3 * cell);
    final arrows = length > viewport + .5;
    Widget arrow(int direction) {
      final previous = direction < 0;
      return AnimatedBuilder(
        animation: track,
        builder: (_, child) {
          final offset = track.hasClients
              ? track.offset
              : track.initialScrollOffset;
          final disabled = previous
              ? offset < .5
              : offset >= length - viewport - .5;
          return IconButton(
            tooltip: previous ? 'Previous tips' : 'More tips',
            icon: TipIcon(previous ? Icons.chevron_left : Icons.chevron_right),
            color: Colors.white,
            disabledColor: Colors.white24,
            onPressed: disabled
                ? null
                : () => track.animateTo(
                    (offset + direction * 3 * cell).clamp(
                      0.0,
                      track.position.maxScrollExtent,
                    ),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                  ),
          );
        },
      );
    }

    return DragTarget<_MoveTip>(
      onWillAcceptWithDetails: (_) => data.library.categories.containsKey(name),
      onAcceptWithDetails: (d) => drop(d.data, name, null),
      builder: (context, hover, _) => Container(
        padding: const EdgeInsets.fromLTRB(7, 0, 7, 7),
        decoration: BoxDecoration(
          color: hover.isEmpty ? null : canvasAccent.withValues(alpha: .13),
          border: const Border(
            top: BorderSide(color: Colors.white12, width: 0),
          ),
        ),
        child: Column(
          children: [
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  Expanded(
                    child: edit.titleHandle(
                      this,
                      name,
                      InkWell(
                        onTap: () => setState(() => edit.tapName(data, name)),
                        child: Container(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.only(left: 7),
                          child: Text(
                            data.library.groupLabel(name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: data.activeRow == name
                                  ? canvasAccent
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (origins.length == 1 && edit.mode == null)
                    Flexible(
                      child: Text(
                        '•  ${origins.single.label}   ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  if (arrows) ...[arrow(-1), arrow(1)],
                  ...edit.controls(this, name, index),
                ],
              ),
            ),
            Expanded(
              child: tips.isEmpty
                  ? Center(
                      child: Text(
                        BrushPreferences.automatic.containsKey(name)
                            ? 'Appears when tips are available'
                            : 'Drop tips here',
                        style: TextStyle(color: Colors.white60),
                      ),
                    )
                  : ListView.builder(
                      scrollDirection: Axis.horizontal,
                      controller: track,
                      padding: EdgeInsets.only(
                        right: math.max(0, length - cols * cell),
                      ),
                      itemCount: cols,
                      itemExtent: cell,
                      itemBuilder: (_, col) => Column(
                        children: [
                          for (int r = 0; r < 2; r++)
                            Expanded(
                              child: Builder(
                                builder: (_) {
                                  final j = (col ~/ 3) * 6 + r * 3 + col % 3;
                                  return j < tips.length
                                      ? tile(name, tips[j])
                                      : const SizedBox.shrink();
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final names = groups;
    final selected = data.visible[widget.active];
    final info = edit.mode != null
        ? edit.footer(this)
        : Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      shows(widget.active)
                          ? selected?.name ?? ''
                          : '${selected?.name ?? ''} · Filtered out',
                      maxLines: 2,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (selected != null && widget.compact.width > 210) ...[
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      selected.style.label,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white60,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
    final filter = query.text.trim().toLowerCase();
    final results = <String, String>{};
    final index = searching
        ? (_searchIndex ??= TipSearch(data.library, data.visible.values))
        : null;
    if (index != null) {
      final matching = index.matches(filter).toSet();
      final allowed = section.isEmpty
          ? null
          : data.library.brushesIn(section).map((b) => b.id).toSet();
      // A tip may belong to several groups. Prefer its active row when possible.
      for (final name in names) {
        for (final id in data.rows[name]!.where(shows)) {
          final brush = data.visible[id];
          if (brush == null || allowed?.contains(id) == false) continue;
          if (!matching.contains(id)) continue;
          if (!results.containsKey(id) || name == data.activeRow)
            results[id] = name;
        }
      }
    }
    // Keep the installed order within each capability, with usable tips first.
    final matches = [
      for (final entry in results.entries)
        if (!widget.blocked.containsKey(entry.key)) entry,
      if (widget.blocked.isNotEmpty)
        for (final entry in results.entries)
          if (widget.blocked.containsKey(entry.key)) entry,
    ];
    return PopScope(
      canPop: edit.mode == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && mounted && edit.mode != null)
          setState(
            edit.selectedRows.isEmpty ? edit.close : edit.selectedRows.clear,
          );
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: PointerDeviceKind.values.toSet(),
          scrollbars: false,
        ),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: LayoutBuilder(
                  builder: (_, constraints) => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: math.max(
                        edit.mode != null || searching ? 240 : 288,
                        constraints.maxWidth,
                      ),
                      height: 48,
                      child: edit.mode != null
                          ? edit.header(this)
                          : Row(
                              children: [
                                IconButton(
                                  tooltip: 'Collapse library',
                                  icon: const TipIcon(Icons.chevron_left),
                                  onPressed: data.toggle,
                                ),
                                if (searching) ...[
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey('tip-library-query'),
                                      controller: query,
                                      autofocus: true,
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                      decoration: const InputDecoration(
                                        hintText: 'Search tips',
                                        hintStyle: TextStyle(
                                          color: Colors.white60,
                                        ),
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    tooltip: 'Filter tips',
                                    initialValue: section,
                                    icon: TipIcon(
                                      Icons.filter_list,
                                      color: section.isEmpty
                                          ? Colors.white
                                          : canvasAccent,
                                    ),
                                    onSelected: (value) =>
                                        setState(() => section = value),
                                    itemBuilder: (_) => [
                                      for (final entry in filters.entries)
                                        CheckedPopupMenuItem(
                                          value: entry.key,
                                          checked: section == entry.key,
                                          child: Text(entry.value),
                                        ),
                                    ],
                                  ),
                                  IconButton(
                                    tooltip: 'Close search',
                                    onPressed: () => setState(() {
                                      section = '';
                                      searching = false;
                                      query.clear();
                                    }),
                                    icon: const TipIcon(Icons.close),
                                  ),
                                ] else ...[
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (_, c) => c.maxWidth < 60
                                          ? const SizedBox.shrink()
                                          : Text(
                                              data.erasing
                                                  ? 'Eraser tips'
                                                  : 'Tip library',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Show tip names',
                                    onPressed: data.toggleNames,
                                    icon: Text(
                                      'Aa',
                                      style: TextStyle(
                                        color: data.names
                                            ? canvasAccent
                                            : Colors.white,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Search tips',
                                    onPressed: () =>
                                        setState(() {
                                          _searchIndex = null;
                                          searching = true;
                                        }),
                                    icon: const TipIcon(Icons.search),
                                  ),
                                  originMenu(),
                                  IconButton(
                                    tooltip: 'Toolbar pins',
                                    onPressed: () =>
                                        organize(TipLibraryEdit.pins),
                                    icon: const TipIcon(
                                      Icons.push_pin_outlined,
                                    ),
                                  ),
                                  data.manage(organize),
                                ],
                              ],
                            ),
                    ),
                  ),
                ),
              ),
              // Leave the opening six tips against the bottom dock.
              if (widget.infoAbove) info,
              Expanded(
                key: const ValueKey('tip-rows'),
                child: LayoutBuilder(
                  builder: (_, c) {
                    final bottom = math.max(
                      0.0,
                      c.maxHeight -
                          initialTop -
                          (names.length - opening) * widget.compact.height,
                    );
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Offstage(
                          offstage: searching || edit.choosingTips,
                          child: ReorderableListView.builder(
                            key: flow,
                            scrollController: scroll,
                            buildDefaultDragHandles: false,
                            onReorderItem: (from, to) =>
                                setState(() => edit.move(from, to)),
                            itemExtent: widget.compact.height,
                            padding: EdgeInsets.only(
                              top: initialPadding,
                              bottom: bottom,
                            ),
                            itemCount: names.length,
                            itemBuilder: (_, i) => KeyedSubtree(
                              key: ValueKey('group-row-${names[i]}'),
                              child: edit.groupTarget(
                                this,
                                names[i],
                                row(i, names[i], c.maxWidth),
                              ),
                            ),
                          ),
                        ),
                        if (names.isEmpty && !searching && edit.mode == null)
                          Center(
                            child: TextButton(
                              onPressed: () => changeFilter(
                                data.library.hiddenOrigins.clear,
                              ),
                              child: const Text('No tips match · Show all'),
                            ),
                          ),
                        if (edit.choosingTips) edit.grid(this),
                        if (searching)
                          if (results.isEmpty)
                            const Center(
                              child: Text(
                                'No matching tips',
                                style: TextStyle(color: Colors.white70),
                              ),
                            )
                          else
                            GridView.builder(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 1,
                                    mainAxisExtent: 28 + MediaQuery.textScalerOf(context).scale(widget.blocked.isEmpty ? 34 : 50),
                                  ),
                              itemCount: matches.length,
                              itemBuilder: (_, i) {
                                final entry = matches[i];
                                return tile(
                                  entry.value,
                                  data.visible[entry.key]!,
                                  location: index!.labels[entry.key],
                                );
                              },
                            ),
                      ],
                    );
                  },
                ),
              ),
              if (!widget.infoAbove) info,
            ],
          ),
        ),
      ),
    );
  }
}

class _RunningLabel extends StatefulWidget {
  const _RunningLabel(this.name, this.active);
  final String name;
  final bool active;
  @override
  State<_RunningLabel> createState() => _RunningLabelState();
}

class _RunningLabelState extends State<_RunningLabel> {
  final controller = ScrollController();
  Timer? pause;
  void start() {
    pause?.cancel();
    if (controller.hasClients && controller.offset != 0) controller.jumpTo(0);
    if (!widget.active || MediaQuery.disableAnimationsOf(context)) return;
    pause = Timer(const Duration(milliseconds: 950), run);
  }

  Future<void> run() async {
    if (!mounted || !controller.hasClients || !widget.active) return;
    final max = controller.position.maxScrollExtent;
    if (max <= 0) return;
    await controller.animateTo(
      controller.offset == 0 ? max : 0,
      duration: Duration(milliseconds: math.max(1300, (max * 45).round())),
      curve: Curves.easeInOut,
    );
    if (mounted && widget.active)
      pause = Timer(const Duration(seconds: 1), run);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    start();
  }

  @override
  void didUpdateWidget(_RunningLabel old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name || old.active != widget.active) start();
  }

  @override
  void dispose() {
    pause?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.name,
      style: const TextStyle(color: Colors.white, fontSize: 11),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return widget.active
        ? SingleChildScrollView(
            controller: controller,
            physics: const NeverScrollableScrollPhysics(),
            scrollDirection: Axis.horizontal,
            child: text,
          )
        : text;
  }
}
