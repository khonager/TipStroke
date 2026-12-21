import 'dart:async' show StreamSubscription, Timer;
import 'gallery_sort.dart';
import 'year_review.dart';
import 'file_drag.dart';
import 'file_drops.dart';
import 'arrange.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'dart:io';
import 'dart:math' as math;
import 'display_rotation.dart';
import 'display_edges.dart';
import 'gallery_inspection.dart';
import 'gallery_vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'tip_icon.dart';
import 'studio_icon.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior, HitTestResult, kLongPressTimeout;
import 'package:flutter/rendering.dart' show BoxHitTestEntry, RenderMetaData;
import 'package:path_provider/path_provider.dart';

import 'package:flutter/services.dart' show MethodChannel, PlatformException, SystemNavigator;
import 'gallery_store.dart';
import 'sample_drawings.dart';
import 'page_book.dart';
import 'gallery_masonry.dart';
import 'gallery_thumbnail.dart';
import 'gallery_export.dart';
import 'gallery_layout.dart';
import 'legacy_gallery.dart';
import 'new_drawing_dialog.dart';
import 'vector_art.dart';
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
    this.openIcons,
    this.supportDirectory,
    this.incomingProjects,
    this.initialRoute = '/',
  });
  final Widget Function(GalleryProject project) editor;
  final ValueChanged<BuildContext>? openIcons;
  final Directory? supportDirectory;
  final MethodChannel? incomingProjects;
  final String initialRoute;
  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> with TickerProviderStateMixin {
  late Directory support;
  late GalleryStore store;
  late GalleryLayout layout;
  late SampleLibrary samples;
  bool get inSamples => stack == SampleLibrary.stackId;
  bool get showSamples => initialized && !trash && !selecting &&
      !reordering && stack == null && samples.visible;

  Future<void> _openSample(SampleDrawing sample) => _perform(() async {
    final project = await samples.open(sample);
    await _open(project);
    await galleryThumbnail(project).evict();
    samples.opened[sample.id] = await store.refresh(project);
  }, reloadGallery: false);

  Future<void> _saveSample(SampleDrawing sample) => _perform(() async {
    final copy = await samples.saveCopy(sample);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved “${copy.name}” in Drawings.')),
    );
  });

  Future<void> _deleteSamples() => _perform(() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Samples?'),
        content: const Text('This removes the stack and permanently deletes its working files and edits. Copies saved in Drawings are safe.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    await samples.remove();
    stack = null;
  }, reloadGallery: false);

  final _index = GalleryIndex();

  List<String> _sorted(String? parent, Map<String, GalleryProject> byId) =>
      _index.arrange(layout.visibleIds(projects, parent), layout.view, byId,
          layout.stacks, layout.membership);

  Future<void> _sort() async {
    final view = await chooseGalleryView(context, layout.view);
    if (!mounted || view == null || view == layout.view) return;
    await _perform(() async {
      await _index.prepare(projects, view);
      layout.view = view;
      await layout.save();
      if (mounted && _gridScroll.hasClients) _gridScroll.jumpTo(0);
    }, reloadGallery: false);
  }

  String? stack;
  Timer? _backHover;
  String? _carried;

  Widget _stackExit(Widget button) => DragTarget<String>(
    onWillAcceptWithDetails: (d) {
      final parent = stack;
      if (parent == null || selecting || reordering || busy ||
          layout.membership[d.data] != parent) return false;
      _backHover?.cancel();
      _backHover = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || stack != parent || busy) return;
        _stopDragScroll();
        setState(() {
          _carried = d.data;
          stack = null;
        });
      });
      return true;
    },
    onLeave: (_) => _backHover?.cancel(),
    onAcceptWithDetails: (_) => _backHover?.cancel(),
    builder: (_, candidates, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: candidates.isEmpty ? Colors.transparent :
            Theme.of(context).colorScheme.primaryContainer,
      ),
      child: button,
    ),
  );

  void _cancelCarry(String source) {
    _backHover?.cancel();
    _stopDragScroll();
    if (_carried == source) {
      setState(() {
        stack = layout.membership[source];
        _carried = null;
      });
    }
  }

  Future<void> _placeCarried(String source, List<String> ids,
      ({String id, bool group, bool after})? target) async {
    _carried = null;
    final parent = layout.membership[source];
    if (target != null && target.group) {
      if (target.id == parent) {
        setState(() => stack = parent);
        return;
      }
      await _dropCard([...ids, source], ids.length, ids.indexOf(target.id), true, false);
      return;
    }
    await _perform(() async {
      layout.move(source, null);
      if (layout.view.sort == GallerySort.manual) {
        final index = target == null ? ids.length :
            ids.indexOf(target.id) + (target.after ? 1 : 0);
        layout.reorder([...ids, source], ids.length, index);
      }
      await layout.save();
    });
  }
  bool selecting = false;
  List<String>? _draftOrder;
  bool get reordering => _draftOrder != null;
  final _gridScroll = _GalleryScroll();
  late final _stackMotion = AnimationController.unbounded(vsync: this);

  bool _scrollStacks(ScrollUpdateNotification event) {
    final delta = event.scrollDelta ?? 0;
    if (event.depth != 0 ||
        delta == 0 ||
        MediaQuery.disableAnimationsOf(context))
      return false;
    final lag = (_stackMotion.value + delta * .42).clamp(-100.0, 100.0);
    _stackMotion.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 160, damping: 15),
        lag,
        0,
        _stackMotion.velocity,
        snapToEnd: true,
      ),
    );
    return false;
  }

  double? _previewSizeDraft;
  double _startSize = 0;
  ({int index, double fraction, double y})? _zoomAnchor;

  void _startZoom(GalleryMasonryDelegate grid, Offset focus) {
    _startSize = grid.previewSize;
    final scroll = _gridScroll.position;
    _zoomAnchor = scroll.pixels <= 0
        ? null : grid.anchorAt(focus, scroll.pixels);
  }

  void _scaleGrid(double ratio) {
    final size = (_startSize + math.log(math.max(.01, ratio)) * .55)
        .clamp(0.0, 1.0);
    if (_previewSizeDraft != size) setState(() => _previewSizeDraft = size);
  }

  Future<void> _endZoom(bool cancelled) async {
    final next = _previewSizeDraft;
    setState(() {
      if (!cancelled && next != null) {
        if (trash) {
          layout.trashPreviewSize = next;
        } else if (stack case final id?) {
          layout.stackPreviewSizes[id] = next;
        } else {
          layout.previewSize = next;
        }
      }
      _previewSizeDraft = null;
    });
    if (cancelled || next == null) return;
    try {
      await layout.save();
    } catch (e) {
      if (mounted) setState(() => error = _message(e));
    }
  }

  final inspectionCache = InspectionCache();
  EdgeDraggingAutoScroller? dragScroller;
  Offset? _dragPoint;
  ({String id, Offset origin})? _heldDrawing;
  ({int start, Set<String> before, bool add})? _sweep;
  final _dropHighlight = ValueNotifier<({String id, bool group, bool after})?>(null);
  void _stopDragScroll() {
    _sweep = null;
    dragScroller?.stopAutoScroll();
    dragScroller = null;
    _dragPoint = null;
    _dropHighlight.value = null;
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    _startupProgressTimer?.cancel();
    _saved.cancel();
    _lifecycle.dispose();
    _backHover?.cancel();
    widget.incomingProjects?.setMethodCallHandler(null);
    _stopDragScroll();
    FileDrops.remove(context);
    _entrance.dispose();
    _previous?.dispose();
    _stackMotion.dispose();
    _gridScroll.dispose();
    _dropHighlight.dispose();
    super.dispose();
  }

  final selected = <String>{};
  var projects = <GalleryProject>[];
  var busy = true, trash = false, initialized = false;
  ({int current, int total, String name})? copyProgress;
  bool recoveryFailed = false;
  String? error;
  Timer? _expiryTimer;
  Timer? _startupProgressTimer;
  late final AppLifecycleListener _lifecycle;
  late final StreamSubscription<void> _saved;

  // Returning from an editor already refreshes the list. Also handle saves
  // from another open surface and changes made while the app was suspended.
  Future<void> _refreshCovers([String? file]) async {
    if (!mounted || !initialized || busy || reordering ||
        ModalRoute.of(context)?.isCurrent == false) return;
    final before = projects;
    try {
      final List<GalleryProject> next;
      if (file == null) {
        next = await store.list(trash: trash);
      } else {
        final index = before.indexWhere((p) => p.sketchFile.path == file);
        if (index < 0) return;
        final updated = await store.refresh(before[index]);
        next = List.of(before)..[index] = updated;
      }
      if (!mounted || busy || reordering || !identical(before, projects)) return;
      setState(() => projects = next);
    } on FileSystemException catch (e) {
      // A project may have moved while its metadata was being read.
      debugPrint('Gallery refresh: $e');
    } on FormatException catch (e) {
      debugPrint('Gallery metadata: $e');
    }
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    if (!initialized || store.nextExpiry == null) return;
    final remaining = store.nextExpiry!.difference(DateTime.now());
    _expiryTimer = Timer(remaining, _expireTrash);
  }

  void _expireTrash() {
    if (!mounted || !initialized || busy || store.nextExpiry == null) return;
    if (store.nextExpiry!.isAfter(DateTime.now())) {
      _scheduleExpiry();
      return;
    }
    _perform(store.purgeExpired, reloadGallery: trash);
  }

  Future<void> _forgetRemoved() async {
    final ids = store.removedIds;
    if (ids.isEmpty) return;
    layout.order.removeWhere(ids.contains);
    layout.membership.removeWhere((id, _) => ids.contains(id));
    await layout.save();
    ids.clear();
  }

  @override
  void initState() {
    super.initState();
    // Avoid flashing the generic indicator during a quick startup. Native
    // drawing copies still show their named progress as soon as they start.
    _startupProgressTimer = Timer(const Duration(milliseconds: 250), () {
      _startupProgressTimer = null;
      if (busy) setState(() {});
    });
    _saved = SketchStore.saves.asyncMap(_refreshCovers).listen(null);
    _lifecycle = AppLifecycleListener(onResume: () {
      _expireTrash();
      _refreshCovers();
    });
    FileDrops.register(context, _receiveFiles);
    widget.incomingProjects?.setMethodCallHandler((call) async {
      if (call.method != 'available') return;
      _incoming = true;
      if (initialized && busy && mounted && ModalRoute.of(context)?.isCurrent == false) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Return to Drawings to import the project.')),
        );
      }
      _takeProject();
    });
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
      samples = SampleLibrary(store);
      try {
        await samples.load();
      } on FileSystemException catch (e) {
        debugPrint('Could not load Samples: $e');
      }
      layout = GalleryLayout(store.root);
      await layout.load();
      await _forgetRemoved();
      projects = await store.list();
      await _index.prepare(projects, layout.view);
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
      _startupProgressTimer?.cancel();
      _startupProgressTimer = null;
      _finishAction();
    }
  }

  // Check once at startup for a cold launch, then only on host notifications.
  bool _incoming = true;

  void _finishAction() {
    if (!mounted) return;
    setState(() => busy = false);
    _scheduleExpiry();
    _takeProject();
  }

  Future<void> _takeProject() async {
    final channel = widget.incomingProjects;
    if (channel == null || !initialized || busy || reordering || !_incoming) return;
    _incoming = false;
    setState(() => busy = true);
    final String? path;
    try {
      path = await channel.invokeMethod<String>('take');
    } catch (e) {
      error = _message(e);
      _finishAction();
      return;
    }
    if (path == null || !mounted) {
      if (path != null) await File(path).delete();
      _finishAction();
      return;
    }
    final file = File(path);
    busy = false;
    await _perform(() async {
      trash = selecting = false;
      selected.clear();
      stack = null;
      await _importPackageFile(file);
    });
  }

  String _message(Object error) {
    if (error is FormatException) return error.message;
    if (error is PlatformException) {
      return error.message ?? 'The device could not complete this operation.';
    }
    return 'Could not complete this operation. ${error is FileSystemException ? error.message : error}';
  }

  Future<void> _perform(
    Future<void> Function() action, {
    bool reloadGallery = true,
    bool? destinationTrash,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      recoveryFailed = false;
    });
    try {
      await action();
      await _forgetRemoved();
    } catch (e) {
      error = _message(e);
    } finally {
      if (reloadGallery || error != null) {
        try {
          // Keep the outgoing cards, controls and preview size together until
          // the destination is ready. A busy frame can paint during any await.
          final nextTrash = destinationTrash ?? trash;
          final nextProjects = await store.list(trash: nextTrash);
          await layout.drained;
          await layout.load();
          if (!nextTrash) await _index.prepare(nextProjects, layout.view);
          projects = nextProjects;
          trash = nextTrash;
        } catch (e) {
          error ??= _message(e);
        }
      }
      _finishAction();
    }
  }

  Future<void> _recordOpen(GalleryProject p) async {
    try {
      await File('${p.directory.path}/opened').writeAsString('');
    } on FileSystemException {
      // History is optional on a read-only or full volume.
    }
  }

  Future<void> _open(GalleryProject p) async {
    if (!mounted) return;
    final recorded = _recordOpen(p);
    await Navigator.of(context).push<void>(DrawingRoute(builder: (_) => widget.editor(p)));
    await recorded;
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
  final _gridKey = GlobalKey();
  late final _entrance = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 350),
  );
  ui.Image? _previous;
  Rect _cover = Rect.zero;

  void _openStack(String id, Rect box, double caption) {
    final grid = _gridKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (grid != null && grid.attached &&
        !MediaQuery.disableAnimationsOf(context)) {
      final at = box.topLeft;
      _cover = at & Size(box.size.width, box.size.height - caption);
      _previous = grid.toImageSync(pixelRatio: math.min(1.5, MediaQuery.devicePixelRatioOf(context)));
      _entrance.forward(from: 0).then((_) {
        _previous?.dispose();
        _previous = null;
        if (mounted) setState(() {});
      });
    }
    setState(() => stack = id);
  }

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
    final choice = await showNewDrawingDialog(
      context, store.root, fromImage: _createFromPhoto,
      fromVector: (drawing) async {
        final project = await store.create(drawing.name, initializeDrawing: (file) async {
          final size = Size(drawing.width.toDouble(), drawing.height.toDouble());
          final doc = Sketch(width: drawing.width, height: drawing.height)
            ..vectorFrames = [VectorFrame(size).svg()];
          await _saveNewSketch(file, doc);
        });
        await _openNew(project);
      },
    );
    if (choice == null) return;
    final project = await store.create(
      choice.name,
      initializeDrawing: (file) async {
        if (choice.layout case final direction?) {
          await PageBook.create(file.parent, choice.width, choice.height, direction);
        } else {
          await _saveNewSketch(file, Sketch(width: choice.width, height: choice.height));
        }
      },
    );
    await _openNew(project);
  });

  Future<void> _openNew(GalleryProject project, {bool open = true}) async {
    if (stack != null) {
      layout.move(project.id, stack);
      await layout.save();
    }
    if (open) await _open(project);
  }

  String _importTitle(String name, String fallback) {
    final title = name.trim();
    if (title.isEmpty) return fallback;
    return title.length <= 120 ? title : title.substring(0, 120);
  }

  Future<void> _receiveFiles(List<DroppedFile> files) async {
    if (!initialized || busy || trash || selecting || reordering || inSamples) {
      throw const FormatException('Return to Drawings to import files.');
    }
    await _perform(() async {
      int tips = 0;
      for (final item in files) {
        if (!mounted) return;
        switch (item.kind) {
          case DropKind.project:
            await _importPackageFile(item.file, dropped: true);
          case DropKind.brushes:
            tips += await item.install(await BrushPreferences.load(store.root));
          case DropKind.photo:
            await _savePhoto(await photoDrawingBytes(await item.photo(), item.name), item.name, open: false);
          case DropKind.clip:
            await _saveClip(await ImportedClip.read(item.file, item.name), item.name, open: false);
        }
      }
      if (mounted && tips > 0) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Imported $tips tips.')));
      }
    });
  }

  Future<void> _createFromPhoto() async {
    final picked = await choosePhoto();
    if (picked == null || !mounted) return;
    final sketch = await choosePhotoDrawing(context, picked);
    if (sketch != null && mounted) await _savePhoto(sketch, picked.name);
  }

  Future<void> _savePhoto(Sketch sketch, String name, {bool open = true}) async {
    final project = await store.create(
      _importTitle(name, 'Photo drawing'),
      initializeDrawing: (file) => _saveNewSketch(file, sketch),
    );
    await _openNew(project, open: open);
  }

  Future<void> _fromClip() => _perform(() async {
    final picked = await chooseClip(includePhotos: false);
    if (picked == null) return;
    final path = picked.path;
    if (path == null) throw const FormatException('Could not read the file.');
    await _saveClip(await ImportedClip.read(File(path), picked.name), picked.name);
  });

  Future<void> _saveClip(ImportedClip incoming, String name, {bool open = true}) async {
    final sketch = incoming.newDrawing();
    final project = await store.create(
      _importTitle(name, 'Media drawing'),
      initializeDrawing: (file) async {
        await incoming.copyInto(file.parent);
        sketch.videoDirectory = file.parent;
        await _saveNewSketch(file, sketch);
      },
    );
    await _openNew(project, open: open);
  }

  Future<void> _openSettings() => _perform(() async {
    final prefs = await BrushPreferences.load(store.root);
    if (!mounted) return;
    await showGestureSettings(context, prefs.gestures, prefs.tips, progressRoot: store.root);
    await prefs.save();
  });

  Future<GalleryProject> _copyNative(
    Directory dir, {
    bool staged = false,
    String? sourceId,
    bool migrating = false,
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
      DateTime? modified;
      final source = await importEditableNativeCopy(dir, onModified: (date) => modified = date);
      final title = _importTitle(source.name, 'Untitled drawing');
      Future<void> save(File file) async {
        await persistImportedMedia(source.sketch, file.parent);
        if (source.sketch.pendingVideoSources.isNotEmpty) {
          source.sketch.videoDirectory = file.parent;
        }
        if (migrating) await File('${file.parent.path}/migration-layout.pending').create();
        await _saveNewSketch(file, source.sketch);
        if (modified != null) await file.setLastModified(modified!);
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
        organizeLegacyDrawing(layout, copy.id, drawing, order.stacks);
        await layout.save();
      }
    }
    await _open(copy);
    projects = await store.list();
    await _index.prepare(projects, layout.view);
  }

  Future<void> _importPackage() => _perform(() => _importPackageFile(null));

  Future<void> _importPackageFile(File? incoming, {bool dropped = false}) async {
    final copied =
        <({GalleryProject project, String? stackId, String? stackName})>[];
    try {
      DateTime? modified;
      await chooseNativePackage((item, name, sketch, stackName) async {
        final project = await store.create(
          _importTitle(name, 'Untitled drawing'),
          initializeDrawing: (file) async {
            await persistImportedMedia(sketch, file.parent);
            if (sketch.pendingVideoSources.isNotEmpty) {
              sketch.videoDirectory = file.parent;
            }
            await _saveNewSketch(file, sketch);
            if (modified != null) await file.setLastModified(modified!);
          },
        );
        copied.add((
          project: project,
          stackId: item.stackId,
          stackName: stackName,
        ));
      }, incoming: incoming, temporary: !dropped, onModified: (date) => modified = date, visitBook: (source, name) async {
        final project = await store.create(name, initializeDrawing: (file) async {
          final book = await PageBook.open(source);
          await book.copyPublishedTo(file.parent,validate:true);
        });
        copied.add((project:project,stackId:null,stackName:null));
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
      if (dropped && sourceId == null) layout.move(item.project.id, stack);
      layout.order.add(item.project.id);
    }
    await layout.save();
    if (!dropped && copied.length == 1) await _open(copied.single.project);
    if (copied.length > 1 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${copied.length} drawings.')),
      );
    }
  }

  Future<void> _recoverDrawings() => _perform(() async {
    try {
      await _recoverNativeCopies();
    } catch (_) {
      recoveryFailed = true;
      rethrow;
    }
  });

  // Scan only on an explicit request. Existing and discarded copies are
  // identified per drawing, so a failed batch can be resumed safely.
  Future<void> _recoverNativeCopies() async {
    final legacy = LegacyGallery(support);
    final library = await legacy.list();
    final copied = await store.copiedNativeIds();
    final batch = <({String id, String name, String? stackId})>[];
    for (final drawing in library.drawings) {
      final id = store.nativeCopyId(drawing.id);
      if (!copied.contains(drawing.id) ||
          await File('${store.root.path}/projects/$id/migration-layout.pending').exists()) {
        batch.add(drawing);
      }
    }
    String? failure;
    try {
      for (final (index, drawing) in batch.indexed) {
        if (!mounted) return;
        setState(() => copyProgress = (current: index + 1, total: batch.length, name: drawing.name));
        try {
          var project = await store.nativeCopy(drawing.id);
          if (project == null) {
            final source = await legacy.open(drawing.id);
            project = await _copyNative(source.directory, staged: source.staged,
                sourceId: drawing.id, migrating: true);
          }
          organizeLegacyDrawing(layout, project.id, drawing, library.stacks);
          await layout.save();
          await File('${project.directory.path}/migration-layout.pending').delete();
        } catch (e) {
          failure ??= 'Could not recover ${drawing.name}. ${_message(e)}';
        }
      }
      if (failure != null) throw FormatException(failure);
      if (!mounted) return;
      final count = batch.length;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(count == 0
            ? 'No older drawings to recover.'
            : 'Recovered $count ${count == 1 ? 'drawing' : 'drawings'}.'),
      ));
    } finally {
      if (mounted) setState(() => copyProgress = null);
    }
  }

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
            leading: const TipIcon(Icons.create_new_folder_outlined),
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
    final route = MaterialPageRoute<void>(
      builder: (_) => StationaryViewport(
        child: PrivateDrawings(
          store: store,
          editor: widget.editor,
          cardWidth: layout.cardWidth,
          previewSize: layout.previewSize,
        ),
      ),
    );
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
          content: Text('Moved to vault. Pull down from the top of Drawings and hold to open it.'),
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

  Future<void> _toggleTrash() => _perform(() async {
    if (!trash) await store.purgeExpired();
  }, destinationTrash: !trash);

  Future<void> _emptyTrash() => _perform(() async {
    final count = projects.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Empty Trash?'),
        content: Text('Permanently delete $count ${count == 1 ? 'drawing' : 'drawings'}? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Empty Trash'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await store.emptyTrash();
      if (mounted) ScaffoldMessenger.of(context).clearSnackBars();
    }
  });

  String? _selectionAt(Offset global) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, global, View.of(context).viewId);
    for (final entry in hit.path.whereType<BoxHitTestEntry>()) {
      if (entry.target case final RenderMetaData box) {
        if (box.metaData case final _GalleryCardId key) return key.value;
      }
    }
    return null;
  }

  Widget _sweepSelection(List<String> ids, Widget child) {
    if (!selecting || busy) return Listener(child: GestureDetector(child: child));
    Iterable<String> members(String id) => layout.stacks.containsKey(id)
        ? layout.visibleIds(projects, id) : [id];

    void extend() {
      final sweep = _sweep, point = _dragPoint;
      if (!mounted || !selecting || sweep == null || point == null) return;
      final end = ids.indexOf(_selectionAt(point) ?? '');
      if (end >= 0) {
        final range = ids.getRange(math.min(sweep.start, end),
            math.max(sweep.start, end) + 1).expand(members);
        final next = Set.of(sweep.before);
        if (sweep.add) {
          next.addAll(range);
        } else {
          next.removeAll(range);
        }
        if (next.length != selected.length || !next.containsAll(selected)) {
          setState(() => selected..clear()..addAll(next));
        }
      }
      dragScroller?.startAutoScrollIfNecessary(
        Rect.fromCenter(center: point, width: 1, height: 96),
      );
    }

    void cancelSweep() {
      final sweep = _sweep;
      if (sweep != null && mounted && selecting) {
        setState(() => selected..clear()..addAll(sweep.before));
      }
      _stopDragScroll();
    }

    return Listener(onPointerCancel: (_) => cancelSweep(), child: GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: (details) {
        final id = _selectionAt(details.globalPosition);
        if (id == null) return;
        _stopDragScroll();
        _sweep = (start: ids.indexOf(id), before: Set.of(selected),
            add: !members(id).every(selected.contains));
        dragScroller = EdgeDraggingAutoScroller(
          _gridScroll.position.context as ScrollableState,
          velocityScalar: 9, onScrollViewScrolled: extend,
        );
        _dragPoint = details.globalPosition;
        extend();
      },
      onHorizontalDragUpdate: (details) {
        _dragPoint = details.globalPosition;
        extend();
      },
      onHorizontalDragEnd: (_) => _stopDragScroll(),
      onHorizontalDragCancel: cancelSweep,
      child: child,
    ));
  }

  void _selectDrawings([String? initial]) => setState(() {
    if (initial != null) selected.add(initial);
    selecting = true;
    _draftOrder = null;
  });

  void _toggleReorder() => setState(() {
    _draftOrder = _sorted(stack, {for (final p in projects) p.id: p});
  });

  void _moveDraft(int from, int to, bool after) => setState(() {
    final ids = _draftOrder!;
    final destination = (to + (after ? 1 : 0) - (from < to ? 1 : 0))
        .clamp(0, ids.length - 1);
    ids.insert(destination, ids.removeAt(from));
  });

  Future<void> _saveOrder() => _perform(() async {
    final order = _draftOrder!;
    final moved = order.toSet();
    layout.view = (sort: GallerySort.manual, descending: false, grouped: layout.view.grouped);
    layout.order
      ..removeWhere(moved.contains)
      ..addAll(order);
    await layout.save();
    _draftOrder = null;
  }, reloadGallery: false);

  void _back() {
    if (reordering) {
      setState(() => _draftOrder = null);
      _takeProject();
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
    final edges = DisplayEdges.from(MediaQuery.of(context));
    // The title and action icons are vertically centered in the app bar.
    final left = DisplayEdges.clearance(edges.radii.topLeft.x, edges.safe.top + 10);
    final right = DisplayEdges.clearance(edges.radii.topRight.x, edges.safe.top + 4, curve: 24);
    final selectionTitle = '${selected.length} selected';
    final titleGap = math.max(4.0, left - edges.safe.left);
    final rightInset = math.max(right, edges.safe.right);
    // Keep room for Back, four full touch targets and the scaled title.
    final inlineSelection = selecting &&
        width - edges.safe.left - rightInset - 2 * titleGap -
            kToolbarHeight - 4 * kMinInteractiveDimension >=
        TextPainter.computeWidth(
          text: TextSpan(
            text: selectionTitle,
            style: Theme.of(context).appBarTheme.titleTextStyle ??
                Theme.of(context).textTheme.titleLarge,
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        );
    final compactHeader =
        width < 410 || MediaQuery.textScalerOf(context).scale(14) > 20;
    final byId = {for (final p in projects) p.id: p};
    final ids = !initialized
        ? <String>[]
        : trash
        ? byId.keys.toList()
        : inSamples
        ? samples.entries.keys.toList()
        : _draftOrder ?? _sorted(stack, byId);
    final visibleDrawings = stack == null ? byId.keys : ids;
    final allSelected =
        visibleDrawings.isNotEmpty && visibleDrawings.every(selected.contains);
    return PopScope<void>(
      canPop:
          !selecting && !reordering && !trash && stack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: titleGap,
          actionsPadding: right > edges.safe.right
              ? EdgeInsets.only(right: right - edges.safe.right) : null,
          title: Text(
            selecting
                ? selectionTitle
                : reordering
                ? 'Drag to reorder'
                : trash
                ? 'Trash'
                : inSamples
                ? 'Samples'
                : stack != null
                ? layout.stacks[stack] ?? 'Drawings'
                : 'Drawings',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          automaticallyImplyLeading: false,
          leading: selecting || reordering || trash || stack != null
              ? _stackExit(IconButton(
                  tooltip: selecting
                      ? 'Cancel selection'
                      : reordering
                      ? 'Cancel arranging'
                      : 'Back to drawings',
                  onPressed: busy ? null : _back,
                  icon: TipIcon(reordering ? Icons.close : Icons.arrow_back),
                ))
              : null,
          actions: [
            if (inSamples)
              IconButton(
                tooltip: 'Delete Samples',
                onPressed: busy ? null : _deleteSamples,
                icon: const TipIcon(Icons.delete_outline),
              ),
            if (initialized && trash)
              TextButton(
                onPressed: busy || projects.isEmpty ? null : _emptyTrash,
                child: const Text('Empty Trash'),
              ),
            if (reordering)
              IconButton(
                tooltip: 'Save order',
                onPressed: busy ? null : _saveOrder,
                icon: const TipIcon(Icons.check),
              ),
            if (initialized && !trash && !selecting && !reordering && !inSamples)
              compactHeader
                  ? IconButton.filled(
                      onPressed: busy ? null : _new,
                      tooltip: 'New drawing',
                      icon: const TipIcon(Icons.add),
                    )
                  : FilledButton.icon(
                      onPressed: busy ? null : _new,
                      icon: const TipIcon(Icons.add),
                      label: const Text('New drawing'),
                    ),
            if (initialized && !trash && !selecting && !reordering && !inSamples)
              PopupMenuButton<String>(
                tooltip: 'Import',
                icon: const TipIcon(Icons.move_to_inbox_outlined),
                enabled: !busy,
                onSelected: (choice) {
                  switch (choice) {
                    case 'photo':
                      _perform(_createFromPhoto);
                    case 'clip':
                      _fromClip();
                    case 'package':
                      _importPackage();
                    case 'recover':
                      _recoverDrawings();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'photo',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: TipIcon(Icons.photo_outlined),
                      title: Text('Photo'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'clip',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: TipIcon(Icons.movie_outlined),
                      title: Text('GIF or video'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'package',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: TipIcon(Icons.folder_open_outlined),
                      title: Text('TipStroke project'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'recover',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: TipIcon(Icons.restore),
                      title: Text('Recover older drawings'),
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
                icon: const TipIcon(Icons.settings_outlined),
                onPressed: busy ? null : _openSettings,
              ),
            if (selecting) ...[
              IconButton(
                tooltip: allSelected
                    ? 'Clear visible selection'
                    : 'Select visible drawings',
                icon: const TipIcon(Icons.select_all),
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
                icon: const TipIcon(Icons.ios_share),
                onPressed: busy || selected.isEmpty
                    ? null
                    : () => exportGallerySelection(
                        context,
                        projects.where((p) => selected.contains(p.id)).toList(),
                        layout: layout,
                      ),
              ),
              if (inlineSelection) ...[
                IconButton(
                  tooltip: 'Duplicate selected drawings',
                  icon: const StudioIcon(StudioGlyph.duplicate),
                  onPressed: busy || selected.isEmpty
                      ? null : () => _changeSelection(duplicate: true),
                ),
                IconButton(
                  tooltip: 'Move selected drawings to Trash',
                  icon: const TipIcon(Icons.delete_outline),
                  onPressed: busy || selected.isEmpty
                      ? null : () => _changeSelection(duplicate: false),
                ),
              ] else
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
            if (initialized && !trash && !selecting && !reordering && !inSamples)
              PopupMenuButton<String>(
                tooltip: 'Gallery options',
                enabled: !busy,
                onSelected: (s) {
                  if ((s == 'rename' || s == 'unstack') && stack != null) {
                    _stackAction(stack!, s);
                  } else if (s == 'select') {
                    _selectDrawings();
                  } else if (s == 'icons') {
                    widget.openIcons?.call(context);
                  } else if (s == 'restoreSamples') {
                    _perform(samples.restore, reloadGallery: false);
                  } else if (s == 'review') {
                    _perform(() => showYearReview(context, store, projects), reloadGallery: false);
                  } else if (s == 'sort') {
                    _sort();
                  } else if (s == 'reorder') {
                    _toggleReorder();
                  } else if (s == 'settings') {
                    _openSettings();
                  } else if (s == 'trash') {
                    _toggleTrash();
                  }
                },
                itemBuilder: (_) => [
                  if (stack != null) ...[
                    const PopupMenuItem(value: 'rename', child: Text('Rename stack')),
                    const PopupMenuItem(value: 'unstack', child: Text('Unstack')),
                  ],
                  const PopupMenuItem(value: 'sort', child: Text('Sort and group')),
                  PopupMenuItem(
                    value: 'reorder',
                    child: const Text('Reorder'),
                  ),
                  const PopupMenuItem(
                    value: 'select',
                    child: Text('Select drawings'),
                  ),
                  if (widget.openIcons != null)
                    const PopupMenuItem(value: 'icons', child: Text('Icon legend')),
                  if (stack == null && !samples.visible)
                    const PopupMenuItem(value: 'restoreSamples', child: Text('Restore Samples')),
                  if (stack == null)
                    const PopupMenuItem(value: 'review', child: Text('Year in review')),
                  const PopupMenuItem(value: 'trash', child: Text('Trash')),
                  if (stack != null)
                    const PopupMenuItem(value: 'settings', child: Text('Settings')),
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
                ),
              ] else if (busy &&
                  _startupProgressTimer == null &&
                  (ModalRoute.isCurrentOf(context) ?? true))
                const LinearProgressIndicator(),
              if (error != null)
                MaterialBanner(
                  content: Text(error!),
                  actions: [
                    TextButton(
                      onPressed: busy
                          ? null
                          : recoveryFailed
                          ? _recoverDrawings
                          : initialized
                          ? () => setState(() => error = null)
                          : _initialize,
                      child: Text(initialized && !recoveryFailed ? 'Dismiss' : 'Retry'),
                    ),
                  ],
                ),
              if (inSamples)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text('Samples can change with app updates. Choose Save a copy from a drawing’s menu to keep it and your edits.'),
                ),
              if (trash && projects.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text('Drawings are permanently deleted after 30 days.',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              Expanded(
                child: ids.isEmpty && !showSamples
                    ? Center(
                        child: busy || !initialized ? const SizedBox.shrink()
                          : trash ? const Text('Trash is empty')
                          : const Text('No drawings yet'),
                      )
                    : _grid(ids, byId, edges),
              ),
            ],
          ),
        )),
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
