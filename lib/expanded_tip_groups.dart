part of 'tip_group_picker.dart';

class TipGroupData {
  const TipGroupData({
    required this.rows,
    required this.erasing,
    required this.library,
    required this.pixelSettings,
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
    required this.pins,
    required this.toggle,
  });
  final BrushPreferences library;
  final ({double size, double opacity}) pixelSettings;
  // An empty key denotes visible tips with no group.
  final Map<String, Set<String>> rows;
  final String activeRow;
  final bool erasing;
  bool get named => library.categories.containsKey(activeRow);
  final Map<String, LibraryBrush> visible;
  final bool names;
  final Map<String, int> pages;
  final VoidCallback toggleNames, adjust, pins, toggle;
  final Widget manage;
  final void Function(String, LibraryBrush) select;
  final void Function(String, String) rename;
  final void Function(String, String, String, String?) move;
}

/// Stage changes so cancelling also undoes a bulk clear.
Future<bool> editToolbarPins(
  BuildContext context,
  BrushPreferences prefs,
) async {
  final hidden = {...prefs.hiddenDockCategories};
  final automatic = {...prefs.pinnedAutomatic};
  final names = prefs.categories.keys.toList();
  final apply = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('Toolbar pins'),
        contentPadding: const EdgeInsets.only(top: 12),
        content: SizedBox(
          width: 380,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Each pinned group shows its last selected tip. The current tip is always available.',
                ),
              ),
              for (final name in names)
                CheckboxListTile(
                  key: ValueKey('toolbar-pin-$name'),
                  title: Text(name),
                  value: !hidden.contains(name),
                  onChanged: (value) => update(() {
                    if (value == true) {
                      hidden.remove(name);
                    } else {
                      hidden.add(name);
                    }
                  }),
                ),
              const Divider(),
              const ListTile(
                title: Text('Automatic groups'),
                subtitle: Text('Empty groups appear when they have tips.'),
              ),
              for (final id in BrushPreferences.automatic.keys)
                CheckboxListTile(
                  key: ValueKey('toolbar-pin-$id'),
                  title: Text(prefs.groupLabel(id)),
                  value: automatic.contains(id),
                  onChanged: (v) => update(() {
                    if (v == true) {
                      automatic.add(id);
                    } else {
                      automatic.remove(id);
                    }
                  }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => update(() {
              automatic.clear();
              hidden.addAll(names);
            }),
            child: const Text('Unpin all'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );
  if (apply != true) return false;
  prefs.pinnedAutomatic
    ..clear()
    ..addAll(automatic);
  prefs.hiddenDockCategories
    ..clear()
    ..addAll(hidden);
  return true;
}

Future<void> _renameGroup(
  BuildContext context,
  TipGroupData data,
  String name,
) async {
  var next = name;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, refresh) {
        void save() {
          try {
            if (next.trim() != name) data.rename(name, next.trim());
            Navigator.pop(dialog);
          } on FormatException catch (e) {
            refresh(() => error = e.message);
          }
        }

        return AlertDialog(
          title: const Text('Rename group'),
          content: TextFormField(
            initialValue: name,
            autofocus: true,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: 'Group name',
              errorText: error,
              errorMaxLines: 3,
            ),
            onChanged: (v) => next = v,
            onFieldSubmitted: (_) => save(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: save, child: const Text('Save')),
          ],
        );
      },
    ),
  );
}

typedef _MoveTip = ({String group, String id});

class _ExpandedGroups extends StatefulWidget {
  const _ExpandedGroups({
    required this.picker,
    required this.navigation,
    required this.infoAbove,
    required this.viewport,
    required this.rowTop,
    required this.compact,
  });
  final TipGroupPicker picker;
  final int navigation;
  final bool infoAbove;
  final double rowTop;
  final Size compact, viewport;
  @override
  State<_ExpandedGroups> createState() => _ExpandedGroupsState();
}

class _ExpandedGroupsState extends State<_ExpandedGroups> {
  TipGroupData get data => widget.picker.groupData;
  List<String> get groups => data.rows.keys.toList();
  late int opening = groups.indexOf(data.activeRow);
  late double initialTop = widget.rowTop;
  double get destination => opening * widget.compact.height - initialTop;
  late double initialPadding = math.max(0, -destination);
  late final scroll = ScrollController(
    initialScrollOffset: destination + initialPadding,
    keepScrollOffset: false,
  );

  @override
  void didUpdateWidget(_ExpandedGroups oldWidget) {
    super.didUpdateWidget(oldWidget);
    final navigate = widget.navigation != oldWidget.navigation;
    if (!navigate &&
        widget.infoAbove == oldWidget.infoAbove &&
        widget.compact == oldWidget.compact &&
        widget.viewport == oldWidget.viewport)
      return;
    if (navigate) {
      section = '';
      searching = false;
      query.clear();
    }
    opening = groups.indexOf(data.activeRow);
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
  final tracks = <int, ScrollController>{};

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
      if (tracks[row] case final c?) step(c, p.dx, box.size.width);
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

  Widget tile(String name, LibraryBrush brush) {
    final selected = data.activeRow == name && widget.picker.active == brush.id;
    final labels = data.names || searching;
    final sample = widget.picker.preview(brush, labels ? 23 : 28);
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
        onTap: () {
          if (selected) {
            data.adjust();
            return;
          }
          final ids = data.rows[name]!.where(data.visible.containsKey).toList();
          data.pages[BrushPreferences.categorySection(name)] =
              ids.indexOf(brush.id) ~/ 6;
          data.select(name, brush);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(child: sample),
              if (labels)
                SizedBox(
                  height: 18,
                  child: _RunningLabel(brush.name, selected),
                ),
            ],
          ),
        ),
      ),
    );
    final child = Semantics(
      label: brush.name,
      selected: selected,
      button: true,
      child: Padding(padding: const EdgeInsets.all(3), child: content),
    );
    if (searching || !data.library.categories.containsKey(name)) return child;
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
                    revision: widget.picker.revision,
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
    final ids = data.rows[name]!;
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
      index,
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
                    child: InkWell(
                      onTap: !data.library.categories.containsKey(name)
                          ? null
                          : () => _renameGroup(context, data, name),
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
                  if (arrows) ...[arrow(-1), arrow(1)],
                ],
              ),
            ),
            Expanded(
              child: tips.isEmpty
                  ? const Center(
                      child: Text(
                        'Drop tips here',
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
    final selected = data.visible[widget.picker.active];
    final info = Container(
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
                selected?.name ?? '',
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
            Text(
              selected.style.label,
              style: const TextStyle(fontSize: 12, color: Colors.white60),
            ),
          ],
        ],
      ),
    );
    final filter = query.text.trim().toLowerCase();
    final results = <String, String>{};
    if (searching) {
      final allowed = section.isEmpty
          ? null
          : data.library.brushesIn(section).map((b) => b.id).toSet();
      // A tip may belong to several groups. Prefer its active row when possible.
      for (final name in names) {
        for (final id in data.rows[name]!) {
          final brush = data.visible[id];
          if (brush == null || allowed?.contains(id) == false) continue;
          final author = brush.source['author'] ?? '';
          if (!'${data.library.groupLabel(name)} ${brush.name} ${brush.style.label} $author'
              .toLowerCase()
              .contains(filter))
            continue;
          if (!results.containsKey(id) || name == data.activeRow)
            results[id] = name;
        }
      }
    }
    return ScrollConfiguration(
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
                    width: math.max(240, constraints.maxWidth),
                    height: 48,
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Collapse library',
                          icon: const TipIcon(Icons.chevron_left),
                          onPressed: data.toggle,
                        ),
                        if (searching) ...[
                          Expanded(
                            child: TextField(
                              controller: query,
                              autofocus: true,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(
                                hintText: 'Search tips',
                                hintStyle: TextStyle(color: Colors.white60),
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
                                color: data.names ? canvasAccent : Colors.white,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Search tips',
                            onPressed: () => setState(() => searching = true),
                            icon: const TipIcon(Icons.search),
                          ),
                          IconButton(
                            tooltip: 'Toolbar pins',
                            onPressed: data.pins,
                            icon: const TipIcon(Icons.push_pin_outlined),
                          ),
                          data.manage,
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
                        offstage: searching,
                        child: ListView.builder(
                          key: flow,
                          controller: scroll,
                          itemExtent: widget.compact.height,
                          padding: EdgeInsets.only(
                            top: initialPadding,
                            bottom: bottom,
                          ),
                          itemCount: names.length,
                          itemBuilder: (_, i) => row(i, names[i], c.maxWidth),
                        ),
                      ),
                      if (searching)
                        if (results.isEmpty)
                          const Center(
                            child: Text(
                              'No matching tips',
                              style: TextStyle(color: Colors.white70),
                            ),
                          )
                        else
                          GridView.extent(
                            maxCrossAxisExtent: 115,
                            mainAxisExtent: 62,
                            children: [
                              for (final entry in results.entries)
                                tile(entry.value, data.visible[entry.key]!),
                            ],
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
