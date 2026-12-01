import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'package:flutter/services.dart' show SystemNavigator;
import 'gallery_store.dart';
import 'gallery_export.dart';
import 'gallery_layout.dart';
import 'new_drawing_dialog.dart';
import 'sketch.dart';
import 'native_import.dart';
import 'native_package_picker.dart';
import 'sketch_store.dart';

class GalleryPage extends StatefulWidget {
  const GalleryPage({
    super.key,
    required this.editor,
    this.supportDirectory,
    this.initialRoute = '/',
  });
  final Widget Function(GalleryProject project) editor;
  final Directory? supportDirectory;
  final String initialRoute;
  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  late Directory support;
  late GalleryStore store;
  late GalleryLayout layout;
  String? stack;
  bool selecting = false;
  final selected = <String>{};
  var projects = <GalleryProject>[];
  var busy = true, trash = false, initialized = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      support =
          widget.supportDirectory ?? await getApplicationSupportDirectory();
      store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      await store.initialize();
      layout = GalleryLayout(store.root);
      await layout.load();
      projects = await store.list();
      initialized = true;
      final id = nativeDrawingIdFromRoute(widget.initialRoute);
      if (id != null && mounted) {
        if (Platform.isIOS) {
          final cache = await getTemporaryDirectory();
          await _import(
            Directory('${cache.path}/tipstroke-native-copy/$id'),
            staged: true,
          );
        } else {
          await _import(Directory('${support.path}/drawings/$id'));
        }
      }
    } catch (e) {
      error = _message(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _message(Object error) => error is FormatException
      ? error.message
      : 'Could not complete this operation. ${error is FileSystemException ? error.message : error}';

  Future<void> _perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      error = _message(e);
    } finally {
      try {
        projects = await store.list(trash: trash);
        await layout.load();
      } catch (e) {
        error ??= _message(e);
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _open(GalleryProject p) async {
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => widget.editor(p)));
  }

  Future<String?> _name(String title, String action, String value) =>
      showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(title: title, action: action, value: value),
      );

  Future<void> _new() => _perform(() async {
    final choice = await showNewDrawingDialog(context, store.root);
    if (choice == null) return;
    final project = await store.create(
      choice.name,
      initializeDrawing: (file) => SketchStore(
        file,
      ).save(Sketch(width: choice.width, height: choice.height)),
    );
    if (stack != null) {
      layout.move(project.id, stack);
      await layout.save();
    }
    await _open(project);
  });

  Future<void> _import(Directory dir, {bool staged = false}) async {
    late final GalleryProject project;
    try {
      final source = await importNativeDrawing(dir);
      project = await store.create(
        source.name,
        initializeDrawing: (file) async {
          await persistImportedMedia(source.sketch, file.parent);
          await SketchStore(file).save(source.sketch);
        },
      );
    } finally {
      if (staged) {
        try {
          await dir.delete(recursive: true);
        } on FileSystemException {
          // iOS may already have purged the temporary copy.
        }
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Created an editable raster copy. Drawing replay and undo history stay in the original.',
        ),
      ),
    );
    await _open(project);
    projects = await store.list();
  }

  Future<void> _importPackage() => _perform(() async {
    final created = <GalleryProject>[];
    await chooseNativePackage(
      persist: (incoming) async {
        try {
          for (final drawing in incoming) {
            final project = await store.create(
              drawing.name,
              initializeDrawing: (file) async {
                await persistImportedMedia(drawing.sketch, file.parent);
                await SketchStore(file).save(drawing.sketch);
              },
            );
            created.add(project);
          }
        } catch (_) {
          // Keep partial imports recoverable without presenting an incomplete batch as successful.
          for (final project in created) {
            await store.move(project, toTrash: true);
          }
          rethrow;
        }
      },
    );
    if (created.length == 1) await _open(created.single);
    if (created.length > 1 && mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${created.length} drawings.')),
      );
  });

  Future<void> _chooseImport() => _perform(() async {
    final drawings = await listNativeDrawings(support);
    if (!mounted) return;
    final choice = await showModalBottomSheet<Directory>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Copy a native drawing')),
          if (drawings.isEmpty)
            const ListTile(
              title: Text('No native drawings found on this device.'),
            ),
          for (final drawing in drawings)
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: Text(drawing.name),
              onTap: () => Navigator.pop(context, drawing.directory),
            ),
        ],
      ),
    );
    if (choice != null) await _import(choice);
  });

  Future<void> _moveToStack(GalleryProject p) async {
    final options = layout.stacks.entries.toList();
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Move to stack')),
          if (stack != null)
            ListTile(
              title: const Text('Drawings'),
              onTap: () => Navigator.pop(context, 'root'),
            ),
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('New stack'),
            onTap: () => Navigator.pop(context, 'new'),
          ),
          for (final entry in options.where((s) => s.key != stack))
            ListTile(
              title: Text(entry.value),
              onTap: () => Navigator.pop(context, entry.key),
            ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    String? destination = selected == 'root' ? null : selected;
    if (selected == 'new') {
      final name = await _name('New stack', 'Create stack', 'Stack');
      if (name == null || !mounted) return;
      destination = layout.addStack(name);
    }
    await _perform(() async {
      layout.move(p.id, destination);
      await layout.save();
    });
  }

  Future<void> _stackAction(String id, String action) async {
    if (action == 'rename') {
      final name = await _name('Rename stack', 'Rename', layout.stacks[id]!);
      if (name == null || !mounted) return;
      await _perform(() async {
        layout.stacks[id] = name;
        await layout.save();
      });
    } else {
      await _perform(() async {
        layout.unstack(id);
        await layout.save();
      });
    }
  }

  Future<void> _action(GalleryProject p, String action) async {
    if (action == 'export') {
      await exportGallerySelection(context, [p]);
      return;
    }
    if (action == 'move') {
      await _moveToStack(p);
      return;
    }
    if (action == 'rename') {
      final name = await _name('Rename drawing', 'Rename', p.name);
      if (name != null && mounted) await _perform(() => store.rename(p, name));
      return;
    }
    await _perform(() async {
      if (action == 'duplicate') {
        final copy = await store.duplicate(p);
        if (stack != null) {
          layout.move(copy.id, stack);
          await layout.save();
        }
      } else {
        final moved = await store.move(p, toTrash: !trash);
        if (mounted && !trash)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Moved ${p.name} to Trash'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => _perform(() async {
                  await store.move(moved, toTrash: false);
                }),
              ),
            ),
          );
      }
    });
  }

  Future<void> _toggleTrash() => _perform(() async => trash = !trash);

  void _back() {
    if (selecting) {
      setState(() {
        selecting = false;
        selected.clear();
      });
      return;
    }
    if (trash) {
      _toggleTrash();
    } else if (stack != null) {
      setState(() => stack = null);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final byId = {for (final p in projects) p.id: p};
    final ids = !initialized
        ? <String>[]
        : trash
        ? byId.keys.toList()
        : layout.visibleIds(projects, stack);
    return PopScope<void>(
      canPop: !selecting && !trash && stack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            selecting
                ? '${selected.length} selected'
                : trash
                ? 'Trash'
                : stack != null
                ? layout.stacks[stack] ?? 'Drawings'
                : 'Drawings',
          ),
          leading: IconButton(
            tooltip: selecting
                ? 'Cancel selection'
                : trash || stack != null
                ? 'Back to drawings'
                : 'Native gallery',
            onPressed: busy ? null : _back,
            icon: const Icon(Icons.arrow_back),
          ),
          actions: [
            if (selecting) ...[
              IconButton(
                tooltip: byId.isNotEmpty && byId.keys.every(selected.contains)
                    ? 'Clear selection'
                    : 'Select whole gallery',
                icon: const Icon(Icons.select_all),
                onPressed: () => setState(() {
                  if (byId.keys.every(selected.contains)) {
                    selected.clear();
                  } else {
                    selected.addAll(byId.keys);
                  }
                }),
              ),
              IconButton(
                tooltip: 'Export selected drawings',
                icon: const Icon(Icons.ios_share),
                onPressed: selected.isEmpty
                    ? null
                    : () => exportGallerySelection(
                        context,
                        projects.where((p) => selected.contains(p.id)).toList(),
                      ),
              ),
            ],
            if (initialized && !trash && !selecting)
              PopupMenuButton<String>(
                tooltip: 'Gallery options',
                enabled: !busy,
                onSelected: (s) => s == 'select'
                    ? setState(() => selecting = true)
                    : s == 'trash'
                    ? _toggleTrash()
                    : s == 'package'
                    ? _importPackage()
                    : s == 'native'
                    ? _back()
                    : _chooseImport(),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'select',
                    child: Text('Select drawings'),
                  ),
                  const PopupMenuItem(
                    value: 'package',
                    child: Text('Import .tipstroke'),
                  ),
                  if (Platform.isAndroid)
                    const PopupMenuItem(
                      value: 'import',
                      child: Text('Copy a native drawing'),
                    ),
                  const PopupMenuItem(value: 'trash', child: Text('Trash')),
                  if (stack == null)
                    const PopupMenuItem(
                      value: 'native',
                      child: Text('Native gallery'),
                    ),
                ],
              ),
          ],
        ),
        floatingActionButton: initialized && !trash && !selecting
            ? FloatingActionButton.extended(
                onPressed: busy ? null : _new,
                icon: const Icon(Icons.add),
                label: const Text('New drawing'),
              )
            : null,
        body: SafeArea(
          child: Column(
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                MaterialBanner(
                  content: Text(error!),
                  actions: [
                    TextButton(
                      onPressed: busy
                          ? null
                          : initialized
                          ? () => setState(() => error = null)
                          : _initialize,
                      child: Text(initialized ? 'Dismiss' : 'Retry'),
                    ),
                  ],
                ),
              Expanded(
                child: ids.isEmpty
                    ? Center(
                        child: Text(
                          busy
                              ? ''
                              : trash
                              ? 'Trash is empty'
                              : 'No drawings yet',
                        ),
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.only(bottom: 88),
                        buildDefaultDragHandles: false,
                        onReorderItem: (a, b) {
                          if (!busy && !trash)
                            _perform(() async {
                              layout.reorder(ids, a, b);
                              await layout.save();
                            });
                        },
                        itemCount: ids.length,
                        itemBuilder: (context, i) {
                          final id = ids[i], p = byId[id];
                          final preview = p == null
                              ? null
                              : File('${p.directory.path}/thumbnail.png');
                          final image = preview == null
                              ? null
                              : FileImage(preview);
                          final card = p == null
                              ? ListTile(
                                  leading: const Icon(Icons.folder_outlined),
                                  title: Text(layout.stacks[id]!),
                                  onTap: busy
                                      ? null
                                      : () => setState(() => stack = id),
                                  trailing: PopupMenuButton<String>(
                                    tooltip: 'Options for ${layout.stacks[id]}',
                                    onSelected: (s) => _stackAction(id, s),
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'rename',
                                        child: Text('Rename stack'),
                                      ),
                                      PopupMenuItem(
                                        value: 'unstack',
                                        child: Text('Unstack'),
                                      ),
                                    ],
                                  ),
                                )
                              : ListTile(
                                  leading:
                                      image != null && preview!.existsSync()
                                      ? SizedBox.square(
                                          dimension: 48,
                                          child: Image(
                                            image: image,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) =>
                                                const Icon(Icons.draw_outlined),
                                          ),
                                        )
                                      : const Icon(Icons.draw_outlined),
                                  title: Text(p.name),
                                  subtitle: Text(
                                    MaterialLocalizations.of(
                                      context,
                                    ).formatMediumDate(p.modified.toLocal()),
                                  ),
                                  onTap: busy || trash
                                      ? null
                                      : () => _perform(() async {
                                          await _open(p);
                                          if (image != null)
                                            await image.evict();
                                        }),
                                  trailing: trash
                                      ? IconButton(
                                          tooltip: 'Restore ${p.name}',
                                          icon: const Icon(
                                            Icons.restore_from_trash,
                                          ),
                                          onPressed: busy
                                              ? null
                                              : () => _action(p, 'restore'),
                                        )
                                      : PopupMenuButton<String>(
                                          tooltip: 'Options for ${p.name}',
                                          enabled: !busy,
                                          onSelected: (s) => _action(p, s),
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                              value: 'export',
                                              child: Text('Export'),
                                            ),
                                            PopupMenuItem(
                                              value: 'rename',
                                              child: Text('Rename'),
                                            ),
                                            PopupMenuItem(
                                              value: 'duplicate',
                                              child: Text('Duplicate'),
                                            ),
                                            PopupMenuItem(
                                              value: 'move',
                                              child: Text('Move to stack'),
                                            ),
                                            PopupMenuItem(
                                              value: 'delete',
                                              child: Text('Move to Trash'),
                                            ),
                                          ],
                                        ),
                                );
                          if (selecting) {
                            final group = p == null
                                ? projects
                                      .where(
                                        (d) => layout.membership[d.id] == id,
                                      )
                                      .map((d) => d.id)
                                      .toList()
                                : [id];
                            final checked =
                                group.isNotEmpty &&
                                group.every(selected.contains);
                            return CheckboxListTile(
                              key: ValueKey(id),
                              title: Text(p?.name ?? layout.stacks[id]!),
                              value: checked,
                              onChanged: (_) => setState(() {
                                if (checked) {
                                  selected.removeAll(group);
                                } else {
                                  selected.addAll(group);
                                }
                              }),
                            );
                          }
                          return ReorderableDelayedDragStartListener(
                            key: ValueKey(id),
                            index: i,
                            enabled: !busy && !trash,
                            child: card,
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.action,
    required this.value,
  });
  final String title, action, value;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final controller = TextEditingController(text: widget.value)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.value.length,
    );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    if (controller.text.trim().isNotEmpty)
      Navigator.pop(context, controller.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      autofocus: true,
      controller: controller,
      maxLength: 120,
      decoration: const InputDecoration(labelText: 'Drawing name'),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: controller.text.trim().isEmpty ? null : submit,
        child: Text(widget.action),
      ),
    ],
  );
}
