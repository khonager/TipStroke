import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'sketch.dart';
import 'video_panel.dart';
import 'video_renderer.dart';
import 'artwork_export.dart';
import 'color_tools.dart';
import 'drawing_palette.dart';
import 'fill_feedback.dart';
import 'sketch_store.dart';
import 'timeline_panel.dart';
import 'stroke_filter.dart';
import 'brush_library_panel.dart';
import 'brush_shelf.dart';
import 'gesture_options.dart';
import 'gesture_panel.dart';
import 'brush_catalog.dart';
import 'brush_preferences.dart';
import 'tip_controls.dart';
import 'document_settings.dart';
import 'selection_geometry.dart';
import 'selection_panel.dart';
import 'gallery_page.dart';
import 'gallery_thumbnail.dart';
import 'progress_recording.dart';
import 'progress_replay.dart';
import 'motion_export.dart';

void main() => runApp(const InkLab());

class InkLab extends StatelessWidget {
  const InkLab({super.key});
  @override
  Widget build(BuildContext context) {
    final gallery = GalleryPage(
      initialRoute: WidgetsBinding.instance.platformDispatcher.defaultRouteName,
      editor: (project) => DrawingPage(
        sketchFile: project.sketchFile,
        title: project.name,
        brushDirectory: project.directory.parent.parent,
      ),
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TipStroke',
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xffa5c3b2),
        useMaterial3: true,
      ),
      // Both mobile hosts can launch the editor with a native-copy route.
      // Give that request to the one gallery instead of expanding URL segments.
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/'),
          builder: (_) => gallery,
        ),
      ],
      routes: {'/': (_) => gallery},
    );
  }
}

const _labels = ['Pencil', 'Pen', 'Eraser', 'Smudge', 'Select'];
const _icons = [
  Icons.edit_outlined,
  Icons.draw_outlined,
  Icons.auto_fix_normal_outlined,
  Icons.blur_on,
  Icons.select_all,
];

const _nibs = {
  InkNib.direct: 'Direct round',
  InkNib.stabilized: 'Stabilized round',
  InkNib.pressure: 'Pressure pen',
  InkNib.chisel: 'Chisel',
  InkNib.tiltShading: 'Tilt shader',
};

class DrawingPage extends StatefulWidget {
  const DrawingPage({
    super.key,
    this.sketchFile,
    this.brushDirectory,
    this.title = 'Flutter drawing lab',
  });
  final File? sketchFile;
  final Directory? brushDirectory;
  final String title;
  @override
  State<DrawingPage> createState() => _DrawingPageState();
}

class _DrawingPageState extends State<DrawingPage> {
  final doc = Sketch()
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..color = 0xff25232b;
  final tiltDegrees = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _paletteTimer?.cancel();
    _clearFillHover();
    _pendingFill?.cancel();
    tiltDegrees.dispose();
    super.dispose();
  }

  bool? timelinePreference;
  bool get timelineVisible => timelinePreference ?? doc.hasAnimationTimeline;
  bool animationPlaying = false;
  Future<void> preferenceWrite = Future.value();
  final surface = GlobalKey<_PaperState>();
  BrushPreferences? brushPrefs;
  bool finger = true, freehand = false;
  final initialGestures = GestureOptions();
  void _shortcut(PenShortcut action, Offset point) {
    switch (action) {
      case PenShortcut.none:
        return;
      case PenShortcut.eraser:
        _select(
          doc.tool == DrawingTool.eraser ? DrawingTool.pen : DrawingTool.eraser,
        );
      case PenShortcut.undo:
        if (doc.canUndo) {
          doc.undo();
          _changed();
        }
      case PenShortcut.redo:
        if (doc.canRedo) {
          doc.redo();
          _changed();
        }
      case PenShortcut.pick:
        if (point.dx >= 0 &&
            point.dy >= 0 &&
            point.dx < doc.width &&
            point.dy < doc.height)
          setState(
            () => doc.color = doc.compositePixel(
              point.dx.floor(),
              point.dy.floor(),
              originalImageColors: colors.originalImageColors,
            ),
          );
    }
  }

  Future<void> _readBrushPreferences() async {
    try {
      final support =
          widget.brushDirectory ??
          widget.sketchFile?.parent ??
          Directory(
            '${(await getApplicationSupportDirectory()).path}/flutter-ink-lab',
          );
      final result = await BrushPreferences.load(support);
      if (mounted)
        setState(() {
          brushPrefs = result;
          doc.tips = result.tips;
          doc.size = doc.preferredSize;
          finger = result.finger;
          doc.smudgeStrength = result.gestures.smudge;
        });
    } catch (e) {
      if (mounted) setState(() => error = 'Brush library could not be opened.');
    }
  }

  Future<void> _saveBrushPreferences() async {
    try {
      await brushPrefs?.save();
    } catch (e) {
      if (mounted) setState(() => error = 'Brush settings could not be saved.');
    }
  }

  Future<void> _pickLibraryBrush() async {
    final prefs = brushPrefs;
    if (prefs == null) return;
    surface.currentState?.abort();
    final chosen = await showModalBottomSheet<LibraryBrush>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => BrushShelf(library: prefs, active: doc.libraryBrush),
    );
    if (!mounted || chosen == null) return;
    setState(() {
      doc.libraryBrush = chosen;
      doc.size = chosen.size;
    });
  }

  Future<void> _tuneBrush() async {
    final brush = doc.activeBrush;
    if (brush == null || brushPrefs == null) return;
    surface.currentState?.abort();
    await tuneLibraryBrush(
      context,
      brush,
      finger,
      (v) => brushPrefs!.finger = finger = v,
      () {
        setState(() => doc.size = brush.size);
      },
    );
    await _saveBrushPreferences();
  }

  SketchStore? store;
  ProgressRecording? recording;
  String? recordingError;
  Future<void>? writing;
  bool ready = false, pendingSave = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
    _readBrushPreferences();
    colors
        .load(widget.brushDirectory ?? widget.sketchFile?.parent)
        .then((_) {
          if (!mounted) return;
          setState(() {});
          if (ready) _queueDrawingPalette();
        })
        .catchError((Object e) => debugPrint('Opening palette failed: $e'));
  }

  Future<void> _load() async {
    try {
      final file =
          widget.sketchFile ??
          File(
            '${(await getApplicationSupportDirectory()).path}/flutter-ink-lab/sketch.bin',
          );
      doc.videoDirectory = file.parent;
      final opened = SketchStore(file);
      await opened.open(doc);
      store = opened;
      final preference = File('${file.path}.timeline-visible');
      try {
        if (await preference.exists()) {
          timelinePreference = bool.tryParse(
            (await preference.readAsString()).trim(),
          );
        }
      } on FileSystemException catch (e) {
        debugPrint('Reading timeline preference failed: $e');
      }
      doc.setOnionPreview(timelineVisible);
      try {
        final history = ProgressRecording(Directory('${file.path}.progress'));
        await history.open(doc);
        recording = history;
      } catch (e) {
        recordingError = 'Drawing progress could not be opened. $e';
      }
    } catch (failure, stack) {
      debugPrint('Opening sketch failed: $failure\n$stack');
      error = 'Saved sketch could not be opened.';
    }
    if (mounted) {
      setState(() => ready = true);
      _queueDrawingPalette();
    }
  }

  void _save() {
    pendingSave = true;
    _flushPending()
        .ignore(); // The editor displays the error and retains unsaved work for retry.
  }

  Future<void> _flushPending() async {
    if (writing != null) return writing!;
    if (!pendingSave) return;
    final opened = store;
    if (opened == null)
      throw StateError('The saved sketch could not be opened.');
    final future = _flush(opened);
    writing = future;
    try {
      await future;
    } finally {
      writing = null;
    }
  }

  Future<void> _flush(SketchStore opened) async {
    try {
      while (pendingSave) {
        pendingSave = false;
        await opened.save(doc);
      }
      if (mounted && error != null) setState(() => error = null);
    } catch (failure, stack) {
      pendingSave = true;
      debugPrint('Saving sketch failed: $failure\n$stack');
      if (mounted) setState(() => error = 'Sketch could not be saved.');
      rethrow;
    }
  }

  final colors = ArtistColors();
  List<int> _drawingColors = [];
  Timer? _paletteTimer;

  List<int> _sampleDrawingPalette(int count) {
    return _drawingColors = drawingPalette(
      doc,
      count,
      originalImageColors: colors.originalImageColors,
    );
  }

  void _queueDrawingPalette() {
    _paletteTimer?.cancel();
    _paletteTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _sampleDrawingPalette(colors.drawingCount));
    });
  }

  Future<void> _openColors() async {
    _paletteTimer?.cancel();
    final picked = await chooseArtistColor(
      context,
      doc.color,
      colors,
      drawn: _sampleDrawingPalette(colors.drawingCount),
      sampleDrawing: _sampleDrawingPalette,
    );
    if (mounted)
      setState(() {
        if (picked != null) doc.color = picked;
      });
  }

  String? colorAction;
  int tolerance = 0;
  bool filling = false;

  Timer? _hoverTimer;
  PreparedFill? _hoverFill, _pendingFill;
  Offset? _hoverPosition;
  bool _hoverAttempted = false;

  void _clearFillHover({bool resetAttempt = true}) {
    _hoverTimer?.cancel();
    _hoverFill?.cancel();
    _hoverFill = null;
    _hoverPosition = null;
    if (resetAttempt) _hoverAttempted = false;
  }

  Offset? _dropPoint(Offset global) {
    final canvas = surface.currentState,
        box = surface.currentContext?.findRenderObject();
    if (canvas == null ||
        box is! RenderBox ||
        filling ||
        animationPlaying ||
        canvas.active != null)
      return null;
    final point = canvas.logical(box.globalToLocal(global));
    return point.dx >= 0 &&
            point.dy >= 0 &&
            point.dx < doc.width &&
            point.dy < doc.height
        ? point
        : null;
  }

  void _hoverColor(DragTargetDetails<int> drop) {
    final point = _dropPoint(drop.offset);
    if (point == null) {
      _clearFillHover(resetAttempt: false);
      return;
    }
    if (_hoverPosition != null &&
        (drop.offset - _hoverPosition!).distance <= 12)
      return;
    _clearFillHover(resetAttempt: false);
    if (_hoverAttempted) return;
    _hoverPosition = drop.offset;
    _hoverTimer = Timer(const Duration(milliseconds: 125), () {
      if (!mounted || _dropPoint(drop.offset) != point) return;
      _hoverAttempted = true;
      _hoverFill = doc.prepareFill(
        point.dx.floor(),
        point.dy.floor(),
        drop.data,
        tolerance: tolerance,
      );
      _hoverFill?.warm();
    });
  }

  void _dropColor(DragTargetDetails<int> drop) {
    final point = _dropPoint(drop.offset);
    final prepared = _hoverFill;
    if (point != null &&
        _hoverPosition != null &&
        (drop.offset - _hoverPosition!).distance <= 14) {
      _hoverFill = null;
    }
    _clearFillHover();
    if (point == null) return;
    doc.color = drop.data;
    colorAction = 'fill';
    applyColorAction(
      point,
      prepared: prepared?.cancelled == false ? prepared : null,
    );
  }

  Future<void> applyColorAction(Offset point, {PreparedFill? prepared}) async {
    final action = colorAction;
    if (action == null || filling) return;
    final x = point.dx.floor(), y = point.dy.floor();
    setState(() => colorAction = null);
    if (action == 'pick') {
      setState(
        () => doc.color = doc.compositePixel(
          x,
          y,
          originalImageColors: colors.originalImageColors,
        ),
      );
    } else {
      final canvas = surface.currentState;
      canvas?.fillFeedback.begin(
        doc,
        point,
        doc.color,
        canvas.images,
        canvas.versions,
      );
      var changed = false;
      setState(() => filling = true);
      try {
        changed = await doc.fillAt(
          x,
          y,
          tolerance: tolerance,
          prepared: prepared,
          onPreparing: (plan) => _pendingFill = plan,
        );
        if (changed) {
          colors.record(doc.color);
          _changed();
        }
      } finally {
        _pendingFill = null;
        if (mounted) {
          if (canvas?.mounted == true)
            canvas!.fillFeedback.finish(
              doc,
              changed,
              (brushPrefs?.gestures ?? initialGestures).fillAnimationMs,
            );
          setState(() => filling = false);
        }
      }
    }
  }

  Future<void> _toggleTimeline() async {
    surface.currentState?.abort();
    final visible = !timelineVisible;
    if (doc.stopLiveRecording()) _changed();
    setState(() {
      timelinePreference = visible;
      animationPlaying = false;
      doc.setOnionPreview(visible);
    });
    final sketch = store?.file;
    if (sketch == null) return;
    preferenceWrite = preferenceWrite
        .then((_) async {
          final file = File('${sketch.path}.timeline-visible');
          final temp = File('${file.path}.tmp');
          await file.parent.create(recursive: true);
          await temp.writeAsString(visible.toString(), flush: true);
          await temp.rename(file.path);
        })
        .catchError((Object error) {
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not save the timeline preference.'),
              ),
            );
        });
    await preferenceWrite;
  }

  Future<void> _openVideoPanel() async {
    final dir = doc.videoDirectory;
    if (dir != null)
      await showVideoPanel(context, doc, dir, _changed, () => setState(() {}));
  }

  void _changed() {
    doc.setOnionPreview(timelineVisible && !animationPlaying);
    _queueDrawingPalette();
    recording?.capture(doc);
    if (mounted) setState(() {});
    _save();
  }

  void _select(DrawingTool value) {
    surface.currentState?.abort();
    setState(() {
      doc.tool = value;
      doc.size = doc.preferredSize;
    });
  }

  bool exiting = false;
  Future<void> _exitEditor() async {
    if (doc.stopLiveRecording()) _changed();
    if (exiting || filling) return;
    exiting = true;
    try {
      await _flushPending();
      await preferenceWrite;
      await recording?.drained;
      final project = widget.sketchFile;
      if (ready && store != null && project != null) {
        try {
          await saveGalleryThumbnail(doc, project);
        } catch (error) {
          debugPrint('Saving gallery thumbnail failed: $error');
        }
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save before closing. Try again to keep your changes.',
            ),
          ),
        );
    } finally {
      exiting = false;
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear the active layer?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && doc.clear()) _changed();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final tablet = screen.shortestSide >= 600;
    final wide = tablet || screen.width > screen.height * 1.35;
    final tools = Wrap(
      alignment: WrapAlignment.center,
      spacing: 4,
      runSpacing: 2,
      children: [
        for (final tool in DrawingTool.values)
          Semantics(
            selected: doc.tool == tool,
            button: true,
            child: TextButton(
              onPressed: () => _select(tool),
              style: TextButton.styleFrom(
                foregroundColor: doc.tool == tool
                    ? const Color(0xffd9f5e7)
                    : const Color(0xffc1c2c2),
                backgroundColor: doc.tool == tool
                    ? const Color(0xff394a43)
                    : Colors.transparent,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                minimumSize: const Size(52, 44),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_icons[tool.index], size: 20),
                  Text(
                    _labels[tool.index],
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    final nibPicker = PopupMenuButton<InkNib>(
      tooltip: 'Pen brushes',
      initialValue: doc.libraryBrush == null ? doc.nib : null,
      onSelected: (nib) {
        surface.currentState?.abort();
        setState(() {
          doc.libraryBrush = null;
          doc.nib = nib;
          doc.size = doc.preferredSize;
        });
      },
      itemBuilder: (_) => [
        for (final entry in _nibs.entries)
          CheckedPopupMenuItem(
            value: entry.key,
            checked: doc.libraryBrush == null && entry.key == doc.nib,
            child: Text(entry.value),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text(doc.activeBrush?.name ?? _nibs[doc.nib]!)),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
    final nibControls = Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      children: [
        nibPicker,
        IconButton(
          tooltip: 'Brush library',
          icon: const Icon(Icons.brush_outlined),
          onPressed: brushPrefs == null ? null : _pickLibraryBrush,
        ),
        if (doc.activeBrush != null)
          IconButton(
            tooltip: 'Brush settings',
            icon: const Icon(Icons.tune),
            onPressed: _tuneBrush,
          ),
        if (doc.activeBrush?.pencil == true ||
            (doc.libraryBrush == null && doc.nib == InkNib.tiltShading))
          ValueListenableBuilder<int?>(
            valueListenable: tiltDegrees,
            builder: (_, angle, _) => Tooltip(
              message: 'Last pen contact. 0° is upright, 90° is flat.',
              child: Text(
                angle == null
                    ? 'Touch pen to measure tilt'
                    : 'Pen tilt ${angle}°',
              ),
            ),
          ),
      ],
    );
    final inkControls = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: wide ? 150 : MediaQuery.sizeOf(context).width * .48,
      ),
      child: QuickColorShelf(
        colors: colors,
        drawn: _drawingColors,
        selected: doc.color,
        openPicker: _openColors,
        onDropEnded: _clearFillHover,
        onSourceChanged: () => setState(colors.switchSource),
        onSelected: (ink) => setState(() => doc.color = ink),
      ),
    );
    final tipControls = TipControls(
      doc: doc,
      vertical: tablet,
      onChanged: () => setState(() {}),
      onFinished: _saveBrushPreferences,
    );
    final paintSettings = Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (!wide) Flexible(child: inkControls),
        if (!tablet && doc.tool != DrawingTool.select)
          Flexible(child: tipControls),
      ],
    );
    final selectionControls = Wrap(
      alignment: WrapAlignment.center,
      children: [
        PopupMenuButton<bool>(
          tooltip: 'Selection shape',
          initialValue: freehand,
          onSelected: (value) {
            surface.currentState?.abort();
            setState(() => freehand = value);
          },
          itemBuilder: (_) => [
            for (final mode in [false, true])
              CheckedPopupMenuItem(
                value: mode,
                checked: mode == freehand,
                child: Text(mode ? 'Freehand' : 'Rectangle'),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(freehand ? 'Freehand ▾' : 'Rectangle ▾'),
          ),
        ),
        IconButton(
          tooltip: 'Transform selection',
          onPressed: doc.canTransformSelection()
              ? () async {
                  if (await editSelectionTransform(context, doc, () {
                        if (mounted) setState(() {});
                      }) &&
                      mounted)
                    _changed();
                }
              : null,
          icon: const Icon(Icons.transform),
        ),
        IconButton(
          tooltip: 'Deselect',
          onPressed: doc.region == null
              ? null
              : () => setState(() => doc.selection = null),
          icon: const Icon(Icons.deselect),
        ),
      ],
    );
    final panel = Material(
      color: const Color(0xff26292a),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: wide
            ? SingleChildScrollView(
                child: Column(
                  children: [
                    tools,
                    if (doc.tool == DrawingTool.pen) nibControls,
                    const Divider(),
                    inkControls,
                    paintSettings,
                    if (doc.tool == DrawingTool.select) selectionControls,
                  ],
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  tools,
                  if (doc.tool == DrawingTool.pen) nibControls,
                  if (doc.tool != DrawingTool.select)
                    paintSettings
                  else
                    selectionControls,
                ],
              ),
      ),
    );
    final drawingSurface = ready
        ? _Paper(
            key: surface,
            doc: doc,
            onOrientationChanged: _save,
            onChanged: () {
              if (doc.tool == DrawingTool.pen || doc.tool == DrawingTool.pencil)
                colors.record(doc.color);
              _changed();
            },
            onColorPoint: colorAction == null ? null : applyColorAction,
            tiltDegrees: tiltDegrees,
            gestures: brushPrefs?.gestures ?? initialGestures,
            onShortcut: _shortcut,
            freehand: freehand,
            onSelection: () => setState(() {}),
          )
        : const Center(child: CircularProgressIndicator());
    final paper = DragTarget<int>(
      onMove: _hoverColor,
      onLeave: (_) => _clearFillHover(resetAttempt: false),
      onAcceptWithDetails: _dropColor,
      builder: (_, _, _) => !tablet || doc.tool == DrawingTool.select
          ? drawingSurface
          : Stack(
              fit: StackFit.expand,
              children: [
                drawingSurface,
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: 84,
                  child: tipControls,
                ),
              ],
            ),
    );
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && Navigator.canPop(context)) _exitEditor();
      },
      child: _FillGuard(
        filling: filling,
        cancel: () {
          _pendingFill?.cancel();
          doc.cancel();
        },
        child: Scaffold(
          backgroundColor: const Color(0xff363b3d),
          appBar: AppBar(
            backgroundColor: const Color(0xff202324),
            leading: Navigator.canPop(context)
                ? BackButton(onPressed: _exitEditor)
                : null,
            title: Text(
              widget.title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            actions: [
              IconButton(
                tooltip: 'Undo',
                onPressed: doc.canUndo
                    ? () {
                        doc.undo();
                        _changed();
                      }
                    : null,
                icon: const Icon(Icons.undo),
              ),
              IconButton(
                tooltip: 'Redo',
                onPressed: doc.canRedo
                    ? () {
                        doc.redo();
                        _changed();
                      }
                    : null,
                icon: const Icon(Icons.redo),
              ),
              PopupMenuButton<String>(
                tooltip: 'Canvas actions',
                onSelected: (v) async {
                  if (filling) return;
                  if (v == 'video') {
                    await _openVideoPanel();
                  } else if (v == 'timeline') {
                    await _toggleTimeline();
                  } else if (v == 'colors') {
                    await _openColors();
                  } else if (v == 'pick' || v == 'fill') {
                    surface.currentState?.abort();
                    setState(() => colorAction = v);
                  } else if (v == 'projectExport') {
                    surface.currentState?.abort();
                    await exportEditableProject(context, doc, widget.title);
                  } else if (v == 'export') {
                    surface.currentState?.abort();
                    await exportArtwork(context, doc, widget.title);
                  } else if (v == 'progress') {
                    final history = recording;
                    if (history != null) {
                      await showDrawingProgress(context, history, widget.title);
                    } else if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            recordingError ?? 'Drawing progress is loading.',
                          ),
                        ),
                      );
                    }
                  } else if (v == 'export-animation') {
                    surface.currentState?.abort();
                    await showClipExport(
                      context,
                      timelineSource(doc, project: widget.sketchFile?.parent),
                      widget.title,
                    );
                  } else if (v == 'fit') {
                    surface.currentState?.fit();
                  } else if (v == 'gestures' && brushPrefs != null) {
                    await showGestureSettings(context, brushPrefs!.gestures);
                    if (!mounted) return;
                    setState(() {
                      finger = brushPrefs!.finger;
                      doc.smudgeStrength = brushPrefs!.gestures.smudge;
                    });
                    await _saveBrushPreferences();
                  } else if (v == 'document') {
                    surface.currentState?.abort();
                    await showDocumentSettings(context, doc, _changed);
                  } else {
                    _clear();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'video',
                    child: Text('Video clips'),
                  ),
                  const PopupMenuItem(
                    value: 'timeline',
                    child: Text('Animation timeline'),
                  ),
                  PopupMenuItem(
                    value: 'gestures',
                    enabled: brushPrefs != null,
                    child: const Text('Gestures and pen'),
                  ),
                  const PopupMenuItem(
                    value: 'document',
                    child: Text('Canvas and layers'),
                  ),
                  const PopupMenuItem(value: 'colors', child: Text('Colors')),
                  const PopupMenuItem(
                    value: 'pick',
                    child: Text('Pick color from canvas'),
                  ),
                  const PopupMenuItem(
                    value: 'fill',
                    child: Text('Fill connected area'),
                  ),
                  const PopupMenuItem(
                    value: 'export',
                    child: Text('Export artwork'),
                  ),
                  const PopupMenuItem(
                    value: 'projectExport',
                    child: Text('Export editable project'),
                  ),
                  const PopupMenuItem(
                    value: 'progress',
                    child: Text('Replay drawing progress'),
                  ),
                  PopupMenuItem(
                    value: 'export-animation',
                    enabled: doc.frameCount > 1 || doc.videoEdit != null,
                    child: const Text('Export animation'),
                  ),
                  const PopupMenuItem(value: 'fit', child: Text('Fit canvas')),
                  const PopupMenuItem(
                    value: 'clear',
                    child: Text('Clear active layer'),
                  ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (filling) const LinearProgressIndicator(),
                if (colorAction != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          colorAction == 'pick'
                              ? 'Tap the color to sample'
                              : 'Tap an area to fill',
                        ),
                      ),
                      if (colorAction == 'fill')
                        Expanded(
                          child: Slider(
                            value: tolerance.toDouble(),
                            max: 255,
                            divisions: 255,
                            label: 'Tolerance $tolerance',
                            onChanged: (v) =>
                                setState(() => tolerance = v.round()),
                          ),
                        ),
                      IconButton(
                        tooltip: 'Cancel',
                        onPressed: () => setState(() => colorAction = null),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                if (error != null) Text(error!),
                if (timelineVisible)
                  TimelinePanel(
                    doc: doc,
                    editClips: _openVideoPanel,
                    close: _toggleTimeline,
                    change: _changed,
                    preview: () => setState(() {}),
                    playing: (v) {
                      surface.currentState?.abort();
                      setState(() {
                        animationPlaying = v;
                        doc.setOnionPreview(!v && timelineVisible);
                      });
                    },
                  ),
                Expanded(
                  child: wide
                      ? Row(
                          children: [
                            SizedBox(width: 138, child: panel),
                            Expanded(
                              child: IgnorePointer(
                                ignoring:
                                    animationPlaying && !doc.liveRecording,
                                child: paper,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: IgnorePointer(
                                ignoring:
                                    animationPlaying && !doc.liveRecording,
                                child: paper,
                              ),
                            ),
                            panel,
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FillGuard extends StatelessWidget {
  const _FillGuard({
    required this.filling,
    required this.cancel,
    required this.child,
  });
  final bool filling;
  final VoidCallback cancel;
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      AbsorbPointer(absorbing: filling, child: child),
      if (filling)
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: FilledButton(
                onPressed: cancel,
                child: const Text('Cancel fill'),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Paper extends StatefulWidget {
  const _Paper({
    super.key,
    required this.doc,
    required this.onChanged,
    required this.onOrientationChanged,
    required this.tiltDegrees,
    required this.gestures,
    required this.onShortcut,
    required this.freehand,
    required this.onSelection,
    this.onColorPoint,
  });
  final Sketch doc;
  final ValueNotifier<int?> tiltDegrees;
  final bool freehand;
  final GestureOptions gestures;
  final void Function(PenShortcut, Offset) onShortcut;
  final VoidCallback onSelection;
  final ValueChanged<Offset>? onColorPoint;
  final VoidCallback onChanged, onOrientationChanged;
  @override
  State<_Paper> createState() => _PaperState();
}

class _PaperState extends State<_Paper> with SingleTickerProviderStateMixin {
  late final fillFeedback = FillFeedback(this);
  late final repaint = Listenable.merge([
    paintRevision,
    fillFeedback.animation,
  ]);
  final images = <int, ui.Image>{};
  final versions = <int, int>{};
  final pending = <int>{};
  bool syncImagesSupported = true;
  final paintRevision = ValueNotifier<int>(0);
  final filter = StrokeFilter();
  final chord = TouchChord();
  Timer? holdTimer;
  int barrel = 0;
  Offset? hoverPoint;
  DrawingTool? temporaryOriginal;
  void restoreTool() {
    if (temporaryOriginal case final tool?) {
      widget.doc.tool = tool;
      widget.doc.size = widget.doc.preferredSize;
      temporaryOriginal = null;
    }
  }

  bool barrelAction(PointerEvent e) {
    if (!pen(e)) return false;
    final pressed = e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton);
    final fresh = pressed & ~barrel;
    barrel = pressed;
    final action = (fresh & kPrimaryStylusButton) != 0
        ? widget.gestures.primary
        : (fresh & kSecondaryStylusButton) != 0
        ? widget.gestures.secondary
        : PenShortcut.none;
    if (action == PenShortcut.none) return false;
    abort();
    widget.onShortcut(action, logical(e.localPosition));
    return action != PenShortcut.eraser;
  }

  late int generation;
  bool navigating = false;
  int? active;
  bool stylus = false, moving = false;
  final pointers = <int, Offset>{};
  Offset? anchor;
  Rect? draft;
  final lasso = <Offset>[];
  Offset move = Offset.zero, pan = Offset.zero;
  double zoom = 1, base = 1, rotation = 0;
  Offset origin = Offset.zero;
  Size area = Size.zero;
  Offset rotate(Offset p, double angle) {
    final c = math.cos(angle), s = math.sin(angle);
    return Offset(c * p.dx - s * p.dy, s * p.dx + c * p.dy);
  }

  Offset get scaledCenter =>
      Offset(widget.doc.width / 2, widget.doc.height / 2) * (base * zoom);
  Offset logical(Offset screen) =>
      rotate(screen - origin, -rotation) / (base * zoom);
  int fittedTurns = 0;
  void restoreOrientation() {
    fittedTurns = widget.doc.galleryRotationQuarterTurns;
    rotation = fittedTurns * math.pi / 2;
  }

  void saveOrientation() {
    final turns = (rotation / (math.pi / 2)).round() % 4;
    if (widget.doc.galleryRotationQuarterTurns == turns) return;
    widget.doc.galleryRotationQuarterTurns = turns;
    widget.onOrientationChanged();
  }

  void fit() {
    setState(() {
      zoom = 1;
      fittedTurns = 0;
      rotation = 0;
      saveOrientation();
      pan = Offset.zero;
    });
  }

  ui.Image? mediaImage;
  VideoEdit? lastEdit;
  int lastPosition = -1, mediaRevision = 0;
  (int, int)? lastMediaSize;
  bool decodingMedia = false;
  String? mediaError;

  void requestMedia() {
    final doc = widget.doc, edit = doc.videoEdit;
    final dims = (doc.width, doc.height);
    if (identical(edit, lastEdit) &&
        lastPosition == doc.videoPositionUs &&
        lastMediaSize == dims)
      return;
    lastEdit = edit;
    lastPosition = doc.videoPositionUs;
    lastMediaSize = dims;
    mediaRevision++;
    if (edit == null) {
      mediaImage?.dispose();
      mediaImage = null;
      doc.previewBase = null;
      return;
    }
    if (!decodingMedia) unawaited(decodeMedia());
  }

  Future<void> decodeMedia() async {
    decodingMedia = true;
    try {
      while (mounted && widget.doc.videoEdit != null) {
        final doc = widget.doc,
            edit = doc.videoEdit,
            revision = mediaRevision,
            dir = doc.videoDirectory;
        if (dir == null) break;
        final ratio = math.min(1.0, 1024 / math.max(doc.width, doc.height));
        final w = math.max(1, (ratio * doc.width).round()),
            h = math.max(1, (ratio * doc.height).round());
        ui.Image? next;
        try {
          next = await videoFrameImage(doc, dir, doc.videoPositionUs, w, h);
          final raw = await next?.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          if (!mounted || !identical(edit, doc.videoEdit)) {
            next?.dispose();
            continue;
          }
          final frame = raw?.buffer.asUint8List(
            raw.offsetInBytes,
            raw.lengthInBytes,
          );
          mediaImage?.dispose();
          mediaImage = next;
          doc.previewBase = frame == null
              ? null
              : (x, y) {
                  final pos =
                      ((y * h ~/ doc.height).clamp(0, h - 1) * w +
                          (x * w ~/ doc.width).clamp(0, w - 1)) *
                      4;
                  final pixel =
                      (frame[pos + 3] << 24) |
                      (frame[pos] << 16) |
                      (frame[pos + 1] << 8) |
                      frame[pos + 2];
                  return Sketch.blend(doc.effectiveBackground, pixel, 1);
                };
          if (doc.needsBackgroundInTiles) versions.clear();
          mediaError = null;
          setState(() {});
        } catch (e) {
          if (mounted && mediaError != e.toString()) {
            mediaError = e.toString();
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text('Could not open video frame: $e')),
            );
          }
        }
        if (revision == mediaRevision) break;
      }
    } finally {
      decodingMedia = false;
    }
  }

  @override
  void initState() {
    super.initState();
    generation = widget.doc.generation;
    restoreOrientation();
    requestMedia();
  }

  @override
  void didUpdateWidget(_Paper old) {
    super.didUpdateWidget(old);
    requestMedia();
    if (generation != widget.doc.generation) {
      fillFeedback.clear();
      for (final image in images.values) {
        image.dispose();
      }
      images.clear();
      versions.clear();
      pending.clear();
      zoom = 1;
      restoreOrientation();
      pan = Offset.zero;
      generation = widget.doc.generation;
    }
  }

  void _schedule() => paintRevision.value++;

  ui.Image? imageFor(int index) {
    final revision = widget.doc.revisions[index];
    if ((versions[index] ?? 0) == revision || pending.contains(index))
      return images[index];
    final tile = widget.doc.compositeTile(
      index,
      includeBackground: widget.doc.needsBackgroundInTiles,
      showOnions: true,
    );
    ui.Image? image;
    if (tile != null) {
      final bytes = Uint8List(Sketch.tilePixels * 4);
      final data = ByteData.sublistView(bytes);
      for (int j = 0; j < tile.length; j++) {
        final p = tile[j], a = p >>> 24;
        if (a == 0) continue;
        if (a == 255) {
          data.setUint32(j * 4, p, Endian.little);
        } else {
          final k = j * 4;
          bytes[k] = ((p & 255) * a + 127) ~/ 255;
          bytes[k + 1] = (((p >> 8) & 255) * a + 127) ~/ 255;
          bytes[k + 2] = (((p >> 16) & 255) * a + 127) ~/ 255;
          bytes[k + 3] = a;
        }
      }
      if (syncImagesSupported) {
        try {
          image = ui.decodeImageFromPixelsSync(
            bytes,
            Sketch.tileSize,
            Sketch.tileSize,
            ui.PixelFormat.bgra8888,
          );
        } catch (reason) {
          // Flutter currently implements synchronous pixel images only on Impeller.
          if (!reason.toString().contains('not implemented on Skia')) rethrow;
          syncImagesSupported = false;
        }
      }
      if (!syncImagesSupported) {
        pending.add(index);
        final requestedGeneration = generation;
        ui.decodeImageFromPixels(
          bytes,
          Sketch.tileSize,
          Sketch.tileSize,
          ui.PixelFormat.bgra8888,
          (result) {
            if (!mounted || requestedGeneration != generation) {
              result.dispose();
              return;
            }
            pending.remove(index);
            images.remove(index)?.dispose();
            images[index] = result;
            versions[index] = revision;
            _schedule();
          },
        );
        return images[index];
      }
    }
    images.remove(index)?.dispose();
    if (image != null) images[index] = image;
    versions[index] = revision;
    return image;
  }

  @override
  void dispose() {
    fillFeedback.dispose();
    widget.doc.previewBase = null;
    mediaImage?.dispose();
    holdTimer?.cancel();
    paintRevision.dispose();
    for (final im in images.values) {
      im.dispose();
    }
    super.dispose();
  }

  void abort() {
    holdTimer?.cancel();
    if (active != null) widget.doc.cancel();
    active = null;
    restoreTool();
    anchor = null;
    draft = null;
    lasso.clear();
    move = Offset.zero;
    moving = false;
    stylus = false;
    _schedule();
  }

  bool pen(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;
  double pressure(PointerEvent e) => pen(e) && e.pressureMax > e.pressureMin
      ? ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin)).clamp(
          .02,
          1,
        )
      : 1;
  void recordTilt(PointerEvent e) {
    if (pen(e) && e.tilt.isFinite) {
      widget.tiltDegrees.value = (e.tilt.abs() * 180 / math.pi)
          .clamp(0, 90)
          .round();
    }
  }

  Duration _sampleTime = Duration.zero;
  Offset _samplePoint = Offset.zero;
  double _lastPressure = 1, _lastTilt = 0, _lastDirection = 0;
  double get smoothMs {
    if (widget.doc.tool != DrawingTool.pen) return 0;
    if (widget.doc.activeBrush case final brush?)
      return 30 * brush.stabilization;
    return widget.doc.nib == InkNib.stabilized ? 48 : 0;
  }

  void down(PointerDownEvent e) {
    if (stylus && !pen(e) && widget.gestures.rejectPalm) return;
    if (pen(e) && !stylus && pointers.isNotEmpty) {
      abort();
      pointers.clear();
      chord.clear();
      navigating = false;
    }
    hoverPoint = null;
    if (barrelAction(e)) return;
    if (e.kind == PointerDeviceKind.touch) {
      chord.down(e.pointer, e.localPosition, e.timeStamp);
      holdTimer?.cancel();
      if (chord.peak == 1 && widget.gestures.hold != PenShortcut.none) {
        holdTimer = Timer(Duration(milliseconds: widget.gestures.holdMs), () {
          if (!mounted || chord.moved || chord.peak != 1) return;
          abort();
          chord.moved = true;
          widget.onShortcut(widget.gestures.hold, logical(e.localPosition));
          setState(() {});
        });
      }
    }
    pointers[e.pointer] = e.localPosition;
    if (pointers.length >= 2) {
      abort();
      navigating = true;
      setState(() {});
      return;
    }
    if (navigating) return;
    if (e.kind == PointerDeviceKind.touch &&
        widget.doc.tool != DrawingTool.select &&
        widget.onColorPoint == null) {
      if (widget.gestures.drag == FingerDrag.navigate ||
          widget.gestures.drag == FingerDrag.disabled)
        return;
      if (widget.gestures.drag == FingerDrag.smudge) {
        temporaryOriginal = widget.doc.tool;
        widget.doc.tool = DrawingTool.smudge;
        widget.doc.size = widget.doc.preferredSize;
      }
    }
    final p = logical(e.localPosition);
    if (!Rect.fromLTWH(
      0,
      0,
      widget.doc.width * 1.0,
      widget.doc.height * 1.0,
    ).contains(p))
      return;
    if (widget.onColorPoint != null) {
      pointers.remove(e.pointer);
      widget.onColorPoint!(p);
      return;
    }
    active = e.pointer;
    stylus = pen(e);
    anchor = p;
    recordTilt(e);
    filter.start(p, e.timeStamp);
    _sampleTime = e.timeStamp;
    _samplePoint = p;
    _lastPressure = pressure(e);
    _lastTilt = e.tilt.abs();
    _lastDirection = e.orientation - rotation;
    widget.doc.strokeSpeed = 0;
    if (widget.doc.tool == DrawingTool.select) {
      moving = widget.doc.region?.contains(p.dx.floor(), p.dy.floor()) ?? false;
      if (!moving) {
        widget.doc.selection = null;
        draft = null;
        lasso.clear();
        if (widget.freehand) lasso.add(p);
      }
    } else {
      widget.doc.start(p, pressure(e), e.tilt.abs(), _lastDirection);
      _schedule();
    }
    setState(() {});
  }

  void drag(PointerMoveEvent e) {
    if (!pointers.containsKey(e.pointer)) return;
    if (barrelAction(e)) return;
    if (e.kind == PointerDeviceKind.touch) {
      chord.move(e.pointer, e.localPosition);
      if (chord.moved) holdTimer?.cancel();
    }
    final previous = pointers.values.take(2).toList();
    pointers[e.pointer] = e.localPosition;
    if (navigating && previous.length == 2) {
      final now = pointers.values.take(2).toList();
      final oldCenter = (previous[0] + previous[1]) / 2;
      final newCenter = (now[0] + now[1]) / 2;
      final before = logical(oldCenter);
      final oldVector = previous[1] - previous[0], newVector = now[1] - now[0];
      if (oldVector.distance > 1 && newVector.distance > 1) {
        final physicalScale = base * View.of(context).devicePixelRatio;
        zoom = (zoom * newVector.distance / oldVector.distance).clamp(
          .08 / physicalScale,
          256 / physicalScale,
        );
        if (!widget.gestures.rotationLocked) {
          rotation += newVector.direction - oldVector.direction;
          rotation = math.atan2(math.sin(rotation), math.cos(rotation));
        }
        origin = newCenter - rotate(before * (base * zoom), rotation);
        pan =
            origin + rotate(scaledCenter, rotation) - area.center(Offset.zero);
        setState(() {});
      }
      return;
    }
    if (active != e.pointer &&
        !navigating &&
        e.kind == PointerDeviceKind.touch &&
        widget.gestures.drag == FingerDrag.navigate &&
        previous.length == 1) {
      setState(() => pan += e.localPosition - previous.first);
      return;
    }
    if (active != e.pointer) return;
    recordTilt(e);
    final raw = logical(e.localPosition);
    final elapsed = (e.timeStamp - _sampleTime).inMicroseconds;
    if (elapsed > 0)
      widget.doc.strokeSpeed =
          (raw - _samplePoint).distance * 1000000 / elapsed;
    _samplePoint = raw;
    _sampleTime = e.timeStamp;
    _lastPressure = pressure(e);
    _lastTilt = e.tilt.abs();
    _lastDirection = e.orientation - rotation;
    final p = smoothMs > 0
        ? filter.sample(raw, e.timeStamp, milliseconds: smoothMs)
        : raw;
    if (widget.doc.tool == DrawingTool.select) {
      if (moving) {
        final r = widget.doc.selection!, delta = p - anchor!;
        move = Offset(
          delta.dx.roundToDouble().clamp(-r.left, widget.doc.width - r.right),
          delta.dy.roundToDouble().clamp(-r.top, widget.doc.height - r.bottom),
        );
      } else {
        if (widget.freehand) {
          if (lasso.isEmpty || (p - lasso.last).distance * base * zoom >= 1)
            lasso.add(p);
        } else {
          draft = widget.doc.clippedSelection(anchor!, p);
        }
      }
      setState(() {});
    } else {
      widget.doc.extend(p, pressure(e), e.tilt.abs(), _lastDirection);
      _schedule();
    }
  }

  void end(PointerEvent e, {bool cancel = false}) {
    holdTimer?.cancel();
    final tapCount = e.kind == PointerDeviceKind.touch
        ? chord.up(e.pointer, e.timeStamp, cancelled: cancel)
        : 0;
    pointers.remove(e.pointer);
    if (pen(e)) barrel = 0;
    if (active == e.pointer) {
      if (cancel) {
        abort();
      } else {
        bool changed = false;
        if (widget.doc.tool == DrawingTool.select) {
          if (moving) {
            changed = widget.doc.moveSelection(
              move.dx.toInt(),
              move.dy.toInt(),
            );
          } else {
            if (widget.freehand) {
              widget.doc.region = PixelSelection.polygon(
                [...lasso, logical(e.localPosition)],
                Rect.fromLTWH(
                  0,
                  0,
                  widget.doc.width.toDouble(),
                  widget.doc.height.toDouble(),
                ),
              );
              lasso.clear();
            } else {
              widget.doc.selection = draft;
            }
            widget.onSelection();
          }
        } else {
          if (smoothMs > 0) {
            widget.doc.extend(
              logical(e.localPosition),
              _lastPressure,
              _lastTilt,
              _lastDirection,
            );
          }
          changed = widget.doc.finish();
        }
        active = null;
        stylus = false;
        draft = null;
        moving = false;
        move = Offset.zero;
        anchor = null;
        if (changed) widget.onChanged();
        _schedule();
      }
      setState(() {});
    }
    if (pointers.isEmpty) {
      if (navigating) saveOrientation();
      navigating = false;
      restoreTool();
      if (tapCount == 2 || tapCount == 3)
        widget.onShortcut(
          tapCount == 2 ? widget.gestures.two : widget.gestures.three,
          logical(e.localPosition),
        );
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, c) {
      area = c.biggest;
      base = math
          .min(
            (area.width - 16) /
                (fittedTurns.isOdd ? widget.doc.height : widget.doc.width),
            (area.height - 16) /
                (fittedTurns.isOdd ? widget.doc.width : widget.doc.height),
          )
          .clamp(.01, 10);
      origin = area.center(Offset.zero) + pan - rotate(scaledCenter, rotation);
      return Listener(
        key: const ValueKey('drawing-surface'),
        behavior: HitTestBehavior.opaque,
        onPointerHover: (e) {
          if (pen(e) && widget.gestures.hover)
            setState(() => hoverPoint = logical(e.localPosition));
        },
        onPointerDown: down,
        onPointerMove: drag,
        onPointerCancel: (e) => end(e, cancel: true),
        onPointerUp: end,
        child: CustomPaint(
          size: area,
          painter: _CanvasPainter(
            widget.doc,
            mediaImage,
            imageFor,
            repaint,
            fillFeedback,
            widget.gestures.hover ? hoverPoint : null,
            origin,
            base * zoom,
            rotation,
            lasso.isNotEmpty
                ? (Path()..addPolygon(lasso, false))
                : draft != null
                ? (Path()..addRect(draft!))
                : widget.doc.region?.path,
            move,
          ),
        ),
      );
    },
  );
}

class _CanvasPainter extends CustomPainter {
  _CanvasPainter(
    this.doc,
    this.mediaImage,
    this.imageFor,
    Listenable repaint,
    this.fillFeedback,
    this.hoverPoint,
    this.origin,
    this.scale,
    this.rotation,
    this.selection,
    this.move,
  ) : super(repaint: repaint);
  final ui.Image? mediaImage;
  final FillFeedback fillFeedback;
  final Sketch doc;
  final ui.Image? Function(int) imageFor;
  final Offset origin, move;
  final Offset? hoverPoint;
  final double scale, rotation;
  final Path? selection;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(rotation);
    canvas.scale(scale);
    final paper = Rect.fromLTWH(
      0,
      0,
      doc.width.toDouble(),
      doc.height.toDouble(),
    );
    canvas.clipRect(paper);
    canvas.drawColor(Color(doc.effectiveBackground), BlendMode.src);
    final video = mediaImage;
    if (video != null)
      canvas.drawImageRect(
        video,
        Rect.fromLTWH(0, 0, video.width.toDouble(), video.height.toDouble()),
        paper,
        Paint()..filterQuality = FilterQuality.low,
      );
    final ink = Paint()..filterQuality = FilterQuality.none;
    if (doc.needsBackgroundInTiles) ink.blendMode = BlendMode.src;
    void drawTiles() {
      final visible = canvas.getLocalClipBounds().intersect(paper);
      if (visible.isEmpty) return;
      final firstX = (visible.left / Sketch.tileSize).floor();
      final firstY = (visible.top / Sketch.tileSize).floor();
      final lastX = (visible.right / Sketch.tileSize).ceil();
      final lastY = (visible.bottom / Sketch.tileSize).ceil();
      final circle = fillFeedback.revealedCircle;
      final inside = circle == null ? null : (Path()..addOval(circle));
      final outside = circle == null
          ? null
          : (Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(paper)
              ..addOval(circle));
      for (var y = firstY; y < lastY; y++) {
        for (var x = firstX; x < lastX; x++) {
          final index = y * doc.columns + x;
          final image = imageFor(index);
          final offset = Offset(
            (x * Sketch.tileSize).toDouble(),
            (y * Sketch.tileSize).toDouble(),
          );
          if (inside != null &&
              outside != null &&
              fillFeedback.affects(index, doc.revisions[index])) {
            final old = fillFeedback.beforeImage(index);
            if (old != null) {
              canvas.save();
              canvas.clipPath(outside);
              canvas.drawImage(old, offset, ink);
              canvas.restore();
            }
            if (image != null) {
              canvas.save();
              canvas.clipPath(inside);
              canvas.drawImage(image, offset, ink);
              canvas.restore();
            }
          } else if (image != null) {
            canvas.drawImage(image, offset, ink);
          }
        }
      }
    }

    drawTiles();
    fillFeedback.drawPreparation(canvas, scale);
    final path = selection;
    if (path != null) {
      final outline = path.shift(move);
      canvas.drawPath(outline, Paint()..color = const Color(0x193b82f6));
      canvas.drawPath(
        outline,
        Paint()
          ..color = const Color(0xff356cc0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / scale,
      );
    }
    if (hoverPoint case final point?) {
      final radius = math.max(2 / scale, doc.size / 2);
      canvas.drawCircle(
        point,
        radius,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 / scale,
      );
      canvas.drawCircle(
        point,
        radius,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = .75 / scale,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CanvasPainter old) => true;
}
