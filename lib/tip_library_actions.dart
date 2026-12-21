import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'arrange.dart';

import 'package:flutter/services.dart' show rootBundle;

import 'brush_lab.dart';
import 'brush_catalog.dart';
import 'brush_library_panel.dart';
import 'color_tools.dart';
import 'brush_exchange.dart';
import 'brush_preferences.dart';
import 'brush_performance.dart';
import 'brush_performance_dialog.dart';
import 'export_destination.dart';
import 'starter_tip_groups.dart';
import 'tip_icon.dart';

/// Library management lives in the expanded picker.
mixin TipLibraryActions<T extends StatefulWidget> on State<T> {
  BrushPreferences get shelf;
  String? get group;
  set group(String? value);
  Future<void> action(Future<void> Function() run);
  String? get selectedCategory => BrushPreferences.categoryName(group);
  String? error;
  bool busy = false;
  String authorOf(LibraryBrush brush) {
    final author = brush.source['author'] as String? ?? '';
    return author.isEmpty && !shelf.custom.contains(brush.id)
        ? 'TipStroke'
        : author;
  }

  static const _formerNames = {
    'jetpack-round-v1': 'jetpack round',
    'jetpack-soft-v1': 'jetpack soft',
    'jetpack-stamp-v1': 'jetpack stamp',
    'jetpack-graphite-v1': 'jetpack graphite',
  };

  bool matches(LibraryBrush brush, String query) =>
      (_formerNames[brush.id]?.contains(query) ?? false) ||
      brush.name.toLowerCase().contains(query) ||
      authorOf(brush).toLowerCase().contains(query);

  bool favoritesFull(LibraryBrush brush) =>
      shelf.favorites.length >= 200 && !shelf.favorites.contains(brush.id);
  Future<String?> name(String title, String initial, int limit) async {
    String input = initial;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          maxLength: limit,
          onChanged: (v) => input = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (input.trim().isNotEmpty) Navigator.pop(ctx, input.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<LibraryBrush?> editInStudio(
    LibraryBrush base, {
    required bool duplicate,
    bool blank = false,
    String? destination,
    required int color,
    ArtistColors? artistColors,
    ValueChanged<int>? onInkSelected,
  }) async {
    final copyName = base.name.length > 55
        ? base.name.substring(0, 55)
        : base.name;
    final brush = duplicate
        ? LibraryBrush.fromPackage({
            ...base.package(),
            'name': blank ? base.name : '$copyName copy',
          })
        : base;
    final accepted = await tuneLibraryBrush(
      context,
      brush,
      shelf.finger,
      (value) => shelf.finger = value,
      () {},
      editMetadata: true,
      artistColors: artistColors,
      onInkSelected: onInkSelected,
      color: color,
      library: duplicate ? null : shelf,
      templates: duplicate ? shelf : null,
      canReplaceDefault: !duplicate && shelf.ownsDefault(brush),
    );
    if (!accepted || !mounted) return null;
    if (duplicate) {
      final current = shelf.create(brush.name, brush);
      if (destination case final category?
          when shelf.categories[category]!.length < maxBrushPackMembers)
        shelf.categories[category]!.add(current.id);
      return current;
    }
    return brush;
  }

  Future<void> editMembership(LibraryBrush brush) async {
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, refresh) => AlertDialog(
          title: Text('Categories for ${brush.name}'),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (shelf.categories.isEmpty)
                  const Text(
                    'Create a group using Manage tip groups in the library.',
                  ),
                for (final entry in shelf.categories.entries)
                  CheckboxListTile(
                    title: Text(entry.key),
                    value: entry.value.contains(brush.id),
                    onChanged:
                        !entry.value.contains(brush.id) &&
                            entry.value.length >= maxBrushPackMembers
                        ? null
                        : (include) async {
                            refresh(() {
                              if (include == true) {
                                entry.value.add(brush.id);
                              } else {
                                entry.value.remove(brush.id);
                              }
                            });
                            setState(() {});
                            try {
                              await shelf.save();
                            } catch (e) {
                              if (mounted) setState(() => error = e.toString());
                            }
                          },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> createCategory({bool open = false}) async {
    final title = await name('New category', '', 80);
    if (title == null) return;
    if (shelf.hasCategory(title)) {
      throw const FormatException('A category already uses this name.');
    }
    shelf.category(title);
    if (open) group = BrushPreferences.categorySection(title);
  }

  final arrangeHost = GlobalKey<ArrangeHostState>();
  final _categoryArrange = GlobalKey<ArrangeHostState>();

  Future<void> arrangeCategories() async {
    final ordered =
        await (_categoryArrange.currentState ?? arrangeHost.currentState!)
            .start<String>(
              title: 'Arrange categories',
              items: shelf.categories.keys.toList(),
              label: (name) => Text(name),
              leading: (_) => const TipIcon(Icons.folder_outlined),
            );
    if (!mounted || ordered == null) return;
    for (final (index, name) in ordered.indexed) {
      shelf.moveCategory(
        name,
        index - shelf.categories.keys.toList().indexOf(name),
      );
    }
  }

  Future<void> addStarterGroup() async {
    final template = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Add a default group'),
        children: [
          for (final entry in starterTipGroups.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text(
                shelf.hasCategory(entry.key)
                    ? '${entry.key} (copy)'
                    : entry.key,
              ),
            ),
        ],
      ),
    );
    if (template != null) shelf.addStarterGroup(template);
  }

  Future<void> manageCategories() => showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final names = shelf.categories.keys.toList();
        Future<void> change(Future<void> Function() operation) async {
          final saved = action(operation);
          update(() {});
          await saved;
          if (ctx.mounted) update(() {});
        }

        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 540),
            child: ArrangeHost(
              key: _categoryArrange,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    title: const Text('Tip categories'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (names.length > 1)
                          IconButton(
                            tooltip: 'Arrange categories',
                            icon: const TipIcon(Icons.reorder),
                            onPressed: busy
                                ? null
                                : () => change(arrangeCategories),
                          ),
                        IconButton(
                          tooltip: 'Create category',
                          icon: const TipIcon(Icons.create_new_folder_outlined),
                          onPressed: busy || names.length >= 64
                              ? null
                              : () => change(() => createCategory()),
                        ),
                        IconButton(
                          tooltip: 'Done',
                          icon: const TipIcon(Icons.check),
                          onPressed: busy ? null : () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        icon: const TipIcon(Icons.add),
                        label: const Text('Add a default group'),
                        onPressed: busy || names.length >= 64
                            ? null
                            : () => change(addStarterGroup),
                      ),
                    ],
                  ),
                  if (error != null) Text(error!),
                  if (names.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No tip categories.'),
                    ),
                  if (names.isNotEmpty)
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: names.length,
                        itemBuilder: (_, index) {
                          final category = names[index];
                          return ListTile(
                            key: ValueKey(category),
                            title: Text(category),
                            subtitle: Wrap(
                              children: [
                                for (final (key, label, icon, enabled) in [
                                  (
                                    'members',
                                    'Choose tips in $category',
                                    Icons.checklist,
                                    true,
                                  ),
                                  (
                                    'rename',
                                    'Rename $category',
                                    Icons.edit_outlined,
                                    true,
                                  ),
                                  (
                                    'remove',
                                    'Remove $category',
                                    Icons.delete_outline,
                                    true,
                                  ),
                                ])
                                  IconButton(
                                    tooltip: label,
                                    icon: TipIcon(icon),
                                    onPressed: busy || !enabled
                                        ? null
                                        : () => change(
                                            () => editCategory(key, category),
                                          ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Future<void> editCategory(String command, String category) async {
    final members = shelf.categories[category]!;
    switch (command) {
      case 'rename':
        final next = await name('Rename category', category, 80);
        if (next != null) {
          shelf.renameCategory(category, next);
          if (selectedCategory == category)
            group = BrushPreferences.categorySection(next.trim());
        }
      case 'arrange':
        await arrangeCategories();
      case 'remove':
        final remove = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Remove $category?'),
            content: const Text(
              'The tips in this category stay in your library.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        );
        if (remove == true) {
          shelf.categories.remove(category);
          shelf.categoryDefaults.remove(category);
          shelf.hiddenDockCategories.remove(category);
          if (selectedCategory == category) group = null;
        }
      case 'members':
        final draft = {...members};
        final brushes = shelf.brushesIn(null);
        var filter = '';
        final apply = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
              title: Text('Tips in $category'),
              content: SizedBox(
                width: 360,
                height: 320,
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Search tips',
                        prefixIcon: TipIcon(Icons.search),
                      ),
                      onChanged: (value) =>
                          update(() => filter = value.trim().toLowerCase()),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final brush in brushes)
                            if (matches(brush, filter))
                              CheckboxListTile(
                                title: Text(brush.name),
                                value: draft.contains(brush.id),
                                onChanged:
                                    !draft.contains(brush.id) &&
                                        draft.length >= maxBrushPackMembers
                                    ? null
                                    : (on) => update(() {
                                        if (on == true) {
                                          draft.add(brush.id);
                                        } else {
                                          draft.remove(brush.id);
                                        }
                                      }),
                              ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        );
        if (apply == true) {
          members
            ..clear()
            ..addAll(draft);
        }
    }
  }

  Future<BrushPack?> pickPack() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return null;
    if ((await file.length() ?? 0) > maxBrushFileBytes)
      throw const FormatException('Tip pack exceeds 32 MB.');
    final buffer = BytesBuilder(copy: false);
    await for (final part in file.readAsByteStream()) {
      if (buffer.length + part.length > maxBrushFileBytes)
        throw const FormatException('Tip pack exceeds 32 MB.');
      buffer.add(part);
    }
    final pack = await compute(decodeBrushFile, buffer.takeBytes());
    return mounted ? pack : null;
  }

  Future<void> export(
    List<LibraryBrush> list, {
    String? label,
    bool share = false,
  }) async {
    final base = (label ?? list.single.name).replaceAll(
      RegExp(r'[/\\\x00-\x1f]'),
      '_',
    );
    await deliverExport(
      context,
      share ? ExportDestination.share : ExportDestination.files,
      '$base.${label == null ? 'tipbrush' : 'tipbrushpack'}',
      encodeBrushFile(list, group: label),
      'application/json',
    );
  }

  Future<void> testDefaults() async {
    final defaults = await shelf.factoryShelf();
    if (!mounted) return;
    await showBrushPerformance(context, [
      for (final b in defaults.brushes)
        BrushProbe.library(b, pixel: defaults.pixelTool(b)),
    ], scope: 'Factory defaults');
  }

  Future<void> testBrush(LibraryBrush brush) => showBrushPerformance(context, [
    BrushProbe.library(brush, pixel: shelf.pixelTool(brush)),
  ]);
}

class TipLibraryMenu extends StatefulWidget {
  const TipLibraryMenu({
    super.key,
    required this.library,
    required this.tip,
    required this.row,
    required this.changed,
    required this.erasing,
    required this.color,
    required this.artistColors,
    required this.onInkSelected,
    required this.onSaved,
  });

  final BrushPreferences library;
  final LibraryBrush tip;
  final int color;
  final ArtistColors artistColors;
  final ValueChanged<int>? onInkSelected;
  final ValueChanged<LibraryBrush> onSaved;
  final String row;
  final VoidCallback changed;
  final bool erasing;

  @override
  State<TipLibraryMenu> createState() => _TipLibraryMenuState();
}

class _TipLibraryMenuState extends State<TipLibraryMenu>
    with TipLibraryActions<TipLibraryMenu> {
  @override
  BrushPreferences get shelf => widget.library;
  @override
  String? group;

  @override
  Future<void> action(Future<void> Function() run) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await run();
      await shelf.save();
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> choose(String key) async {
    final tip = widget.tip;
    final row = widget.row;
    error = null;
    var refresh = false;
    try {
      switch (key) {
        case 'create':
          final source = await rootBundle.loadString(
            'assets/brushes/new_tip_templates.json',
          );
          if (!mounted) return;
          final base = LibraryBrush.parse(source)
              .singleWhere((b) => b.style == TipStyle.stamp);
          final next = await editInStudio(
            base,
            duplicate: true,
            blank: true,
            destination: row.isEmpty ? null : row,
            color: widget.color,
            artistColors: widget.artistColors,
            onInkSelected: widget.onInkSelected,
          );
          if (mounted && next != null) widget.onSaved(next);
        case 'hide':
          await action(() async => shelf.setHidden(tip, true));
          refresh = true;
        case 'restore':
          final hidden = shelf.brushesIn(BrushPreferences.hiddenSection);
          final restore = await showDialog<Set<String>>(
            context: context,
            builder: (context) => _RestoreTips(hidden),
          );
          if (restore == null || !mounted) return;
          await action(() async {
            for (final brush in hidden) {
              if (restore.contains(brush.id)) shelf.setHidden(brush, false);
            }
          });
          refresh = true;
        case 'delete':
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Delete ${tip.name}?'),
              content: const Text(
                'Existing drawings keep their painted strokes.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          );
          if (confirmed != true || !mounted) return;
          await action(() async {
            shelf.deleteCustom(tip.id);
          });
          refresh = true;
        case 'visible':
          await showBrushPerformance(context, [
            for (final b in shelf.brushesIn(null))
              BrushProbe.library(b, pixel: shelf.pixelTool(b)),
          ], scope: 'Visible tips');
        case 'lab':
          final defaults = await shelf.factoryShelf();
          if (!mounted) return;
          final soft = defaults.brushes.firstWhere(
            (b) => b.id == 'jetpack-soft-v1',
          );
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => BrushLab(
                soft: BrushProbe.library(soft, title: 'Soft · Original'),
                initial: tip.id,
                tips: [
                  for (final b in shelf.brushesIn(null))
                    BrushProbe.library(b, pixel: shelf.pixelTool(b)),
                ],
              ),
            ),
          );
        case 'groups':
          await manageCategories();
          refresh = true;
        case 'membership':
          await editMembership(tip);
          refresh = true;
        case 'edit':
        case 'duplicate':
          final edited = await editInStudio(
            tip,
            duplicate: key == 'duplicate',
            destination: row.isEmpty ? null : row,
            color: widget.color,
            artistColors: widget.artistColors,
            onInkSelected: widget.onInkSelected,
          );
          if (edited == null || !mounted) return;
          widget.onSaved(edited);
        case 'import':
          final pack = await pickPack();
          if (pack == null || !mounted) return;
          await action(() async {
            shelf.installPack(pack);
          });
          refresh = true;
          if (mounted && error == null) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(
                  'Imported ${pack.group ?? pack.brushes.first.name}',
                ),
              ),
            );
          }
        case 'pack':
          await export(
            shelf.brushesIn(BrushPreferences.categorySection(row)),
            label: row,
          );
        case 'export':
        case 'share':
          await export([tip], share: key == 'share');
        case 'favorite':
          await action(() async {
            if (!shelf.favorites.remove(tip.id)) shelf.favorites.add(tip.id);
          });
          refresh = true;
        case 'test':
          await testBrush(tip);
        case 'defaults':
          await testDefaults();
      }
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(error!)));
    }
    if (refresh) widget.changed();
  }

  @override
  Widget build(BuildContext context) {
    final tip = widget.tip;
    final row = widget.row;
    return PopupMenuButton<String>(
      tooltip: 'Manage library',
      enabled: !busy,
      icon: const TipIcon(Icons.folder_open),
      onSelected: choose,
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'create', child: Text('Create tip')),
        const PopupMenuItem(value: 'groups', child: Text('Manage tip groups')),
        const PopupMenuItem(value: 'import', child: Text('Import tip or pack')),
        if (row.isNotEmpty)
          PopupMenuItem(value: 'pack', child: Text('Export $row pack')),
        if (shelf.hasHidden)
          const PopupMenuItem(value: 'restore', child: Text('Hidden tips')),
        const PopupMenuDivider(),
        PopupMenuItem(
          enabled: false,
          child: Text(tip.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        const PopupMenuItem(value: 'membership', child: Text('Edit groups')),
        if (!widget.erasing && shelf.custom.contains(tip.id))
          const PopupMenuItem(value: 'edit', child: Text('Edit tip')),
        const PopupMenuItem(
          value: 'duplicate',
          child: Text('Duplicate and edit'),
        ),
        PopupMenuItem(
          value: 'favorite',
          enabled: !favoritesFull(tip),
          child: Text(
            shelf.favorites.contains(tip.id)
                ? 'Remove from favorites'
                : 'Add to favorites',
          ),
        ),
        const PopupMenuItem(value: 'share', child: Text('Share tip')),
        const PopupMenuItem(value: 'export', child: Text('Export tip')),
        PopupMenuItem(
          value: 'hide',
          enabled: shelf.brushesIn(null).length > 1,
          child: const Text('Hide tip'),
        ),
        if (shelf.custom.contains(tip.id))
          PopupMenuItem(
            value: 'delete',
            enabled: shelf.brushesIn(null).length > 1,
            child: const Text('Delete tip'),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'lab', child: Text('Tip Lab')),
        const PopupMenuItem(value: 'visible', child: Text('Test visible tips')),
        const PopupMenuItem(value: 'test', child: Text('Test tip performance')),
        const PopupMenuItem(
          value: 'defaults',
          child: Text('Test default tips'),
        ),
      ],
    );
  }
}

class _RestoreTips extends StatefulWidget {
  const _RestoreTips(this.hidden);
  final List<LibraryBrush> hidden;

  @override
  State<_RestoreTips> createState() => _RestoreTipsState();
}

class _RestoreTipsState extends State<_RestoreTips> {
  final chosen = <String>{};
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Hidden tips'),
    contentPadding: const EdgeInsets.symmetric(vertical: 8),
    content: SizedBox(
      width: 340,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final b in widget.hidden)
            CheckboxListTile(
              title: Text(b.name),
              value: chosen.contains(b.id),
              onChanged: (v) => setState(() {
                if (v == true) {
                  chosen.add(b.id);
                } else {
                  chosen.remove(b.id);
                }
              }),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: chosen.isEmpty ? null : () => Navigator.pop(context, chosen),
        child: const Text('Show tips'),
      ),
    ],
  );
}
