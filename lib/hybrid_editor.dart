import 'canvas_view_controls.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'page_book.dart';
import 'gallery_store.dart' show ProjectMode;
import 'prototype_project.dart';
import 'prototype_links.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'adaptive_tip_picker.dart';
import 'brush_catalog.dart';
import 'brush_specimen.dart';
import 'paint_presets.dart';
import 'color_tools.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'size_lock.dart';
import 'size_camera.dart';
import 'fine_slider.dart';
import 'hybrid_export.dart';
import 'sketch.dart' show DrawingTool, Sketch;
import 'tip_adjustment_stamp.dart';
import 'tip_icon.dart';
import 'tip_controls.dart';
import 'tip_group_picker.dart';
import 'tip_adjustments.dart';
import 'gesture_options.dart';
import 'world/world_book.dart';
import 'world/world_pad.dart';

import 'document_settings.dart' show PlaneLayerRow;

part 'hybrid_views.dart';
part 'hybrid_layers.dart';

enum _Tool {
  pen('Round pen', Icons.edit_outlined, 4, WorldGrade.scalable),
  rectangle('Rectangle', Icons.crop_square, 4, WorldGrade.scalable),
  wash('Watercolor Wash', Icons.water_drop_outlined, 54, WorldGrade.hybrid),
  stamp('Tip Library', Icons.brush_outlined, 24, WorldGrade.hybrid);

  const _Tool(this.label, this.icon, this.width, this.grade);
  final String label;
  final IconData icon;
  final double width;
  final WorldGrade grade;
}

/// One drawing, with geometry above its saved pigment surface.
/// The camera is independent of the checkpointed artwork and its history.
class HybridEditor extends StatefulWidget {
  const HybridEditor({
    super.key,
    required this.directory,
    required this.title,
    this.adaptive = false,
    this.onReady,
    this.views,
    this.onViews,
    this.brushDirectory,
  });
  final PrototypeProject? views;
  final ValueChanged<PrototypeProject>? onViews;
  final Directory directory;
  final Directory? brushDirectory;
  final String title;
  final bool adaptive;
  final VoidCallback? onReady;

  @override
  State<HybridEditor> createState() => _HybridEditorState();
}

class _HybridEditorState extends State<HybridEditor>
    with WidgetsBindingObserver {
  final _surface = GlobalKey<WorldPadState>();
  final _colors = ArtistColors();
  final _swatch = GlobalKey();
  final _noticeDock = GlobalKey();
  final _sideDock = GlobalKey();
  bool _rails = true, _closeOnRelease = false;
  bool get _side {
    final size = MediaQuery.sizeOf(context);
    return _hasLibrary && size.width > size.height && size.height >= 320;
  }

  BuildContext? get _dockAnchor =>
      _sideDock.currentContext ?? _noticeDock.currentContext;

  final _zoomPercent = ValueNotifier(100);
  final _widths = {for (final t in _Tool.values) t: t.width};
  _Tool _current = _Tool.pen;
  _Tool _lastPaths = _Tool.pen, _lastPaint = _Tool.wash;
  _Tool get _tool => _current;
  set _tool(_Tool value) {
    _current = value;
    if (_plane == WorldPlane.paths) {
      _lastPaths = value;
    } else {
      _lastPaint = value;
    }
  }

  WorldPlane get _plane => _tool.grade == WorldGrade.scalable
      ? WorldPlane.paths
      : WorldPlane.pigment;
  final _planePreview = ValueNotifier<WorldLayers?>(null);

  void _layers(BuildContext anchor) => _run((book, pad) async {
    try {
      final result = await showEditorPanel<(WorldPlane, WorldLayers)>(
        context,
        anchor: anchor,
        size: const Size(374, 356),
        builder: (_) => _PlanePanel(book.layers, _plane, pad, (draft) {
          if (mounted) _planePreview.value = draft;
        }),
      );
      if (!mounted || result == null) return;
      if (result.$2 != book.layers) await book.setLayers(result.$2);
      if (mounted)
        setState(() {
          _tool = result.$1 == WorldPlane.paths
              ? _lastPaths
              : _lastPaint == _Tool.stamp && _stamp == null
              ? _Tool.wash
              : _lastPaint;
        });
    } finally {
      if (mounted) _planePreview.value = null;
    }
  });

  LibraryBrush? _stamp;
  AdaptiveTips? _library;
  late LibraryBrush _nativeWash = paintPresets().firstWhere(
    (b) => b.id == 'paint-wash-v1',
  );
  final _tipValue = ValueNotifier<String?>(null);
  final _adjustments = TipAdjustments();
  final _defaults = GestureOptions();
  String get _tipId =>
      _tool == _Tool.stamp ? 'stamp:${_stamp!.id}' : _tool.name;
  double get _opacity => switch (_tool) {
    _Tool.stamp => _stamp!.opacity,
    _Tool.wash => _nativeWash.opacity,
    _ => _adjustments.opacities[_tipId] ?? 1,
  };
  void _opacityChanged(double value) {
    _adjustments.opacities[_tipId] = value;
    if (_tool == _Tool.stamp) {
      _stamp = LibraryBrush.fromPackage(_stamp!.package())..opacity = value;
    } else if (_tool == _Tool.wash) {
      _nativeWash = LibraryBrush.fromPackage(_nativeWash.package())
        ..opacity = value;
    }
  }

  late final _tipDrag = TipPanelDrag(
    sizeRail: _widthRail,
    beforeResize: () {
      if (_sizing == null) _startSizing(0);
    },
    onAdjust: _lockPanel,
    adjustAfterInk: (_, apply) {
      if (!_busy && _surface.currentState?.drawing != true) apply();
    },
  );
  void _finishTip() {
    _tipValue.value = null;
    if (_sizing != null) setState(() => _sizing = null);
  }

  void _chord(int count) {
    final g = _library?.preferences.gestures ?? _defaults;
    final shortcut = count == 2 ? g.two : g.three;
    final book = _book;
    if (book == null ||
        _busy ||
        book.busy ||
        _surface.currentState?.pending != false)
      return;
    if (shortcut == PenShortcut.tipControls) setState(() => _rails = !_rails);
    if (shortcut == PenShortcut.undo && book.length > 0) _undo();
    if (shortcut == PenShortcut.redo && book.canRedo) _redo();
  }

  Sketch? _sizing;
  bool get _hasLibrary => widget.adaptive && widget.brushDirectory != null;
  var _ink = 0xff25232b;
  Offset _center = Offset.zero;
  bool _previewOpen = false;
  double _zoom = 1;
  final _screenStamps = <String>{};
  final _screenTools = <_Tool>{};
  bool get _screen => _screenTools.contains(_tool);
  double get _canvasWidth => _widths[_tool]! / (_screen ? _zoom : 1);

  Future<void> _lockPanel(BuildContext anchor) async {
    if (_busy || _surface.currentState?.drawing == true) return;
    await showEditorPanel<void>(
      context,
      anchor: _dockAnchor ?? anchor,
      size: const Size(300, 136),
      builder: (panel) => StatefulBuilder(
        builder: (context, refresh) => Padding(
          padding: const EdgeInsets.all(10),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Lock brush size to'),
                SizeLock(
                  screen: _screen,
                  value: _widths[_tool]!,
                  scale: _zoom,
                  minimum: .25,
                  changed: (mode) {
                    if (mode == _screen) return;
                    setState(() {
                      _widths[_tool] = convertedSize(
                        _widths[_tool]!,
                        _zoom,
                        mode,
                      );
                      _adjustments.sizes[_tipId] = _widths[_tool]!;
                      if (_tool == _Tool.stamp) {
                        if (mode) {
                          _screenStamps.add(_tipId);
                        } else {
                          _screenStamps.remove(_tipId);
                        }
                      }
                      if (mode) {
                        _screenTools.add(_tool);
                      } else {
                        _screenTools.remove(_tool);
                      }
                    });
                    refresh(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  WorldBook? _book;
  String? _openError;
  bool _busy = false, _loading = false, _failed = false;
  Timer? _saveLater;
  int _errors = 0;
  Future<void> _viewSave = Future.value();

  File _file(String name) => File('${widget.directory.path}/$name');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveLater?.cancel();
    _planePreview.dispose();
    _zoomPercent.dispose();
    _tipValue.dispose();
    final book = _book;
    if (book != null && !book.isClosed) unawaited(book.close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || _book == null || _book!.isClosed) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _surface.currentState?.interrupt();
      if (!_busy && state == AppLifecycleState.hidden)
        unawaited(_rememberView());
    }
  }

  Future<void> _open() async {
    final WorldBook book;
    try {
      book = await WorldBook.open(widget.directory, adaptive: widget.adaptive);
    } catch (e) {
      if (mounted)
        setState(() => _openError = 'Could not open this canvas.\n$e');
      return;
    }
    // A damaged preference must never prevent access to the drawing.
    String? warning = book.recoveredFrom;
    _center = book.lastEditCenter ?? Offset.zero;
    try {
      await _colors.load(widget.directory);
      final file = _file('view.json');
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString()) as Map;
        if (data['tipControls'] case final Map<String, dynamic> controls
            when _hasLibrary) {
          _adjustments.restore(controls, minimumSize: .25);
          _nativeWash.opacity =
              _adjustments.opacities[_Tool.wash.name] ?? _nativeWash.opacity;
        }
        if (data['screenStamps'] case final List keys when _hasLibrary) {
          _screenStamps.addAll(keys.whereType<String>().take(2048));
        }
        final camera = Offset(
          (data['x'] as num).toDouble(),
          (data['y'] as num).toDouble(),
        );
        final zoom = (data['zoom'] as num).toDouble();
        if (camera.isFinite && zoom >= 1 / 4096 && zoom <= 4096) {
          _center = camera;
          _zoom = zoom;
        }
        if (data['color'] case final int color) _ink = color | 0xff000000;
        for (final tool in _Tool.values) {
          if (data['tool'] == tool.name && tool != _Tool.stamp) _tool = tool;
          if (data[tool.name] case final num size
              when size >= .25 && size <= 65536) {
            _widths[tool] = size.toDouble();
            if (_hasLibrary && data['screen-${tool.name}'] == true)
              _screenTools.add(tool);
          }
        }
        if (data['lastPaths'] == _Tool.rectangle.name &&
            _plane == WorldPlane.pigment) {
          _lastPaths = _Tool.rectangle;
        }
        if (_hasLibrary &&
            (data['tool'] == _Tool.stamp.name ||
                (_plane == WorldPlane.paths &&
                    data['lastPaint'] == _Tool.stamp.name))) {
          _library = await AdaptiveTips.load(widget.brushDirectory!);
          final tip = _library?.byId(data['activeTip']);
          if (tip != null) {
            _stamp = LibraryBrush.fromPackage(tip.package());
            if (data['stampOpacity'] case final num opacity
                when opacity >= 0.05 && opacity <= 1) {
              _stamp!.opacity = opacity.toDouble();
            }
            _lastPaint = _Tool.stamp;
            if (data['tool'] == _Tool.stamp.name) _tool = _Tool.stamp;
          } else if (data['tool'] == _Tool.stamp.name) {
            warning ??= 'The last tip is unavailable. Round pen selected.';
          }
        }
      }
    } catch (_) {
      warning ??= 'Could not restore all view preferences.';
    }
    if (!mounted) {
      await book.close();
      return;
    }
    _zoomPercent.value = (_zoom * 100).round();
    setState(() {
      _book = book;
      _loading = book.length > 0;
    });
    widget.onReady?.call();
    if (warning != null) _notice(warning);
    if (_hasLibrary && _library == null) unawaited(_refreshLibrary());
  }

  Future<void> _refreshLibrary() async {
    try {
      final library = await AdaptiveTips.load(widget.brushDirectory!);
      if (mounted && _library == null) setState(() => _library = library);
    } catch (_) {
      // A damaged shelf must not prevent opening a drawing. The picker retries.
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _onError(Object error) {
    if (!mounted) return;
    if (_loading) setState(() => _failed = true);
    _errors++;
    _notice('Could not finish this canvas operation. $error');
  }

  void _cameraChanged() {
    final pad = _surface.currentState!;
    _center = pad.center;
    _zoom = pad.zoom;
    _zoomPercent.value = (_zoom * 100).round();
    _saveLater?.cancel();
    _saveLater = Timer(const Duration(milliseconds: 750), () {
      if (mounted && !_busy && _book?.isClosed == false)
        unawaited(_rememberView());
    });
  }

  Future<void> _rememberView() {
    _saveLater?.cancel();
    final data = jsonEncode({
      'x': _center.dx,
      'y': _center.dy,
      'zoom': _zoom,
      if (_hasLibrary) 'tipControls': _adjustments.toJson(),
      if (_hasLibrary) 'screenStamps': _screenStamps.toList(),
      for (final tool in _screenTools) 'screen-${tool.name}': true,
      'color': _ink,
      'tool': _tool.name,
      'lastPaths': _lastPaths.name,
      'lastPaint': _lastPaint.name,
      if (_lastPaint == _Tool.stamp && _stamp != null) 'activeTip': _stamp!.id,
      if (_lastPaint == _Tool.stamp && _stamp != null)
        'stampOpacity': _stamp!.opacity,
      for (final e in _widths.entries) e.key.name: e.value,
    });
    return _viewSave = _viewSave
        .then((_) async {
          final temp = _file('view.tmp');
          await temp.writeAsString(data, flush: true);
          await temp.rename(_file('view.json').path);
        })
        .catchError((Object _) {
          _notice(
            'Could not save the current view. Drawing checkpoints are separate.',
          );
        });
  }

  // Only render a small full-art cover from committed data.
  Future<void> _cover() async {
    try {
      final cover = _file('cover.png');
      final png = await _surface.currentState?.thumbnail(fitBounds: true);
      if (png == null) {
        if (_book?.contentBounds == null && await cover.exists())
          await cover.delete();
        return;
      }
      final temp = _file('cover.tmp');
      await temp.writeAsBytes(png, flush: true);
      await temp.rename(cover.path);
    } on Object {
      // The gallery can always use its project icon.
    }
  }

  /// A command takes a place after all lifted strokes. If a pending stroke
  /// failed, leave its warning visible instead of undoing an older edit.
  Future<void> _run(
    Future<void> Function(WorldBook, WorldPadState) action, {
    bool waitForInk = true,
  }) async {
    final book = _book, pad = _surface.currentState;
    if (_busy || book == null || pad == null || book.isClosed) return;
    if (pad.drawing) {
      if (waitForInk) pad.cancelContact();
      return;
    }
    final errors = _errors;
    setState(() => _busy = true);
    try {
      if (waitForInk) await book.settled;
      if (mounted && _errors == errors) await action(book, pad);
    } catch (e) {
      _onError(e);
    } finally {
      if (mounted &&
          (!book.isClosed || ModalRoute.isCurrentOf(context) == true))
        setState(() => _busy = false);
    }
  }

  void _exit() {
    if (_busy) return;
    if (_book == null || _book!.isClosed) {
      Navigator.pop(context);
      return;
    }
    _run((book, pad) async {
      await Future.wait([_rememberView(), _colors.flush(), _cover()]);
      if (!mounted) return;
      await book.close();
      if (mounted) Navigator.pop(context);
    });
  }

  void _undo() => _run((book, _) => book.undo());
  void _redo() => _run((book, _) => book.redo());
  void _export() => _run((book, pad) async {
    final bounds = pad.visibleArea;
    if (bounds.isFinite && !bounds.isEmpty) {
      // Freeze the view now. Only Save needs the final pigment.
      final errors = _errors;
      await exportHybridRegion(
        context,
        book,
        bounds,
        () => mounted && _errors == errors && !book.isClosed,
        viewportDensity: book.adaptive
            ? pad.zoom * MediaQuery.devicePixelRatioOf(context)
            : 1,
      );
    }
  }, waitForInk: false);

  Future<void> _pick() async {
    if (_busy) return;
    final selected = await chooseArtistColor(
      context,
      _ink,
      _colors,
      anchor: _swatch.currentContext,
    );
    if (selected != null && mounted && selected != _ink) {
      _colors.recordSelection(_ink);
      setState(() => _ink = selected);
    }
  }

  void _info() {
    final wash = widget.adaptive
        ? 'Adaptive · Tap the brush to pick compatible tips from the Tip Library. Use Manage library to organize or import tips. Watercolor and stamps share pigment at working resolution. Zooming in and large exports enlarge those samples.'
        : 'Hybrid · Watercolor Wash mixes with other washes at one pigment sample per canvas unit. A larger export can preserve the pigment or recompute it with a different result.';
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(widget.adaptive ? 'Adaptive Hybrid' : 'Hybrid canvas'),
        content: SingleChildScrollView(
          child: Text(
            'Pinch to pan and zoom. Pinch inward quickly to fit. With a mouse, scroll to zoom, Shift-scroll to pan sideways, or drag with the right button to pan.\n\n'
            'Scalable · Round pen and rectangles redraw at export size. They always sit above the pigment.\n\n'
            '$wash\n\n'
            'Layers · Paths stay above pigment. Apply saves names, visibility and opacity on this page. Layer undo is available while editing the panel. Older versions show both layers at full opacity.\n\n'
            'Other paint tips are available in regular drawings. Completed strokes save locally. Export captures the visible canvas only.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _header(WorldBook book) => ListenableBuilder(
    listenable: book,
    builder: (context, _) => CanvasHeader(
      title: widget.title,
      exit: _exit,
      zoomPercent: _zoomPercent,
      layerName: book.layers[_plane].name,
      openLayers: _layers,
      exportMenu: (_) => IconButton(
        key: const ValueKey('hybrid-export'),
        tooltip: 'Export visible canvas',
        onPressed: _export,
        icon: const TipIcon(Icons.ios_share),
      ),
      colors: IconButton(
        tooltip: 'Colors',
        key: _swatch,
        onPressed: _pick,
        icon: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: Color(_ink),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
        ),
      ),
      undo: book.length > 0 ? _undo : null,
      redo: book.canRedo ? _redo : null,
      more: PopupMenuButton<String>(
        tooltip: 'More',
        icon: const TipIcon(Icons.more_horiz),
        onSelected: (choice) {
          if (choice == 'views') {
            _views();
          } else if (choice == 'export') {
            _export();
          } else if (choice == 'preview') {
            setState(() => _previewOpen = !_previewOpen);
          } else if (choice == 'fit') {
            _surface.currentState?.resetView();
          } else if (choice == 'rectangle') {
            setState(() => _tool = _Tool.rectangle);
          } else {
            _info();
          }
        },
        itemBuilder: (c) => [
          if (widget.onViews != null)
            const PopupMenuItem(value: 'views', child: Text('Canvas view')),
          const PopupMenuItem(
            value: 'export',
            child: Text('Export visible canvas'),
          ),
          PopupMenuItem(
            value: 'preview',
            child: Text(_previewOpen ? 'Hide canvas preview' : 'Canvas preview'),
          ),
          PopupMenuItem(
            value: 'fit',
            child: Text(book.length == 0 ? 'Reset view' : 'Fit artwork'),
          ),
          if (_hasLibrary)
            const PopupMenuItem(
              value: 'rectangle',
              child: Text('Rectangle tool'),
            ),
          const PopupMenuItem(value: 'info', child: Text('Hybrid canvas help')),
        ],
      ),
    ),
  );

  Future<void> _pickTip() async {
    final picked = await showDialog<(LibraryBrush, AdaptiveTips)>(
      context: context,
      builder: (_) => AdaptiveTipPicker(
        colors: _colors,
        ink: _ink,
        onInk: (color) {
          if (mounted && color != _ink)
            setState(() {
              _colors.recordSelection(_ink);
              _ink = color;
            });
        },
        onLibrary: (library) {
          if (mounted)
            setState(() {
              _library = library;
              if (_stamp != null && library.byId(_stamp!.id) == null) {
                _stamp = null;
                _lastPaint = _Tool.wash;
                if (_tool == _Tool.stamp) _tool = _Tool.pen;
              }
            });
        },
        directory: widget.brushDirectory!,
        selected: _tool == _Tool.stamp
            ? _stamp?.id
            : _tool == _Tool.wash
            ? _nativeWash.id
            : null,
      ),
    );
    if (!mounted || picked == null) return;
    // Keep the exact snapshot that supplied the selection. A late initial
    // load must never replace it or hide a newly imported tip's group.
    _library = picked.$2;
    _selectTip(picked.$1, refresh: true);
  }

  Future<void> _compactTips(String? id, BuildContext slot) async {
    final library = _library;
    final group = id == null ? null : library?.category(id);
    if (library == null || group == null) return _pickTip();
    final tips = library.groups[group]!;
    final prefs = library.preferences;
    final openLibrary = Object();
    final selected = await showGeneralDialog<Object>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 130),
      pageBuilder: (panel, _, _) => LayoutBuilder(builder: (overlay, constraints) {
        final size = MediaQuery.sizeOf(overlay);
        final vertical = size.width > size.height && size.height >= 320;
        final dock = _dockAnchor?.findRenderObject() as RenderBox?;
        final tile = slot.mounted ? slot.findRenderObject() as RenderBox? : null;
        if (dock == null || !dock.hasSize || tile == null || !tile.hasSize) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (panel.mounted && ModalRoute.isCurrentOf(panel) == true) {
              Navigator.pop(panel);
            }
          });
          return const SizedBox.shrink();
        }
        final center = tile.localToGlobal(tile.size.center(Offset.zero));
        final edge = dock.localToGlobal(vertical
            ? dock.size.centerRight(Offset.zero)
            : dock.size.topCenter(Offset.zero));
        return anchoredTipPanel(
          p: vertical ? Offset(edge.dx, center.dy) : Offset(center.dx, edge.dy),
          vertical: vertical,
          content: (_, _, _, _, _) => Column(
            children: [
              CompactTipHeader(
                name: prefs.groupLabel(group),
                expand: () => Navigator.pop(panel, openLibrary),
                onRename: !prefs.categories.containsKey(group)
                    ? null
                    : (next) {
                        prefs.renameCategory(group, next);
                        setState(() => _library = AdaptiveTips.from(prefs));
                        unawaited(
                          prefs.save().catchError((Object _) {
                            if (mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Could not save tip changes.'),
                                ),
                              );
                          }),
                        );
                        Navigator.pop(panel);
                      },
              ),
              Expanded(
                child: CompactTipPages(
                  tips: tips,
                  active: id!,
                  names: prefs.showTipNames,
                  onSelect: (tip) => Navigator.pop(panel, tip),
                  page: tips.indexWhere((t) => t.id == id) ~/ 6,
                  onPage: (_) {},
                  revision: 0,
                ),
              ),
            ],
          ),
        );
      }),
    );
    if (!mounted || selected == null) return;
    if (identical(selected, openLibrary)) return _pickTip();
    if (selected is LibraryBrush) _selectTip(selected);
  }

  void _selectTip(LibraryBrush picked, {bool refresh = false}) {
    if (_busy || _surface.currentState?.drawing == true) return;
    // One width/opacity slot for the native Wash button and its library row.
    // Retain the stamp slot in existing documents until a different tip is chosen.
    if (picked.id == _nativeWash.id &&
        !(_tool == _Tool.stamp && _stamp?.id == picked.id)) {
      setState(() => _tool = _Tool.wash);
      return;
    }
    setState(() {
      if (refresh || _stamp?.id != picked.id) {
        _screenTools.remove(_Tool.stamp);
        final key = 'stamp:${picked.id}';
        if (_screenStamps.contains(key)) _screenTools.add(_Tool.stamp);
        _widths[_Tool.stamp] =
            _adjustments.sizes[key] ?? picked.size.clamp(.25, 65536).toDouble();
        _stamp = LibraryBrush.fromPackage(picked.package())
          ..opacity = _adjustments.opacities[key] ?? picked.opacity;
      }
      _tool = _Tool.stamp;
    });
  }

  void _startSizing(double _) {
    final pad = _surface.currentState;
    if (pad == null || pad.drawing || _busy) return;
    // A settings snapshot for the same isolated dab used by Pixel. No world
    // tiles are read, resized, painted or checkpointed by the adjustment.
    final sample = Sketch(width: 128, height: 128)
      ..tool = DrawingTool.pen
      ..libraryBrush = pad.widget.wash ? pad.widget.pigmentTip : null
      ..size = _canvasWidth
      ..color = _ink;
    sample.tips.useScreenSize = false;
    setState(() => _sizing = sample);
  }

  Widget _sizePreview(Sketch sample) => LayoutBuilder(
    builder: (context, constraints) {
      final width = sample.size;
      String format(double v) =>
          v < .1 ? '<0.1' : v.toStringAsFixed(v < 10 ? 1 : 0);
      final unit = Theme.of(context).platform == TargetPlatform.iOS
          ? 'pt'
          : 'dp';
      return TipAdjustmentPreview(
        doc: sample,
        center: _center,
        canvasScale: _zoom,
        viewport: constraints.biggest,
        angle: 0,
        geometry: sample.libraryBrush == null,
        screenLocked: _screen,
        readout: '${format(width)} canvas · ${format(width * _zoom)} $unit',
      );
    },
  );

  // The old engine-specific shortcut row is replaced by one tip shelf.
  // Existing analytic pen and native watercolor recipes remain real tips;
  // the rectangle remains an editing tool in More, not a brush shortcut.
  Widget _widthRail(Widget rail) => SizeCamera(
    read: () {
      final p = _surface.currentState;
      if (_screen || _busy || p == null || !p.canSizeCamera) return null;
      final size = p.context.size!;
      return (
        tip: (_tool, _stamp?.id),
        width: _canvasWidth,
        scale: p.zoom,
        minimum: 1 / 4096,
        maximum: 4096.0,
        anchor: size.center(Offset.zero),
        world: p.center,
        bounds: Offset.zero & size,
        angle: 0.0,
      );
    },
    apply: (scale) {
      _surface.currentState!.sizeCamera(scale);
      if (mounted) setState(() {});
    },
    child: KeyedSubtree(key: const ValueKey('hybrid-width'), child: rail),
  );

  Widget _adaptiveDock() {
    final vertical = _side;
    final axis = vertical ? Axis.vertical : Axis.horizontal;
    final width = _widths[_tool]!;
    final rating = _tool.grade == WorldGrade.scalable ? 'Scalable' : 'Adaptive';
    final label = width.toStringAsFixed(width < 10 ? 1 : 0);
    final active = _tool == _Tool.stamp ? _stamp : null;
    final nativeWash = _nativeWash;
    final shelf = <LibraryBrush>[
      if (active != null) _library?.byId(active.id) ?? active,
      for (final (tip, reason)
          in _library?.rows ?? const <(LibraryBrush, String?)>[])
        if (reason == null && tip.id != active?.id && tip.id != nativeWash.id)
          tip,
    ];
    Widget tile(BuildContext slot, {
      required Key key,
      required bool selected,
      required String name,
      required VoidCallback select,
      required Widget sample,
      String? groupTip,
    }) => SizedBox(
      width: vertical ? null : 65,
      height: vertical ? 54 : null,
      child: Semantics(
        selected: selected,
        button: true,
        label: name,
        child: Tooltip(
          message: name,
          child: GestureDetector(
            key: key,
            behavior: HitTestBehavior.opaque,
            onTap: selected ? () => _compactTips(groupTip, slot) : select,
            onLongPressStart: (_) {
              _tipDrag.reset();
              _closeOnRelease = selected && _rails;
              if (!selected) select();
              setState(() => _rails = true);
            },
            onLongPressMoveUpdate: (e) {
              if (e.offsetFromOrigin.distance > 6) _closeOnRelease = false;
              _tipDrag.move(e.globalPosition);
            },
            onLongPressEnd: (_) {
              _tipDrag.finish();
              if (_closeOnRelease) setState(() => _rails = false);
            },
            onLongPressCancel: _tipDrag.finish,
            child: Container(
              margin: const EdgeInsets.all(2),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: selected ? canvasAccent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: TipDockReadout(
                value: _tipValue,
                selected: selected,
                name: _library?.preferences.showTipNames == true ? name : null,
                child: sample,
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: vertical ? (_rails ? 110 : 66) : 640,
          maxHeight: 640,
        ),
        child: CanvasDock(
          vertical: vertical,
          status: vertical
              ? null
              : Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${active?.name ?? _tool.label} · $rating · $label ${_screen ? 'screen' : 'canvas'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
          adjustments: !_rails
              ? null
              : precisionTipRails(
                  tips: _adjustments,
                  adjustmentId: _tipId,
                  unit: _screen
                      ? (Theme.of(context).platform == TargetPlatform.iOS
                            ? 'pt'
                            : 'dp')
                      : 'px',
                  minSize: .25,
                  maxSize: 65536,
                  readSize: () => _widths[_tool]!,
                  writeSize: (value) {
                    _widths[_tool] = value;
                    _adjustments.sizes[_tipId] = value;
                    _sizing?.size = _canvasWidth;
                  },
                  readOpacity: () => _opacity,
                  writeOpacity: _opacityChanged,
                  drag: _tipDrag,
                  dockAxis: axis,
                  wrapOpacity: (slider) => KeyedSubtree(
                    key: const ValueKey('hybrid-opacity'),
                    child: slider,
                  ),
                  adjustKey: const ValueKey('hybrid-adjust'),
                  onPreview: (text) => _tipValue.value = text,
                  onChanged: () => setState(() {}),
                  onFinished: _finishTip,
                ),
          child: SizedBox(
            height: vertical ? null : 50,
            child: Flex(
              direction: axis,
              children: [
                Expanded(
                  child: ListView.builder(
                    key: const ValueKey('adaptive-tip-shelf'),
                    scrollDirection: axis,
                    itemCount: shelf.length + 2,
                    itemBuilder: (_, index) => Builder(builder: (context) {
                      if (index == 0) {
                        return tile(context,
                          key: const ValueKey('hybrid-pen'),
                          selected: _tool == _Tool.pen,
                          name: _Tool.pen.label,
                          select: () => setState(() => _tool = _Tool.pen),
                          sample: const SpecimenFrame(
                            height: 36,
                            color: 0xffe6e5e3,
                            child: CustomPaint(painter: _RoundPenSpecimen()),
                          ),
                        );
                      }
                      if (index == 1) {
                        return tile(context,
                          key: const ValueKey('hybrid-wash'),
                          selected: _tool == _Tool.wash,
                          groupTip: nativeWash.id,
                          name: _Tool.wash.label,
                          select: () => setState(() => _tool = _Tool.wash),
                          sample: BrushSpecimen(
                            brush: nativeWash,
                            revision: 0,
                            height: 36,
                          ),
                        );
                      }
                      final tip = shelf[index - 2];
                      return tile(context,
                        key: ValueKey('adaptive-quick-${tip.id}'),
                        selected: active?.id == tip.id,
                        groupTip: tip.id,
                        name: tip.name,
                        select: () => _selectTip(tip),
                        sample: BrushSpecimen(
                          brush: tip,
                          revision: 0,
                          height: 36,
                        ),
                      );
                    }),
                  ),
                ),
                IconButton(
                  key: const ValueKey('hybrid-stamp'),
                  tooltip: 'Open Tip Library',
                  onPressed: _pickTip,
                  icon: const TipIcon(Icons.brush_outlined),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dock() {
    if (_hasLibrary) return _adaptiveDock();
    final width = _widths[_tool]!;
    final rating = _tool.grade == WorldGrade.scalable
        ? 'Scalable'
        : widget.adaptive
        ? 'Adaptive'
        : 'Hybrid';
    final label = width.toStringAsFixed(width < 10 ? 1 : 0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ChromeIsland(
          child: Row(
            children: [
              for (final tool in _Tool.values)
                if (tool != _Tool.stamp || _hasLibrary)
                  Semantics(
                    selected: tool == _tool,
                    child: IconButton(
                      key: ValueKey('hybrid-${tool.name}'),
                      tooltip: tool.label,
                      onPressed: tool == _Tool.stamp
                          ? _pickTip
                          : () => setState(() => _tool = tool),
                      color: _tool == tool ? canvasAccent : null,
                      icon: TipIcon(tool.icon, size: 22),
                    ),
                  ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 10, 0),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${_tool == _Tool.stamp ? _stamp!.name : _tool.label} · $rating · $label',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    Semantics(
                      label: 'Brush width',
                      child: SizedBox(
                        height: 38,
                        child: FineSlider(
                          key: const ValueKey('hybrid-width'),
                          min: math.log(.25),
                          max: math.log(65536),
                          value: math.log(width),
                          semanticFormatterCallback: (v) =>
                              math.exp(v).toStringAsFixed(1),
                          onChangeStart: _startSizing,
                          onChanged: (v) => setState(() {
                            final width = math.exp(v);
                            _widths[_tool] = width;
                            _sizing?.size = width;
                          }),
                          onChangeEnd: (_) => setState(() => _sizing = null),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    if (book == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: _openError == null
              ? const CircularProgressIndicator()
              : Text(_openError!),
        ),
      );
    }
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (pop, _) {
        if (!pop) _exit();
      },
      child: CanvasNoticeHost(
        dock: _noticeDock,
        child: Scaffold(
          body: CallbackShortcuts(
            bindings: {
              for (final ctrl in [true, false]) ...{
                SingleActivator(
                  LogicalKeyboardKey.keyZ,
                  control: ctrl,
                  meta: !ctrl,
                ): _undo,
                SingleActivator(
                  LogicalKeyboardKey.keyZ,
                  shift: true,
                  control: ctrl,
                  meta: !ctrl,
                ): _redo,
              },
              const SingleActivator(LogicalKeyboardKey.keyY, control: true):
                  _redo,
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  _surface.currentState?.cancelContact(),
            },
            child: Focus(
              autofocus: true,
              child: AbsorbPointer(
                absorbing: _busy,
                child: Stack(
                  key: const ValueKey('hybrid-ready'),
                  fit: StackFit.expand,
                  children: [
                    // The camera, hit coordinates and visible export all
                    // use the full window. Only controls need insets.
                    WorldPad(
                      key: _surface,
                      layerPreview: _planePreview,
                      onHiddenLayer: () => _notice(
                        'This layer is hidden or at 0% opacity. Open Layers to show it.',
                      ),
                      onFirstView: () {
                        if (_loading && mounted)
                          setState(() => _loading = false);
                      },
                      book: book,
                      initialCenter: _center,
                      initialZoom: _zoom,
                      onCamera: _cameraChanged,
                      wash: _tool == _Tool.wash || _tool == _Tool.stamp,
                      brush: _tool == _Tool.stamp
                          ? _stamp
                          : _hasLibrary && _tool == _Tool.wash
                          ? _nativeWash
                          : null,
                      onChord: _hasLibrary ? _chord : null,
                      rectangle: _tool == _Tool.rectangle,
                      width: _widths[_tool]!,
                      screenWidth: _screen,
                      color:
                          _hasLibrary &&
                              (_tool == _Tool.pen || _tool == _Tool.rectangle)
                          ? (_ink & 0xffffff) | ((_opacity * 255).round() << 24)
                          : _ink,
                      onError: _onError,
                    ),
                    if (_previewOpen && !_loading && _surface.currentState != null)
                      WorldPreview(
                        key: ObjectKey(book),
                        pad: _surface.currentState!,
                        ink: Color(_ink),
                        onRemove: () => setState(() => _previewOpen = false),
                      ),
                    if (_sizing case final sample?) _sizePreview(sample),
                    if (_loading)
                      ColoredBox(
                        color: canvasDesk,
                        child: Center(
                          child: _failed
                              ? const Text(
                                  'Could not load the canvas. Close and reopen this project.',
                                )
                              : const CircularProgressIndicator(
                                  semanticsLabel: 'Loading canvas',
                                ),
                        ),
                      ),
                    SafeArea(
                      minimum: EdgeInsets.only(
                        top: CanvasHeader.topInset(MediaQuery.of(context)),
                      ),
                      child: Column(
                        children: [
                          _header(book),
                          if (widget.views case final board?
                              when board.mode != null)
                            CanvasViewControls(
                              board: board,
                              id: board.selectedWorld,
                              command: _views,
                            ),
                          if (_side)
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: KeyedSubtree(
                                  key: _sideDock,
                                  child: _dock(),
                                ),
                              ),
                            )
                          else ...[
                            const Spacer(),
                            SizeChangedLayoutNotifier(
                              key: _noticeDock,
                              child: _dock(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (_busy && ModalRoute.isCurrentOf(context) == true)
                      const SafeArea(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: LinearProgressIndicator(minHeight: 2),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundPenSpecimen extends CustomPainter {
  const _RoundPenSpecimen();
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * .1, size.height * .63)
      ..quadraticBezierTo(
        size.width * .38,
        size.height * .18,
        size.width * .52,
        size.height * .57,
      )
      ..quadraticBezierTo(
        size.width * .71,
        size.height * .86,
        size.width * .9,
        size.height * .35,
      );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xffe6e5e3)
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RoundPenSpecimen oldDelegate) => false;
}
