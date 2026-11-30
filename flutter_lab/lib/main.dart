import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'sketch.dart';
import 'artwork_export.dart';
import 'sketch_store.dart';
import 'stroke_filter.dart';
import 'brush_library_panel.dart';
import 'brush_preferences.dart';
import 'document_settings.dart';
import 'gallery_page.dart';
import 'gallery_thumbnail.dart';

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
      title: 'Flutter drawing lab',
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xffa5c3b2),
        useMaterial3: true,
      ),
      // Android can launch the embedded editor with a native-copy route.
      // Give that request to the one gallery instead of expanding URL segments.
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/'),
          builder: (_) => gallery,
        ),
      ],
      home: gallery,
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
const _inks = [0xff25232b, 0xffb34638, 0xff315b98, 0xff33735e, 0xffd99d36];
const _inkNames = ['Graphite', 'Vermilion', 'Ultramarine', 'Pine', 'Ochre'];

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
    ..color = _inks.first;
  final tiltDegrees = ValueNotifier<int?>(null);

  @override
  void dispose() {
    tiltDegrees.dispose();
    super.dispose();
  }

  final surface = GlobalKey<_PaperState>();
  final sizes = <double>[9, 10, 34, 34, 0];
  BrushPreferences? brushPrefs;
  bool finger = true;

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
          finger = result.finger;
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
    final chosen = await pickLibraryBrush(
      context,
      prefs.brushes,
      doc.libraryBrush,
    );
    if (!mounted || chosen == null) return;
    setState(() {
      doc.libraryBrush = chosen;
      sizes[DrawingTool.pen.index] = doc.size = chosen.size;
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
        setState(() => sizes[DrawingTool.pen.index] = doc.size = brush.size);
      },
    );
    await _saveBrushPreferences();
  }

  SketchStore? store;
  Future<void>? writing;
  bool ready = false, pendingSave = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
    _readBrushPreferences();
  }

  Future<void> _load() async {
    try {
      final file =
          widget.sketchFile ??
          File(
            '${(await getApplicationSupportDirectory()).path}/flutter-ink-lab/sketch.bin',
          );
      final opened = SketchStore(file);
      await opened.open(doc);
      store = opened;
    } catch (failure, stack) {
      debugPrint('Opening sketch failed: $failure\n$stack');
      error = 'Saved sketch could not be opened.';
    }
    if (mounted) setState(() => ready = true);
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

  void _changed() {
    if (mounted) setState(() {});
    _save();
  }

  void _select(DrawingTool value) {
    surface.currentState?.abort();
    setState(() {
      doc.tool = value;
      doc.size = sizes[value.index];
      if (value != DrawingTool.select) doc.selection = null;
    });
  }

  bool exiting = false;
  Future<void> _exitEditor() async {
    if (exiting) return;
    exiting = true;
    try {
      await _flushPending();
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
    final wide =
        MediaQuery.sizeOf(context).width >
        MediaQuery.sizeOf(context).height * 1.35;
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
          if (doc.libraryBrush != null)
            sizes[DrawingTool.pen.index] = doc.size = 10;
          doc.libraryBrush = null;
          doc.nib = nib;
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
    final inkControls = Wrap(
      alignment: WrapAlignment.center,
      children: [
        for (var i = 0; i < _inks.length; i++)
          Semantics(
            label: _inkNames[i],
            selected: doc.color == _inks[i],
            button: true,
            child: InkResponse(
              onTap: () => setState(() => doc.color = _inks[i]),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(_inks[i]),
                    border: Border.all(
                      color: doc.color == _inks[i]
                          ? Colors.white
                          : Colors.white30,
                      width: doc.color == _inks[i] ? 2.5 : 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final paintSettings = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!wide) inkControls,
        if (doc.tool != DrawingTool.select) ...[
          Expanded(
            child: Slider(
              value: doc.size,
              min: 2,
              max: doc.activeBrush != null ? 512 : 72,
              semanticFormatterCallback: (v) => '${v.round()} pixels',
              onChanged: (v) => setState(() {
                doc.size = v;
                sizes[doc.tool.index] = v;
                doc.activeBrush?.size = v;
              }),
              onChangeEnd: doc.activeBrush == null
                  ? null
                  : (_) => _saveBrushPreferences(),
            ),
          ),
          Text('${doc.size.round()} px', style: const TextStyle(fontSize: 12)),
        ],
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
                    if (doc.tool == DrawingTool.select)
                      const Text(
                        'Outline an area, then drag inside to move.',
                        textAlign: TextAlign.center,
                      ),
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
                    const Padding(
                      padding: EdgeInsets.all(6),
                      child: Text('Outline an area, then drag inside to move.'),
                    ),
                ],
              ),
      ),
    );
    final paper = ready
        ? _Paper(
            key: surface,
            doc: doc,
            onChanged: _changed,
            tiltDegrees: tiltDegrees,
            finger: finger,
          )
        : const Center(child: CircularProgressIndicator());
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && Navigator.canPop(context)) _exitEditor();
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
              onSelected: (v) async {
                if (v == 'export') {
                  surface.currentState?.abort();
                  await exportArtwork(context, doc, widget.title);
                } else if (v == 'fit') {
                  surface.currentState?.fit();
                } else if (v == 'document') {
                  surface.currentState?.abort();
                  await showDocumentSettings(context, doc, _changed);
                } else {
                  _clear();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'document',
                  child: Text('Canvas and layers'),
                ),
                const PopupMenuItem(
                  value: 'export',
                  child: Text('Export artwork'),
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
              if (error != null) Text(error!),
              Expanded(
                child: wide
                    ? Row(
                        children: [
                          SizedBox(width: 138, child: panel),
                          Expanded(child: paper),
                        ],
                      )
                    : Column(
                        children: [
                          Expanded(child: paper),
                          panel,
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Paper extends StatefulWidget {
  const _Paper({
    super.key,
    required this.doc,
    required this.onChanged,
    required this.tiltDegrees,
    required this.finger,
  });
  final Sketch doc;
  final ValueNotifier<int?> tiltDegrees;
  final bool finger;
  final VoidCallback onChanged;
  @override
  State<_Paper> createState() => _PaperState();
}

class _PaperState extends State<_Paper> {
  final images = <int, ui.Image>{};
  final versions = <int, int>{};
  final pending = <int>{};
  bool syncImagesSupported = true;
  final paintRevision = ValueNotifier<int>(0);
  final filter = StrokeFilter();
  late int generation;
  bool navigating = false;
  int? active;
  bool stylus = false, moving = false;
  final pointers = <int, Offset>{};
  Offset? anchor;
  Rect? draft;
  Offset move = Offset.zero, pan = Offset.zero;
  double zoom = 1, base = 1;
  Offset origin = Offset.zero;
  Size area = Size.zero;
  Offset logical(Offset p) => (p - origin) / (base * zoom);
  void fit() {
    setState(() {
      zoom = 1;
      pan = Offset.zero;
    });
  }

  @override
  void initState() {
    super.initState();
    generation = widget.doc.generation;
  }

  @override
  void didUpdateWidget(_Paper old) {
    super.didUpdateWidget(old);
    if (generation != widget.doc.generation) {
      for (final image in images.values) {
        image.dispose();
      }
      images.clear();
      versions.clear();
      pending.clear();
      zoom = 1;
      pan = Offset.zero;
      generation = widget.doc.generation;
    }
  }

  void _schedule() => paintRevision.value++;

  ui.Image? imageFor(int index) {
    final revision = widget.doc.revisions[index];
    if ((versions[index] ?? 0) == revision || pending.contains(index))
      return images[index];
    final tile = widget.doc.compositeTile(index);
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
    paintRevision.dispose();
    for (final im in images.values) {
      im.dispose();
    }
    super.dispose();
  }

  void abort() {
    if (active != null) widget.doc.cancel();
    active = null;
    anchor = null;
    draft = null;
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
    if (stylus && !pen(e)) return;
    if (pen(e) && active != null && !stylus) {
      abort();
      pointers.clear();
    }
    pointers[e.pointer] = e.localPosition;
    if (pointers.length >= 2) {
      abort();
      navigating = true;
      setState(() {});
      return;
    }
    if (navigating ||
        (!widget.finger &&
            e.kind == PointerDeviceKind.touch &&
            widget.doc.tool != DrawingTool.select))
      return;
    final p = logical(e.localPosition);
    if (!Rect.fromLTWH(
      0,
      0,
      widget.doc.width * 1.0,
      widget.doc.height * 1.0,
    ).contains(p))
      return;
    active = e.pointer;
    stylus = pen(e);
    anchor = p;
    recordTilt(e);
    filter.start(p, e.timeStamp);
    _sampleTime = e.timeStamp;
    _samplePoint = p;
    _lastPressure = pressure(e);
    _lastTilt = e.tilt.abs();
    _lastDirection = e.orientation;
    widget.doc.strokeSpeed = 0;
    if (widget.doc.tool == DrawingTool.select) {
      moving = widget.doc.selection?.contains(p) ?? false;
      if (!moving) {
        widget.doc.selection = null;
        draft = null;
      }
    } else {
      widget.doc.start(p, pressure(e), e.tilt.abs(), e.orientation);
      _schedule();
    }
    setState(() {});
  }

  void drag(PointerMoveEvent e) {
    if (!pointers.containsKey(e.pointer)) return;
    final previous = pointers.values.take(2).toList();
    pointers[e.pointer] = e.localPosition;
    if (navigating && previous.length == 2) {
      final now = pointers.values.take(2).toList();
      final oldCenter = (previous[0] + previous[1]) / 2;
      final newCenter = (now[0] + now[1]) / 2;
      final before = logical(oldCenter);
      final length = (previous[0] - previous[1]).distance;
      if (length > 1) {
        zoom = (zoom * (now[0] - now[1]).distance / length).clamp(.5, 8);
        pan =
            newCenter -
            before * (base * zoom) -
            Offset(
              (area.width - widget.doc.width * base * zoom) / 2,
              (area.height - widget.doc.height * base * zoom) / 2,
            );
        origin = newCenter - before * (base * zoom);
        setState(() {});
      }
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
    _lastDirection = e.orientation;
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
        draft = widget.doc.clippedSelection(anchor!, p);
      }
      setState(() {});
    } else {
      widget.doc.extend(p, pressure(e), e.tilt.abs(), e.orientation);
      _schedule();
    }
  }

  void end(PointerEvent e, {bool cancel = false}) {
    pointers.remove(e.pointer);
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
            widget.doc.selection = draft;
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
    if (pointers.isEmpty) navigating = false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, c) {
      area = c.biggest;
      base = math
          .min(
            (area.width - 16) / widget.doc.width,
            (area.height - 16) / widget.doc.height,
          )
          .clamp(.01, 10);
      origin =
          Offset(
            (area.width - widget.doc.width * base * zoom) / 2,
            (area.height - widget.doc.height * base * zoom) / 2,
          ) +
          pan;
      return Listener(
        key: const ValueKey('drawing-surface'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: down,
        onPointerMove: drag,
        onPointerCancel: (e) => end(e, cancel: true),
        onPointerUp: end,
        child: CustomPaint(
          size: area,
          painter: _CanvasPainter(
            widget.doc,
            imageFor,
            paintRevision,
            origin,
            base * zoom,
            draft ?? widget.doc.selection,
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
    this.imageFor,
    Listenable repaint,
    this.origin,
    this.scale,
    this.selection,
    this.move,
  ) : super(repaint: repaint);
  final Sketch doc;
  final ui.Image? Function(int) imageFor;
  final Offset origin, move;
  final double scale;
  final Rect? selection;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale);
    final paper = Rect.fromLTWH(
      0,
      0,
      doc.width.toDouble(),
      doc.height.toDouble(),
    );
    canvas.clipRect(paper);
    canvas.drawColor(Colors.white, BlendMode.src);
    final ink = Paint()..filterQuality = FilterQuality.none;
    void drawTiles() {
      final visible = canvas.getLocalClipBounds().intersect(paper);
      if (visible.isEmpty) return;
      final firstX = (visible.left / Sketch.tileSize).floor();
      final firstY = (visible.top / Sketch.tileSize).floor();
      final lastX = (visible.right / Sketch.tileSize).ceil();
      final lastY = (visible.bottom / Sketch.tileSize).ceil();
      for (var y = firstY; y < lastY; y++) {
        for (var x = firstX; x < lastX; x++) {
          final image = imageFor(y * doc.columns + x);
          if (image != null) {
            canvas.drawImage(
              image,
              Offset(
                (x * Sketch.tileSize).toDouble(),
                (y * Sketch.tileSize).toDouble(),
              ),
              ink,
            );
          }
        }
      }
    }

    final r = selection;
    if (move != Offset.zero && r != null && doc.layerCount == 1) {
      canvas.save();
      canvas.clipRect(r, clipOp: ui.ClipOp.difference);
      drawTiles();
      canvas.restore();
      canvas.save();
      canvas.translate(move.dx, move.dy);
      canvas.clipRect(r);
      drawTiles();
      canvas.restore();
    } else {
      drawTiles();
    }
    if (r != null) {
      final dest = r.shift(move);
      canvas.drawRect(dest, Paint()..color = const Color(0x193b82f6));
      canvas.drawRect(
        dest,
        Paint()
          ..color = const Color(0xff356cc0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / scale,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CanvasPainter old) => true;
}
