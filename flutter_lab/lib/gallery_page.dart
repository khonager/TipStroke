import 'dart:io';
import 'dart:math' as math;
import 'gallery_inspection.dart';
import 'gallery_vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/rendering.dart' show BoxHitTestEntry, RenderMetaData;
import 'package:path_provider/path_provider.dart';

import 'package:flutter/services.dart' show PlatformException, SystemNavigator;
import 'gallery_store.dart';
import 'gallery_masonry.dart';
import 'gallery_thumbnail.dart';
import 'gallery_export.dart';
import 'gallery_layout.dart';
import 'gallery_order.dart';
import 'legacy_gallery.dart';
import 'new_drawing_dialog.dart';
import 'media_import.dart';
import 'photo_import.dart';
import 'brush_preferences.dart';
import 'gesture_panel.dart';
import 'sketch.dart';
import 'native_import.dart';
import 'native_replay_files.dart';
import 'copy_paint_layer.dart';
import 'native_package_picker.dart';
import 'sketch_store.dart';
part 'gallery_grid.dart';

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
  bool selecting = false, reordering = false;
  final inspectionCache = InspectionCache();
  EdgeDraggingAutoScroller? dragScroller;
  Offset? _dragPoint;
  final _dropHighlight = ValueNotifier<({String id, bool group, bool after})?>(null);
  void _stopDragScroll() {
    dragScroller?.stopAutoScroll();
    dragScroller = null;
    _dragPoint = null;
    _dropHighlight.value = null;
  }

  @override
  void dispose() {
    _stopDragScroll();
    _dropHighlight.dispose();
    super.dispose();
  }

  final selected = <String>{};
  var projects = <GalleryProject>[];
  var busy = true, trash = false, initialized = false;
  ({int current, int total, String name})? copyProgress;
  bool stopCopying = false;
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
          await _import(Directory('${support.path}/drawings/$id'), sourceId: id);
        }
      }
    } catch (e) {
      error = _message(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _message(Object error) {
    if (error is FormatException) return error.message;
    if (error is PlatformException) {
      return error.message ?? 'The device could not complete this operation.';
    }
    return 'Could not complete this operation. ${error is FileSystemException ? error.message : error}';
  }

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
        _hasOriginals = null;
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

  void _toggleGroup(List<String> group, bool checked) => setState(() {
    if (checked) {
      selected.removeAll(group);
    } else {
      selected.addAll(group);
    }
  });
  void _openStack(String id) => setState(() => stack = id);

  Future<void> _saveNewSketch(File file, Sketch sketch) async {
    await SketchStore(file).save(sketch);
    try {
      await saveGalleryThumbnail(sketch, file);
    } catch (error) {
      // A lazy grid preview can recover independently of the saved artwork.
      debugPrint('Saving gallery thumbnail failed: $error');
    }
  }

  Future<void> _new() => _perform(() async {
    final choice = await showNewDrawingDialog(context, store.root, fromImage: _createFromPhoto);
    if (choice == null) return;
    final project = await store.create(
      choice.name,
      initializeDrawing: (file) => _saveNewSketch(
        file,
        Sketch(width: choice.width, height: choice.height),
      ),
    );
    await _openNew(project);
  });

  Future<void> _openNew(GalleryProject project) async {
    if (stack != null) {
      layout.move(project.id, stack);
      await layout.save();
    }
    await _open(project);
  }

  String _importTitle(String name, String fallback) {
    final title = name.trim();
    if (title.isEmpty) return fallback;
    return title.length <= 120 ? title : title.substring(0, 120);
  }

  Future<void> _createFromPhoto() async {
    final picked = await choosePhoto();
    if (picked == null) return;
    final sketch = await photoDrawing(picked);
    final project = await store.create(
      _importTitle(picked.name, 'Photo drawing'),
      initializeDrawing: (file) => _saveNewSketch(file, sketch),
    );
    await _openNew(project);
  }

  Future<void> _fromClip() => _perform(() async {
    final picked = await chooseClip(includePhotos: false);
    if (picked == null) return;
    final path = picked.path;
    if (path == null) throw const FormatException('Could not read the file.');
    final incoming = await ImportedClip.read(File(path), picked.name);
    final ratio = math.min(
      1.0,
      Sketch.maxDimension / math.max(incoming.width, incoming.height),
    );
    final sketch = Sketch(
      width: (incoming.width * ratio).round().clamp(16, Sketch.maxDimension),
      height: (incoming.height * ratio).round().clamp(16, Sketch.maxDimension),
    )..setVideoEdit(incoming.appendTo(null));
    sketch.addMediaDrawing();
    sketch.resetHistory();
    final project = await store.create(
      _importTitle(picked.name, 'Media drawing'),
      initializeDrawing: (file) async {
        await incoming.copyInto(file.parent);
        sketch.videoDirectory = file.parent;
        await _saveNewSketch(file, sketch);
      },
    );
    await _openNew(project);
  });

  Future<void> _openSettings() => _perform(() async {
    final prefs = await BrushPreferences.load(store.root);
    if (!mounted) return;
    await showGestureSettings(context, prefs.gestures, prefs.tips);
    await prefs.save();
  });

  Future<GalleryProject> _copyNative(
    Directory dir, {
    bool staged = false,
    String? sourceId,
  }) async {
    try {
      sourceId ??= await readNativeDrawingId(dir);
      if (sourceId != null) {
        final existing = await store.reusableNativeCopy(sourceId);
        if (existing != null) {
          if (await hasNativeReplay(dir)) await retainNativeReplay(dir, existing.directory);
          return existing;
        }
      }
      final source = await importEditableNativeCopy(dir);
      final title = _importTitle(source.name, 'Untitled drawing');
      Future<void> save(File file) async {
        await persistImportedMedia(source.sketch, file.parent);
        if (source.sketch.pendingVideoSources.isNotEmpty) {
          source.sketch.videoDirectory = file.parent;
        }
        await _saveNewSketch(file, source.sketch);
      }

      return sourceId == null
          ? await store.create(title, initializeDrawing: save)
          : await store.createNativeCopy(sourceId, title, save);
    } finally {
      if (staged) {
        try {
          await dir.delete(recursive: true);
        } on FileSystemException {
          // iOS may already have purged the temporary copy.
        }
      }
    }
  }

  Future<void> _import(Directory dir, {bool staged = false, String? sourceId}) async {
    final copy = await _copyNative(dir, staged: staged, sourceId: sourceId);
    if (copy.id.startsWith('native-') && !layout.order.contains(copy.id) &&
        !layout.membership.containsKey(copy.id)) {
      final original = copy.id.substring('native-'.length);
      final order = await LegacyGallery(support).organizationFor(original, copy.name);
      final drawing = order.drawings.where((item) => item.id == original).firstOrNull;
      if (drawing != null) {
        organizeLegacyCopy(layout, copy, drawing, order.stacks);
        await layout.save();
      }
    }
    await _open(copy);
    projects = await store.list();
  }

  Future<void> _importPackage() => _perform(() async {
    final copied =
        <({GalleryProject project, String? stackId, String? stackName})>[];
    try {
      await chooseNativePackage((item, name, sketch, stackName) async {
        final project = await store.create(
          _importTitle(name, 'Untitled drawing'),
          initializeDrawing: (file) async {
            await persistImportedMedia(sketch, file.parent);
            if (sketch.pendingVideoSources.isNotEmpty) {
              sketch.videoDirectory = file.parent;
            }
            await _saveNewSketch(file, sketch);
          },
        );
        copied.add((
          project: project,
          stackId: item.stackId,
          stackName: stackName,
        ));
      });
    } catch (_) {
      // A partial import is recoverable from Trash.
      for (final item in copied) {
        await store.move(item.project, toTrash: true);
      }
      rethrow;
    }
    if (copied.isEmpty) return;
    final importedStacks = <String, String>{};
    for (final item in copied) {
      final sourceId = item.stackId;
      if (sourceId != null && item.stackName != null) {
        final destination = importedStacks.putIfAbsent(sourceId, () {
          final id = 'stack-${item.project.id}';
          layout.stacks[id] = item.stackName!;
          layout.order.add(id);
          return id;
        });
        layout.move(item.project.id, destination);
      }
      layout.order.add(item.project.id);
    }
    await layout.save();
    if (copied.length == 1) await _open(copied.single.project);
    if (copied.length > 1 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${copied.length} drawings.')),
      );
    }
  });

  Future<bool>? _hasOriginals;
  Future<({List<GallerySourceDrawing> available, GallerySourceOrder library})> _legacyChoices() async {
    final library = await LegacyGallery(support).list();
    final copied = await store.copiedNativeIds();
    return (
      available: [for (final drawing in library.drawings) if (!copied.contains(drawing.id)) drawing],
      library: library,
    );
  }

  Future<void> _chooseImport() => _perform(() async {
    final legacy = LegacyGallery(support);
    final (:available, :library) = await _legacyChoices();
    if (!mounted) return;
    final choice = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _LegacyDrawingPicker(
        drawings: available,
        stackNames: library.stacks,
        hasOriginals: library.drawings.isNotEmpty,
      ),
    );
    if (choice == null) return;
    final copied = <GalleryProject>[];
    final failed = <String>[];
    Object? firstError;
    final batch = available.where((d) => choice.contains(d.id)).toList();
    stopCopying = false;
    try {
      for (var index = 0; index < batch.length; index++) {
        if (!mounted || stopCopying) break;
        final drawing = batch[index];
        setState(() => copyProgress = (current: index + 1, total: batch.length, name: drawing.name));
        try {
          final source = await legacy.open(drawing.id);
          final copy = await _copyNative(
            source.directory,
            staged: source.staged,
            sourceId: drawing.id,
          );
          organizeLegacyCopy(layout, copy, drawing, library.stacks);
          await layout.save();
          copied.add(copy);
        } catch (e) {
          failed.add(drawing.name);
          firstError ??= e;
        }
      }
    } finally {
      if (mounted) setState(() => copyProgress = null);
    }
    if (!mounted) return;
    if (failed.isNotEmpty) {
      final remaining = failed.length > 3
          ? ' and ${failed.length - 3} others'
          : '';
      throw FormatException(
        'Copied ${copied.length}. Could not copy ${failed.take(3).join(', ')}$remaining. '
        '${_message(firstError!)}',
      );
    }
    if (copied.length == 1 && !stopCopying) {
      await _open(copied.single);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied ${copied.length} drawings.')),
      );
    }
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
        if (stack == id) stack = null;
      });
    }
  }

  Future<void> _openVault() => _perform(() async {
    final shield = VaultShield.of(context);
    if (shield == null || !await authenticateVault(context, store) || !mounted) return;
    final route = MaterialPageRoute<void>(builder: (_) => PrivateDrawings(store: store, editor: widget.editor, cardWidth: layout.cardWidth));
    await shield.begin(store);
    try {
      if (!mounted) return;
      await Navigator.of(context).push(route);
      await route.completed;
    } finally {
      if (shield.mounted) await shield.finish();
    }
  });

  Future<void> _action(GalleryProject p, String action) async {
    if (action == 'vault') {
      await _perform(() async {
        if (!await authenticateVault(context, store) || !mounted) return;
        await store.moveVault(p, intoVault: true);
        await galleryThumbnail(p).evict();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(p.id.startsWith('native-')
            ? 'Copy moved to vault. The original remains in the legacy gallery.'
            : 'Moved to vault. Pull down from the top of Drawings and hold to open it.'),
        ));
      });
      return;
    }
    if (action == 'export') {
      await exportGallerySelection(context, [p]);
      return;
    }
    if (action == 'move') {
      await _moveToStack(p);
      return;
    }
    if (action == 'moveOut') {
      await _perform(() async {
        layout.move(p.id, null);
        await layout.save();
      });
      return;
    }
    if (action == 'rename') {
      final name = await _name('Rename drawing', 'Rename', p.name);
      if (name != null && mounted) await _perform(() => store.rename(p, name));
      return;
    }
    await _perform(() async {
      if (action == 'duplicate') {
        await _duplicateProject(p);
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

  Future<void> _changeSelection({required bool duplicate}) async {
    final chosen = projects.where((p) => selected.contains(p.id)).toList();
    if (busy || chosen.isEmpty) return;
    if (!duplicate) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            'Move ${chosen.length} selected ${chosen.length == 1 ? 'drawing' : 'drawings'} to Trash?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Move to Trash'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    await _perform(() async {
      Object? firstError;
      for (final p in chosen) {
        try {
          if (duplicate) {
            await _duplicateProject(p);
          } else {
            await store.move(p, toTrash: true);
          }
          selected.remove(p.id);
        } catch (e) {
          firstError ??= e;
        }
      }
      selecting = selected.isNotEmpty;
      if (firstError != null) throw firstError;
    });
  }

  Future<void> _duplicateProject(GalleryProject project) async {
    final copy = await store.duplicate(project);
    if (stack != null) {
      layout.move(copy.id, stack);
      await layout.save();
    }
  }

  Future<void> _toggleTrash() => _perform(() async => trash = !trash);

  void _selectDrawings() => setState(() {
    selecting = true;
    reordering = false;
  });

  void _toggleReorder() => setState(() => reordering = !reordering);

  void _back() {
    if (reordering) {
      setState(() => reordering = false);
      return;
    }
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _gallery(context, constraints.maxWidth),
  );

  Widget _gallery(BuildContext context, double width) {
    final compactHeader =
        width < 410 || MediaQuery.textScalerOf(context).scale(14) > 20;
    final wideActions = width >= 720 && !compactHeader;
    final byId = {for (final p in projects) p.id: p};
    final ids = !initialized
        ? <String>[]
        : trash
        ? byId.keys.toList()
        : layout.visibleIds(projects, stack);
    final visibleDrawings = stack == null ? byId.keys : ids;
    final allSelected =
        visibleDrawings.isNotEmpty && visibleDrawings.every(selected.contains);
    return PopScope<void>(
      canPop: !selecting && !reordering && !trash && stack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 4,
          title: Text(
            selecting
                ? '${selected.length} selected'
                : trash
                ? 'Trash'
                : stack != null
                ? layout.stacks[stack] ?? 'Drawings'
                : 'Drawings',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          automaticallyImplyLeading: false,
          leading: selecting || reordering || trash || stack != null
              ? IconButton(
                  tooltip: selecting
                      ? 'Cancel selection'
                      : reordering
                      ? 'Done reordering'
                      : 'Back to drawings',
                  onPressed: busy ? null : _back,
                  icon: const Icon(Icons.arrow_back),
                )
              : null,
          actions: [
            if (initialized && !trash && !selecting && !reordering)
              compactHeader
                  ? IconButton.filled(
                      onPressed: busy ? null : _new,
                      tooltip: 'New drawing',
                      icon: const Icon(Icons.add),
                    )
                  : FilledButton.icon(
                      onPressed: busy ? null : _new,
                      icon: const Icon(Icons.add),
                      label: const Text('New drawing'),
                    ),
            if (initialized && !trash && !selecting && !reordering)
              PopupMenuButton<String>(
                tooltip: 'Import',
                icon: const Icon(Icons.file_upload_outlined),
                enabled: !busy,
                onSelected: (choice) {
                  switch (choice) {
                    case 'photo':
                      _perform(_createFromPhoto);
                    case 'clip':
                      _fromClip();
                    case 'package':
                      _importPackage();
                    case 'original':
                      _chooseImport();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'photo',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.photo_outlined),
                      title: Text('Photo'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'clip',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.movie_outlined),
                      title: Text('GIF or video'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'package',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.folder_open_outlined),
                      title: Text('TipStroke project'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'original',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.collections_bookmark_outlined),
                      title: Text('Copy existing drawings'),
                    ),
                  ),
                ],
              ),
            if (initialized &&
                !trash &&
                !selecting &&
                !reordering &&
                stack == null)
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: busy ? null : _openSettings,
              ),
            if (wideActions && initialized && !trash && !selecting && !reordering) ...[
              IconButton(
                tooltip: 'Reorder',
                icon: const Icon(Icons.swap_vert),
                onPressed: busy ? null : _toggleReorder,
              ),
              IconButton(
                tooltip: 'Import project',
                icon: const Icon(Icons.file_open_outlined),
                onPressed: busy ? null : _importPackage,
              ),
              IconButton(
                tooltip: 'Preview size',
                icon: const Icon(Icons.grid_view_outlined),
                onPressed: busy ? null : _sizePicker,
              ),
              IconButton(
                tooltip: 'Select drawings',
                icon: const Icon(Icons.checklist),
                onPressed: busy ? null : _selectDrawings,
              ),
            ],
            if (selecting) ...[
              IconButton(
                tooltip: allSelected
                    ? 'Clear visible selection'
                    : 'Select visible drawings',
                icon: const Icon(Icons.select_all),
                onPressed: busy ? null : () => setState(() {
                  if (allSelected) {
                    selected.removeAll(visibleDrawings);
                  } else {
                    selected.addAll(visibleDrawings);
                  }
                }),
              ),
              IconButton(
                tooltip: 'Export selected drawings',
                icon: const Icon(Icons.ios_share),
                onPressed: busy || selected.isEmpty
                    ? null
                    : () => exportGallerySelection(
                        context,
                        projects.where((p) => selected.contains(p.id)).toList(),
                        layout: layout,
                      ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Selection actions',
                enabled: !busy && selected.isNotEmpty,
                onSelected: (value) =>
                    _changeSelection(duplicate: value == 'duplicate'),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'duplicate',
                    child: Text('Duplicate selected drawings'),
                  ),
                  PopupMenuItem(
                    value: 'trash',
                    child: Text('Move selected drawings to Trash'),
                  ),
                ],
              ),
            ],
            if (initialized && !trash && !selecting)
              PopupMenuButton<String>(
                tooltip: 'Gallery options',
                enabled: !busy,
                onSelected: (s) {
                  if ((s == 'rename' || s == 'unstack') && stack != null) {
                    _stackAction(stack!, s);
                  } else if (s == 'select') {
                    _selectDrawings();
                  } else if (s == 'size') {
                    _sizePicker();
                  } else if (s == 'reorder') {
                    _toggleReorder();
                  } else if (s == 'trash') {
                    reordering = false;
                    _toggleTrash();
                  } else if (s == 'native') {
                    _back();
                  } else if (s == 'settings') {
                    _openSettings();
                  }
                },
                itemBuilder: (_) => [
                  if (stack != null) ...[
                    const PopupMenuItem(value: 'rename', child: Text('Rename stack')),
                    const PopupMenuItem(value: 'unstack', child: Text('Unstack')),
                  ],
                  const PopupMenuItem(
                    value: 'size',
                    child: Text('Preview size'),
                  ),
                  PopupMenuItem(
                    value: 'reorder',
                    child: Text(reordering ? 'Done reordering' : 'Reorder'),
                  ),
                  const PopupMenuItem(
                    value: 'select',
                    child: Text('Select drawings'),
                  ),
                  const PopupMenuItem(value: 'trash', child: Text('Trash')),
                  const PopupMenuItem(
                    value: 'settings',
                    child: Text('Settings'),
                  ),
                  if (stack == null)
                    const PopupMenuItem(
                      value: 'native',
                      child: Text('Native gallery'),
                    ),
                ],
              ),
          ],
        ),
        body: SafeArea(child: VaultPull(
          enabled: initialized && !busy && !trash && !selecting && !reordering && stack == null && VaultShield.of(context) != null,
          open: _openVault,
          child: Column(
            children: [
              if (copyProgress case final progress?) ...[
                LinearProgressIndicator(value: (progress.current - 1) / progress.total),
                ListTile(
                  title: Text('Copying ${progress.current} of ${progress.total}'),
                  subtitle: Text(progress.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: progress.current == progress.total
                      ? null
                      : IconButton(
                          tooltip: 'Stop after this drawing',
                          onPressed: stopCopying ? null : () => setState(() => stopCopying = true),
                          icon: const Icon(Icons.stop_circle_outlined),
                        ),
                ),
              ] else if (busy && (ModalRoute.isCurrentOf(context) ?? true))
                const LinearProgressIndicator(),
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
                        child: busy || !initialized ? const SizedBox.shrink()
                          : trash ? const Text('Trash is empty')
                          : stack != null ? const Text('No drawings yet')
                          : FutureBuilder<bool>(
                              future: _hasOriginals ??= LegacyGallery(support).hasUncopiedDrawings(store),
                              builder: (_, result) => result.data == true
                                  ? FilledButton.icon(onPressed: _chooseImport,
                                      icon: const Icon(Icons.collections_bookmark_outlined),
                                      label: const Text('Bring in existing drawings'))
                                  : const Text('No drawings yet'),
                            ),
                      )
                    : _grid(ids, byId),
              ),
            ],
          ),
        )),
      ),
    );
  }
}

class _LegacyDrawingPicker extends StatefulWidget {
  const _LegacyDrawingPicker({
    required this.drawings,
    required this.stackNames,
    required this.hasOriginals,
  });
  final List<GallerySourceDrawing> drawings;
  final Map<String, String> stackNames;
  final bool hasOriginals;

  @override
  State<_LegacyDrawingPicker> createState() => _LegacyDrawingPickerState();
}

class _LegacyDrawingPickerState extends State<_LegacyDrawingPicker> {
  final chosen = <String>{};

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .75,
    child: Column(
      children: [
        ListTile(
          title: const Text('Copy existing drawings'),
          subtitle: widget.drawings.isEmpty
              ? null
              : const Text('Create editable copies from the original gallery.'),
          trailing: widget.drawings.isEmpty
              ? null
              : TextButton(
                  onPressed: () => setState(() {
                    if (chosen.length == widget.drawings.length) {
                      chosen.clear();
                    } else {
                      chosen.addAll(widget.drawings.map((d) => d.id));
                    }
                  }),
                  child: Text(
                    chosen.length == widget.drawings.length
                        ? 'Clear'
                        : 'Select all',
                  ),
                ),
        ),
        Expanded(
          child: widget.drawings.isEmpty
              ? Center(
                  child: Text(
                    widget.hasOriginals
                        ? 'These drawings already have editable copies.'
                        : 'No older drawings found on this device.',
                  ),
                )
              : ListView.builder(
                  itemCount: widget.drawings.length,
                  itemBuilder: (context, index) {
                    final drawing = widget.drawings[index];
                    final stackName = widget.stackNames[drawing.stackId];
                    return CheckboxListTile(
                      title: Text(drawing.name),
                      subtitle: stackName == null ? null : Text(stackName),
                      value: chosen.contains(drawing.id),
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          chosen.add(drawing.id);
                        } else {
                          chosen.remove(drawing.id);
                        }
                      }),
                    );
                  },
                ),
        ),
        if (widget.drawings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.pop(context, chosen),
              icon: const Icon(Icons.copy_outlined),
              label: Text(
                chosen.isEmpty ? 'Copy drawings' : 'Copy ${chosen.length}',
              ),
            ),
          ),
      ],
    ),
  );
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
