part of 'tip_group_picker.dart';

enum TipLibraryEdit {
  pins,
  groups,
  membership,
  members,
  restore,
  order,
  defaults,
  naming,
  deleteTips,
}

/// Only transient edits live here. The library owns the scroll position,
/// preview tiles and stable row keys throughout an edit.
class _GroupEditor {
  TipLibraryEdit? mode, returnTo;
  final chosen = <String>{};
  final order = <String>[];
  String target = '', input = '', active = '';
  String? error;

  bool get choosingTips =>
      mode == TipLibraryEdit.members || mode == TipLibraryEdit.restore;
  bool get sortable =>
      mode == TipLibraryEdit.order || mode == TipLibraryEdit.pins;
  void reset() {
    mode = returnTo = null;
    error = null;
    input = target = '';
    chosen.clear();
    order.clear();
  }

  void start(
    TipLibraryEdit next,
    TipGroupData data,
    String id, [
    String name = '',
  ]) {
    final back = mode == TipLibraryEdit.groups ? mode : null;
    reset();
    returnTo = back;
    mode = next;
    active = id;
    target = name;
    final prefs = data.library;
    if (sortable) order.addAll(prefs.categories.keys);
    switch (next) {
      case TipLibraryEdit.pins:
        chosen.addAll(
          prefs.categories.keys.where(
            (v) => !prefs.hiddenDockCategories.contains(v),
          ),
        );
        chosen.addAll(prefs.pinnedAutomatic);
      case TipLibraryEdit.membership:
        chosen.addAll(
          prefs.categories.keys.where((n) => prefs.categories[n]!.contains(id)),
        );
      case TipLibraryEdit.members:
        chosen.addAll(prefs.categories[name]!);
      case TipLibraryEdit.naming:
        input = name;
      default:
        break;
    }
  }

  List<String> rows(TipGroupData data) {
    if (mode == TipLibraryEdit.defaults) {
      return starterTipGroups.keys
          .where((n) => starterTipGroups[n]!.any(data.visible.containsKey))
          .toList();
    }
    if (!sortable) return data.rows.keys.toList();
    return [
      ...order,
      for (final name in data.rows.keys)
        if (!order.contains(name)) name,
      if (mode == TipLibraryEdit.pins)
        for (final name in BrushPreferences.automatic.keys)
          if (!data.rows.containsKey(name)) name,
    ];
  }

  Iterable<String> tips(TipGroupData data, String name) =>
      mode == TipLibraryEdit.defaults
      ? starterTipGroups[name]!
      : data.rows[name] ?? const <String>{};

  void move(int from, int to) {
    if (!sortable || from >= order.length) return;
    order.insert(to.clamp(0, order.length - 1), order.removeAt(from));
  }

  bool full(TipGroupData data, String name) =>
      !chosen.contains(name) &&
      data.library.categories[name]!.length >= maxBrushPackMembers;

  void toggle(TipGroupData data, String name, String id) {
    error = null;
    if (mode == TipLibraryEdit.deleteTips) {
      if (data.library.custom.contains(id) && !chosen.remove(id))
        chosen.add(id);
      return;
    }
    if (choosingTips) {
      if (chosen.remove(id)) return;
      if (mode == TipLibraryEdit.members &&
          chosen.length >= maxBrushPackMembers) {
        error = 'Up to $maxBrushPackMembers tips per group';
        return;
      }
      chosen.add(id);
    } else if (mode == TipLibraryEdit.pins && name.isNotEmpty ||
        mode == TipLibraryEdit.membership &&
            data.library.categories.containsKey(name) &&
            !full(data, name)) {
      if (!chosen.remove(name)) chosen.add(name);
    }
  }

  void tapName(TipGroupData data, String name) {
    if (mode == TipLibraryEdit.pins || mode == TipLibraryEdit.membership) {
      toggle(data, name, '');
    } else if ((mode == null || mode == TipLibraryEdit.groups) &&
        data.library.categories.containsKey(name)) {
      start(TipLibraryEdit.naming, data, active, name);
    }
  }

  void close() {
    final back = returnTo;
    reset();
    mode = back;
  }

  void save(_ExpandedGroupsState view) {
    final data = view.data;
    final prefs = data.library;
    final categories = prefs.categories;
    try {
      switch (mode) {
        case TipLibraryEdit.naming:
          final name = input.trim();
          if (target.isEmpty) {
            if (prefs.hasCategory(name))
              throw const FormatException('Choose a unique group name.');
            prefs.category(name);
          } else {
            data.rename(target, name);
            close();
            return;
          }
        case TipLibraryEdit.deleteTips:
          return;
        case TipLibraryEdit.defaults:
          prefs.addStarterGroup(target);
        case TipLibraryEdit.order:
        case TipLibraryEdit.pins:
          if (mode == TipLibraryEdit.pins) {
            prefs.hiddenDockCategories
              ..clear()
              ..addAll(categories.keys.where((v) => !chosen.contains(v)));
            prefs.pinnedAutomatic
              ..clear()
              ..addAll(BrushPreferences.automatic.keys.where(chosen.contains));
          }
          for (final (i, name) in order.indexed) {
            prefs.moveCategory(
              name,
              i - categories.keys.toList().indexOf(name),
            );
          }
        case TipLibraryEdit.membership:
          for (final e in categories.entries) {
            if (chosen.contains(e.key)) {
              e.value.add(active);
            } else if (e.value.remove(active) &&
                prefs.categoryDefaults[e.key] == active) {
              prefs.categoryDefaults.remove(e.key);
            }
          }
        case TipLibraryEdit.members:
          categories[target]!
            ..clear()
            ..addAll(chosen);
          if (!chosen.contains(prefs.categoryDefaults[target]))
            prefs.categoryDefaults.remove(target);
        case TipLibraryEdit.restore:
          for (final b in prefs.brushes.where((b) => chosen.contains(b.id))) {
            prefs.setHidden(b, false);
          }
        case TipLibraryEdit.groups:
        case null:
          close();
          return;
      }
      close();
      data.changed();
    } on FormatException catch (e) {
      error = e.message;
    }
  }

  Future<void> confirmRemoval(
    _ExpandedGroupsState view, {
    String? group,
  }) async {
    final prefs = view.data.library;
    final messenger = ScaffoldMessenger.of(view.context);
    final members = group == null
        ? Set.of(chosen)
        : Set.of(prefs.categories[group]!);
    final ids = members.intersection(prefs.custom);
    final shared = ids
        .where(
          (id) => prefs.categories.entries.any(
            (e) => e.key != group && e.value.contains(id),
          ),
        )
        .toSet();
    if (group != null) ids.removeAll(shared);
    final count = ids.length;
    if (group == null && count == 0) return;
    final label = '$count custom ${count == 1 ? "tip" : "tips"}';
    final action = await showDialog<String>(
      context: view.context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(group == null ? 'Delete $label?' : 'Remove $group?'),
        content: Text(
          [
            if (group != null)
              'Only in this group · $label. Shared and built-in tips stay in your library.',
            if (group == null) 'The selected tips will be removed from all groups and favorites.',
            'Existing drawings keep their painted strokes.',
          ].join(' '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          if (group != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'keep'),
              child: const Text('Remove group only'),
            ),
          if (count > 0)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: Text(
                group == null ? 'Delete $count' : 'Delete group and $label',
              ),
            ),
        ],
      ),
    );
    if (action == null || !view.mounted) return;
    try {
      final undo = prefs.removeTips(
        action == 'delete' ? ids : <String>{},
        group: group,
      );
      view.update(reset);
      view.data.changed();
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(action == 'keep' ? 'Group removed' : 'Deleted $label'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (!undo()) {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('The library changed. Unable to undo.'),
                  ),
                );
                return;
              }
              if (view.mounted) {
                view.data.changed();
              } else {
                prefs.save();
              }
            },
          ),
        ),
      );
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Iterable<Widget> controls(
    _ExpandedGroupsState view,
    String name,
    int index,
  ) sync* {
    final data = view.data;
    final editable = data.library.categories.containsKey(name);
    if (mode == TipLibraryEdit.pins && name.isNotEmpty) {
      final pinned = chosen.contains(name);
      yield IconButton(
        key: ValueKey('toolbar-pin-$name'),
        tooltip: '${pinned ? "Unpin" : "Pin"} ${data.library.groupLabel(name)}',
        onPressed: () => view.update(() => toggle(data, name, '')),
        isSelected: pinned,
        icon: TipIcon(
          pinned ? Icons.push_pin : Icons.push_pin_outlined,
          color: pinned ? canvasAccent : Colors.white60,
        ),
      );
    }
    if (mode == TipLibraryEdit.defaults) {
      yield IconButton(
        tooltip: 'Add $name',
        icon: const TipIcon(Icons.add),
        onPressed: () => view.update(() {
          target = name;
          save(view);
        }),
      );
      return;
    }
    if (mode == TipLibraryEdit.deleteTips) {
      final eligible = (data.rows[name] ?? <String>{})
          .intersection(data.library.custom)
          .where(data.visible.containsKey)
          .toSet();
      if (eligible.isNotEmpty) {
        final all = chosen.containsAll(eligible);
        yield IconButton(
          tooltip: all
              ? 'Clear ${data.library.groupLabel(name)}'
              : 'Select all in ${data.library.groupLabel(name)}',
          icon: TipIcon(all ? Icons.deselect : Icons.select_all),
          onPressed: () => view.update(() {
            if (all) {
              chosen.removeAll(eligible);
            } else {
              chosen.addAll(eligible);
            }
          }),
        );
      }
      return;
    }
    if (!editable) return;
    if (mode == TipLibraryEdit.membership) {
      yield Checkbox(
        key: ValueKey('include-in-$name'),
        value: chosen.contains(name),
        onChanged: full(data, name)
            ? null
            : (_) => view.update(() => toggle(data, name, '')),
      );
    }
    if (mode == TipLibraryEdit.groups) {
      yield IconButton(
        tooltip: 'Choose tips in $name',
        icon: const TipIcon(Icons.checklist),
        onPressed: () => view.update(
          () => start(
            TipLibraryEdit.members,
            data,
            view.widget.picker.active,
            name,
          ),
        ),
      );
      yield IconButton(
        tooltip: 'Remove $name',
        icon: const TipIcon(Icons.delete_outline),
        onPressed: () => confirmRemoval(view, group: name),
      );
    }
    if (sortable) {
      yield ReorderableDragStartListener(
        index: index,
        child: SizedBox.square(
          key: ValueKey('drag-$index'),
          dimension: 44,
          child: const ColoredBox(
            color: Colors.transparent,
            child: TipIcon(Icons.drag_handle),
          ),
        ),
      );
    }
  }

  Widget header(_ExpandedGroupsState view) {
    final prefs = view.data.library;
    final title = switch (mode) {
      TipLibraryEdit.pins => 'Toolbar pins',
      TipLibraryEdit.membership => 'Edit groups',
      TipLibraryEdit.members => 'Tips in $target',
      TipLibraryEdit.order => 'Arrange groups',
      TipLibraryEdit.groups => 'Manage tip groups',
      TipLibraryEdit.restore => 'Hidden tips',
      TipLibraryEdit.deleteTips => '${chosen.length} selected',
      TipLibraryEdit.defaults => 'Add a default group',
      _ => '',
    };
    void cancel() => view.update(close);
    void apply() => view.update(() => save(view));
    return Row(
      children: [
        if (mode != TipLibraryEdit.groups)
          IconButton(
            tooltip: 'Cancel',
            icon: const TipIcon(Icons.close),
            onPressed: cancel,
          ),
        Expanded(
          child: mode == TipLibraryEdit.naming
              ? TextFormField(
                  autofocus: true,
                  initialValue: input,
                  maxLength: 80,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    hintText: 'Group name',
                    counterText: '',
                  ),
                  onChanged: (v) => input = v,
                  onFieldSubmitted: (_) => apply(),
                )
              : Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
        ),
        if (mode == TipLibraryEdit.groups) ...[
          if (prefs.categories.length > 1)
            IconButton(
              tooltip: 'Arrange categories',
              icon: const TipIcon(Icons.reorder),
              onPressed: () => view.organize(TipLibraryEdit.order),
            ),
          IconButton(
            tooltip: 'Create category',
            icon: const TipIcon(Icons.create_new_folder_outlined),
            onPressed: prefs.categories.length >= 64
                ? null
                : () => view.organize(TipLibraryEdit.naming),
          ),
          IconButton(
            tooltip: 'Done',
            icon: const TipIcon(Icons.check),
            onPressed: cancel,
          ),
        ] else if (mode == TipLibraryEdit.order)
          IconButton(
            tooltip: 'Save order',
            icon: const TipIcon(Icons.check),
            onPressed: apply,
          )
        else if (mode == TipLibraryEdit.deleteTips)
          TextButton(
            onPressed: chosen.isEmpty ? null : () => confirmRemoval(view),
            child: Text('Delete ${chosen.length}'),
          )
        else if (mode != TipLibraryEdit.defaults)
          TextButton(
            onPressed: mode == TipLibraryEdit.restore && chosen.isEmpty
                ? null
                : apply,
            child: Text(switch (mode) {
              TipLibraryEdit.naming => 'Save',

              TipLibraryEdit.restore => 'Show tips',
              TipLibraryEdit.pins => 'Apply',
              _ => 'Done',
            }),
          ),
      ],
    );
  }

  Widget footer(_ExpandedGroupsState view) {
    final data = view.data;
    return SizedBox(
      height: 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            if (choosingTips && error == null) ...[
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search tips',
                    prefixIcon: TipIcon(Icons.search),
                  ),
                  onChanged: (v) => view.update(() => input = v),
                ),
              ),
              Text('  ${chosen.length} selected'),
            ] else
              Expanded(
                child: Text(
                  error ??
                      switch (mode) {
                        TipLibraryEdit.pins => '${chosen.length} pinned',
                        TipLibraryEdit.membership =>
                          data.visible[active]?.name ?? '',
                        TipLibraryEdit.order => 'Drag a group by its handle',
                        TipLibraryEdit.groups => 'Tap a name to rename',
                        TipLibraryEdit.defaults => 'Add a copy to your groups',
                        TipLibraryEdit.deleteTips =>
                          'Select custom tips or a whole group',
                        _ => target.isEmpty ? 'New group' : 'Rename group',
                      },
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: error == null ? Colors.white70 : canvasAccent,
                  ),
                ),
              ),
            if (mode == TipLibraryEdit.pins)
              TextButton(
                onPressed: () => view.update(chosen.clear),
                child: const Text('Unpin all'),
              ),
            if (mode == TipLibraryEdit.groups)
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TextButton(
                    onPressed: data.library.categories.length >= 64
                        ? null
                        : () => view.organize(TipLibraryEdit.defaults),
                    child: const Text('Add a default group'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget grid(_ExpandedGroupsState view) {
    final prefs = view.data.library;
    final items = prefs
        .brushesIn(
          mode == TipLibraryEdit.restore
              ? BrushPreferences.hiddenSection
              : null,
        )
        .where(
          (b) =>
              '${b.name} ${b.source["author"] ?? "TipStroke"} ${b.style.label}'
                  .toLowerCase()
                  .contains(input.trim().toLowerCase()),
        )
        .toList();
    if (items.isEmpty) return const Center(child: Text('No matching tips'));
    return GridView.builder(
      key: ValueKey(input),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 115,
        mainAxisExtent: 62,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) => view.tile(target, items[i]),
    );
  }
}
