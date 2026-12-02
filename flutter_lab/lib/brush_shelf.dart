import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'brush_catalog.dart';
import 'brush_exchange.dart';
import 'brush_preferences.dart';
import 'brush_specimen.dart';
import 'export_destination.dart';

class BrushShelf extends StatefulWidget {
  const BrushShelf({
    super.key,
    required this.library,
    required this.active,
    this.erasing = false,
    this.forPin = false,
  });
  final bool erasing;
  final bool forPin;
  final BrushPreferences library;
  final LibraryBrush? active;
  @override
  State<BrushShelf> createState() => _BrushShelfState();
}

class _BrushShelfState extends State<BrushShelf> {
  late LibraryBrush current = widget.active ?? widget.library.brushes.first;
  late String? group = widget.forPin
      ? (shelf.favorites.isEmpty ? '/pins' : '/stars')
      : null;
  final _samples = <LibraryBrush, Future<Uint8List>>{};
  Future<void> _sampleQueue = Future.value();

  Future<Uint8List> _shelfSample(LibraryBrush brush) {
    final cached = _samples.remove(brush);
    if (cached != null) return _samples[brush] = cached;
    if (_samples.length >= 32) _samples.remove(_samples.keys.first);
    final result = _sampleQueue.then((_) async {
      if (!mounted || !_samples.containsKey(brush)) return Uint8List(0);
      return renderBrushSample(brush);
    });
    _samples[brush] = result;
    _sampleQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  String? error;
  String query = '';
  bool busy = false;
  BrushPreferences get shelf => widget.library;
  Iterable<LibraryBrush> get visible =>
      shelf.brushesIn(group).where((b) => b.name.toLowerCase().contains(query));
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
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> create(LibraryBrush base) async {
    final title = await name('Create brush', '${base.name} copy', 60);
    if (title == null || !mounted) return;
    current = shelf.create(title, base);
    if (shelf.categories.containsKey(group))
      shelf.categories[group]!.add(current.id);
    group = '/custom';
  }

  Future<void> delete(LibraryBrush brush) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${brush.name}?'),
        content: const Text(
          'Remove this tip from your library. Existing drawings keep their painted strokes.',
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
    if (confirmed == true && shelf.deleteCustom(brush.id)) {
      current = shelf.brushes.first;
    }
  }

  Future<void> load() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return;
    if ((await file.length() ?? 0) > maxBrushFileBytes)
      throw const FormatException('Brush pack exceeds 32 MB.');
    final buffer = BytesBuilder(copy: false);
    await for (final part in file.readAsByteStream()) {
      if (buffer.length + part.length > maxBrushFileBytes)
        throw const FormatException('Brush pack exceeds 32 MB.');
      buffer.add(part);
    }
    current = shelf.importFile(buffer.takeBytes()).first;
    group = '/custom';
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

  @override
  Widget build(BuildContext context) => SafeArea(
    child: FractionallySizedBox(
      heightFactor: .8,
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.erasing ? 'Eraser tips' : 'Brush library',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              PopupMenuButton<String>(
                enabled: !busy,
                tooltip: 'Library actions',
                onSelected: (key) => action(() async {
                  if (key == 'import') {
                    await load();
                  } else if (key == 'new') {
                    await create(current);
                  } else if (key == 'category') {
                    final title = await name('New category', '', 80);
                    if (title != null) {
                      shelf.category(title);
                      group = title;
                      shelf.categories[title]!.add(current.id);
                    }
                  } else if (key == 'export') {
                    await export(
                      visible.toList(),
                      label: shelf.categories.containsKey(group)
                          ? group
                          : 'Brush collection',
                    );
                  }
                }),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'new',
                    child: Text('Create from selected brush'),
                  ),
                  const PopupMenuItem(
                    value: 'category',
                    child: Text('Create category'),
                  ),
                  const PopupMenuItem(
                    value: 'import',
                    child: Text('Import tip or pack'),
                  ),
                  PopupMenuItem(
                    value: 'export',
                    enabled: visible.isNotEmpty,
                    child: const Text('Export visible brushes'),
                  ),
                ],
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final e in <(String?, String)>[
                  (null, 'All'),
                  ('/stars', 'Favorites'),
                  ('/pins', 'Pinned'),
                  ('/custom', 'Custom'),
                  ...shelf.categories.keys.map((k) => (k, k)),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      label: Text(e.$2),
                      selected: group == e.$1,
                      onSelected: (_) => setState(() => group = e.$1),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
            child: TextField(
              decoration: const InputDecoration(
                labelText: 'Search brushes',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) =>
                  setState(() => query = value.trim().toLowerCase()),
            ),
          ),
          if (error != null) Text(error!),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: ReorderableListView(
              onReorderItem: (from, to) {
                if (busy || from == to) return;
                final shown = visible.toList();
                action(() async {
                  shelf.moveInShelf(group, shown[from].id, shown[to].id);
                });
              },
              children: [
                for (final b in visible)
                  ListTile(
                    key: ValueKey(b.id),
                    title: Text(b.name),
                    subtitle: BrushSpecimen(
                      brush: b,
                      revision: 0,
                      height: 28,
                      sample: _shelfSample,
                    ),
                    selected: b.id == current.id,
                    onTap: busy ? null : () => Navigator.pop(context, b),
                    leading: IconButton(
                      tooltip: shelf.favorites.contains(b.id)
                          ? 'Remove favorite'
                          : 'Favorite brush',
                      icon: Icon(
                        shelf.favorites.contains(b.id)
                            ? Icons.star
                            : Icons.star_outline,
                      ),
                      onPressed: busy
                          ? null
                          : () => action(() async {
                              if (!shelf.favorites.remove(b.id))
                                shelf.favorites.add(b.id);
                            }),
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Options for ${b.name}',
                      enabled: !busy,
                      onSelected: (value) => action(() async {
                        current = b;
                        if (value == '/new') {
                          await create(b);
                        } else if (value == '/delete') {
                          await delete(b);
                        } else if (value == '/export' || value == '/share') {
                          await export([b], share: value == '/share');
                        } else if (value == '/earlier' || value == '/later') {
                          shelf.movePin(b.id, value == '/earlier' ? -1 : 1);
                        } else {
                          final ids = shelf.categories[value]!;
                          if (!ids.remove(b.id)) ids.add(b.id);
                        }
                      }),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: '/new',
                          child: Text('Duplicate and edit'),
                        ),
                        const PopupMenuItem(
                          value: '/share',
                          child: Text('Share tip'),
                        ),
                        const PopupMenuItem(
                          value: '/export',
                          child: Text('Export tip'),
                        ),
                        if (shelf.custom.contains(b.id))
                          const PopupMenuItem(
                            value: '/delete',
                            child: Text('Delete tip'),
                          ),
                        if (shelf.pinnedTips.indexOf(b) > 0)
                          const PopupMenuItem(
                            value: '/earlier',
                            child: Text('Move pin earlier'),
                          ),
                        if (shelf.pinnedTips.indexOf(b) >= 0 &&
                            shelf.pinnedTips.indexOf(b) + 1 <
                                shelf.pinnedTips.length)
                          const PopupMenuItem(
                            value: '/later',
                            child: Text('Move pin later'),
                          ),
                        for (final e in shelf.categories.entries)
                          CheckedPopupMenuItem(
                            value: e.key,
                            checked: e.value.contains(b.id),
                            child: Text(e.key),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
