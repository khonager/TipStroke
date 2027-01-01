import 'paper_preview.dart';
import 'text_tool.dart';
import 'app_accents.dart' show AppAccents;
import 'save_warning.dart';
import 'file_drops.dart';
import 'fill_gap_dialog.dart';
import 'media_import.dart';
import 'photo_import.dart';
import 'dart:typed_data';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'studio_activity.dart';
import 'export_destination.dart';
import 'dart:async';
import 'dart:developer' as dev;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, listEquals, kDebugMode, kReleaseMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart'
    show MethodChannel, Clipboard, ClipboardData, HardwareKeyboard, HapticFeedback, KeyUpEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'tip_icon.dart';
import 'package:path_provider/path_provider.dart';

import 'sketch.dart';
import 'vector_editor.dart';
import 'vector_source.dart';
import 'path_brush.dart';
import 'path_input.dart';
import 'vector_objects.dart';
import 'video_panel.dart';
import 'video_renderer.dart';
import 'video_playback.dart';
import 'artwork_export.dart';
import 'sprite_sheet_export.dart';
import 'color_tools.dart';
import 'color_pick_loupe.dart';
import 'drawing_palette.dart';
import 'brush_specimen.dart' show BrushSpecimen, PenNibSample;
import 'pixel_tip_preview.dart';
import 'fill_feedback.dart';
import 'tile_overview.dart';
import 'sketch_store.dart';
import 'copy_paint_layer.dart';
import 'timeline_panel.dart';
import 'frame_thumbnail.dart';
import 'photo_layer.dart';
import 'photo_motion_dialog.dart';
import 'stroke_filter.dart';
import 'shape_hold.dart';
import 'brush_library_panel.dart';
import 'tip_group_picker.dart';
import 'tip_library_actions.dart';
import 'gesture_options.dart';
import 'stylus_input.dart';
import 'tablet_buttons.dart';
import 'linux_pen.dart';
import 'stylus_hover.dart';
import 'desk_stroke.dart';
import 'processing_trail.dart';
import 'ink_mode.dart';
import 'ink_experiments.dart';
import 'ink_report.dart';
import 'ink_cases.dart';
import 'ink_metrics.dart';
import 'ink_phases.dart';
import 'ink_progress.dart';
import 'brush_performance_run.dart' show tipTest, tipTestHost;
import 'dart:convert' show base64Decode, utf8;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'gesture_panel.dart';
import 'brush_catalog.dart';
import 'brush_preferences.dart';
import 'tip_controls.dart';
import 'quick_tip_adjustments.dart';
import 'size_lock.dart';
import 'size_camera.dart';
import 'branch_picker.dart';
import 'tip_adjustment_stamp.dart';
import 'tool_dock.dart';
import 'laser_pointer.dart';
import 'icon_legend.dart';
import 'editor_chrome.dart';
import 'clone_stamp_panel.dart';
import 'canvas_preview.dart';
import 'canvas_presets.dart';
import 'canvas_diagnostics.dart';
import 'editor_log.dart';
import 'brush_aids_panel.dart';
import 'document_settings.dart';
import 'drawing_time.dart';
import 'blend_preview.dart';
import 'filter_dialogs.dart';
import 'replace_color_panel.dart';
import 'selection_geometry.dart';
import 'selection_panel.dart';
import 'selection_transform_editor.dart';
import 'gallery_page.dart';
import 'gallery_store.dart' show SampleEdit, ProjectMode, GalleryProject;
import 'prototype_project.dart' show PrototypeProject;
import 'prototype_links.dart' show PrototypeLinks;
import 'display_rotation.dart';
import 'display_edges.dart';
import 'editor_panel.dart';
import 'last_stroke_panel.dart';
import 'character_panel.dart';
import 'page_book.dart';
import 'page_history.dart';
import 'prototype_route.dart';
import 'page_browser.dart';
import 'page_exchange.dart';
import 'gallery_vault.dart';
import 'gallery_thumbnail.dart';
import 'gallery_manifest.dart';
import 'progress_recording.dart';
import 'progress_replay.dart';
import 'motion_export.dart';
import 'quick_fit_pinch.dart';
import 'layer_thumbnail.dart';

part 'ink_device.dart';
part 'canvas_views.dart';
part 'vector_layer_actions.dart';
part 'svg_tip_controls.dart';
part 'svg_display.dart';

void main() => runApp(const InkLab());

void _showIcons(BuildContext context) => showIconLegend(
  context,
  (file, number) => DrawingPage(
    sketchFile: file,
    brushDirectory: file.parent.parent,
    title: 'Icon #$number',
    iconDraft: true,
  ),
);

class InkLab extends StatefulWidget {
  const InkLab({super.key});

  @override
  State<InkLab> createState() => _InkLabState();
}

class _InkLabState extends State<InkLab> {
  final _drawingRoutes = DrawingRouteObserver();
  IconLibrary? _icons;

  @override
  void initState() {
    super.initState();
    loadIconLibrary().then((library) {
      if (mounted) setState(() => _icons = library);
    });
  }

  @override
  void dispose() {
    _icons?.dispose();
    _drawingRoutes.active.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gallery = GalleryPage(
      openIcons: _showIcons,
      incomingProjects: Platform.isAndroid || Platform.isIOS
          ? const MethodChannel('dev.tipstroke/incoming-projects')
          : null,
      editor: galleryEditor,
    );
    return IconScope(
      notifier: _icons,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'TipStroke',
        navigatorObservers: [_drawingRoutes],
        builder: (_, child) => VaultShield(
          child: EditorDisplay(active: _drawingRoutes.active, child: child!),
        ),
        theme: tipStrokeTheme(),
        // Files arrive through the project channel. Always start in one gallery.
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/'),
            builder: (_) => StationaryViewport(child: gallery),
          ),
        ],
        routes: {'/': (_) => StationaryViewport(child: gallery)},
      ),
    );
  }
}

typedef _ToolChoice = ({
  DrawingTool tool,
  InkNib nib,
  PixelTip? pixel,
  bool pixelEraser,
  LibraryBrush? brush,
  LibraryBrush? eraser,
  DrawingAction? action,
  String? colorAction,
});

typedef _PageCamera = ({double zoom, double rotation, Offset pan, int fittedTurns});

class BookEditor extends StatefulWidget {
  const BookEditor({super.key, required this.book, required this.title});
  final PageBook book;
  final String title;
  @override
  State<BookEditor> createState() => _BookEditorState();
}

class _BookEditorState extends State<BookEditor> {
  int revision = 0;
  final history = PageHistory();
  final cameras = <String,_PageCamera>{};
  @override
  Widget build(BuildContext context) => DrawingPage(
    key: ValueKey(revision),
    title: widget.title,
    sketchFile: widget.book.artwork(widget.book.currentId),
    book: widget.book,
    mode: widget.book.sharedPages ? ProjectMode.comic : null,
    pageCameras: cameras,
    pageHistory: history,
    brushDirectory: widget.book.directory.parent.parent,
    onPageChange: () => setState(() => revision++),
  );
}

class DrawingPage extends StatefulWidget {
  const DrawingPage({
    super.key,
    this.canvasSession,
    this.sketchFile,
    this.drawingTime,
    this.mode,
    this.book,
    this.pageCameras,
    this.pageHistory,
    this.onPageChange,
    this.brushDirectory,
    this.title = 'Flutter drawing lab',
    this.iconDraft = false,
    this.glyphGuide,
  });
  final bool iconDraft;
  final String? glyphGuide;
  final _CanvasEditorState? canvasSession;
  final File? sketchFile;
  final DrawingTime? drawingTime;
  final ProjectMode? mode;
  final PageBook? book;
  final Map<String,_PageCamera>? pageCameras;
  final PageHistory? pageHistory;
  final VoidCallback? onPageChange;
  final Directory? brushDirectory;
  final String title;
  @override
  State<DrawingPage> createState() => _DrawingPageState();
}

typedef _TipDrop = ({bool erase, LibraryBrush? brush, PixelTip? pixel, DrawingTool tool});

class _DrawingPageState extends State<DrawingPage> with WidgetsBindingObserver {
  DrawingTime? _time;
  bool _foreground = WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool _onTop = false;

  void _interaction() {
    if (_foreground && _onTop && !exiting && !turningPage &&
        _replay == null && !animationPlaying && store != null) {
      _time?.interact();
    }
  }

  late final parked = widget.book == null ? null : widget.pageHistory?.take(widget.book!.currentId);
  Object? _lastStep;
  late final doc = parked?.doc ?? (Sketch()
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..color = 0xff25232b);
  final tiltDegrees = ValueNotifier<int?>(null);
  int _brushPreviewRevision = 0, _libraryPreviewRevision = 0;
  final _tunedTipRevisions = <String, int>{};
  final zoomPercent = ValueNotifier(100);
  final inkProgress = InkProgress();
  final layerThumbnails = LayerThumbnailCache();
  final frameThumbnails = FrameThumbnailCache();
  Timer? _thumbnailWarmup;
  final _canvasContacts = <int>{};

  bool _tipControlsOpen = false;
  PathBrushKind _pathPen = PathBrushKind.pen;
  bool get _tipDockAvailable =>
      ready && !_controlsHidden && !_transformingPhoto && _strokeViewport == null;

  // Keep the user's choice while a tool without adjustments is active.
  Object? get _adjustingTip {
    if (!_tipControlsOpen || !ready) return null;
    if (_drawingTipSelected) return doc.onPathLayer ? _pathPen : _drawingTipId ?? 'current-tip';
    if (_eraserSelected) return DrawingTool.eraser;
    final tray = _activeTrayTool;
    if (doc.onPathLayer && tray != TrayTool.lassoFill) return null;
    return tray != null && tray.adjustsTip ? tray : null;
  }
  late final _tipDrag = TipPanelDrag(
    onAdjust: (anchor) {
      final paper = surface.currentState;
      if (paper?.active != null) return;
      _clearTipPreview();
      _adjustTip(fromRail: true, anchor: anchor);
    },
    beforeResize: () => surface.currentState?.prepareResize(),
    sizeRail: (child) => SizeCamera(
      read: () {
        final p = surface.currentState;
        if (p == null || p.active != null || p.pointers.isNotEmpty || p.navigating || p.fitStart != null ||
            p.widget.navigationOnly || doc.wetStroke || _awaitingInk ||
            !doc.supportsScreenSize || doc.tips.useScreenSize) return null;
        final scale = p.base * p.zoom;
        final density = View.of(p.context).devicePixelRatio;
        final anchor = p.sizeAnchor;
        return (tip: doc.adjustmentId, width: doc.diameterAtScale(scale),
          scale: scale, minimum: .08 / density, maximum: 256 / density,
          anchor: anchor, world: p.logical(anchor), bounds: p._fitViewport,
          angle: p.rotation);
      },
      apply: (scale) {
        final p = surface.currentState!;
        final anchor = p.sizeAnchor;
        p._navigate(anchor, anchor, scale / (p.base * p.zoom), 0, sizing: true);
      },
      child: child,
    ),
    adjustAfterInk: _adjustAfterInk,
    onPenHover: () {
      if (defaultTargetPlatform != TargetPlatform.android) return;
      _penOverRail = true;
      _hideTipPreview?.cancel();
      _hideTipPreview = Timer(_hoverTimeout, _clearTipPreview);
    },
  );
  final _tipValue = ValueNotifier<String?>(null);
  Timer? _hideTipPreview, _hideTipName;
  bool _penOverRail = false;
  final _tipName = ValueNotifier<String?>(null);
  final _layerMessage = ValueNotifier<String?>(null);
  static const _deskTapSlop = 8.0;
  PointerDownEvent? _emptyTap;

  bool _outsidePaper(Offset global) {
    final canvas = surface.currentState;
    final box = surface.currentContext?.findRenderObject();
    return canvas != null &&
        box is RenderBox &&
        !canvas.canvasBounds.contains(
          canvas.logical(box.globalToLocal(global)),
        );
  }

  void _moveCanvasContact(PointerMoveEvent event) {
    _playbackTap.move(event.pointer, event.position);
    final down = _emptyTap;
    if (down != null &&
        (event.position - down.position).distance > _deskTapSlop) {
      _emptyTap = null;
    }
  }

  void _beginCanvasContact(PointerEvent event) {
    if (event is PointerDownEvent) {
      _clearTipPreview();
      _clearTipName();
      surface.currentState?.fillFeedback.endRetraction();
    }
    if (animationPlaying &&
        !doc.guides.recording &&
        !doc.liveRecording &&
        event is PointerDownEvent &&
        event.buttons == kPrimaryButton) {
      _playbackTap.down(event.pointer, event.position, event.timeStamp);
    } else {
      _playbackTap.clear();
    }
    // A visible tip picker owns the first desk tap. Never also close the
    // adjustment rail or switch away from Eraser with that same contact.
    _emptyTap =
        !_replacing && (_adjustingTip != null || (ready && _eraserSelected)) &&
            _groupPanel.currentContext == null &&
            _canvasContacts.isEmpty &&
            event is PointerDownEvent &&
            event.buttons == kPrimaryButton &&
            _outsidePaper(event.position)
        ? event
        : null;
    _canvasContacts.add(event.pointer);
    _thumbnailWarmup?.cancel();
    layerThumbnails.pauseBackground(true);
  }

  void _endCanvasContact(PointerEvent event) {
    final down = _emptyTap;
    _emptyTap = null;
    if (down != null &&
        event is PointerUpEvent &&
        down.pointer == event.pointer &&
        event.timeStamp - down.timeStamp < kLongPressTimeout &&
        (event.position - down.position).distance <= _deskTapSlop &&
        _outsidePaper(event.position)) {
      _closeTipControls();
      final paper = surface.currentState;
      if (paper != null && _eraserSelected && !paper.widget.navigationOnly &&
          paper.temporaryOriginal == null &&
          (down.kind != PointerDeviceKind.touch ||
              paper.widget.gestures.drag != FingerDrag.disabled) &&
          event.timeStamp - down.timeStamp <= const Duration(milliseconds: 350)) {
        _afterErase();
      }
    }
    final taps = _playbackTap.up(
      event.pointer,
      event.timeStamp,
      cancelled: event is! PointerUpEvent,
    );
    if (taps == 1) _timelineKey.currentState?.pausePlayback();
    if (_canvasContacts.remove(event.pointer) && _canvasContacts.isEmpty) {
      if (_pendingTurn != null) _scheduleTurn();
      _warmLayerThumbnails();
    }
  }
  final _previewDock = PreviewDock();
  final _references = <ReferenceImage>[];

  Future<void> _addReference() async {
    try {
      final reference = await ReferenceImage.pick();
      if (reference == null) return;
      if (!mounted) {
        reference.image.dispose();
        return;
      }
      setState(() => _references.add(reference));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open image reference. $error')),
      );
    }
  }

  final _canvasPreview = GlobalKey<CanvasPreviewState>();
  final _previewRevision = ValueNotifier(0);
  PhotoTransformSession? _photoSession;
  final _replacement = GlobalKey<ReplaceColorState>();
  List<int>? _replacementColors;
  bool get _replacing => _replacementColors != null;

  void _endReplacement(bool applied) {
    setState(() => _replacementColors = null);
    if (applied) {
      surface.currentState?._schedule();
      _changed();
    }
  }

  bool get _transformingPhoto => _hidePhotoChrome || _photoSession != null;
  bool _previewOpen = false, _controlsHidden = false, _hidePhotoChrome = false;
  final _deskKey = GlobalKey();
  final _panelSpace = GlobalKey();
  final _colorsButton = GlobalKey();
  final _tipButtons = <String, GlobalKey>{};
  BuildContext? get _currentTipAnchor {
    final category = _activeCategory;
    if (category != null && brushPrefs?.categoryDefaults[category] == _drawingTipId) {
      final anchor = _tipButtons[BrushPreferences.categorySection(category)]?.currentContext;
      if (anchor != null) return anchor;
    }
    return _tipButtons[_drawingTipId ?? 'current-tip']?.currentContext;
  }
  final _folderAnchor = GlobalKey();
  final _groupPanel = GlobalKey();
  final _canvasHeader = GlobalKey();
  final _noticeDock = GlobalKey();
  final _groupPages = <String, int>{};
  final _shortcutScroll = ScrollController();
  static const _stripInset = 3.0;
  String? _libraryTip;
  (ScrollPosition, int, double, double, double)? _revealedSlot;

  // The dock is lazy. A distant group's button may have no context yet.
  // Resolve its index from the rendered list, then use only this viewport.
  void _revealLibraryTip(int index, double extent) {
    final id = _libraryTip;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _libraryTip != id || _drawingTipId != id ||
          !_drawingTipSelected || _shortcutScroll.positions.length != 1) return;
      final p = _shortcutScroll.position;
      if (!p.hasContentDimensions || !p.hasViewportDimension) return;
      final slot = (p, index, extent, p.viewportDimension, p.maxScrollExtent);
      if (_revealedSlot == slot) return;
      _revealedSlot = slot;
      final start = _stripInset + index * extent;
      final end = start + extent;
      final target = math.min(start, math.max(p.pixels, end - p.viewportDimension))
          .clamp(p.minScrollExtent, p.maxScrollExtent);
      if (target == p.pixels) {
        // A second selection can already be visible during the first animation.
        if (p.isScrollingNotifier.value) p.jumpTo(target);
      } else if (MediaQuery.disableAnimationsOf(context)) {
        p.jumpTo(target);
      } else {
        p.animateTo(target, duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic);
      }
    });
  }

  String? _openGroup, _activeCategory, _eraserCategory;
  final _eraserPages = <String, int>{};
  bool _expandedTips = false;
  int _tipNavigation = 0;
  void _dismissGroup() => setState(() {
    _openGroup = null;
    _expandedTips = false;
  });
  final _eraserButton = GlobalKey();
  final _toolsButton = GlobalKey();
  final _canvasActionsButton = GlobalKey();
  // The menu itself never edits a layer. Opening it should not force the
  // whole lifted stroke through a pointer callback. Commands fence below.
  bool _openingActions(Offset position) {
    if (surface.currentState?.viewportDraining != true) return false;
    final box = _canvasActionsButton.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize &&
        box.size.contains(box.globalToLocal(position));
  }

  Rect? _strokeViewport;
  CanvasMeasurements? _measurements;

  late final stylusHost = StylusHost(
    _hostShortcut,
    onWindowModeChanged: _refreshWindowHandle,
    onHoverExit: () {
      if (_penOverRail) _clearTipPreview();
      surface.currentState?._clearStylusHover();
    },
    onHoverAlive: () => surface.currentState?._refreshHoverExpiry(),
    useSystemPencilActions: () => (brushPrefs?.gestures ?? initialGestures).systemPencilActions,
  );
  DrawingTool lastDrawingTip = DrawingTool.pen;
  String? get _drawingTipId => lastDrawingTip == DrawingTool.pencil
      ? null
      : doc.pixelTip?.id ?? doc.libraryBrush?.id;
  bool get _drawingTipSelected =>
      _transform == null && colorAction == null &&
      drawingAction == null &&
      (doc.tool == DrawingTool.pen || doc.tool == DrawingTool.pencil);
  bool get _eraserSelected =>
      _transform == null && colorAction == null &&
      drawingAction == null &&
      doc.tool == DrawingTool.eraser;

  _ToolChoice? previousTool, _beforeEraser;
  // Null means Draw. Navigation and retouch tools don't consume the ink.
  TrayTool? _lastInkTool;
  _ToolChoice get _toolChoice => (
    tool: doc.tool,
    nib: doc.nib,
    pixel: doc.pixelTip,
    pixelEraser: doc.usePixelEraser,
    brush: doc.libraryBrush,
    eraser: doc.eraserBrush,
    action: drawingAction,
    colorAction: colorAction,
  );
  void _changeTool(VoidCallback change) {
    _leaveLayerPicker();
    _resetWand();
    _finishTransform();
    final before = _toolChoice;
    _clearTipPreview();
    setState(() {
      colorAction = null;
      _pathDetail = null;
      doc.colorPushTip = false;
      drawingAction = null;
      change();
      final active = _activeTrayTool;
      if (active != null) _lastTrayTool = active;
      if (_drawingTipSelected || active == TrayTool.lassoFill || active == TrayTool.fill) {
        _lastInkTool = active;
      }
    });
    if (_eraserSelected && (before.tool != DrawingTool.eraser ||
        before.action != null || before.colorAction != null)) {
      _beforeEraser = before;
    } else if (drawingAction == DrawingAction.strokeEraser && before.action != drawingAction) {
      _beforeEraser = before;
    }
    if (_toolChoice != before) previousTool = before;
    _clearTipName();
    _tipName.value = _drawingTipSelected || _eraserSelected
        ? doc.activeBrush?.name ?? doc.activePixelTip?.label ??
            (_eraserSelected ? 'Round eraser' : doc.tool == DrawingTool.pencil
                ? 'Sketch pencil' : penNibLabels[doc.nib])
        : null;
    if (_tipName.value != null && doc.vectorSource(doc.activeLayer) != null) {
      _tipName.value = _eraserSelected ? 'SVG · Erase whole paths' : _pathLabel;
    }
    if (_tipName.value != null) {
      _hideTipName = Timer(const Duration(milliseconds: 900), () => _tipName.value = null);
    }
  }

  void _afterErase({bool? changed}) {
    if (!_eraserSelected && drawingAction != DrawingAction.strokeEraser) return;
    final g = brushPrefs?.gestures ?? initialGestures;
    // A navigation tap has no stroke, even when it lands on blank paper.
    if (!(changed != null && g.oneStrokeEraser) &&
        !(changed != true && g.returnOnEmptyErase)) return;
    if (_beforeEraser case final choice?) _usePreviousTool(returning: choice);
  }

  Future<void> _usePreviousTool({_ToolChoice? returning}) async {
    if (_awaitingInk && !await _afterInk()) return;
    final previous = returning ?? previousTool;
    if (previous == null) return;
    if (doc.hasFloatingMove && await surface.currentState?.placeMove() != true) return;
    if (!mounted) return;
    if (returning == null) surface.currentState?.abort();
    _changeTool(() {
      doc.tool = previous.tool;
      doc.nib = previous.nib;
      doc.pixelTip = previous.pixel;
      if (returning == null) doc.usePixelEraser = previous.pixelEraser;
      doc.libraryBrush = previous.brush;
      if (returning == null) doc.eraserBrush = previous.eraser;
      drawingAction = previous.action;
      doc.colorPushTip = drawingAction == DrawingAction.colorPush;
      colorAction = previous.colorAction;
      if (doc.tool == DrawingTool.pen || doc.tool == DrawingTool.pencil)
        lastDrawingTip = doc.tool;
      doc.restorePaintSize();
      brushPrefs?.penNib = doc.nib.name;
      brushPrefs?.penId = doc.libraryBrush?.id;
      brushPrefs?.eraserId = doc.usePixelEraser ? null : doc.eraserBrush?.id;
    });
    if (returning == null) _saveBrushPreferences();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) == true;
    _onTop = current;
    if (!current) _time?.pause();
    stylusHost.setActive(current);
    if (!current) surface.currentState?._clearStylusHover();
    final route = ModalRoute.of(context);
    if (route is PrototypeDrawingRoute && route.landscape != null) {
      final next = MediaQuery.orientationOf(context);
      if (_prototypeWindow == null) {
        _viewTurn = route.startRotated;
      } else if (_prototypeWindow != next && current) {
        _pendingTurn = next;
        _scheduleTurn();
      }
      _prototypeWindow = next;
    }
  }

  Orientation? _prototypeWindow, _pendingTurn;
  bool _viewTurn = false;
  bool _switchingLayout = false;

  // Don't re-map the coordinate system under a live pointer. Switch files
  // through the ordinary save/exit path, and only on an actual axis change.
  void _scheduleTurn() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !ready || _pendingTurn == null ||
          _canvasContacts.isNotEmpty || _switchingLayout) return;
      final orientation = _pendingTurn!;
      _pendingTurn = null;
      final route = ModalRoute.of(context);
      if (route is! PrototypeDrawingRoute || !route.isCurrent ||
          !_canDrop || _replay != null || _replacing || _transform != null ||
          _photoSession != null || doc.hasFloatingMove || doc.region != null ||
          doc.liveRecording || exiting) return;
      final turn = (orientation == Orientation.landscape) != route.landscape;
      if (!route.hasOtherLayout) {
        // Only the camera turns. No alternate or gallery rotation is saved.
        route.reopenFor = orientation;
        if (turn != _viewTurn) {
          setState(() => _viewTurn = turn);
          if (turn) _layerNotice('Rotated view · editing original');
        }
        return;
      }
      if (!turn) return;
      setState(() => _switchingLayout = true);
      try {
        await _returnToBoard();
        if (!route.isActive || !route.isCurrent) {
          route.reopenFor = _pendingTurn ?? orientation;
        }
      } finally {
        if (mounted && route.isCurrent) setState(() => _switchingLayout = false);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _hostShortcut(String shortcut, int? timeMs) async {
    if (_awaitingInk && !await _afterInk()) return;
    if (!mounted ||
        !ready ||
        _replacing ||
        exiting ||
        _blockingFill ||
        committingLayer ||
        ModalRoute.isCurrentOf(context) != true)
      return;
    final paper = surface.currentState;
    if (paper == null) return;
    switch (shortcut) {
      case 'primary':
      case 'secondary':
        paper.performButton(
          primary: shortcut == 'primary',
          via: StylusDelivery.androidKey,
          timeMs: timeMs ?? 0,
        );
      case 'motionPrimary':
      case 'motionSecondary':
        paper.performButton(
          primary: shortcut == 'motionPrimary',
          via: StylusDelivery.androidButton,
          timeMs: timeMs ?? 0,
        );
      case 'toggleEraser':
        paper.finishPenContact();
        _shortcut(PenShortcut.eraser, Offset.zero);
      case 'previousTool':
        paper.finishPenContact();
        _usePreviousTool();
      case 'colors':
        paper.finishPenContact();
        _openColors();
      case 'tools':
        paper.finishPenContact();
        _openDrawingTools();
      case 'sizeUp':
      case 'sizeDown':
        _tipDrag.stepSize(shortcut == 'sizeUp');
      case 'sizeFinished':
        _finishTipAdjustment();
      case 'adjustTip':
        paper.finishPenContact();
        _adjustTip();
    }
  }

  StreamSubscription<String>? _tabletPresses;

  bool _tabletButton(String key, {bool repeat = false}) {
    final action = brushPrefs?.gestures.tabletButtons[key];
    final paper = surface.currentState;
    if (action == null || paper == null || !ready || exiting ||
        ModalRoute.isCurrentOf(context) != true) return false;
    if (!repeat) {
      if (action == PenShortcut.layerPicker && paper.pointers.isNotEmpty) return true;
      paper.finishPenContact();
      _shortcut(action, paper.lastPenPoint ?? const Offset(-1, -1));
    }
    return true;
  }

  @override
  void didHaveMemoryPressure() {
    widget.pageHistory?.releasePages();
    _thumbnailWarmup?.cancel();
    layerThumbnails.releaseUnused();
    frameThumbnails.releaseUnused();
  }

  @override
  void dispose() {
    _time?.pause();
    _shortcutScroll.dispose();
    _blending.dispose();
    _photoSession?.cancel();
    doc.clearStrokeSession();
    _transform?.dispose();
    FileDrops.remove(context);
    WidgetsBinding.instance.removeObserver(this);
    _tabletPresses?.cancel();
    clipPlayback.dispose();
    stylusHost.setActive(false);
    stylusHost.setDrawingFocus(null);
    _paletteTimer?.cancel();
    _drawingColors.dispose();
    _previewMean.dispose();
    _hideTipPreview?.cancel();
    _tipValue.dispose();
    _hideTipName?.cancel();
    _tipName.dispose();
    _layerMessage.dispose();
    _clearFillHover();
    _pendingFill?.cancel();
    _editableFill?.cancel();
    zoomPercent.dispose();
    inkProgress.dispose();
    tiltDegrees.dispose();
    _thumbnailWarmup?.cancel();
    layerThumbnails.dispose();
    frameThumbnails.dispose();
    for (final reference in _references) {
      reference.image.dispose();
    }
    _previewRevision.dispose();
    super.dispose();
  }

  bool? timelinePreference;
  bool get _hasViews => widget.canvasSession?.board != null;
  bool get _allowsTimeline => widget.mode == null && !_hasViews || widget.mode == ProjectMode.animation;
  bool get timelineVisible => _allowsTimeline && (timelinePreference ?? (widget.mode == ProjectMode.animation || doc.hasAnimationTimeline));
  bool animationPlaying = false;
  final clipPlayback = ClipPlayback();
  Future<void> preferenceWrite = Future.value();
  final surface = GlobalKey<_PaperState>();
  final _timelineKey = GlobalKey<TimelinePanelState>();
  final _playbackTap = TouchChord();
  BrushPreferences? brushPrefs;
  late final Future<void> _brushesLoaded;
  bool finger = true;
  bool _selectionPanelOpen = true;
  SelectionTransform? _transform;
  PathDetail? _pathDetail;

  bool _implicitRegion = false;
  void _startTransform({bool implicit = false, Set<String>? hiddenParts}) {
    if (_transform != null) return;
    if (doc.vectorSource(doc.activeLayer) != null) {
      _transformSvg(doc.activeLayer, useSelection: true);
      return;
    }
    if (!doc.canTransformSelection()) return;
    surface.currentState?.abort();
    final source = implicit ? doc.region : doc.transformRegion();
    if (source == null) return;
    setState(() {
      _finishModification();
      _selectionPanelOpen = true;
      _implicitRegion = implicit;
      _lastTrayTool = TrayTool.transform;
      _transform = SelectionTransform(
        doc,
        source: source,
        hiddenParts: hiddenParts,
      );
    });
  }

  void _finishTransform({bool cancel = false}) {
    final tool = _transform;
    if (tool == null) return;
    _transform = null;
    final clearRegion = _implicitRegion && tool.current;
    final applied = !cancel && tool.apply(keepSelection: !clearRegion);
    if (clearRegion) {
      doc.region = null;
      // A character pose temporarily selects multiple layers. Do not leave
      // the next eraser stroke targeting the entire character.
      if (tool.hiddenParts != null) doc.selectLayer(doc.activeLayer);
    }
    tool.dispose();
    if (applied) {
      _changed();
    } else {
      setState(() {});
    }
  }

  int _wandRequest = 0;
  Future<void> _wandQueue = Future.value();

  final _wandParts = <PixelSelection>[];
  PixelSelection? _wandCombined;

  void _resetWand() {
    _wandRequest++;
    _wandParts.clear();
    _wandCombined = null;
  }

  // Finish earlier taps before testing membership for the next one.
  void _selectConnected(Offset point) {
    final request = _wandRequest, sketch = doc, generation = doc.generation;
    final layer = sketch.activeLayer, frame = sketch.selectedFrame;
    bool valid() => mounted && request == _wandRequest && identical(doc, sketch) &&
        sketch.generation == generation && sketch.activeLayer == layer &&
        sketch.selectedFrame == frame && sketch.tool == DrawingTool.select &&
        selectionShape == SelectionShape.wand && !sketch.hasFloatingMove && _transform == null;
    _wandQueue = _wandQueue.then((_) async {
      if (!valid()) return;
      final base = sketch.region;
      final x = point.dx.floor(), y = point.dy.floor();
      // Tapping a soft edge or repaired speck must remove the same region
      // as tapping its center. Sampling that pixel again could select a
      // different color or even the entire background.
      if (!identical(_wandCombined, base)) {
        _wandCombined = null;
        _wandParts.clear();
      }
      final hit = _wandParts.lastIndexWhere((part) => part.contains(x, y));
      if (hit >= 0) {
        _wandParts.removeAt(hit);
        PixelSelection? remaining;
        for (final part in _wandParts) {
          remaining = remaining?.combined(part, SelectionOperation.add) ?? part;
        }
        setState(() {
          sketch.region = _wandCombined = remaining;
          _finishModification();
        });
        return;
      }
      final region = await sketch.smartSelection(x, y, automatic: true,
          continueWork: () => valid() && identical(sketch.region, base));
      if (!valid() || !identical(sketch.region, base)) return;
      if (region == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tap inside a visible paint layer.')),
        );
        return;
      }
      final next = base == null ? region : base.combined(region,
          base.contains(x, y) ? SelectionOperation.subtract : SelectionOperation.add);
      setState(() {
        if (base == null || _wandCombined != null) {
          _wandParts.add(region);
          _wandCombined = next;
        }
        sketch.region = next.bounds.isEmpty ? null : next;
        _finishModification();
      });
    });
  }

  PixelSelection? _modifyingRegion;
  bool get _modifyingSelection =>
      _modifyingRegion != null && identical(_modifyingRegion, doc.region);

  void _finishModification() {
    _modifyingRegion = null;
    selectionOperation = SelectionOperation.replace;
  }
  SelectionShape selectionShape = SelectionShape.rectangle;
  SelectionOperation selectionOperation = SelectionOperation.replace;
  final initialGestures = GestureOptions();
  bool get _awaitingInk => surface.currentState?.viewportPending == true ||
      surface.currentState?._pathWork != null;
  Future<bool> _afterInk() async {
    final paper = surface.currentState;
    if (paper == null) return mounted;
    while (paper._pathWork != null) {
      final pending = paper._pathWork!;
      await pending;
      if (!mounted || !identical(paper, surface.currentState)) return false;
    }
    if (!paper.viewportPending) return mounted;
    return await paper.whenDry() && mounted && identical(surface.currentState, paper);
  }

  VoidCallback _startUndoHold() {
    void step() => _shortcut(PenShortcut.undo, Offset.zero);
    if (_awaitingInk) {
      bool requested = false;
      return () {
        if (requested && _awaitingInk) return;
        requested = true;
        step();
      };
    }
    if (_photoSession != null) return _photoSession!.cancel;
    if (MediaQuery.disableAnimationsOf(context) || filling) return step;
    final trails = doc.undoTrails();
    return () {
      final canvas = surface.currentState;
      final token = doc.undoToken;
      final trail = trails.remove(token);
      if (trail == null || canvas == null || filling || _transform != null ||
          canvas.active != null || canvas.shadow != null || doc.hasFloatingMove) {
        step();
        return;
      }
      final feedback = canvas.fillFeedback;
      feedback.clear();
      feedback.captureBackdrop(doc, canvas.images, canvas.versions,
          only: trail.tiles, tileOpacity: canvas.displayedTileOpacity);
      step();
      feedback.retract(doc, trail, identical(doc.redoToken, token));
    };
  }

  void _shortcut(PenShortcut action, Offset point) async {
    if (action == PenShortcut.none) return;
    if (_awaitingInk && !await _afterInk()) return;
    surface.currentState?.flushReleasedInk();
    if (action != PenShortcut.none) _interaction();
    if (_replacing) {
      if (action == PenShortcut.undo) _replacement.currentState?.cancel();
      return;
    }
    if (_photoSession != null && action == PenShortcut.undo) {
      _photoSession!.cancel();
      return;
    }
    if (_blockingFill || committingLayer || _transformingPhoto) return;
    switch (action) {
      case PenShortcut.none:
        return;
      case PenShortcut.nextTip:
        if (doc.onPathLayer) {
          final pens = _pathPens.keys.toList();
          await _selectPathPen(pens[(pens.indexOf(_pathPen) + 1) % pens.length]);
          return;
        }
        final groups = brushPrefs?.toolbarGroups.entries.toList();
        if (groups == null || groups.isEmpty || doc.hasFloatingMove) return;
        var current = groups.indexWhere((e) => e.key == _activeCategory);
        if (current < 0) current = groups.indexWhere((e) => e.value.id == _drawingTipId);
        final next = groups[(current + 1) % groups.length];
        _equipBrush(next.value, erasing: false, category: next.key);
      case PenShortcut.tipControls:
        if (!_tipDockAvailable) return;
        if (_adjustingTip != null) {
          _closeTipControls();
        } else if (_drawingTipSelected || _eraserSelected || _activeTrayTool?.adjustsTip == true) {
          setState(() => _tipControlsOpen = true);
        }
      case PenShortcut.eraser:
        _select(
          doc.tool == DrawingTool.eraser ? lastDrawingTip : DrawingTool.eraser,
        );
      case PenShortcut.undo:
        surface.currentState?.fillFeedback.endRetraction();
        if (_transform != null) { _finishTransform(cancel: true); return; }
        if (surface.currentState?.cancelMove() == true) return;
        if (surface.currentState?.cancelShadowPull() == true) return;
        if (widget.pageHistory != null) { _applyPageHistory(false); return; }
        if (doc.canUndo) {
          doc.undo();
          widget.book?.resolveColors(doc);
          _changed();
        }
      case PenShortcut.redo:
        surface.currentState?.fillFeedback.endRetraction();
        _finishTransform(cancel: true);
        if (widget.pageHistory != null) { _applyPageHistory(true); return; }
        if (doc.canRedo) {
          doc.redo();
          widget.book?.resolveColors(doc);
          _changed();
        }
      case PenShortcut.layerPicker:
        _pickLayer(point);
      case PenShortcut.pick:
        if (point.dx >= 0 &&
            point.dy >= 0 &&
            point.dx < doc.width &&
            point.dy < doc.height)
          _selectInk(
            doc.compositePixel(
              point.dx.floor(),
              point.dy.floor(),
              originalImageColors: colors.originalImageColors,
            ),
          );
    }
  }

  void _prepareIconTip() {
    doc.libraryBrush = null;
    doc.nib = InkNib.stabilized;
    doc.tips.useScreenSize = false;
    doc.changeTipSize(20);
    doc.tipOpacity = 1;
  }

  // The drawing and catalog load concurrently. A tiny canvas can already
  // be using a grid tool when its editable tip becomes available.
  void _resolveDrawingTips(BrushPreferences prefs) {
    if (doc.pixelTip case final pixel?) {
      final tip = prefs.brushes.where((b) => b.id == pixel.id &&
          !prefs.custom.contains(b.id) && !prefs.isHidden(b)).firstOrNull;
      if (tip != null) doc.libraryBrush = tip;
      doc.pixelTip = null;
    }
    doc.usePixelEraser = prefs.eraserId == null;
    doc.eraserBrush = prefs.eraserForPen(doc.libraryBrush);
    doc.restorePaintSize();
  }

  Future<void> _readBrushPreferences() async {
    final previews = layerThumbnails.options;
    final initial = previews.value;
    try {
      final support =
          widget.brushDirectory ??
          widget.sketchFile?.parent ??
          Directory(
            '${(await getApplicationSupportDirectory()).path}/flutter-ink-lab',
          );
      final result = await BrushPreferences.load(support);
      if (!mounted) return;
      if (result.gestures.rotateInApp) EditorDisplay.setAppRotation(context, true);
      setState(() {
        brushPrefs = result;
        doc.tips = result.tips;
        doc.libraryBrush = result.editorPen;
        _resolveDrawingTips(result);
        doc.nib =
            InkNib.values.where((n) => n.name == result.penNib).firstOrNull ??
            InkNib.direct;
        if (widget.iconDraft) _prepareIconTip();
        doc.restorePaintSize();
        finger = result.finger;
        doc.smudgeStrength = result.gestures.smudge;
      });
      // Layers can open while the library is still loading.
      void savePreviews() {
        result.layerPreviews = previews.value;
        _saveBrushPreferences();
      }
      if (previews.value == initial) {
        previews.value = result.layerPreviews;
      } else {
        savePreviews();
      }
      previews.addListener(savePreviews);
      stylusHost.setDrawingFocus(result.gestures.focusedDrawing);
    } catch (e) {
      if (mounted) setState(() => error = 'Tip library could not be opened.');
    }
  }

  void _clearTipName() {
    _hideTipName?.cancel();
    _hideTipName = null;
    _tipName.value = null;
    _layerMessage.value = null;
  }

  void _previewTipValue(String? value) {
    if (!mounted) return;
    _penOverRail = false;
    _hideTipPreview?.cancel();
    if (value == null) {
      if (_tipValue.value != null) {
        _hideTipPreview = Timer(
          const Duration(milliseconds: 300),
          _clearTipPreview,
        );
      }
    } else if (drawingAction != DrawingAction.lassoFill) {
      _clearTipName();
      _tipValue.value = value;
    }
  }

  void _clearTipPreview() {
    _penOverRail = false;
    _hideTipPreview?.cancel();
    _tipValue.value = null;
  }

  void _closeTipControls() {
    _clearTipPreview();
    if (_tipControlsOpen) setState(() => _tipControlsOpen = false);
  }

  Future<void> _holdTip(
    Object tip, {
    required bool Function() isSelected,
    required Future<void> Function() select,
  }) async {
    _tipDrag.reset();
    if (_adjustingTip == tip) {
      _closeTipControls();
      return;
    }
    if (!isSelected()) await select();
    if (mounted && isSelected()) setState(() => _tipControlsOpen = true);
  }

  void _moveTipAdjustment(Object tip, Offset position) {
    if (_adjustingTip == tip) _tipDrag.move(position);
  }

  void _tipAdjusted() {
    if (!mounted) return;
    setState(() {});
  }

  final _delayedAdjustments = <bool, VoidCallback>{};
  void _adjustAfterInk(bool size, VoidCallback change) {
    final paper = surface.currentState;
    if (paper != null && paper._buffersInk &&
        paper.active != null && paper._processing.pending) {
      paper.finishPenContact();
    }
    if (!_awaitingInk) {
      change();
      return;
    }
    final scheduled = _delayedAdjustments.containsKey(size);
    _delayedAdjustments[size] = change;
    if (scheduled) return;
    final tip = doc.activeBrush;
    final paths = doc.onPathLayer;
    _afterInk().then((valid) {
      final apply = _delayedAdjustments.remove(size);
      if (valid && paths == doc.onPathLayer && identical(tip, doc.activeBrush)) {
        apply?.call();
        _finishTipAdjustment();
      }
    });
  }

  void _finishTipAdjustment() {
    _previewTipValue(null);
    if (doc.tool == DrawingTool.pen && !doc.onPathLayer) brushPrefs?.sharePixelControls(doc.activeBrush);
    _saveBrushPreferences();
  }

  Future<void> _saveBrushPreferences() async {
    try {
      await brushPrefs?.save();
    } catch (e) {
      if (mounted) setState(() => error = 'Tip settings could not be saved.');
    }
  }

  Future<void> _equipBrush(LibraryBrush brush, {
    required bool erasing,
    String? category,
    bool fromLibrary = false,
  }) async {
    if (_awaitingInk && !await _afterInk()) return;
    if (_photoSession != null && !await _finishPhotoTransform()) return;
    if (doc.hasFloatingMove && await surface.currentState?.placeMove() != true) return;
    if (!mounted) return;
    final prefs = brushPrefs;
    if (prefs == null) return;
    if (doc.onPathLayer) {
      await _paintTipsForSvg();
      return;
    }
    _libraryTip = fromLibrary && !erasing ? brush.id : null;
    _revealedSlot = null;
    if (!erasing) {
      _activeCategory = null;
      if (category != null && (prefs.categories[category]?.contains(brush.id) == true ||
          BrushPreferences.automatic.containsKey(category))) {
        prefs.categoryDefaults[category] = brush.id;
        _activeCategory = category;
      }
    }
    surface.currentState?.abort();
    _changeTool(() {
      if (erasing) {
        doc.usePixelEraser = false;
        prefs.eraserId = brush.id;
        doc.eraserBrush = prefs.eraserTip;
      } else {
        doc.tool = lastDrawingTip = DrawingTool.pen;
        doc.pixelTip = null;
        prefs.penId = brush.id;
        doc.libraryBrush = brush;
        doc.eraserBrush = prefs.eraserForPen(brush);
      }
      doc.restorePaintSize();
    });
    _saveBrushPreferences();
  }

  // A suggested swatch should never recolor an entire linked layer.
  ValueChanged<int>? get _tipInkSelection =>
      doc.layerLinkedColor(doc.activeLayer) == null ? _selectInk : null;

  Future<void> _tuneBrush() async {
    if (_awaitingInk && !await _afterInk()) return;
    final brush = doc.activeBrush;
    if (brush == null || brushPrefs == null) return;
    surface.currentState?.abort();
    final saved = await tuneLibraryBrush(
      surface.currentContext ?? context,
      brush,
      finger,
      (v) => brushPrefs!.finger = finger = v,
      () {
        setState(() {
          doc.size = brush.size;
          _tunedTipRevisions[brush.id] = ++_brushPreviewRevision;
        });
      },
      color: doc.tool == DrawingTool.eraser ? 0xffffffff : doc.color,
      artistColors: colors,
      onInkSelected: doc.tool == DrawingTool.eraser ? null : _tipInkSelection,
      library: brushPrefs,
      canReplaceDefault: doc.tool != DrawingTool.eraser && brushPrefs!.ownsDefault(brush),
    );
    if (!mounted) return;
    if (saved && doc.tool == DrawingTool.pen) {
      brushPrefs!.sharePixelControls(brush);
      setState(() => doc.eraserBrush = brushPrefs!.eraserForPen(brush));
    }
    await _saveBrushPreferences();
  }

  SketchStore? store;
  String get _projectTitle => SampleEdit.titleFor(store, widget.title);
  ValueNotifier<ui.Image?>? _replay;
  ProgressRecording? recording;
  String? recordingError;
  Future<void>? writing;
  bool ready = false, pendingSave = false;
  bool _saveFailed = false, _rescuing = false;
  DateTime? _lastSaved;

  Future<void> _recoverSave({required bool copy}) async {
    if (_rescuing) return;
    setState(() => _rescuing = true);
    try {
      if (!copy) {
        await _flushPending();
        return;
      }
      surface.currentState?.finishPenContact();
      if (_awaitingInk && !await _afterInk()) return;
      if (!await confirmEditableExport(context) || !mounted) return;
      final saved = await exportEditableProject(context, doc, '$_projectTitle copy');
      if (saved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Copy exported. Check it in Files. The original saves separately.'),
        ));
      }
    } catch (failure) {
      debugPrint('Save retry failed: $failure');
    } finally {
      if (mounted) setState(() => _rescuing = false);
    }
  }
  String? error;
  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.linux) _tabletPresses = TabletButtons.presses.listen((key) => _tabletButton(key));
    doc.retainLastStroke = !widget.iconDraft;
    if (widget.iconDraft) _prepareIconTip();
    FileDrops.register(context, _receiveFiles);
    WidgetsBinding.instance.addObserver(this);
    _refreshWindowHandle();
    _load();
    _brushesLoaded = _readBrushPreferences();
    colors
        .load(widget.brushDirectory ?? widget.sketchFile?.parent)
        .then((_) {
          if (!mounted) return;
          setState(() {});
          if (ready) _queueDrawingPalette();
        })
        .catchError((Object e) => debugPrint('Opening palette failed: $e'));
  }

  bool _windowHandle = false;
  int _handleRequest = 0;

  @override
  void didChangeMetrics() => _refreshWindowHandle();

  Future<void> _refreshWindowHandle() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final request = ++_handleRequest;
    final handle = await StylusHost.hasWindowHandle();
    if (mounted && request == _handleRequest && handle != _windowHandle) {
      setState(() => _windowHandle = handle);
    }
  }

  bool get _canDrop => mounted && ready && store != null && !exiting && !turningPage &&
      !filling && !committingLayer && !_transformingPhoto && !animationPlaying &&
      _canvasContacts.isEmpty && ModalRoute.of(context)?.isCurrent == true;

  Future<void> _receiveFiles(List<DroppedFile> files) async {
    for (final item in files) {
      if (!_canDrop) throw const FormatException('Finish editing before dropping files.');
      final revision = doc.generation;
      switch (item.kind) {
        case DropKind.project:
          throw const FormatException('Drop editable projects in Drawings.');
        case DropKind.brushes:
          await _brushesLoaded;
          if (!_canDrop || brushPrefs == null) return;
          final n = await item.install(brushPrefs!);
          if (mounted) {
            setState(() {});
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Imported $n tips.')));
          }
        case DropKind.photo:
          final bytes = await item.photo();
          if (!_canDrop || doc.generation != revision) return;
          if (await importLayerPhotoBytes(doc, bytes, name: item.name) && mounted) _changed();
        case DropKind.clip:
          final dir = widget.sketchFile?.parent;
          if (dir == null) throw const FormatException('Save the drawing first.');
          final incoming = await ImportedClip.read(item.file, item.name);
          final staged = await incoming.copyInto(dir);
          var installed = false;
          try {
            if (!_canDrop || doc.generation != revision) {
              throw const FormatException('The drawing changed. Drop the clip again.');
            }
            final edit = incoming.insertInto(doc);
            doc.videoDirectory = dir;
            installed = doc.setVideoEdit(edit, positionUs: edit.startUs(edit.sequenceLength - 1));
            if (installed) _changed();
          } finally {
            if (!installed && await staged.exists()) await staged.delete();
          }
      }
    }
  }

  Future<void> _load() async {
    try {
      final file =
          widget.sketchFile ??
          File(
            '${(await getApplicationSupportDirectory()).path}/flutter-ink-lab/sketch.bin',
          );
      if (!widget.iconDraft) {
        _time = widget.drawingTime ?? DrawingTime(widget.book?.directory ?? file.parent);
        unawaited(_time!.restore());
      }
      doc.videoDirectory = file.parent;
      final opened = parked?.store ?? SampleEdit.storeFor(file, widget.book);
      final found = parked != null || await opened.open(doc);
      if (found) {
        final stat = await opened.file.stat();
        if (stat.type == FileSystemEntityType.file) _lastSaved = stat.modified.toLocal();
        if (opened.recoveredBackup && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Opened the previous save. Recent changes may be missing.'),
          ));
        }
      }
      if (mounted && (found || !await file.exists()) && mounted) {
        final route = ModalRoute.of(context);
        if (route is DrawingRoute && route.isCurrent) route.onReady?.call();
      }
      if (doc.vectorFrames != null && mounted) {
        setState(() => store = opened);
        return;
      }
      _lastStep = doc.undoToken;
      if (widget.book != null && !found) throw const FormatException('Missing page artwork.');
      widget.book?.resolveColors(doc);
      doc.layerMemoryAllowance = await CanvasPresets.layerMemoryAllowance();
      if (parked == null && doc.width <= 128 && doc.height <= 128) {
        doc.choosePixelTip(PixelTip.pencil);
        if (brushPrefs case final prefs?) _resolveDrawingTips(prefs);
      }
      store = opened;
      timelinePreference = widget.mode == null && !_hasViews ? await opened.readTimelinePreference() : null;
      doc.setOnionPreview(timelineVisible);
      try {
        final history = ProgressRecording(
          Directory('${file.path}.progress'),
          settingsRoot: widget.brushDirectory ?? file.parent,
        );
        await history.open(doc);
        doc.progressDirectory = history.directory;
        recording = history;
      } catch (e) {
        recordingError = 'Drawing progress could not be opened. $e';
      }
    } catch (failure, stack) {
      debugPrint('Opening sketch failed: $failure\n$stack');
      store = null;
      error = failure is UnsupportedError
          ? 'This drawing requires a newer version of TipStroke.'
          : 'Saved sketch could not be opened.';
    }
    if (mounted) {
      setState(() => ready = true);
      if (_pendingTurn != null) _scheduleTurn();
      final history = widget.pageHistory;
      if (history?.pendingRedo case final redo?) {
        history!.pendingRedo = null;
        if (store != null) _applyPageHistory(redo);
      }
      _queueDrawingPalette();
      _warmLayerThumbnails();
    }
  }

  bool _pagePreviewDirty = false;
  void _save() {
    _pagePreviewDirty = true;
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
        final title = _projectTitle;
        if (widget.book case final book? when book.paletteDirty) {
          await book.save();
          await SampleEdit.afterPageChange(book);
        }
        await opened.save(doc);
        if (mounted && title != _projectTitle) setState(() {});
        _lastSaved = DateTime.now();
      }
      if (mounted && _saveFailed) setState(() => _saveFailed = false);
    } catch (failure, stack) {
      pendingSave = true;
      debugPrint('Saving sketch failed: $failure\n$stack');
      unawaited(recordEditorError('Saving sketch', failure, stack));
      if (mounted) setState(() => _saveFailed = true);
      rethrow;
    }
  }

  final colors = ArtistColors();
  final _drawingColors = ValueNotifier<List<int>>(const []);
  final _previewMean = ValueNotifier<List<int>>(const [0xff808080]);
  void _setPreviewMean(int rgb) {
    if (_previewMean.value.single != rgb) _previewMean.value = [rgb];
  }
  Timer? _paletteTimer;
  int _paletteRequest = 0;

  List<int> _sampleDrawingPalette(int count) {
    final sampled = drawingPalette(
      doc,
      count,
      onMean: _setPreviewMean,
      originalImageColors: colors.originalImageColors,
    );
    if (!listEquals(sampled, _drawingColors.value)) _drawingColors.value = sampled;
    return sampled;
  }

  void _queueDrawingPalette({bool opening = false}) {
    _paletteTimer?.cancel();
    final request = ++_paletteRequest;
    bool cancelled() => !mounted || request != _paletteRequest;
    _paletteTimer = Timer(opening ? Duration.zero : const Duration(milliseconds: 300), () async {
      final result = await backgroundDrawingPalette(
        doc,
        colors.drawingCount,
        onMean: (rgb) { if (!cancelled()) _setPreviewMean(rgb); },
        originalImageColors: colors.originalImageColors,
        cancelled: cancelled,
      );
      if (!cancelled() && result != null && !listEquals(result, _drawingColors.value)) {
        _drawingColors.value = result;
      }
    });
  }

  void _selectInk(int color) async {
    if (_awaitingInk && !await _afterInk()) return;
    final previous = doc.color;
    if (doc.layerLinkedColor(doc.activeLayer) == null) {
      setState(() => doc.color = color);
    } else if (doc.isLayerLocked(doc.activeLayer)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unlock this layer to change its linked color.')),
      );
      return;
    } else if (widget.book case final book? when doc.pageColorId(doc.activeLayer) != null) {
      final id = doc.pageColorId(doc.activeLayer)!;
      final ink = book.colors[id]!;
      final next = color | 0xff000000;
      if (ink.rgb != next) {
        doc.changePageColor(id, ink.rgb, next, (rgb) => book.setColor(id, (name:ink.name,rgb:rgb)));
        _changed();
      }
    } else if (widget.mode != null && doc.pageColorId(doc.activeLayer) != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Change this shared color in Comic mode.')),
      );
      return;
    } else if (doc.changeLinkedColor(doc.activeLayer, color)) {
      _changed();
    }
    if (doc.color != previous) colors.recordSelection(previous);
    if (_eraserSelected || drawingAction == DrawingAction.strokeEraser) {
      if (_lastInkTool case final tool?) {
        _chooseDrawingTool(tool.name);
      } else {
        _select(lastDrawingTip);
      }
    }
  }

  Future<void> _openColors() async {
    if (_awaitingInk && !await _afterInk()) return;
    if (_photoSession != null && !await _finishPhotoTransform()) return;
    _paletteRequest++;
    _paletteTimer?.cancel();
    final book = widget.book;
    final picked = await chooseArtistColor(
      context,
      doc.color,
      colors,
      anchor: _colorsButton.currentContext,
      drawn: _sampleDrawingPalette(colors.drawingCount),
      sampleDrawing: _sampleDrawingPalette,
      linkedLayerName: doc.layerLinkedColor(doc.activeLayer) == null ? null : doc.layerName(doc.activeLayer),
      bookColors: widget.book != null,
      existingColors: book != null && book.colors.isNotEmpty && doc.layerCount < Sketch.maxLayers
        ? Builder(builder: (dialog) => PopupMenuButton<String>(
          tooltip: 'Use project color', child: const ListTile(leading: TipIcon(Icons.palette_outlined), title: Text('Use project color')),
          itemBuilder: (_) => [for (final entry in book.colors.entries) PopupMenuItem(
            value: entry.key, child: Row(children:[TipIcon(Icons.circle, color:Color(entry.value.rgb)), const SizedBox(width:8), Flexible(child:Text(entry.value.name))]))],
          onSelected: (id) {
            Navigator.pop(dialog,-1);
            final ink = book.colors[id]!;
            if (doc.addLinkedColorLayer(ink.rgb,name:ink.name,pageColorId:id)) _changed();
          })) : null,
      addLinkedLayer: doc.layerCount < Sketch.maxLayers ? (color, name) {
        final id = book == null ? null : PageBook.newId();
        if (doc.addLinkedColorLayer(color, name: name, pageColorId: id)) {
          if (id != null) book!.setColor(id,(name:doc.layerName(doc.activeLayer),rgb:color | 0xff000000));
          _changed();
        }
      } : null,
    );
    if (!mounted) return;
    // Source and slot preferences persist even when color editing is cancelled.
    setState(() {});
    if (picked != null) _selectInk(picked);
  }

  String? colorAction;
  int tolerance = 0, fillGap = 1;
  bool askAboutGaps = false, _reviewingGaps = false;

  void _prepareDrop(PreparedFill plan) {
    _pendingFill = plan;
    if (askAboutGaps) {
      plan.previewWhileReviewing(() {
        if (mounted) surface.currentState?._schedule();
      });
    }
  }

  Future<bool?> _reviewGap(PreparedFill plan, Rect opening) async {
    if (!mounted || plan.cancelled) return null;
    final canvas = surface.currentState;
    if (canvas == null) return null;
    setState(() => _reviewingGaps = true);
    void focus() {
      if (canvas.mounted) canvas._focusGap(opening, plan.reviewBridge);
    }
    focus();
    return reviewFillGap(context, (dialog) => canvas.panelNavigation(dialog, review: true), focus);
  }
  bool filling = false, _blockingFill = false;
  bool _committingPhoto = false, _committingPaths = false;
  void _setLayerState(VoidCallback change) => setState(change);
  bool get committingLayer => _committingPhoto || _committingPaths;
  EditableFill? _editableFill;

  List<String> _usageKeys() {
    if (drawingAction case final action?) return ['tool:${action.label}'];
    final erasing = doc.tool == DrawingTool.eraser;
    if (doc.onPathLayer) return [erasing ? 'tool:SVG eraser' : 'tool:SVG paths'];
    final Object? tip = switch (doc.tool) {
      DrawingTool.pen => doc.activeBrush ?? doc.activePixelTip ?? doc.nib,
      DrawingTool.eraser => doc.activeBrush ?? doc.activePixelTip ?? DrawingTool.eraser,
      DrawingTool.pencil => DrawingTool.pencil,
      _ => null,
    };
    return [
      'tool:${switch (doc.tool) {
        DrawingTool.pen => "Brush",
        DrawingTool.pencil => "Pencil",
        DrawingTool.eraser => "Eraser",
        DrawingTool.smudge => "Smudge",
        DrawingTool.cloneStamp => "Clone Stamp",
        DrawingTool.blur => "Blur",
        DrawingTool.pixelate => "Pixelate",
        DrawingTool.select => "Select",
      }}',
      if (tip != null) tipKey(tip, erasing),
    ];
  }

  Future<void> _finishPhotoErase(bool permanent) async {
    final usage = _usageKeys();
    final choice = _toolChoice;
    if (committingLayer) return;
    setState(() => _committingPhoto = true);
    try {
      final changed = await doc.finishPhotoEraser();
      if (!mounted) return;
      if (changed) {
        brushPrefs?.activity.record(usage);
        _changed();
      }
      if (permanent && choice == _toolChoice) {
        _afterErase(changed: changed);
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update the image mask. $error')),
        );
    } finally {
      if (mounted) setState(() => _committingPhoto = false);
    }
  }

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
    if (askAboutGaps || doc.vectorSource(doc.activeLayer) != null) return;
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
        gap: fillGap,
      );
      _hoverFill?.warm();
    });
  }

  Future<void> _dropTip(DragTargetDetails<_TipDrop> drop) async {
    if (_awaitingInk && !await _afterInk()) return;
    final point = _dropPoint(drop.offset);
    if (point == null || doc.hasFloatingMove || _transform != null ||
        doc.guides.subject != null || doc.vectorFrames != null) return;
    final tip = drop.data;
    if (doc.vectorSource(doc.activeLayer) != null) {
      await _paintPath(point, doc.color, erase: tip.erase);
      return;
    }
    final reason = doc.colorDropUnavailableReason ??
        (tip.erase && doc.isAlphaLocked(doc.activeLayer) ? 'Unlock alpha to erase this area.' : null);
    if (reason != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
      return;
    }
    final ink = doc.color;
    surface.currentState?.fillFeedback.clear();
    setState(() {
      filling = _blockingFill = true;
    });
    try {
      final changed = await doc.dropTip(
        point.dx.floor(), point.dy.floor(),
        review: askAboutGaps ? _reviewGap : null,
        erase: tip.erase, brush: tip.brush, pixel: tip.pixel, drawingTool: tip.tool,
        tolerance: tolerance,
        gap: askAboutGaps ? doc.suggestedFillGap(point.dx.floor(), point.dy.floor(), tolerance: tolerance) : fillGap,
        onPreparing: _prepareDrop,
      );
      if (mounted && changed) {
        if (!tip.erase) colors.record(ink);
        _changed();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not fill the area. $error')),
      );
    } finally {
      _pendingFill?.endPreview();
      _pendingFill = null;
      _reviewingGaps = false;
      surface.currentState?._restoreGap();
      if (mounted) setState(() => filling = _blockingFill = false);
    }
  }

  void _dropColor(DragTargetDetails<int> drop) async {
    if (_awaitingInk && !await _afterInk()) return;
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
    applyColorAction(
      point,
      prepared: prepared?.cancelled == false ? prepared : null,
    );
  }

  Future<void> applyColorAction(Offset point, {PreparedFill? prepared}) async {
    if (filling) return;
    final x = point.dx.floor(), y = point.dy.floor();
    final canvas = surface.currentState;
    final ink = doc.color;
    if (doc.vectorSource(doc.activeLayer) != null) {
      prepared?.cancel();
      await _paintPath(point, ink);
      return;
    }
    if (doc.colorDropUnavailableReason case final reason?) {
      prepared?.cancel();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
      return;
    }
    final reviewed = askAboutGaps
        ? doc.prepareFill(x, y, ink, tolerance: tolerance, gap: doc.suggestedFillGap(x, y, tolerance: tolerance))
        : null;
    if (reviewed != null) _prepareDrop(reviewed);
    final editable = _editableFill = askAboutGaps ? null : doc.beginEditableFill(
      x,
      y,
      tolerance: tolerance,
      gap: fillGap,
      prepared: prepared,
    );
    final duration = askAboutGaps || MediaQuery.disableAnimationsOf(context)
        ? 0
        : (brushPrefs?.gestures ?? initialGestures).fillAnimationMs;
    if (duration == 0) {
      canvas?.fillFeedback.clear();
    } else {
      canvas?.fillFeedback.begin(
        doc,
        point,
        ink,
        canvas.images,
        canvas.versions,
        tileOpacity: canvas.displayedTileOpacity,
        deferBackdrop: editable != null,
      );
    }
    var changed = false;
    setState(() {
      filling = true;
      _blockingFill = editable == null;
    });
    try {
      if (askAboutGaps) {
        if (reviewed != null) {
          await reviewed.prepareDrop(_reviewGap);
          changed = reviewed.commit();
        }
      } else {
        changed = editable != null
            ? await editable.finish(
                beforeCommit: duration == 0 ? null : () => canvas?.fillFeedback.captureBackdrop(
                  doc,
                  canvas.images,
                  canvas.versions,
                  tileOpacity: canvas.displayedTileOpacity,
                ),
              )
            : await doc.fillAt(
                x,
                y,
                tolerance: tolerance,
                gap: fillGap,
                onPreparing: (plan) => _pendingFill = plan,
              );
      }
      if (changed && mounted) {
        brushPrefs?.activity.record(['tool:Fill']);
        colors.record(ink);
        _changed();
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not fill the area. $error')),
        );
    } finally {
      _pendingFill?.endPreview();
      _pendingFill = null;
      _reviewingGaps = false;
      surface.currentState?._restoreGap();
      _editableFill = null;
      if (mounted) {
        if (canvas?.mounted == true)
          canvas!.fillFeedback.finish(
            doc,
            changed,
            duration,
            reach: editable?.revealRadius,
          );
        setState(() {
          filling = false;
          _blockingFill = false;
        });
      }
    }
  }

  Future<void> _toggleTimeline() async {
    if (!_allowsTimeline) return;
    if (_timelineKey.currentState?.hasRecording == true) {
      await _timelineKey.currentState?.finishRecording();
      if (!mounted) return;
    }
    surface.currentState?.abort();
    final visible = !timelineVisible;
    _timelineKey.currentState?.finishMotion();
    if (doc.stopLiveRecording()) _changed();
    setState(() {
      timelinePreference = visible;
      animationPlaying = false;
      doc.setOnionPreview(visible);
    });
    if (widget.mode != null) return;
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

  Future<void> _openVideoTimeline({String? clipId}) async {
    if (!_allowsTimeline) return;
    if (!timelineVisible) await _toggleTimeline();
    if (!mounted) return;
    if (_timelineKey.currentState == null) await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final timeline = _timelineKey.currentState;
    if (timeline == null) return;
    timeline.pausePlayback();
    if (doc.videoEdit == null) {
      await _openClipTools();
    } else {
      timeline.showVideoTrack(clipId);
    }
  }

  Future<void> _openClipTools([BuildContext? anchor]) async {
    final dir = doc.videoDirectory;
    if (dir == null) return;
    final timeline = _timelineKey.currentState;
    timeline?.pausePlayback();
    var id = timeline?.selectedVideoId;
    await showClipTools(
      context, doc, dir, _changed, anchor: anchor,
      importOnOpen: doc.videoEdit == null, clipId: id,
      onSelected: (selected) => id = selected,
    );
    if (mounted && doc.videoEdit != null) {
      _timelineKey.currentState?.showVideoTrack(id);
    }
  }

  Future<void> _transformMediaClip(String id) async {
    final edit = doc.videoEdit;
    final project = doc.videoDirectory;
    if (edit == null || project == null) return;
    final index = edit.clips.indexWhere((clip) => clip.id == id);
    if (index < 0) return;
    final clip = edit.clips[index];
    final start = edit.startUs(index);
    final offset = doc.videoPositionUs - start;
    final local = offset >= 0 && offset < clip.durationUs ? offset : 0;
    final paper = surface.currentState;
    if (paper == null || _transformingPhoto) return;
    setState(() => _hidePhotoChrome = true);
    final ClipKey? key;
    try {
      key = await showClipPlacement(context, doc, project, edit, index, local,
          expanded: true, onCanvas: paper.placeMediaClip);
    } finally {
      if (mounted) setState(() => _hidePhotoChrome = false);
    }
    if (!mounted || key == null || !identical(doc.videoEdit, edit)) return;
    try {
      if (doc.setVideoEdit(edit.replace(index, clip.withKey(key)), positionUs: start + local)) {
        _changed();
      }
    } on FormatException catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<bool> _withPhotoControls(Future<bool>? Function() open) async {
    if (_transformingPhoto) return false;
    setState(() => _hidePhotoChrome = true);
    try {
      return await open() ?? false;
    } finally {
      if (mounted) setState(() => _hidePhotoChrome = false);
    }
  }

  Future<bool> _showPhotoTransform(PhotoTransformSession session) async {
    if (!mounted || _transformingPhoto) return false;
    setState(() {
      _openGroup = null;
      _expandedTips = false;
      _photoSession = session;
    });
    try {
      return await session.result;
    } finally {
      if (mounted) setState(() => _photoSession = null);
    }
  }

  Future<bool> _finishPhotoTransform() async =>
      await _photoSession!.finish() && mounted;

  Widget _drawingChrome(Widget child) =>
      IgnorePointer(
        ignoring: _hidePhotoChrome,
        child: Opacity(opacity: _hidePhotoChrome ? 0 : 1, child: child),
      );

  Future<void> _transformPhotoLayer(String id) async {
    if (!mounted || _transformingPhoto) return;
    final layer = Iterable<int>.generate(
      doc.layerCount,
    ).where((index) => doc.layerId(index) == id).firstOrNull;
    if (layer == null || doc.isLayerLocked(layer)) return;
    if (doc.selectLayer(layer)) _changed();
    if (await surface.currentState?.transformPhoto() == true && mounted) {
      _changed();
    }
  }

  void _changed({bool refreshControls = true}) {
    if (doc.onPathLayer && _openGroup != null) {
      _openGroup = null;
      _expandedTips = false;
    }
    if (widget.pageHistory case final history? when !identical(_lastStep,doc.undoToken)) {
      _lastStep=doc.undoToken;
      history.remember(widget.book!.currentId,_lastStep);
    }
    doc.setOnionPreview(timelineVisible && !animationPlaying);
    _queueDrawingPalette();
    _warmLayerThumbnails();
    if (mounted && _previewOpen) _previewRevision.value++;
    recording?.capture(doc);
    if (mounted && refreshControls) setState(() {});
    _save();
  }

  void _warmLayerThumbnails() {
    _thumbnailWarmup?.cancel();
    if (_canvasContacts.isNotEmpty || _awaitingInk) return;
    _thumbnailWarmup = Timer(const Duration(milliseconds: 240), () {
      if (!mounted || _awaitingInk) return;
      layerThumbnails.pauseBackground(false);
      final ratio = View.of(context).devicePixelRatio;
      final active = doc.activeLayer;
      for (final index in [active, active + 1, active - 1]) {
        if (index >= 0 && index < doc.layerCount) {
          layerThumbnails.warm(doc, index, ratio);
        }
      }
    });
  }

  void _redrawAppearance() {
    if (!mounted) return;
    clipPlayback.sync(doc, playing: animationPlaying);
    surface.currentState?._schedule();
    if (_previewOpen) {
      _previewRevision.value++;
      _queueDrawingPalette();
    }
  }

  double _lastBrushOpacity = 1;
  DrawingAction? drawingAction;
  TrayTool? _lastTrayTool;
  TrayTool? get _activeTrayTool => _transform != null ? TrayTool.transform
      : colorAction == 'fill' ? TrayTool.fill
      : drawingAction != null ? TrayTool.values.byName(drawingAction!.name)
      : doc.tool.retouches ? TrayTool.values.byName(doc.tool.name) : null;

  Future<void> _holdTools(TrayTool tool) async {
    if (!tool.adjustsTip) {
      await _chooseDrawingTool(tool.name);
      return;
    }
    await _holdTip(tool, isSelected: () => _activeTrayTool == tool,
        select: () => _chooseDrawingTool(tool.name));
  }


  Future<void> _openText([int? replace]) async {
    final canvas = surface.currentState;
    if (canvas == null) return;
    if (replace == null && doc.layerCount >= Sketch.maxLayers) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Layer limit reached.')));
      return;
    }
    canvas.abort();
    final directory = widget.brushDirectory ?? widget.sketchFile?.parent ??
        Directory('${(await getApplicationSupportDirectory()).path}/flutter-ink-lab');
    if (!mounted) return;
    final visible = canvas._visibleDocumentRect();
    final start = visible.isEmpty
        ? Offset(doc.width / 2, doc.height / 2)
        : Offset(visible.left + visible.width * .4, visible.top + visible.height * .32);
    if (replace != null) {
      doc.previewLayerAppearance(replace, 0, doc.layerBlendMode(replace));
      _redrawAppearance();
    }
    bool saved = false;
    try {
      saved = await showGeneralDialog<bool>(
        context: context,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (ctx, _, _) => TextTool(
          doc: doc, colors: colors, support: directory, replace: replace,
          sampleDrawing: _sampleDrawingPalette,
          start: start, initialSize: (visible.width / 12).clamp(2, 1024),
          editor: (file, glyph) => DrawingPage(
            sketchFile: file, brushDirectory: file.parent.parent,
            title: 'Draw $glyph', iconDraft: true, glyphGuide: glyph,
          ),
          navigate: (from, to, factor, angle) {
            final box = canvas.context.findRenderObject();
            if (box is! RenderBox || !box.attached) return;
            canvas._interruptFit();
            canvas._navigate(box.globalToLocal(from), box.globalToLocal(to), factor, angle);
          },
          endNavigation: canvas.saveOrientation,
          view: (root) {
            final paper = surface.currentState;
            final box = surface.currentContext?.findRenderObject();
            final panel = _panelSpace.currentContext?.findRenderObject();
            if (box is! RenderBox || panel is! RenderBox || paper == null ||
                !box.hasSize || !panel.hasSize) return null;
            Offset point(Offset p) => root.globalToLocal(box.localToGlobal(p));
            final origin = point(paper.origin);
            final unit = point(paper.origin + paper.rotate(Offset(paper.base * paper.zoom, 0), paper.rotation)) - origin;
            final area = MatrixUtils.transformRect(panel.getTransformTo(root), Offset.zero & panel.size);
            return (origin: origin, unit: unit, area: area.deflate(8));
          },
        ),
      ) ?? false;
    } finally {
      if (replace != null) doc.clearLayerAppearancePreview();
      _redrawAppearance();
      if (saved && mounted) _changed();
    }
  }

  Future<void> _openDrawingTools() async {
    if (_photoSession != null && !await _finishPhotoTransform()) return;
    surface.currentState?.abort();
    final choice = await showDrawingToolsTray(
      context,
      anchor: _toolsButton.currentContext,
      action: drawingAction,
      transforming: _transform != null,
      filling: colorAction == 'fill',
      smudging: drawingAction == null && doc.tool == DrawingTool.smudge,
      filter: drawingAction == null && (doc.tool.filtersPixels || doc.tool == DrawingTool.cloneStamp) ? doc.tool : null,
    );
    if (mounted && choice != null) await _chooseDrawingTool(choice);
  }

  double get _tipScale {
    final paper = surface.currentState;
    return paper == null ? 1 : paper.base * paper.zoom;
  }

  void _switchSizeUnit(bool screen) {
    if (screen == doc.tips.useScreenSize || doc.wetStroke) return;
    if (doc.supportsScreenSize && doc.activePixelTip == null) {
      final next = convertedSize(doc.size, _tipScale, screen);
      if (next < 1 || next > 65536) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Adjust size or zoom before switching to keep the same width.')));
        return;
      }
      doc.changeTipSize(next);
    }
    setState(() => doc.tips.useScreenSize = screen);
  }

  Future<void> _adjustTip({bool fromRail = false, BuildContext? anchor, bool studio = false}) async {
    if (_awaitingInk && !await _afterInk()) return;
    if (anchor != null && !anchor.mounted) return;
    _finishTransform();
    final active = _activeTrayTool;
    if (doc.onPathLayer) {
      if (!_drawingTipSelected && !_eraserSelected && active != TrayTool.lassoFill) return;
      _clearTipPreview();
      if (fromRail) {
        await TipControls.showSheet(context, doc: doc, anchor: anchor,
            onPreview: _previewTipValue, onChanged: _tipAdjusted, onFinished: _finishTipAdjustment);
      } else if (_tipDockAvailable) {
        setState(() => _tipControlsOpen = true);
      }
      return;
    }
    // Only non-library tools use the inline fallback controls.
    final inlineTip = _tipDockAvailable &&
        (_drawingTipSelected || _eraserSelected) && doc.activeBrush == null;
    if (!fromRail && (inlineTip || active?.adjustsTip == true)) {
      _clearTipPreview();
      setState(() => _tipControlsOpen = true);
    } else if (doc.activeBrush case final brush?) {
      if (!studio) {
        surface.currentState?.abort();
        final open = await showQuickTipAdjustments(
          context,
          anchor: anchor ?? (_eraserSelected ? _eraserButton.currentContext : _currentTipAnchor),
          brush: brush,
          color: _eraserSelected ? 0xffffffff : doc.color,
          selectInk: _eraserSelected ? null : _tipInkSelection,
          lockControl: doc.supportsScreenSize && doc.activePixelTip == null
              ? (refresh) => SizeLock(
                  screen: doc.tips.useScreenSize, value: doc.size, scale: _tipScale,
                  changed: (screen) {
                    _switchSizeUnit(screen);
                    refresh();
                  },
                ) : null,
          changed: () => setState(() {
            doc.size = brush.size;
            _tunedTipRevisions[brush.id] = ++_brushPreviewRevision;
          }),
        );
        if (!mounted) return;
        _finishTipAdjustment();
        if (!open || doc.activeBrush != brush) return;
      }
      await _tuneBrush();
    } else if (doc.tool != DrawingTool.select) {
      await TipControls.showSheet(context, doc: doc,
          anchor: doc.tool == DrawingTool.eraser ? _eraserButton.currentContext : _currentTipAnchor,
          colorPush: drawingAction == DrawingAction.colorPush || doc.tool.filtersPixels,
          onPreview: _previewTipValue,
          onChanged: _tipAdjusted, onFinished: _finishTipAdjustment);
    }
  }

  Future<void> _editCanvasFilter(String id) async {
    final layer = doc.indexOfLayerId(id);
    if (layer < 0 || !mounted) return;
    final opacity = doc.effectiveLayerOpacity(layer);
    final applied = await editFilter(
      context, doc, layer,
      repaintCanvas: () => surface.currentState?._schedule(),
      overlay: (image) => surface.currentState?.setFilterOverlay(image, opacity),
    );
    if (applied && mounted) _changed();
  }

  (DrawingAction?, String?)? _beforeLayerPick;

  void _leaveLayerPicker() {
    if (_beforeLayerPick case final before?) {
      drawingAction = before.$1;
      colorAction = before.$2;
      _lastTrayTool = _activeTrayTool ?? _lastTrayTool;
      _beforeLayerPick = null;
    }
  }

  void _layerNotice(String message) {
    _clearTipName();
    // The tip name also drives a footprint at the centre of the paper.
    // Keep the picking target unobscured.
    _layerMessage.value = message;
    _hideTipName = Timer(const Duration(milliseconds: 1400), _clearTipName);
  }

  bool get _canPickLayer => _transform == null && !doc.hasFloatingMove &&
      !_transformingPhoto && !animationPlaying && !doc.liveRecording;

  void _pickLayer(Offset point) {
    setState(_leaveLayerPicker);
    if (!_canPickLayer) {
      _layerNotice('Finish the current edit or playback first');
      return;
    }
    final index = doc.layerAt(point);
    if (index == null) {
      _layerNotice('No visible layer here');
      return;
    }
    final name = doc.layerName(index);
    if (doc.isUserLocked(index)) {
      _layerNotice('Locked · $name');
      return;
    }
    // Use the same single selection as Layers. No paint, colour or
    // recording command is needed for a change of editing target.
    if (doc.selectLayer(index)) {
      _resetWand();
      surface.currentState?._schedule();
      _save();
    }
    _layerNotice('Selected · $name');
  }

  Future<void> _chooseDrawingTool(String choice) async {
    if (_awaitingInk && !await _afterInk()) return;
    if (choice == TrayTool.layerPicker.name) {
      if (!_canPickLayer) {
        _layerNotice('Finish the current edit or playback first');
        return;
      }
      surface.currentState?.abort();
      if (_beforeLayerPick != null) {
        setState(_leaveLayerPicker);
        _clearTipName();
        return;
      }
      _clearTipPreview();
      setState(() {
        _beforeLayerPick = (drawingAction, colorAction);
        _lastTrayTool = TrayTool.layerPicker;
        drawingAction = DrawingAction.layerPicker;
        colorAction = null;
      });
      _layerNotice('Drag to aim, release to select a layer');
      return;
    }
    _leaveLayerPicker();
    surface.currentState?.abort();
    _finishTransform();
    if (const {'smudge','blur','pixelate','cloneStamp','colorPush','replaceColor','colorize'}.contains(choice) &&
        doc.layerCapabilities(doc.activeLayer).target(LayerOperation.editPixels) != LayerTarget.normal &&
        !await _offerPaintCopy()) return;
    if (!mounted) return;
    if (choice == 'draw') {
      if (await _select(lastDrawingTip) && mounted) {
        setState(() => _lastTrayTool = null);
      }
      return;
    }
    setState(() {
      _lastTrayTool = TrayTool.values.byName(choice);
      _clearTipPreview();
      colorAction = null;
    });
    if (choice == 'text') {
      await _openText();
      return;
    }
    if (choice == 'transform') {
      if (doc.vectorSource(doc.activeLayer) != null) {
        _transformSvg(doc.activeLayer, useSelection: true);
        return;
      }
      if (doc.layerPhoto(doc.activeLayer) != null) {
        await _transformPhotoLayer(doc.layerId(doc.activeLayer));
        return;
      }
      if (doc.hasFloatingMove && await surface.currentState?.placeMove() != true) return;
      if (!mounted) return;
      final implicit = doc.region == null;
      doc.region ??= doc.paintedSelection();
      if (!doc.canTransformSelection()) {
        if (implicit) doc.region = null;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Choose an unlocked, visible layer with paint to transform.')));
        return;
      }
      _startTransform(implicit: implicit);
      return;
    }
    if (choice == 'replaceColor') {
      if (doc.hasFloatingMove && await surface.currentState?.placeMove() != true) return;
      if (!mounted) return;
      if (animationPlaying || doc.liveRecording) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Stop playback or recording before replacing colors.')));
        return;
      }
      setState(() {
        _openGroup = null;
        _expandedTips = false;
        _tipControlsOpen = false;
        _replacementColors = _sampleDrawingPalette(colors.drawingCount);
      });
      return;
    }
    if (choice == 'fill') {
      if (filling || !await _select(lastDrawingTip) || !mounted) return;
      setState(() {
        colorAction = 'fill';
        _lastInkTool = TrayTool.fill;
      });
      return;
    }
    if (choice == 'colorize') {
      await _openColorizeMask();
      return;
    }
    if (choice == 'aids') {
      await _openBrushAids();
      return;
    }
    final action = DrawingAction.values
        .where((v) => v.name == choice)
        .firstOrNull;
    if (action == null) {
      await _select(DrawingTool.values.byName(choice));
      return;
    }
    await _select(
      action == DrawingAction.colorPush
          ? DrawingTool.smudge
          : (doc.tool == DrawingTool.pencil
                ? DrawingTool.pencil
                : DrawingTool.pen),
      action: action,
    );
  }

  Future<void> _openColorizeMask() async {
    if (doc.hasFloatingMove && await surface.currentState?.placeMove() != true)
      return;
    if (!mounted) return;
    final output = doc.activeColorizeOutput;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Colorize mask'),
        children: [
          if (output < 0)
            ListTile(
              title: const Text('Create mask'),
              subtitle: const Text(
                'Add color hints above your line art and generated colors below it.',
              ),
              onTap: () => Navigator.pop(ctx, 'create'),
            )
          else
            for (final (label, value) in [
              ('Edit hints', 'edit'),
              ('Transparent hint', 'transparent'),
              ('Preview colors', 'preview'),
            ])
              ListTile(
                title: Text(label),
                onTap: () => Navigator.pop(ctx, value),
              ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'preview') {
      if (await editColorize(context, doc, output) && mounted) _changed();
      return;
    }
    final created = action == 'create';
    if (!(created ? doc.createColorizeMask() : doc.editColorizeHints(output))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            created
                ? 'Choose a paint layer in a still drawing with room for two more layers.'
                : 'The hints layer is missing or locked.',
          ),
        ),
      );
      return;
    }
    await _select(DrawingTool.pen);
    if (!mounted) return;
    final ink = brushPrefs?.brushes.where((b) => b.id == 'ink-v1').firstOrNull;
    if (ink != null) _equipBrush(ink, erasing: false);
    doc.selection = null;
    doc.aids
      ..paintInside = false
      ..mirrorCopies = 1
      ..ruler = RulerMode.off
      ..elasticLine = false
      ..placing = null;
    colorAction = null;
    if (action == 'transparent')
      doc.color = doc.colorizeInputs(output)!.transparentColor;
    _changed();
  }

  Future<void> _openBrushAids() async {
    if (_awaitingInk && !await _afterInk()) return;
    surface.currentState?.abort();
    doc.aids.placing = null;
    await showBrushAids(surface.currentContext ?? context, doc.aids);
    if (!mounted) return;
    setState(() {});
    if (doc.aids.placing case final target?) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            target == AidPoint.mirrorCenter
                ? 'Tap to place the mirror center.'
                : 'Tap to place the vanishing point. You can place it outside the canvas.',
          ),
        ),
      );
    }
  }

  Future<bool> _select(DrawingTool value, {DrawingAction? action}) async {
    if (_awaitingInk && !await _afterInk()) return false;
    if (_photoSession != null && !await _finishPhotoTransform()) return false;
    if (doc.hasFloatingMove && await surface.currentState?.placeMove() != true)
      return false;
    if (!mounted) return false;
    if (doc.tool == DrawingTool.pen || doc.tool == DrawingTool.pencil)
      _lastBrushOpacity = doc.tipOpacity;
    surface.currentState?.abort();
    _changeTool(() {
      drawingAction = action;
      doc.colorPushTip = action == DrawingAction.colorPush;
      if (value == DrawingTool.pencil)
        doc.pixelTip = null;
      doc.tool = value;
      _selectionPanelOpen = true;
      _finishModification();
      if (value == DrawingTool.pen || value == DrawingTool.pencil)
        lastDrawingTip = value;
      doc.restorePaintSize();
    });
    return true;
  }

  Future<void> _saveBeforeExit() async {
    if (_awaitingInk && !await _afterInk()) return;
    surface.currentState?.flushReleasedInk();
    await _time?.pause();
    if (_timelineKey.currentState?.hasRecording == true) {
      await _timelineKey.currentState?.finishRecording();
    }
    _finishTransform();
    await _flushPending();
    await preferenceWrite;
    await recording?.drained;
    final project = widget.sketchFile;
    final book = widget.book;
    if (book != null && project != null && !_pagePreviewDirty) {
      final info = await galleryManifest(project);
      if (await cachedGalleryCover(project, info.revision, book.paletteRevision) != null) return;
    }
    if (ready && store != null && project != null) {
      try {
        await saveGalleryThumbnail(doc, project, palette: book?.paletteRevision);
        _pagePreviewDirty = false;
      } catch (error) {
        debugPrint('Saving gallery thumbnail failed: $error');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      surface.currentState?.flushReleasedInk();
      _time?.pause();
    }
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _timelineKey.currentState?.finishRecording();
      _timelineKey.currentState?.pausePlayback();
    }
  }

  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (defaultTargetPlatform != TargetPlatform.linux) return ui.AppExitResponse.exit;
    if (_blockingFill || committingLayer) return ui.AppExitResponse.cancel;
    surface.currentState?.finishPenContact();
    _timelineKey.currentState?.finishMotion();
    if (doc.stopLiveRecording()) _changed();
    try {
      await _saveBeforeExit();
      return ui.AppExitResponse.exit;
    } catch (_) {
      if (mounted && !_saveFailed) setState(() => error = 'Could not save before closing. Try again.');
      return ui.AppExitResponse.cancel;
    }
  }

  Future<void> _pickBranch() async {
    if (!doc.hasBranches || doc.liveRecording || animationPlaying ||
        _transform != null || _blockingFill || doc.hasFloatingMove ||
        surface.currentState?.active != null || surface.currentState?.shadow != null) return;
    final selected = await chooseEnding(context, doc);
    if (!mounted || selected == null || !doc.switchBranch(selected)) return;
    widget.pageHistory?.switched(widget.book!.currentId, doc);
    _lastStep = doc.undoToken;
    widget.book?.resolveColors(doc);
    _changed();
  }

  bool _hasPageHistory(bool redo) => widget.pageHistory?.target(widget.book!.currentId,doc,redo:redo)!=null;
  void _applyPageHistory(bool redo) {
    final book=widget.book!,history=widget.pageHistory!;
    final id=history.target(book.currentId,doc,redo:redo);
    if(id!=null && id!=book.currentId){
      _changePage(() async {
        await book.select(await book.indexOf(id));
        history.pendingRedo=redo;
      });
      return;
    }
    if(redo ? doc.canRedo : doc.canUndo){
      history.apply(book.currentId,doc,redo:redo);
      _lastStep=doc.undoToken;
      book.resolveColors(doc);
      _changed();
    }
  }

  var _pages = GlobalKey<PageDeskState>();
  bool turningPage = false;
  bool _layersOpen = false;
  final _blending = ValueNotifier(false);

  void _showBlendWheel(BlendPreview? preview, bool adjusting) {
    if (!mounted) return;
    surface.currentState?.setBlendPreview(preview);
    _blending.value = adjusting;
  }

  Future<void> _turnPage(int index) => _changePage(() => widget.book!.select(index));

  Future<void> _managePages() async {
    final book = widget.book!;
    if (!ready || turningPage || filling || _canvasContacts.isNotEmpty) return;
    setState(()=>turningPage=true);
    try {
      await _saveBeforeExit();
    } catch (failure) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not save this page. $failure')));
      return;
    } finally { if(mounted)setState(()=>turningPage=false); }
    if(!mounted)return;
    final choice = await showPageBrowser(context, book);
    if (!mounted || choice == null) return;
    if (choice.action == 'select') {
      await _turnPage(choice.index!);
    } else if (choice.action == 'layout') {
      await _changePage(() async {
        final previous = book.layout;
        book.layout = PageLayout.values[choice.index!];
        try { await book.save(); } catch (_) { book.layout = previous; rethrow; }
      });
    } else {
      await _changePage(() async {
        await book.edit(choice.action, destination: choice.index, order: choice.order);
        if(book.lastRemoved case final id?) widget.pageHistory?.forget(id);
      });
    }
  }

  Future<void> _changePage(Future<void> Function() change) async {
    if (turningPage || !ready || exiting || filling || committingLayer || _replacing || _transformingPhoto ||
        _canvasContacts.isNotEmpty || doc.hasFloatingMove) {
      _pages.currentState?.reset();
      return;
    }
    setState(() => turningPage = true);
    try {
      surface.currentState?.finishPenContact();
      _timelineKey.currentState?.finishMotion();
      if (doc.stopLiveRecording()) _changed();
      await _saveBeforeExit();
      final paper = surface.currentState, cameras = widget.pageCameras;
      if (paper != null && cameras != null) {
        final id = widget.book!.currentId;
        cameras.remove(id);
        cameras[id] = (zoom:paper.zoom,pan:paper.pan,rotation:paper.rotation,fittedTurns:paper.fittedTurns);
        if (cameras.length > 16) cameras.remove(cameras.keys.first);
      }
      final source = widget.book!.currentId;
      await change();
      await SampleEdit.afterPageChange(widget.book!);
      if (store != null && widget.book!.lastRemoved != source) widget.pageHistory?.park(source,doc,store!,destination:widget.book!.currentId);
      if (mounted) widget.onPageChange!();
    } catch (e) {
      _pages.currentState?.reset();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Page change failed. $e')));
    } finally {
      if (mounted) setState(() => turningPage = false);
    }
  }

  bool exiting = false;
  Future<void> _returnToBoard() async {
    if (!mounted || _canvasContacts.isNotEmpty || _replay != null ||
        animationPlaying || !ready || filling || exiting || _replacing ||
        _transform != null || _photoSession != null || doc.hasFloatingMove ||
        doc.region != null || ModalRoute.of(context)?.isCurrent != true) return;
    await _exitEditor();
  }

  Future<void> _exitEditor() async {
    if (_photoSession != null && !await _finishPhotoTransform()) return;
    if (surface.currentState?.cancelMove() == true) return;
    surface.currentState?.finishPenContact();
    _timelineKey.currentState?.finishMotion();
    if (doc.stopLiveRecording()) _changed();
    if (exiting || _blockingFill || committingLayer) return;
    _editableFill?.cancel();
    exiting = true;
    try {
      await _saveBeforeExit();
      await widget.book?.finishSession();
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

  Future<void> _brushRendering(_PaperState paper, {Future<bool>? waitingForInk}) async {
    final trials = paper._inkTrials ??= InkTrials(paper._processing);
    InkTestAction? action;
    final selected = await chooseInkMode(context, doc, trials,
        waitingForInk: waitingForInk, onTest: (choice) => action = choice);
    if (!mounted || surface.currentState != paper || doc.wetStroke || doc.liveRecording) return;
    if (action != null) {
      final dir = widget.brushDirectory ?? widget.sketchFile?.parent ??
          await getApplicationSupportDirectory();
      if (!mounted || surface.currentState != paper || doc.wetStroke || doc.liveRecording) return;
      final shelf = brushPrefs?.brushes ?? const <LibraryBrush>[];
      final tip = doc.activeBrush;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _InkDevicePage(action!, InkReportStore(dir), shelf, tip),
      ));
      return;
    }
    if (selected != null) doc.inkMode = selected;
  }

  Future<void> _canvasAction(String v, {BuildContext? anchor}) async {
    // Inspecting a scheduling mode does not need committed pixels. Only
    // bypass the command fence for a lifted, otherwise idle paint tool.
    if (v == 'ink-mode' && showInkExperiments && !doc.liveRecording &&
        !animationPlaying && !_blockingFill && _photoSession == null &&
        _transform == null && !doc.hasFloatingMove && (anchor == null || anchor.mounted)) {
      final paper = surface.currentState;
      if (paper != null && paper.viewportDraining && paper.pointers.isEmpty &&
          paper._dry == null) {
        await _brushRendering(paper, waitingForInk: paper._watchRelease());
        return;
      }
    }
    if (_awaitingInk && !await _afterInk()) return;
    if (anchor != null && !anchor.mounted) return;
    surface.currentState?.flushReleasedInk();
    if (v != 'actual-pixels' && _photoSession != null && !await _finishPhotoTransform()) return;
    _finishTransform();
    if (_blockingFill) return;
    if (doc.hasFloatingMove &&
        await surface.currentState?.placeMove() != true)
      return;
    if (!mounted) return;
    if (v == 'canvas-views') return _chooseView();
    if (v == 'character') {
      if (animationPlaying || doc.liveRecording) return;
      surface.currentState?.abort();
      setState(() => colorAction = null);
      final hidden = await showEditorPanel<Set<String>>(
        context,
        anchor: _canvasActionsButton.currentContext,
        size: const Size(344, 500),
        builder: (_) => CharacterPanel(
          doc: doc, cache: layerThumbnails,
          changed: () {
            if (!mounted) return;
            surface.currentState?._schedule();
            _changed();
          },
        ),
      );
      if (mounted && hidden != null) {
        _startTransform(implicit: true, hiddenParts: hidden);
      }
      return;
    }
    if (v == 'last-stroke') {
      final edit = doc.editLastStroke();
      if (edit == null) return;
      try {
        final apply = await showEditorPanel<bool>(
          context,
          anchor: _canvasActionsButton.currentContext,
          size: const Size(390, 320),
          builder: (_) => LastStrokePanel(
            edit: edit,
            colors: colors,
            repaint: () => surface.currentState?._schedule(),
          ),
        );
        if (mounted && apply == true && edit.apply()) _changed();
      } finally {
        edit.cancel();
        surface.currentState?._schedule();
      }
      return;
    }
    if (v == 'video') {
      await _openVideoTimeline();
    } else if (v == 'timeline') {
      await _toggleTimeline();
    } else if (v == 'colors') {
      await _openColors();
    } else if (v == 'projectExport') {
      surface.currentState?.abort();
      await recording?.drained;
      if (!mounted || !await confirmEditableExport(context) || !mounted) return;
      if (widget.book case final book?) {
        if (turningPage || exiting) return;
        setState(() => turningPage = true);
        try {
          _timelineKey.currentState?.finishMotion();
          if (doc.stopLiveRecording()) _changed();
          await _saveBeforeExit();
          if (!mounted || _awaitingInk || _saveFailed) return;
          if (_hasViews) {
            final project = widget.canvasSession!.project;
            final destination = await chooseExportDestination(context, 'application/octet-stream');
            if (mounted && destination != null) {
              await deliverPageBooks(context, destination, [(directory: project.directory, title: project.name)]);
            }
          } else {
            await sharePageBook(context, book, _projectTitle);
          }
        } catch (failure) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not export project. $failure')));
        } finally {
          if (mounted) setState(() => turningPage = false);
        }
      } else {
        await exportEditableProject(context, doc, _projectTitle);
      }
    } else if (v == 'export') {
      surface.currentState?.abort();
      await exportArtwork(context, doc, _projectTitle);
    } else if (v == 'progress') {
      final history = recording;
      if (history != null) {
        final canvas = surface.currentState;
        if (canvas == null || _replay != null) return;
        canvas._interruptFit();
        final frame = ValueNotifier<ui.Image?>(null);
        // Leave the artwork visible until the first frame is decoded.
        // Subsequent frames invalidate only the replay painter.
        void firstFrame() {
          frame.removeListener(firstFrame);
          if (mounted) setState(() {});
        }
        frame.addListener(firstFrame);
        _time?.pause();
        setState(() => _replay = frame);
        try {
          await showDrawingProgress(
            context, history, _projectTitle,
            elapsed: _time?.seconds,
            turns: doc.galleryRotationQuarterTurns,
            frame: frame,
            navigation: (dialog, toggle) => canvas.panelNavigation(dialog, replayTap: toggle),
          );
        } finally {
          if (mounted) setState(() => _replay = null);
          frame.dispose();
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(recordingError ?? 'Drawing progress is loading.'),
          ),
        );
      }
    } else if (v == 'export-sheet') {
      surface.currentState?.abort();
      await showSpriteSheetExport(context, doc, _projectTitle);
    } else if (v == 'export-animation') {
      surface.currentState?.abort();
      await withExportPhotoFrames(
        (frames) => showClipExport(
          context,
          timelineSource(
            doc,
            project: widget.sketchFile?.parent,
            photoFrames: frames,
          ),
          _projectTitle,
          videoSource: doc.videoEdit == null
              ? null
              : (timing, format) => timelineSource(
                  doc,
                  project: widget.sketchFile?.parent,
                  timing: timing,
                  format: format,
                  photoFrames: frames,
                ),
          exportCurrentFrame: () => exportArtwork(context, doc, _projectTitle),
        ),
      );
    } else if (v == 'actual-pixels') {
      surface.currentState?.fit(actualPixels: true);
    } else if (v == 'image-reference') {
      await _addReference();
    } else if (v == 'canvas-preview') {
      setState(() => _previewOpen = !_previewOpen);
    } else if (v == 'hide-controls') {
      setState(() => _controlsHidden = true);
    } else if (v == 'ink-mode' && showInkExperiments) {
      final paper = surface.currentState;
      if (paper == null || doc.wetStroke || doc.liveRecording) return;
      await _brushRendering(paper);
    } else if (v == 'diagnostics') {
      setState(
        () =>
            _measurements = _measurements == null ? CanvasMeasurements() : null,
      );
    } else if (v == 'copy-diagnostics') {
      final report = _measurements?.report;
      if (report != null) {
        await Clipboard.setData(ClipboardData(text: report));
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Canvas diagnostics copied')));
      }
    } else if (v == 'brush-size-unit' && brushPrefs != null) {
      final screen = await chooseBrushSizeUnit(context, doc.tips.useScreenSize);
      if (screen == null || !mounted) return;
      _switchSizeUnit(screen);
      await _saveBrushPreferences();
    } else if (v == 'export-settings') {
      await showExportSettings(context);
    } else if (v == 'gestures' && brushPrefs != null) {
      await showGestureSettings(surface.currentContext ?? context, brushPrefs!.gestures, doc.tips,
          onSizeUnit: _switchSizeUnit,
          progressRoot: recording?.settingsRoot, initial: SettingsSection.gestures);
      await recording?.reloadSettings();
      if (!mounted) return;
      setState(() {
        finger = brushPrefs!.finger;
        doc.smudgeStrength = brushPrefs!.gestures.smudge;
      });
      EditorDisplay.setAppRotation(context, brushPrefs!.gestures.rotateInApp);
      stylusHost.setDrawingFocus(brushPrefs!.gestures.focusedDrawing);
      await _saveBrushPreferences();
    } else if (v == 'layers') {
      final canvas = surface.currentState;
      canvas?.abort();
      canvas?.queueOpacityWarmup();
      _layersOpen = true;
      try {
        await showLayersPanel(
          context,
          doc,
          () {
            _changed();
            canvas?.queueOpacityWarmup();
          },
          anchor: anchor,
          colors: colors,
          navigationSurface: canvas?.panelNavigation,
          visibleDocumentRect: canvas?._visibleDocumentRect,
          thumbnails: layerThumbnails,
          onPreview: () {
            canvas?.cancelOpacityWarmup();
            _redrawAppearance();
          },
          onBlending: _showBlendWheel,
          onCanvasTransform: _transformPhotoLayer,
          onCanvasFilter: _editCanvasFilter,
          onEditText: _openText,
          onImportSvg: _importSvg,
          onTransformSvg: _transformSvg,
          onEditSvg: _editPaths,
          onExportSvg: _exportSvg,
          onMediaTransform: _transformMediaClip,
          onMediaClip: (id) => _openVideoTimeline(clipId: id),
          onMediaTrack: _allowsTimeline && (doc.videoEdit != null || timelineVisible)
              ? () => _openVideoTimeline()
              : null,
        );
      } finally {
        _layersOpen = false;
        canvas?.cancelOpacityWarmup();
        canvas?._clearOpacityTextures();
      }
    } else if (v == 'document') {
      surface.currentState?.abort();
      await showDocumentSettings(
        context,
        doc,
        _changed,
        colors: colors,
        anchor: _canvasActionsButton.currentContext,
        fixedDimensions: ModalRoute.of(context) is PrototypeDrawingRoute,
        thumbnails: layerThumbnails,
        onPreview: _redrawAppearance,
        onBlending: _showBlendWheel,
      );
    } else if (v == 'clear') {
      _clear();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final screen = constraints.biggest;
      if (ready && store == null) {
        return Scaffold(
          appBar: AppBar(title: Text(_projectTitle)),
          body: Center(child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(error ?? 'Saved sketch could not be opened.'),
              const SizedBox(height: 12),
              FilledButton(onPressed: () {
                setState(() {
                  ready = false;
                  error = null;
                });
                _load();
              }, child: const Text('Retry')),
            ]),
          )),
        );
      }
      if (doc.vectorFrames != null && store != null) {
        return VectorTools(
          store: store!, doc: doc, title: _projectTitle,
          builder: (tools) => _buildEditor(context, screen, tools),
        );
      }
      final editor = _buildEditor(context, screen);
      return _prototypeWindow == null ? editor :
          AbsorbPointer(absorbing: _switchingLayout, child: editor);
    },
  );

  Widget _buildEditor(BuildContext context, Size host, [VectorToolsState? vector]) {
    final tablet = host.shortestSide >= 600;
    // Rotate the tablet controls as one layout. Keep the paper and its
    // pointer coordinates in the stationary host throughout a turn.
    final followDevice = tablet;
    final physicalTurns = EditorDisplay.turnsOf(context);
    final displaySize = physicalTurns.isOdd ? host.flipped : host;
    final screen = followDevice ? displaySize : host;
    final turns = followDevice ? 0 : physicalTurns;
    final tabletRails = tablet && screen.width > screen.height && screen.width >= 900;
    final landscapeRails = !tablet && screen.width > screen.height;
    final horizontalTabletDock = tablet && !tabletRails;
    final gestures = brushPrefs?.gestures ?? initialGestures;
    final verticalStrip = landscapeRails || tabletRails;
    Widget dropSource(Widget child, _TipDrop tip) => _photoSession != null ? child : Draggable<_TipDrop>(
      // Draggable chooses its axis recognizer at mount. Recreate it when
      // the strip turns so a swipe along the new axis still scrolls.
      key: ValueKey((verticalStrip, child.key)),
      data: tip,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      affinity: tip.erase ? null : verticalStrip ? Axis.horizontal : Axis.vertical,
      maxSimultaneousDrags: 1,
      feedback: FractionalTranslation(
        translation: const Offset(-.5, -.5),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tip.erase ? canvasDesk : Color(doc.color),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: SizedBox.square(
            dimension: 34,
            child: Center(child: tip.erase
                ? const ToolGlyph(DrawingTool.eraser)
                : Icon(Icons.brush, size: 18,
                    color: Color(doc.color).computeLuminance() > .45 ? canvasDesk : Colors.white)),
          ),
        ),
      ),
      child: child,
    );

    Widget? picker;
    final pathTips = doc.onPathLayer;
    final prefs = pathTips ? null : brushPrefs;
    final visible = <String, LibraryBrush>{
      if (prefs != null)
        for (final b in prefs.brushes)
          if (!prefs.isHidden(b)) b.id: b,
    };
    final groups = prefs?.toolbarGroups ?? <String, LibraryBrush>{};
    final activeCategory = _openGroup == 'current' ? null : groups[_activeCategory]?.id == _drawingTipId && _activeCategory != null
        ? _activeCategory
        : groups.entries.where((e) => e.value.id == _drawingTipId).firstOrNull?.key;
    void buildPicker({required String id, required GlobalKey anchor,
        required bool erasing, String? category}) {
      if (prefs == null || visible.isEmpty) return;
      final rows = prefs.groupRows(erasing: erasing);
      final previews = erasing
          ? visible.map((key, tip) => MapEntry(key, prefs.eraserPreview(tip)))
          : visible;
      if (!visible.containsKey(id)) id = visible.keys.first;
      final preferred = category ?? (erasing ? _eraserCategory : _activeCategory);
      final activeRow = rows[preferred]?.contains(id) == true ? preferred! :
          rows.keys.firstWhere((key) => rows[key]!.contains(id));
      final pages = erasing ? _eraserPages : _groupPages;
      final groupKey = BrushPreferences.categorySection(activeRow);
      final tips = rows[activeRow]!.map((key) => previews[key]).nonNulls.toList();
      final expanded = _expandedTips;
      void selectGroup(String name) {
        if (erasing) {
          _eraserCategory = name;
          _openGroup = 'eraser';
        } else {
          _activeCategory = name;
          _openGroup = name.isEmpty || prefs.hiddenDockCategories.contains(name) ||
              (BrushPreferences.automatic.containsKey(name) && !prefs.pinnedAutomatic.contains(name))
              ? 'current' : BrushPreferences.categorySection(name);
        }
      }
      void chooseTip(String name, LibraryBrush tip) {
        setState(() => selectGroup(name));
        _equipBrush(tip, erasing: erasing, category: name.isEmpty ? null : name,
            fromLibrary: expanded);
      }
      picker = TipGroupPicker(
        key: ValueKey(expanded ? 'expanded-tip-library' : 'compact-tip-picker'),
        navigation: _tipNavigation,
        timeline: timelineVisible ? _timelineKey : null,
        anchor: anchor, panel: _groupPanel,
        header: tablet ? _canvasHeader : null,
        expanded: expanded,
        groupData: TipGroupData(
          library: prefs, erasing: erasing,
          rows: rows, activeRow: activeRow,
          visible: previews, names: prefs.showTipNames,
          pages: pages,
          toggleNames: () {
            setState(() => prefs.showTipNames = !prefs.showTipNames);
            _saveBrushPreferences();
          },
          select: chooseTip,
          adjust: () => _adjustTip(fromRail: true, studio: true),
          rename: (name, next) {
            prefs.renameCategory(name, next);
            setState(() {
              final old = BrushPreferences.categorySection(name);
              pages[BrushPreferences.categorySection(next)] = pages.remove(old) ?? 0;
              if (activeRow == name) selectGroup(next);
            });
            _saveBrushPreferences();
          },
          move: (from, to, tip, before) {
            final follow = activeRow == from && id == tip;
            prefs.moveGroupTip(from, to, tip, before: before);
            setState(() {
              if (follow) {
                if (!erasing) prefs.categoryDefaults[to] = tip;
                selectGroup(to);
              } else if (!erasing && category != null) {
                prefs.categoryDefaults[category] = id;
              }
              for (final name in {from, to}) {
                final list = prefs.categories[name]!.where(visible.containsKey).toList();
                final preview = prefs.categoryPreview(name, visible);
                pages[BrushPreferences.categorySection(name)] =
                    preview == null ? 0 : list.indexOf(preview.id) ~/ 6;
              }
            });
            _saveBrushPreferences();
          },
          manage: (organize) => TipLibraryMenu(
            organize: organize,
            library: prefs,
            tip: previews[id]!,
            row: prefs.categories.containsKey(activeRow) ? activeRow : '',
            erasing: erasing,
            color: erasing ? 0xffffffff : doc.color,
            artistColors: colors,
            onInkSelected: erasing ? null : _tipInkSelection,
            onImported: (name) {
              final first=prefs.categories[name]!.first;
              final imported=prefs.brushes.firstWhere((b)=>b.id==first);
              chooseTip(name,erasing?prefs.eraserPreview(imported):imported);
              setState(()=>_tipNavigation++);
            },
            onSaved: (edited) {
              finger = prefs.finger;
              _libraryPreviewRevision = ++_brushPreviewRevision;
              _tunedTipRevisions.clear();
              final member = prefs.categories[activeRow]?.contains(edited.id) == true;
              chooseTip(member ? activeRow : '', edited);
              _saveBrushPreferences();
            },
            changed: () {
              if (!mounted) return;
              // Membership edits can remove the slot that anchored the picker.
              final removed = prefs.isHidden(visible[id]!) || !prefs.brushes.any((tip) => tip.id == id);
              if (removed) {
                if (doc.pixelTip?.id == id) {
                  doc.pixelTip = null;
                  doc.usePixelEraser = false;
                }
                if (doc.libraryBrush?.id == id) {
                  prefs.penId = null;
                  doc.libraryBrush = prefs.editorPen;
                }
                if (doc.eraserBrush?.id == id) {
                  prefs.eraserId = null;
                  doc.usePixelEraser = true;
                  doc.eraserBrush = prefs.eraserForPen(doc.libraryBrush);
                }
                doc.restorePaintSize();
                _saveBrushPreferences();
              }
              final lostSlot = removed || category != null &&
                  prefs.toolbarGroups[category]?.id != id;
              setState(() {
                if (lostSlot) {
                  _openGroup = null;
                  _expandedTips = false;
                } else {
                  _tipNavigation++;
                }
              });
            },
          ),
          changed: () {
            if (!mounted) return;
            final removedPen=doc.libraryBrush!=null && !prefs.brushes.any((b)=>b.id==doc.libraryBrush!.id);
            final removedEraser=doc.eraserBrush!=null && !prefs.brushes.any((b)=>b.id==doc.eraserBrush!.id);
            if(removedPen)doc.libraryBrush=prefs.editorPen;
            if(removedEraser)doc.eraserBrush=prefs.eraserForPen(doc.libraryBrush);
            if(removedPen || removedEraser)doc.restorePaintSize();
            // Keep the expanded picker mounted even if its old slot disappears.
            setState(() {
              if (erasing) return;
              final slots = prefs.toolbarGroups;
              final next = slots[activeRow]?.id == id ? activeRow :
                  slots.entries.where((e) => e.value.id == id).firstOrNull?.key;
              _openGroup = next == null ? 'current' : BrushPreferences.categorySection(next);
              if (next != null) _activeCategory = next;
            });
            _saveBrushPreferences();
          },
          toggle: () {
            if (expanded && _libraryTip == null && anchor.currentContext != null) {
              Scrollable.ensureVisible(anchor.currentContext!);
            }
            setState(() => _expandedTips = !expanded);
          },
        ),
        strip: erasing ? _eraserButton : _folderAnchor, scroll: _shortcutScroll,
        vertical: landscapeRails || tabletRails, turns: turns,
        name: prefs.groupLabel(activeRow),
        tips: tips, active: id, revision: _brushPreviewRevision,
        page: (pages[groupKey] ?? 0).clamp(0, (tips.length - 1) ~/ 6),
        onPage: (page) => pages[groupKey] = page,
        onSelect: (b) => chooseTip(activeRow, b),
      );
    }

    if (!pathTips && _openGroup == 'eraser' && _eraserSelected) {
      buildPicker(id: (doc.usePixelEraser ? doc.pixelTip?.id : null) ??
          doc.eraserBrush?.id ?? 'jetpack-round-v1', anchor: _eraserButton, erasing: true);
    }
    final buttonWidth = tablet ? 40.0 : 42.0;
    const buttonHeight = 40.0;
    const buttonMargin = 2.0;
    final slotExtent = (verticalStrip ? buttonHeight : buttonWidth) + 2 * buttonMargin;
    Widget groupButton(LibraryBrush? brush, {String? category}) {
      final id = brush?.id ?? _drawingTipId ?? 'current-tip';
      final slot = category == null ? 'current' : BrushPreferences.categorySection(category);
      final buttonId = category == null ? id : slot;
      final anchor = _tipButtons.putIfAbsent(buttonId, GlobalKey.new);
      final current = category == activeCategory;
      final selected = current && _drawingTipSelected;
      if (_openGroup == slot) buildPicker(id: id, anchor: anchor, erasing: false, category: category);
      final pixel = brush == null ? doc.pixelTip : null;
      final name =
          pixel?.label ??
          brush?.name ??
          (lastDrawingTip == DrawingTool.pencil
              ? 'Sketch pencil'
              : penNibLabels[doc.nib]!);
      // Group shortcuts open a particular shelf. Expose the active brush too
      // to screen readers, even with the visible names switched off.
      final group = category ?? (current && prefs?.categories[_activeCategory]?.contains(id) == true
          ? _activeCategory : null);
      final label = group == null ? name : prefs!.groupLabel(group);

      Future<void> select() async {
        if (brush == null) {
          await _select(lastDrawingTip);
        } else {
          await _equipBrush(brush, erasing: false, category: category);
        }
      }

      final button = Tooltip(
        key: ValueKey('slot-$buttonId'),
        message: label,
        excludeFromSemantics: true,
        triggerMode: TooltipTriggerMode.manual,
        child: Semantics(
          key: anchor,
          button: true,
          selected: selected,
          identifier: current ? 'editor-current-tip' : null,
          label: label == name ? name : '$label · $name',
          hint: selected || _openGroup != null
              ? 'Tap to toggle tip group. Hold for size and opacity. Drag onto canvas to fill.'
              : 'Tap to select. Tap again to open the group. Hold for size and opacity. Drag onto canvas to fill.',
          child: GestureDetector(
            key: ValueKey('tip-button-$buttonId'),
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              if (_photoSession != null && !await _finishPhotoTransform()) return;
              if (_openGroup == slot) return _dismissGroup();
              if (!selected && _openGroup == null) {
                await select();
                return;
              }
              if (prefs == null) return;
              _clearTipPreview();
              setState(() {
                if (_openGroup == null) _expandedTips = false;
                _openGroup = slot;
                _tipNavigation++;
              });
              if (!selected) select();
            },
            onLongPressStart: (_) => _holdTip(
              id,
              isSelected: () =>
                  _drawingTipSelected && (_drawingTipId ?? 'current-tip') == id,
              select: select,
            ),
            onLongPressMoveUpdate: (event) =>
                _moveTipAdjustment(id, event.globalPosition),
            onLongPressEnd: (_) => _tipDrag.finish(),
            onLongPressCancel: _tipDrag.finish,
            child: Container(
              // Keep the outline inside the clipped dock, including the first slot.
              width: buttonWidth,
              height: buttonHeight,
              margin: const EdgeInsets.all(buttonMargin),
              padding: const EdgeInsets.all(3),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: selected
                    ? Border.all(color: canvasAccent, width: 2)
                    : null,
              ),
              alignment: Alignment.center,
              child: ExcludeSemantics(
                child: UprightControl(
                  rotateLayout: tablet,
                  child: TipDockReadout(
                    name: prefs?.showTipNames == true ? name : null,
                    value: _tipValue,
                    selected: selected,
                    // Keep the stroke across the strip and the numbers upright.
                    child: RotatedBox(
                      quarterTurns: horizontalTabletDock ? 3 : 0,
                      child: pixel != null
                          ? PixelTipPreview(pixel, settings: doc.pixelPreviewSettings())
                          : brush == null
                          ? PenNibSample(doc.nib)
                          : BrushSpecimen(
                              brush: brush,
                              revision:
                                  _tunedTipRevisions[brush.id] ??
                                  _libraryPreviewRevision,
                              height: 24,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return dropSource(button, (
        erase: false, brush: brush, pixel: pixel,
        tool: brush == null ? lastDrawingTip : DrawingTool.pen,
      ));
    }

    final currentBrush =
        lastDrawingTip == DrawingTool.pencil || doc.pixelTip != null
        ? null
        : doc.libraryBrush;
    final shortcuts = pathTips ? _pathButtons(tablet: tablet) : <Widget>[
      if (activeCategory == null) groupButton(currentBrush),
      for (final e in groups.entries) groupButton(e.value, category: e.key),
    ];
    void revealSlot() {
      if (pathTips || _libraryTip == null) return;
      final index = activeCategory == null ? 0 : groups.keys.toList().indexOf(activeCategory);
      if (index >= 0) _revealLibraryTip(index, slotExtent);
    }
    revealSlot();
    final brushShortcuts = KeyedSubtree(
      key: _folderAnchor,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          revealSlot();
          return false;
        },
        child: NotificationListener<UserScrollNotification>(
          onNotification: (_) {
            // Manual browsing takes precedence until the next library pick.
            _libraryTip = null;
            _revealedSlot = null;
            return false;
          },
          child: ListView(
            key: ValueKey(pathTips ? 'svg-brush-shortcuts' : 'brush-shortcuts'),
            controller: pathTips ? null : _shortcutScroll,
            itemExtent: slotExtent,
            padding: verticalStrip
                ? const EdgeInsets.symmetric(vertical: _stripInset)
                : const EdgeInsets.symmetric(horizontal: _stripInset),
            primary: false,
            shrinkWrap: tabletRails,
            scrollDirection: verticalStrip ? Axis.vertical : Axis.horizontal,
            children: shortcuts,
          ),
        ),
      ),
    );
    final shortcut = _lastTrayTool ?? _activeTrayTool;
    final tools = ToolDock(
      transforming: _transform != null,
      filling: colorAction == 'fill',
      shortcut: shortcut,
      toolsAdjustment: shortcut == null ? null : (
        onHold: () => _holdTools(shortcut),
        onMove: (position) => _moveTipAdjustment(shortcut, position),
        onFinish: _tipDrag.finish,
        value: _tipValue,
      ),
      eraserAnchor: _eraserButton,
      wrapEraser: (button) => dropSource(button, (
        erase: true, brush: null, pixel: null, tool: DrawingTool.eraser,
      )),
      toolsAnchor: _toolsButton,
      compact: true,
      slotExtent: tablet ? 48 : 44,
      showBrushButton: false,
      currentTool: doc.tool,
      vertical: landscapeRails || tabletRails,
      action: drawingAction,
      eraserName: doc.vectorSource(doc.activeLayer) != null ? 'SVG · Erase whole paths' : (doc.usePixelEraser ? doc.pixelTip?.label : null) ?? doc.eraserBrush?.name ?? 'Round eraser',
      eraserAdjustment: (
        onHold: () => _holdTip(
          DrawingTool.eraser,
          isSelected: () => _eraserSelected,
          select: () => _select(DrawingTool.eraser),
        ),
        onMove: (position) => _moveTipAdjustment(DrawingTool.eraser, position),
        onFinish: _tipDrag.finish,
        value: _tipValue,
      ),
      brushName: pathTips ? _pathLabel : doc.pixelTip?.label ?? (lastDrawingTip == DrawingTool.pencil
          ? 'Sketch pencil' : doc.libraryBrush?.name ?? penNibLabels[doc.nib]!),
      onSelect: (tool) async {
        if (_openGroup != null && !(tool == DrawingTool.eraser && _eraserSelected)) _dismissGroup();
        if (_photoSession != null && !await _finishPhotoTransform()) return;
        if (tool == DrawingTool.pen) {
          _select(lastDrawingTip);
        } else if (tool == DrawingTool.eraser && _eraserSelected) {
          _clearTipPreview();
          if (pathTips) {
            setState(() => _tipControlsOpen = !_tipControlsOpen);
            return;
          }
          if (_openGroup == 'eraser') return _dismissGroup();
          setState(() {
            if (_openGroup == null) _expandedTips = false;
            _openGroup = 'eraser';
            _tipNavigation++;
          });
        } else if (tool == DrawingTool.select && _transform != null) {
          _select(tool);
        } else if (tool == DrawingTool.select && doc.tool == tool) {
          if (_modifyingSelection) surface.currentState?.abort();
          setState(() {
            _selectionPanelOpen = !_selectionPanelOpen;
            _finishModification();
          });
        } else {
          _select(tool);
        }
      },
      onTools: _openDrawingTools,
    );
    final media = followDevice ? EditorDisplay.uprightMedia(context) : MediaQuery.of(context);
    final showTabletTools = tabletRails && vector == null && !_controlsHidden &&
        !_hidePhotoChrome && (_photoSession == null || turns.isEven);
    // The Android caption stays on the host's top edge. In compact split
    // windows only the icons rotate, so the header still shares that edge.
    final spanHandle = _windowHandle && (!followDevice || physicalTurns == 0) &&
        CanvasHeader.canSpanHandle(media, rail: showTabletTools);
    final narrowHandle = spanHandle && CanvasHeader.needsNarrowGroups(media);
    final besideCamera = CanvasHeader.canSpanCamera(media) ||
        (spanHandle && (screen.width < 1024 || media.padding.horizontal > 0 || vector != null));
    final exportInMenu = narrowHandle || screen.width - media.padding.horizontal < 360;
    final topInset = spanHandle ? 0.0 : CanvasHeader.topInset(media);
    final inkControls = ValueListenableBuilder<List<int>>(
      valueListenable: _drawingColors,
      builder: (_, drawn, _) => QuickColorShelf(
        pickerKey: _colorsButton,
        compact: besideCamera || screen.width - media.padding.horizontal < 700 ||
            (tabletRails && screen.width < 824),
        colors: colors,
        drawn: drawn,
        selected: doc.color,
        openPicker: _openColors,
        onDropEnded: _clearFillHover,
        onSourceChanged: () => setState(colors.switchSource),
        onSelected: _selectInk,
      ),
    );
    final tipControls = _adjustingTip == null || !_tipDockAvailable
        ? null
        : TipControls(
            doc: doc,
            vertical: landscapeRails || tabletRails,
            drag: _tipDrag,
            pathFill: pathTips && drawingAction == DrawingAction.lassoFill,
            colorPush: doc.tool.retouches,
            onPreview: _previewTipValue,
            onChanged: _tipAdjusted,
            onFinished: _finishTipAdjustment,
          );
    if (defaultTargetPlatform == TargetPlatform.android) {
      stylusHost.setSizeRailVisible(tipControls != null);
    }
    final tiltStatus = tipControls != null && !pathTips &&
            (doc.activeBrush?.pencil == true ||
                (doc.tool == DrawingTool.pen &&
                    doc.libraryBrush == null &&
                    doc.nib == InkNib.tiltShading))
        ? ValueListenableBuilder<int?>(
            valueListenable: tiltDegrees,
            builder: (_, angle, _) => Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
              child: Text(
                angle == null ? 'Touch pen to measure tilt' : 'Pen tilt ${angle}°',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
              ),
            ),
          )
        : null;
    final selectionControls = _transform != null
        ? TransformControls(tool: _transform!, cancel: () => _finishTransform(cancel: true),
            apply: _applyTransform)
        : Stack(
      alignment: Alignment.center,
      children: [
        Offstage(
          offstage: doc.hasFloatingMove,
          child: SelectionControls(
            doc: doc,
            pathDetail: _pathDetail,
            onDetail: _changeDetail,
            onPathSelection: (copy) {
              final target = doc;
              _writePaths(() => target.editSelectedPaths(copy: copy,
                  stillOpen: () => mounted && identical(target, doc)));
            },
            selectionShape: selectionShape,
            selectionOperation: selectionOperation,
            closeDraft: () => surface.currentState?.abort(),
            onShadow: () => surface.currentState?.armShadowPull(),
            onTransform: _startTransform,
            onTransformPhoto: () => _transformPhotoLayer(doc.layerId(doc.activeLayer)),
            modifying: _modifyingSelection,
            onModify: () => setState(() {
              _resetWand();
              if (_modifyingSelection) {
                _finishModification();
              } else {
                _modifyingRegion = doc.region;
              }
            }),
            onShape: (value) => setState(() {
              _resetWand();
              selectionShape = value;
            }),
            onOperation: (value) => setState(() => selectionOperation = value),
            redraw: () {
              _resetWand();
              setState(_finishModification);
            },
            edited: () {
              _finishModification();
              _changed();
            },
          ),
        ),
        if (doc.hasFloatingMove)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Drag to adjust · Tap to place'),
              IconButton(
                tooltip: 'Cancel move',
                icon: const TipIcon(Icons.close),
                onPressed: () => surface.currentState?.cancelMove(),
              ),
              IconButton(
                tooltip: 'Place selection',
                icon: const TipIcon(Icons.check),
                onPressed: () => surface.currentState?.placeMove(),
              ),
            ],
          ),
      ],
    );
    clipPlayback.sync(doc, playing: animationPlaying);
    final historyButtons = (doc.canUndo, doc.canRedo, doc.hasBranches);
    final route = ModalRoute.of(context);
    final drawingSurface = vector != null || ready && (widget.book == null || store != null)
        ? _Paper(
            key: surface,
            pathPen: _pathPen,
            pathDetail: doc.tool == DrawingTool.select && _transform == null ? _pathDetail : null,
            board: route is PrototypeDrawingRoute && _replay == null &&
                !_replacing && _transform == null && _photoSession == null &&
                !filling && !animationPlaying && doc.region == null
                ? route : null,
            returnToBoard: _returnToBoard,
            turnView: _viewTurn,
            replay: _replay,
            glyphGuide: widget.glyphGuide,
            showPhotoTransform: _showPhotoTransform,
            replacement: !_replacing ? null : (camera) => ReplaceColorPanel(
              key: _replacement,
              doc: doc,
              colors: colors,
              drawn: _replacementColors!,
              camera: camera,
              panelSpace: tablet ? _panelSpace : null,
              onFinish: _endReplacement,
            ),
            vector: vector,
            transform: _transform,
            preview: _previewOpen ? _canvasPreview : null,
            pageCamera:widget.pageCameras?[widget.book?.currentId],
            canOnlyNavigate: () => vector?.play != null || _layersOpen || doc.guides.subject != null || doc.guides.gesture != null || (animationPlaying && !doc.liveRecording) ||
                (_timelineKey.currentState?.loadingDrawing ?? false),
            edgeAxis: tablet || _controlsHidden ? null : landscapeRails ? Axis.horizontal : Axis.vertical,
            fitViewport: _strokeViewport,
            onStrokeEdge: (viewport) {
              final box = _deskKey.currentContext?.findRenderObject() as RenderBox?;
              final rect = viewport == null || box == null
                  ? null : viewport.shift(-box.localToGlobal(Offset.zero));
              if (_strokeViewport != rect) setState(() => _strokeViewport = rect);
            },
            doc: doc,
            onOrientationChanged: () {
              if (vector != null) return;
              setState(() {});
              _save();
            },
            onEraseEnd: _afterErase,
            onPhotoErase: _finishPhotoErase,
            saveGestures: _saveBrushPreferences,
            clipPlayback: clipPlayback,
            onPlacingPhotos: (busy) => setState(() => _committingPhoto = busy),
            zoomPercent: zoomPercent,
            inkProgress: inkProgress,
            diagnostics: _measurements,
            shadowOpacity: _lastBrushOpacity,
            tipValue: _tipValue,
            tipName: _tipName,
            onChanged: () {
              brushPrefs?.activity.record(_usageKeys());
              if (doc.tool == DrawingTool.pen || doc.tool == DrawingTool.pencil)
                colors.record(doc.color);
              // Every commit still repaints the paper, records history and
              // saves. Avoid rebuilding the entire dock between already
              // lifted strokes when its history controls are unchanged.
              final queued = surface.currentState?._processing.following.firstOrNull?.lifted == true &&
                  widget.book == null && !timelineVisible && !_layersOpen &&
                  _openGroup == null && !animationPlaying && !doc.liveRecording &&
                  historyButtons == (doc.canUndo, doc.canRedo, doc.hasBranches);
              _changed(refreshControls: !queued);
            },
            onColorPoint: colorAction == null ? null : applyColorAction,
            tiltDegrees: tiltDegrees,
            gestures: gestures,
            onShortcut: vector == null ? _shortcut : (action, _) {
              if (action == PenShortcut.undo) vector.undoAction?.call();
              if (action == PenShortcut.redo) vector.redoAction?.call();
            },
            originalImageColors: colors.originalImageColors,
            selectionShape: selectionShape,
            selectionOperation: selectionOperation,
            drawingAction: vector != null
                ? (vector.pan ? DrawingAction.hand : null)
                : colorAction == null ? drawingAction : null,
            modifyingSelection: _modifyingSelection,
            onWand: _selectConnected,
            onSelection: () => setState(() {
              if (!_modifyingSelection &&
                  (_modifyingRegion != null || doc.region != null)) {
                _finishModification();
              }
            }),
          )
        : const Center(child: CircularProgressIndicator());
    final colorTarget = DragTarget<int>(
      onMove: _hoverColor,
      onLeave: (_) => _clearFillHover(resetAttempt: false),
      onAcceptWithDetails: _dropColor,
      builder: (_, _, _) => Listener(
        onPointerDown: _beginCanvasContact,
        onPointerMove: _moveCanvasContact,
        onPointerUp: _endCanvasContact,
        onPointerCancel: _endCanvasContact,
        onPointerPanZoomStart: _beginCanvasContact,
        onPointerPanZoomEnd: _endCanvasContact,
        child: drawingSurface,
      ),
    );
    final paper = DragTarget<_TipDrop>(
      onAcceptWithDetails: _dropTip,
      builder: (_, _, _) => colorTarget,
    );
    final wideTimeline = displaySize.width > displaySize.height;
    final timeline = TimelinePanel(
      landscape: wideTimeline,
      // Phone docks stay fixed in the host even when their contents invert.
      bottomDocked: turns != 2,
      key: _timelineKey,
      doc: doc,
      thumbnails: frameThumbnails,
      editClips: _openClipTools,
      recordMotion: (end, timing) async {
        return _withPhotoControls(() => surface.currentState?.recordMotion(end, timing));
      },
      close: _toggleTimeline,
      change: _changed,
      preview: () {
        if (_previewOpen) {
          _previewRevision.value++;
          _queueDrawingPalette();
        }
        setState(() {});
      },
      playing: (v) {
        if (v) _time?.pause();
        surface.currentState?.abort();
        setState(() {
          _playbackTap.clear();
          animationPlaying = v;
          doc.setOnionPreview(!v && timelineVisible);
        });
      },
    );
    // Side rails keep their full height. Rotated phone panels already align
    // to the lower edge in their own upright coordinate system.
    final timelineInCanvas = landscapeRails || turns.isOdd;
    final timelineDock = Offstage(
      offstage: _replacing || _controlsHidden || _strokeViewport != null || _photoSession != null,
      child: _drawingChrome(UprightPanel(
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              if (_openGroup != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _openGroup != null) setState(() {});
                });
              }
              return false;
            },
            child: SizeChangedLayoutNotifier(
              child: followDevice
                  ? Padding(padding: const EdgeInsets.all(6), child: timeline)
                  : timeline,
            ),
          ),
        ),
      )),
    );
    final canvasOverlays = Stack(
      key: _panelSpace,
      fit: StackFit.expand,
      children: [
        if (_previewOpen && !_transformingPhoto && !_replacing)
          CanvasPreview(
            key: _canvasPreview,
            dock: _previewDock,
            palette: _previewMean,
            onPullDirty: () {
              if (_paletteTimer?.isActive == true) _queueDrawingPalette(opening: true);
            },
            onHandleBounds: defaultTargetPlatform == TargetPlatform.android
                ? stylusHost.setPreviewHandle
                : null,
            doc: doc,
            changes: _previewRevision,
            onRemove: () => setState(() => _previewOpen = false),
          ),
        if (!_transformingPhoto && !_replacing)
          for (final (index, reference) in _references.indexed)
            PreviewWindow(
              key: ObjectKey(reference),
              dock: _previewDock,
              label: 'Image reference ${index + 1}, ${reference.name}',
              initialOrigin: Offset(40 + 24.0 * (index % 6), 104 + 28.0 * (index % 9)),
              aspectRatio: reference.image.width / reference.image.height,
              artwork: RawImage(image: reference.image, fit: BoxFit.contain),
              ink: reference.color,
              onHandleBounds: defaultTargetPlatform == TargetPlatform.android
                  ? (rect) => stylusHost.setPreviewHandle(rect, owner: reference)
                  : null,
              onRemove: () {
                setState(() => _references.remove(reference));
                reference.image.dispose();
              },
            ),
        if (doc.tool == DrawingTool.cloneStamp && _tipDockAvailable && !_replacing &&
            vector == null && !animationPlaying && _photoSession == null)
          UprightPanel(
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Flexible(child: CloneStampPanel(
                doc: doc,
                done: () => _chooseDrawingTool('draw'),
                save: _saveBrushPreferences,
              )),
              if (timelineVisible && timelineInCanvas) timelineDock,
            ]),
          )
        else if (timelineVisible && timelineInCanvas) timelineDock,
        if (_controlsHidden)
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filledTonal(
              tooltip: 'Show drawing controls',
              icon: const UprightControl(child: TipIcon(Icons.more_horiz)),
              onPressed: () => setState(() => _controlsHidden = false),
            ),
          ),
        if (!_controlsHidden && vector == null)
          IgnorePointer(
            child: Align(
              alignment: const Alignment(0, -.62),
              child: ListenableBuilder(
                listenable: Listenable.merge([_tipName, _layerMessage]),
                builder: (_, _) {
                  final name = _layerMessage.value ?? _tipName.value;
                  if (name == null) return const SizedBox.shrink();
                  return UprightControl(
                    child: ChromeIsland(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 14)),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        if (_measurements case final counters?)
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Align(
              alignment: Alignment.topLeft,
              child: CanvasDiagnostics(doc: doc, measurements: counters),
            ),
          ),
      ],
    );
    // Rotate the whole panel so its rows, text and hit targets share the
    // device's axes. Keep it attached to the stationary dock.
    final selection = !_replacing && _photoSession == null && (_transform != null || doc.tool == DrawingTool.select && _selectionPanelOpen)
        ? RotatedBox(
            quarterTurns: turns,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: turns.isOdd && !tabletRails ? 192 : 384,
                maxHeight: turns.isOdd
                    ? tabletRails ? math.min(320, screen.width * .3) : 320
                    : screen.height * (landscapeRails && selectionShape == SelectionShape.wand ? .8 : .4),
              ),
              child: SingleChildScrollView(
                primary: false,
                child: selectionControls,
              ),
            ),
          )
        : null;

    void clearSelection() {
      surface.currentState?.abort();
      _resetWand();
      setState(() {
        _finishModification();
        doc.region = null;
      });
    }
    final deselect = !_replacing && _photoSession == null && selection == null &&
            doc.region != null && !doc.hasFloatingMove
        ? Tooltip(
            message: 'Deselect',
            child: landscapeRails || tabletRails
                ? IconButton(
                    icon: const UprightControl(child: TipIcon(Icons.deselect)),
                    onPressed: clearSelection,
                  )
                : UprightControl(
                    rotateLayout: true,
                    child: TextButton.icon(
                      onPressed: clearSelection,
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      icon: const TipIcon(Icons.close),
                      label: const Text('Deselect'),
                    ),
                  ),
          )
        : null;
    final edges = DisplayEdges.from(media.copyWith(
      padding: media.padding.copyWith(top: topInset),
    ));
    final visiblePicker = _controlsHidden || _reviewingGaps || _transformingPhoto || vector != null
        ? null : picker;
    Widget layoutControls(Widget controls) {
      if (!tabletRails || vector != null) return controls;
      return Row(
        textDirection: TextDirection.ltr,
        children: [
          if (showTabletTools)
            TabletToolRail(
              brush: brushShortcuts,
              tools: tools,
              adjustments: tipControls,
              adjustmentStatus: tiltStatus,
            ),
          Expanded(child: controls),
        ],
      );
    }
    Widget workspace(Widget controls) {
      final chrome = Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            top: !besideCamera && !spanHandle,
            minimum: EdgeInsets.only(top: topInset),
            // Keep the tablet panel space measured without exposing inactive
            // editor controls to paint, hit testing, focus or accessibility.
            child: Offstage(
              offstage: _reviewingGaps || _replacing,
              child: ExcludeFocus(
                excluding: _replacing,
                child: layoutControls(controls),
              ),
            ),
          ),
          if (visiblePicker != null) visiblePicker,
          if (_saveFailed)
            SaveWarning(
              lastSaved: _lastSaved,
              busy: _rescuing,
              page: widget.book != null,
              retry: () => _recoverSave(copy: false),
              copy: () => _recoverSave(copy: true),
            ),
        ],
      );
      return TipTapObserver(
        excluded: [_folderAnchor, _eraserButton, _groupPanel, if (visiblePicker == null) _timelineKey],
        canDismiss: () => visiblePicker != null || _timelineKey.currentState?.hasFrameMenu == true,
        // The canvas listener runs first. Keep controls, pen dots on the
        // artwork and secondary-button camera gestures out of dismissal.
        acceptClick: visiblePicker == null ? null : (event) =>
            _canvasContacts.contains(event.pointer) &&
            (event.kind == PointerDeviceKind.mouse || _outsidePaper(event.position)),
        dismiss: () {
          if (visiblePicker != null) {
            _dismissGroup();
          } else {
            _timelineKey.currentState?.dismissFrameMenu();
          }
        },
        child: Stack(
          key: _deskKey,
          fit: StackFit.expand,
          children: [
            if (widget.book case final book?)
              PageDesk(key: _pages, book: book, paper: paper, onTurn: _turnPage)
            else if (vector == null) paper,
            if (_photoSession case final session?) session.child,
            ValueListenableBuilder<bool>(
              valueListenable: _blending,
              builder: (_, hidden, child) => Offstage(offstage: hidden || _replay != null, child: child),
              child: followDevice ? UprightPanel(child: chrome) : chrome,
            ),
          ],
        ),
      );
    }
    final editor = PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || committingLayer || turningPage) return;
        if (_replacing) {
          _replacement.currentState?.cancel();
          return;
        }
        if (visiblePicker != null) return _dismissGroup();
        if (_photoSession case final session?) return session.cancel();
        if (vector != null) return vector.close();
        if (_transform != null) { _finishTransform(cancel: true); return; }
        if (surface.currentState?.finishClipPlacement(null) == true) return;
        if (_controlsHidden) {
          setState(() => _controlsHidden = false);
          return;
        }
        if (surface.currentState?.cancelMove() == true) return;
        if (doc.region != null) {
          surface.currentState?.abort();
          setState(() => doc.region = null);
          return;
        }
        // Some Android devices deliver Back even inside gesture exclusions.
        // Keep the canvas open until the artist uses the editor arrow.
        if (!Platform.isAndroid && Navigator.canPop(context)) _exitEditor();
      },
      child: _FillGuard(
        filling: filling && !_reviewingGaps,
        blockingFill: _blockingFill,
        committingLayer: committingLayer,
        cancel: () {
          _editableFill?.cancel();
          _pendingFill?.cancel();
          if (_blockingFill) doc.cancel();
        },
        child: CanvasNoticeHost(
          dock: _noticeDock,
          child: Scaffold(
          backgroundColor: canvasDesk,
          body: workspace(
            Column(
              children: [
                if (vector != null) ...[
                  _drawingChrome(CanvasHeader(
                    edges: edges, besideCamera: besideCamera, title: _projectTitle,
                    narrowHandle: narrowHandle,
                    exit: vector.close, zoomPercent: zoomPercent, layerName: '',
                    layerControl: Padding(padding: const EdgeInsets.all(3), child: vector.colorButton()),
                    undo: vector.undoAction, redo: vector.redoAction,
                    exportMenu: (_) => vector.files(),
                    more: exportInMenu ? vector.files() : IconButton(
                      tooltip: 'Fit canvas', icon: const TipIcon(Icons.fit_screen),
                      onPressed: () => surface.currentState?.fit(),
                    ),
                  )),
                  if (vector.busy) const LinearProgressIndicator(),
                  Expanded(
                    child: Flex(
                      direction: landscapeRails ? Axis.horizontal : Axis.vertical,
                      children: [
                        Expanded(child: Padding(padding: const EdgeInsets.all(8), child: paper)),
                        Padding(
                          padding: const EdgeInsets.all(6),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: landscapeRails ? math.min(340, screen.width * .48) : 520,
                              maxHeight: landscapeRails ? screen.height : screen.height * .38,
                            ),
                            child: SingleChildScrollView(child: vector.dock()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                if (!_controlsHidden && _strokeViewport == null)
                  _drawingChrome(CanvasHeader(
                    key: _canvasHeader,
                    edges: edges,
                    besideCamera: besideCamera,
                    title: _viewTurn ? 'Rotated view · $_projectTitle' : _projectTitle,
                    spanHandle: spanHandle,
                    narrowHandle: narrowHandle,
                    colors: inkControls,
                    exit: Navigator.canPop(context) ? _exitEditor : null,
                    layerName: doc.layerPosition,
                    inkProgress: inkProgress,
                    zoomPercent: zoomPercent,
                    openLayers: (anchor) =>
                        _canvasAction('layers', anchor: anchor),
                    undo: !turningPage && !exiting &&
                        (_photoSession != null || _transform != null || doc.canUndo || _hasPageHistory(false) ||
                            doc.hasFloatingMove ||
                            surface.currentState?.shadow != null)
                        ? () => _shortcut(PenShortcut.undo, Offset.zero)
                        : null,
                    startUndoHold: _startUndoHold,
                    branches: doc.hasBranches && _photoSession == null ? _pickBranch : null,
                    redo: _photoSession == null && (doc.canRedo || _hasPageHistory(true))
                        ? () => _shortcut(PenShortcut.redo, Offset.zero)
                        : null,
                    exportMenu: (withLabel) => Semantics(
                      identifier: 'editor-export',
                      child: CanvasMenuButton<String>(
                        tooltip: 'Export',
                        onSelected: _canvasAction,
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'export',
                            child: Text('Export artwork'),
                          ),
                          if (widget.mode == null || _hasViews) const PopupMenuItem(
                            value: 'projectExport',
                            child: Text('Export editable project'),
                          ),
                          if (_allowsTimeline) PopupMenuItem(
                            value: 'export-animation',
                            enabled:
                                doc.frameCount > 1 || doc.videoEdit != null,
                            child: const Text('Export animation'),
                          ),
                          if (_allowsTimeline && doc.videoEdit == null && doc.hasAnimationTimeline)
                            const PopupMenuItem(
                              value: 'export-sheet',
                              child: Text('Sprite sheet'),
                            ),
                        ],
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: withLabel ? 8 : 4,
                          ),
                          child: SizedBox(
                            height: besideCamera || screen.width < 390 ? 40 : 46,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const UprightControl(child: TipIcon(Icons.ios_share, size: 18)),
                                if (withLabel) ...[
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: const UprightControl(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            'Export',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    more: Semantics(
                      customSemanticsActions: {
                        const CustomSemanticsAction(label: 'Fit canvas'): () => surface.currentState?.fit(),
                      },
                      child: CanvasMenuButton<String>(
                      key: _canvasActionsButton,
                      tooltip: 'Canvas actions',
                      icon: UprightControl(child: ProgressWarning(
                        recording: recording, child: const TipIcon(Icons.more_horiz),
                      )),
                      onSelected: (value) {
                        if (value == 'lock-screen-rotation') {
                          EditorDisplay.toggleRotationLock(context);
                        } else if (value == 'legend') {
                          _showIcons(context);
                        } else {
                          _canvasAction(value);
                        }
                      },
                      itemBuilder: (_) => [
                        if (widget.canvasSession != null && !animationPlaying)
                          const PopupMenuItem(value:'canvas-views',child:Text('Canvas view')),
                        if (doc.canEditLastStroke && !animationPlaying)
                          PopupMenuItem(value: 'last-stroke', child: Text(doc.editableStrokeCount > 1 ? 'Edit strokes' : 'Edit last stroke')),
                        if (!widget.iconDraft && !animationPlaying && !doc.liveRecording)
                          const PopupMenuItem(value: 'character', child: Text('Character creator')),
                        if (!widget.iconDraft)
                          const PopupMenuItem(value: 'legend', child: Text('Icon legend')),
                        if (exportInMenu) ...[
                          const PopupMenuItem(value: 'export', child: Text('Export artwork')),
                          if (widget.mode == null || _hasViews) const PopupMenuItem(value: 'projectExport', child: Text('Export editable project')),
                          if (_allowsTimeline) const PopupMenuItem(value: 'export-animation', child: Text('Export animation')),
                          if (_allowsTimeline && doc.videoEdit == null && doc.hasAnimationTimeline)
                            const PopupMenuItem(value: 'export-sheet', child: Text('Sprite sheet')),
                        ],
                        if (showInkExperiments && !widget.iconDraft)
                          PopupMenuItem(
                            value: 'ink-mode',
                            enabled: (!doc.wetStroke || surface.currentState?.viewportDraining == true) &&
                                !doc.liveRecording && !animationPlaying,
                            child: const Text('Brush rendering'),
                          ),
                        PopupMenuItem(
                          value: 'brush-size-unit',
                          enabled: brushPrefs != null,
                          child: const Text('Tip size unit'),
                        ),
                        const PopupMenuItem(
                          value: 'document',
                          child: Text('Canvas and layers'),
                        ),
                        const PopupMenuItem(
                          value: 'actual-pixels',
                          child: Text('Actual pixels (100%)'),
                        ),
                        PopupMenuItem(
                          value: 'canvas-preview',
                          child: Text(
                            _previewOpen
                                ? 'Hide canvas preview'
                                : 'Canvas preview',
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'image-reference',
                          child: Text('Add image reference'),
                        ),
                        const PopupMenuItem(value: 'export-settings', child: Text('Export destination')),
                        PopupMenuItem(
                          value: 'gestures',
                          enabled: brushPrefs != null,
                          child: const Text('Gestures and pen'),
                        ),
                        const PopupMenuDivider(),
                        if (_allowsTimeline) const PopupMenuItem(
                          value: 'timeline',
                          child: Text('Animation timeline'),
                        ),
                        if (_allowsTimeline) const PopupMenuItem(
                          value: 'video',
                          child: Text('Video clips'),
                        ),
                        PopupMenuItem(
                          value: 'progress',
                          child: ProgressWarning(
                            recording: recording, menu: true,
                            child: const Text('Replay drawing progress'),
                          ),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'clear',
                          child: Text('Clear active layer'),
                        ),
                        const PopupMenuItem(
                          value: 'hide-controls',
                          child: Text('Hide controls'),
                        ),
                        if (EditorDisplay.rotationLocked(context) case final locked?)
                          PopupMenuItem(
                            value: 'lock-screen-rotation',
                            child: Text(
                              locked
                                  ? 'Unlock screen rotation'
                                  : 'Lock screen rotation',
                            ),
                          ),
                        PopupMenuItem(
                          value: 'diagnostics',
                          child: Text(
                            _measurements == null
                                ? 'Diagnostics'
                                : 'Hide diagnostics',
                          ),
                        ),
                        if (_measurements != null)
                          const PopupMenuItem(value: 'copy-diagnostics', child: Text('Copy diagnostics')),
                      ],
                      ),
                    ),
                  )),
                if (committingLayer) const LinearProgressIndicator(),
                if (!_replacing && colorAction != null && !filling && _photoSession == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: ChromeIsland(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  'Tap an area to fill',
                                ),
                              ),
                              if (colorAction == 'fill')
                                Expanded(
                                  child: FineSlider(
                                    value: tolerance.toDouble(),
                                    max: 255,
                                    divisions: 255,
                                    label: 'Tolerance $tolerance',
                                    onChanged: (v) =>
                                        setState(() => tolerance = v.round()),
                                  ),
                                ),
                              if (colorAction == 'fill')
                                PopupMenuButton<int>(
                                  tooltip: 'Close outline gaps',
                                  onSelected: (gap) {
                                    _clearFillHover();
                                    setState(() {
                                      askAboutGaps = gap < 0;
                                      if (!askAboutGaps) fillGap = gap;
                                    });
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: -1,
                                      child: Text('Ask about gaps'),
                                    ),
                                    const PopupMenuDivider(),
                                    for (final gap in gapWidths)
                                      PopupMenuItem(
                                        value: gap,
                                        child: Text(gap == 0 ? 'Off' : 'Close up to $gap px'),
                                      ),
                                  ],
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      askAboutGaps ? 'Ask about gaps' : fillGap == 0 ? 'Gaps off' : 'Gaps $fillGap px',
                                    ),
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Cancel',
                                onPressed: () => setState(() {
                                  colorAction = null;
                                  _lastInkTool = null;
                                }),
                                icon: const TipIcon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (widget.book case final book? when (!_hasViews || widget.mode != ProjectMode.animation) && !_replacing && !_controlsHidden && _strokeViewport == null && _photoSession == null)
                  PageControls(
                    book: book, desk: _pages, turn: _turnPage, manage: _managePages,
                    add: () => _changePage(() => book.edit('add')),
                    viewIcon: !_hasViews ? null : switch (widget.mode) {
                      ProjectMode.comic => Icons.menu_book_outlined,
                      ProjectMode.prototype => Icons.account_tree_outlined,
                      _ => Icons.layers_outlined,
                    },
                    chooseView: () => _canvasAction('canvas-views'),
                  ),
                if (error != null && _strokeViewport == null) Text(error!),
                if (_replacing && !tablet)
                  const Spacer()
                else if (landscapeRails && !_controlsHidden)
                  Expanded(
                    child: LandscapeCanvasWorkspace(
                      edges: edges,
                      hideRails: _strokeViewport != null,
                      showTools: !_hidePhotoChrome && (_photoSession == null || turns.isEven),
                      canvas: canvasOverlays,
                      tools: tools,
                      colors: const SizedBox.shrink(),
                      brush: brushShortcuts,
                      adjustments: tipControls,
                      adjustmentStatus: tiltStatus,
                      selection: selection,
                      deselect: deselect,
                    ),
                  )
                else if (tabletRails)
                  Expanded(
                    child: TabletCanvasWorkspace(
                      canvas: canvasOverlays,
                      showTools: showTabletTools,
                      selection: selection,
                      deselect: deselect,
                    ),
                  )
                else
                  Expanded(child: canvasOverlays),
                if (timelineVisible && !timelineInCanvas) timelineDock,
                if (!tabletRails && !landscapeRails && (tablet || !_replacing) &&
                    !_controlsHidden && _strokeViewport == null && _photoSession == null)
                  _drawingChrome(SizeChangedLayoutNotifier(
                    key: _noticeDock,
                    child: CanvasFooter(
                    edges: edges,
                    tools: tools,
                    brush: brushShortcuts,
                    selection: selection,
                    deselect: deselect,
                    adjustments: tipControls,
                    adjustmentStatus: tiltStatus,
                  ))),
                ],
              ],
            ),
          ),
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        for (final meta in [false, true]) ...{
          SingleActivator(
            LogicalKeyboardKey.keyZ,
            control: !meta,
            meta: meta,
          ): () => vector == null ? _shortcut(PenShortcut.undo, Offset.zero) : vector.undoAction?.call(),
          SingleActivator(
            LogicalKeyboardKey.keyZ,
            control: !meta,
            meta: meta,
            shift: true,
          ): () => vector == null ? _shortcut(PenShortcut.redo, Offset.zero) : vector.redoAction?.call(),
          SingleActivator(
            LogicalKeyboardKey.digit0,
            control: !meta,
            meta: meta,
          ): () =>
              surface.currentState?.fit(),
        },
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        onKeyEvent: TabletButtons.desktop ||
            defaultTargetPlatform == TargetPlatform.android ? (_, event) {
          if (event is KeyUpEvent ||
              FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) {
            return KeyEventResult.ignored;
          }
          final key = TabletButtons.chord(event);
          return key != null && _tabletButton(key, repeat: event is KeyRepeatEvent)
              ? KeyEventResult.handled : KeyEventResult.ignored;
        } : null,
        child: CanvasPanelScope(
          panelSpace: _panelSpace,
          navigation: (dialog, {onTap}) => surface.currentState?.panelNavigation(dialog, panelTap: onTap) ?? const SizedBox.shrink(),
          child: Listener(
            onPointerDown: (event) {
              // The paper handles its own contact before this listener. Keep
              // the fence for controls, without draining on a camera gesture.
              if (!_canvasContacts.contains(event.pointer) && !_openingActions(event.position)) {
                surface.currentState?.flushReleasedInk();
              }
              _interaction();
            },
            onPointerMove: (_) => _interaction(),
            onPointerSignal: (_) => _interaction(),
            onPointerPanZoomUpdate: (_) => _interaction(),
            child: AbsorbPointer(absorbing: turningPage, child: editor),
          ),
        ),
      ),
    );
  }
}

class _FillGuard extends StatelessWidget {
  const _FillGuard({
    required this.filling,
    required this.blockingFill,
    required this.committingLayer,
    required this.cancel,
    required this.child,
  });
  final bool filling, blockingFill, committingLayer;
  final VoidCallback cancel;
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      AbsorbPointer(absorbing: blockingFill || committingLayer, child: child),
      if (filling)
        SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: IconButton.filledTonal(
                tooltip: 'Cancel fill',
                onPressed: cancel,
                icon: const TipIcon(Icons.close),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Paper extends StatefulWidget {
  final Future<bool> Function(PhotoTransformSession) showPhotoTransform;
  final Widget Function(ReplaceCamera)? replacement;
  final String? glyphGuide;
  final ValueNotifier<ui.Image?>? replay;
  final PrototypeDrawingRoute? board;
  final bool turnView;
  final Future<void> Function()? returnToBoard;
  final PathDetail? pathDetail;
  final PathBrushKind pathPen;
  const _Paper({
    this.pathPen = PathBrushKind.pen,
    this.pathDetail,
    this.board,
    this.returnToBoard,
    this.turnView = false,
    this.replay,
    this.glyphGuide,
    this.replacement,
    required this.showPhotoTransform,
    super.key,
    this.pageCamera,
    this.vector,
    this.transform,
    this.preview,
    required this.doc,
    required this.onChanged,
    required this.onOrientationChanged,
    required this.onEraseEnd,
    required this.onPhotoErase,
    required this.canOnlyNavigate,
    required this.edgeAxis,
    required this.fitViewport,
    required this.onStrokeEdge,
    required this.saveGestures,
    required this.clipPlayback,
    required this.onPlacingPhotos,
    required this.zoomPercent,
    this.inkProgress,
    required this.diagnostics,
    required this.shadowOpacity,
    required this.tipValue,
    required this.tipName,
    required this.tiltDegrees,
    required this.gestures,
    required this.onShortcut,
    required this.originalImageColors,
    required this.selectionShape,
    required this.selectionOperation,
    required this.drawingAction,
    required this.modifyingSelection,
    required this.onSelection,
    required this.onWand,
    this.onColorPoint,
  });
  final ValueGetter<bool> canOnlyNavigate;
  bool get navigationOnly => canOnlyNavigate();
  final Axis? edgeAxis;
  final Rect? fitViewport;
  final ValueChanged<Rect?> onStrokeEdge;
  final GlobalKey<CanvasPreviewState>? preview;
  final _PageCamera? pageCamera;
  final VectorToolsState? vector;
  final SelectionTransform? transform;
  final Sketch doc;
  final ClipPlayback clipPlayback;
  final ValueNotifier<int> zoomPercent;
  final InkProgress? inkProgress;
  final CanvasMeasurements? diagnostics;
  final ValueNotifier<int?> tiltDegrees;
  final SelectionShape selectionShape;
  final SelectionOperation selectionOperation;
  final bool modifyingSelection;
  final DrawingAction? drawingAction;
  final double shadowOpacity;
  final ValueNotifier<String?> tipValue, tipName;
  final GestureOptions gestures;
  final Future<void> Function() saveGestures;
  final void Function(PenShortcut, Offset) onShortcut;
  final bool originalImageColors;
  final VoidCallback onSelection;
  final ValueChanged<Offset> onWand;
  final ValueChanged<Offset>? onColorPoint;
  final VoidCallback onChanged, onOrientationChanged;
  final void Function({bool? changed}) onEraseEnd;
  final ValueChanged<bool> onPhotoErase;
  final ValueChanged<bool> onPlacingPhotos;
  @override
  State<_Paper> createState() => _PaperState();
}

class _ZoomSample {
  final clock = Stopwatch()..start();
  int changes = 0, tilesAtNewLevel = 0, dirtyOrCold = 0, beginUs = 0;

  void painted(int queued, int pending) {
    final end = clock.elapsedMicroseconds;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      debugPrint('InkWatch zoom changes=$changes beforeTilesUs=$beginUs '
          'tilePaintUs=${end - beginUs} frameCallbackUs=${clock.elapsedMicroseconds} '
          'levelChanges=$tilesAtNewLevel dirtyOrCold=$dirtyOrCold '
          'pendingImages=$pending queuedPoints=$queued');
    });
  }
}

class _OpacityTextures {
  _OpacityTextures(this.revision, this.step);
  final int revision, step;
  ui.Image? below, full;
  bool disposed = false;

  void dispose() {
    disposed = true;
    below?.dispose();
    full?.dispose();
  }
}

const _hoverTimeout = Duration(milliseconds: 1200);

class _PaperState extends State<_Paper> with TickerProviderStateMixin, WidgetsBindingObserver {
  String? initialPaintLayer;
  late final fillFeedback = FillFeedback(this);
  late final repaint = Listenable.merge([
    paintRevision,
    fillFeedback.animation,
  ]);
  final images = <int, ui.Image>{};
  final versions = <int, int>{};
  final rawVersions = <int, (int, int)>{};
  final _svgDisplay = _SvgDisplay();
  BlendPreview? _blendPreview;

  void setBlendPreview(BlendPreview? preview) {
    if (_blendPreview == preview) return;
    _blendPreview = preview;
    if (preview != null) {
      cancelOpacityWarmup();
      _clearOpacityTextures();
      preview.prepare(
        _visibleDocumentRect(),
        overviewStep(base * zoom * View.of(context).devicePixelRatio, Sketch.tileSize),
      );
    }
  }

  final opacityTextures = <int, _OpacityTextures>{};
  (int, int, int, int)? _opacityContext;
  int _preparedOpacityTiles = 0;
  int? _warmingOpacityLayer;

  void _clearOpacityTextures() {
    for (final pair in opacityTextures.values) {
      pair.dispose();
    }
    opacityTextures.clear();
    _opacityContext = null;
  }

  (ui.Image, ui.Image)? _opacityTexturesFor(int index, int step) {
    final contextKey = _opacityContext;
    if (contextKey == null) return null;
    final doc = widget.doc;
    final revision = doc.contentRevision(index);
    var pair = opacityTextures[index];
    if (pair != null && (pair.revision != revision || pair.step != step)) {
      pair.dispose();
      opacityTextures.remove(index);
      pair = null;
    }
    if (pair == null) {
      // At full resolution 64 pairs occupy 8 MiB. Spread first uploads over
      // frames; cold tiles continue to use the normal display compositor.
      if (_preparedOpacityTiles >= 2 || opacityTextures.length >= 64) return null;
      final endpoints = doc.opacityEndpoints(index, contextKey.$4);
      if (endpoints == null) return null;
      _preparedOpacityTiles++;
      final slot = _OpacityTextures(revision, step);
      opacityTextures[index] = slot;
      void accept(ui.Image result, bool full) {
        if (slot.disposed || !mounted) {
          result.dispose();
          return;
        }
        if (full) {
          slot.full = result;
        } else {
          slot.below = result;
        }
        if (slot.below != null && slot.full != null && doc.previewingLayerOpacity) _schedule();
      }
      slot.below = _uploadTile(endpoints.$1, step, (image) => accept(image, false));
      slot.full = _uploadTile(endpoints.$2, step, (image) => accept(image, true));
      pair = slot;
    }
    final below = pair.below, full = pair.full;
    return below != null && full != null ? (below, full) : null;
  }

  final pending = <int>{};
  int texturePressureEpoch = 0;
  bool syncImagesSupported = true;
  final paintRevision = ValueNotifier<int>(0);
  final _guideRevision = ValueNotifier<int>(0);
  late final _guidePaint = Listenable.merge([paintRevision, _guideRevision]);
  Offset? _guideHead;
  int _pendingContacts = 0;
  final filter = StrokeFilter();
  final _pencilTilt = PencilTiltFilter();
  final chord = TouchChord();
  Timer? holdTimer;
  ({int pointer, PenShortcut action})? fingerDragShortcut;
  final fingerSample = ValueNotifier<({Offset at, int color})?>(null);
  void previewFingerSample(Offset position) {
    final p = logical(position);
    final doc = widget.doc;
    if (p.dx < 0 || p.dy < 0 || p.dx >= doc.width || p.dy >= doc.height) {
      fingerSample.value = null;
      return;
    }
    fingerSample.value = (
      at: position,
      color: doc.compositePixel(
        p.dx.floor(),
        p.dy.floor(),
        originalImageColors: widget.originalImageColors,
      ),
    );
  }

  final _paths = PathInput();
  Future<void>? _pathWork;

  // Keep gestures in contact order, even if a second pen-down beats the
  // previous tile readback. Editing commands and saves wait at _afterInk.
  void _publishPath(PathCommand command, {required bool erasing}) {
    final target = widget.doc, i = target.activeLayer, id = target.layerId(target.activeLayer);
    final previous = _pathWork;
    bool current() => mounted && identical(widget.doc, target) &&
        target.activeLayer == i && target.layerId(i) == id;
    late final Future<void> job;
    job = Future<void>.microtask(() async {
      if (previous != null) await previous;
      try {
        if (!current()) return;
        final changed = await target.applyPathCommand(i, command, stillOpen: current);
        if (!current()) return;
        if (changed) {
          if (command is MovePathNode) _paths.followEdit(target.vectorSource(i)!, command);
          widget.onChanged();
          _schedule();
        }
        if (erasing) widget.onEraseEnd(changed: changed);
      } catch (error) {
        if (mounted) _pathNotice(error is FormatException ? error.message : 'Could not update paths.');
      } finally {
        if (identical(_pathWork, job)) _pathWork = null;
        if (mounted) _paths.published(command);
      }
    });
    _pathWork = job;
  }

  void _pathNotice(String message) {
    final notices = ScaffoldMessenger.of(context);
    notices.clearSnackBars();
    notices.showSnackBar(SnackBar(content: Text(message)));
  }

  bool _beginPathInput(PointerEvent e, Offset at) {
    final doc = widget.doc;
    if (doc.vectorSource(doc.activeLayer) == null) return false;
    final action = temporaryOriginal == null ? widget.drawingAction : null;
    final detail = doc.tool == DrawingTool.select ? widget.pathDetail : null;
    final operation = action == DrawingAction.strokeEraser || doc.tool == DrawingTool.eraser
        ? LayerOperation.erase
        : action == DrawingAction.lassoFill ? LayerOperation.lassoFill
        : doc.tool == DrawingTool.select && detail == null ? LayerOperation.select
        : doc.tool.retouches || action == DrawingAction.colorPush ? LayerOperation.editPixels
        : LayerOperation.draw;
    final route = doc.layerCapabilities(doc.activeLayer).target(operation);
    if (route == LayerTarget.normal) return false;
    String? blocked;
    if (route == LayerTarget.unavailable || doc.liveRecording) {
      blocked = 'Choose a visible, unlocked SVG and stop recording.';
    } else if (route == LayerTarget.paintCopy) {
      blocked = 'Use Layers → Make paint copy for pixel effects.';
    } else if (doc.region != null && operation != LayerOperation.erase) {
      blocked = 'Deselect the paths before drawing a new one.';
    }
    if (blocked != null) {
      active = null;
      holdTimer?.cancel();
      _pathNotice(blocked);
      return true;
    }
    final kind = switch (detail) {
      PathDetail.nodes => null,
      PathDetail.line => PathBrushKind.line,
      PathDetail.rectangle => PathBrushKind.rectangle,
      PathDetail.ellipse => PathBrushKind.ellipse,
      null => operation == LayerOperation.erase ? PathBrushKind.eraser
          : operation == LayerOperation.lassoFill ? PathBrushKind.polygon
          : widget.pathPen,
    };
    _paths.begin(doc, at, base * zoom, kind);
    if (_paths.drawing && !doc.aids.hasRuler) {
      shapeHold.begin(_shapeSample(at, e), e.position, base * zoom, elastic: doc.aids.elasticLine);
    }
    return true;
  }

  late final shapeHold = ShapeHold((samples) {
    if (!mounted || active == null) return;
    if (_paths.drawing) {
      _paths.snapped(samples.map((sample) => sample.point));
      HapticFeedback.mediumImpact();
      return;
    }
    if (!widget.doc.wetStroke) return;
    _processing.clear();
    widget.doc.replaceProvisionalStroke(samples, canvasScale: base * zoom);
    HapticFeedback.mediumImpact();
    _schedule();
  });
  int? shapeFrame;
  Offset? shapeTarget;
  void renderShapeAt(Offset pointer) {
    final preview = shapeHold.adjust(pointer);
    if (preview == null) return;
    if (_paths.drawing) {
      _paths.snapped(preview.map((sample) => sample.point));
      return;
    }
    if (!widget.doc.wetStroke) return;
    _processing.clear();
    widget.doc.replaceProvisionalStroke(preview, canvasScale: base * zoom);
    _schedule();
  }

  void queueShapeAt(Offset pointer) {
    shapeTarget = pointer;
    shapeFrame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
      shapeFrame = null;
      final target = shapeTarget;
      shapeTarget = null;
      if (mounted && target != null) renderShapeAt(target);
    });
  }

  void clearShape() {
    if (shapeFrame case final id?)
      WidgetsBinding.instance.cancelFrameCallbackWithId(id);
    shapeFrame = null;
    shapeTarget = null;
    shapeHold.clear();
  }

  Duration shapeStart = Duration.zero;
  RevealPoint _shapeSample(Offset raw, PointerEvent e) => (
    point: raw,
    pressure: _lastPressure,
    tilt: _lastTilt,
    direction: _lastDirection,
    // A full queue can drain an older sample synchronously, moving the
    // raster cursor's speed backwards before ShapeHold reads this event.
    speed: filter.speed,
    micros: (e.timeStamp - shapeStart).inMicroseconds.clamp(0, 1 << 52),
  );

  int barrel = 0;
  final _shortcutContacts = <int>{};
  final hoverPoint = ValueNotifier<Offset?>(null);
  late final _laser = LaserPointer(this);
  int? _laserPointer, _layerPickPointer;
  bool get _pickingLayer => widget.drawingAction == DrawingAction.layerPicker;
  final _layerSample = ValueNotifier<Offset?>(null);

  void _startLayerPick(int pointer, Offset position) {
    _layerPickPointer = pointer;
    _layerSample.value = position;
  }

  void _clearLayerPick() {
    _layerPickPointer = null;
    _layerSample.value = null;
  }

  bool get _hand => widget.drawingAction == DrawingAction.hand;
  bool get _pointing => widget.drawingAction == DrawingAction.laser;
  bool get _showBrushHover => widget.vector == null && !_hand && !_pointing && !_pickingLayer && widget.gestures.hover && !widget.navigationOnly &&
      widget.doc.tool != DrawingTool.select && widget.drawingAction != DrawingAction.lassoFill &&
      widget.drawingAction != DrawingAction.strokeEraser;
  int? _hoverPointer;
  Timer? _hoverExpiry;
  PointerEvent? _canvasHover;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _clearStylusHover();
      if (widget.gestures.hold == PenShortcut.layerPicker) holdTimer?.cancel();
      _clearLayerPick();
    }
    if (_buffersInk || state == AppLifecycleState.resumed) {
      _processing.suspend(state != AppLifecycleState.resumed);
    }
  }

  void _clearStylusHover() {
    _hoverExpiry?.cancel();
    _hoverExpiry = null;
    _canvasHover = null;
    final pointer = _hoverPointer;
    if (pointer != null) {
      WidgetsBinding.instance.pointerRouter.removeRoute(pointer, _trackStylusExit);
      _hoverPointer = null;
    }
    hoverPoint.value = null;
  }

  void _trackStylusExit(PointerEvent event) {
    if (event is PointerRemovedEvent || event is PointerCancelEvent || event is PointerDownEvent) {
      _clearStylusHover();
    } else if (event is PointerHoverEvent && pen(event) &&
        !identical(event.original ?? event, _canvasHover)) {
      // The pointer route runs after hit testing. An overlay (for example
      // the tip dock) may cover a point still inside the paper's bounds.
      _clearStylusHover();
    }
  }

  void _hoverStylus(PointerHoverEvent event) {
    if (!widget.navigationOnly) barrelAction(event);
    if (!pen(event)) return;
    if (!_showBrushHover || active != null || pointers.isNotEmpty) {
      _clearStylusHover();
      return;
    }
    if (_hoverPointer != event.pointer) {
      _clearStylusHover();
      _hoverPointer = event.pointer;
      WidgetsBinding.instance.pointerRouter.addRoute(event.pointer, _trackStylusExit);
    }
    _canvasHover = event.original ?? event;
    final point = logical(event.localPosition);
    if (!canvasBounds.contains(point)) {
      _clearStylusHover();
      return;
    }
    hoverPoint.value = point;
    _refreshHoverExpiry();
  }

  void _refreshHoverExpiry() {
    if (hoverPoint.value == null) return;
    // Some Android drivers go silent instead of sending HOVER_EXIT.
    if (defaultTargetPlatform == TargetPlatform.android) {
      _hoverExpiry?.cancel();
      _hoverExpiry = Timer(_hoverTimeout, _clearStylusHover);
    }
  }
  DrawingTool? temporaryOriginal;
  double? temporarySize;
  void useTemporaryTool(DrawingTool tool) {
    temporaryOriginal = widget.doc.tool;
    temporarySize = widget.doc.size;
    widget.doc.tool = tool;
    widget.doc.size = widget.doc.preferredSize;
  }

  void restoreTool() {
    if (temporaryOriginal case final tool?) {
      widget.doc.tool = tool;
      widget.doc.size = temporarySize!;
      temporaryOriginal = null;
      temporarySize = null;
    }
  }

  final presses = StylusPresses();
  Offset? lastPenPoint;
  PointerEvent? lastPenEvent;

  void prepareResize() {
    if (!widget.doc.wetStroke || _buffersInk) return;
    // Finish old samples before changing the diameter. Do not lift the pen.
    _processing.finish();
    clearShape();
  }

  bool get viewportDraining => viewportPending && active == null;

  // Save and commands which need committed pixels can wait without running
  // the pending brush inside the event callback. Invalidate on doc changes.
  Completer<bool>? _dry;
  bool get _buffersInk => widget.doc.inkMode == InkMode.viewport ||
      _processing.buffersGuide;
  bool get viewportPending => _processing.releasing && _buffersInk;
  Future<bool> whenDry() {
    if (!viewportPending) return Future.value(true);
    return (_dry ??= Completer<bool>()).future;
  }

  // A dismissed picker must never prevent the next pen contact. Only
  // whenDry() for a real command closes admission via _dry.
  Completer<bool>? _pickerReady;
  Future<bool> _watchRelease() => (_pickerReady ??= Completer<bool>()).future;

  void _notifyDry(bool valid) {
    _pickerReady?.complete(valid);
    _pickerReady = null;
    _dry?.complete(valid);
    _dry = null;
  }

  int get processingCapacityHits => _processing.capacityHits;
  int get processingIncompatibleHits => _processing.incompatibleHits;

  bool _capacityWarning = false;
  void _notifyCapacity({String? incompatible}) {
    if (incompatible == null) {
      _processing.capacityHits++;
    } else {
      _processing.incompatibleHits++;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (_capacityWarning || messenger == null) return;
    _capacityWarning = true;
    messenger.showSnackBar(SnackBar(
      content: Text(incompatible ?? 'Ink queue full. Wait for a stroke to finish, then try again.'),
      duration: Duration(seconds: 2),
    )).closed.then((_) => _capacityWarning = false);
  }

  bool _drawWithPenEnd(PointerEvent e) =>
      e.kind == PointerDeviceKind.invertedStylus && TabletButtons.desktop &&
      widget.gestures.penEnd == PenEnd.draw;

  bool _bufferPenDown(PointerEvent e) {
    final doc = widget.doc;
    // Barrel shortcuts have already had first refusal. A held or unassigned
    // button does not make an ordinary tip contact a different paint tool.
    final drawing = switch (e.kind) {
      PointerDeviceKind.invertedStylus when _drawWithPenEnd(e) => e.buttons & kStylusContact != 0,
      PointerDeviceKind.stylus => e.buttons == 0 || e.buttons & kStylusContact != 0,
      PointerDeviceKind.mouse => e.buttons & kPrimaryMouseButton != 0,
      PointerDeviceKind.touch => widget.gestures.drag == FingerDrag.draw,
      _ => false,
    };
    final supported = drawing && viewportDraining &&
        (pointers.isEmpty || (pointers.length == 1 && pointers.containsKey(e.pointer))) &&
        !navigating && !widget.navigationOnly && widget.drawingAction == null &&
        widget.vector == null && widget.onColorPoint == null &&
        temporaryOriginal == null && _pendingTouch == null &&
        !doc.liveRecording && doc.videoEdit == null && !doc.revealArmed &&
        doc.tool == DrawingTool.pen && doc.activeBrush?.usesStamps == true &&
        doc.activeBrush?.dynamics != null && !doc.aids.hasRuler &&
        !doc.aids.elasticLine && doc.aids.placing == null &&
        !doc.hasFloatingMove && shadow == null && fitStart == null;
    if (_dry != null || !supported) {
      _notifyCapacity(incompatible: _dry != null
          ? 'An action is waiting for the ink to finish. Try again after it completes.'
          : 'Wait for the current strokes to finish before using this tool.');
      return false;
    }
    if (!_processing.canQueueContact) {
      _notifyCapacity();
      return false;
    }
    return true;
  }

  int get queuedPenSamples => _processing.followingSamples;
  OrderedInk get orderedInk => _processing.ordered;

  // Commit a complete transaction before starting the next. The new wet
  // brush must sample final pigment, never temporary feedback.
  void _committedInk() {
    final doc = widget.doc;
    final watch = kDebugMode && _inkTrials != null ? (Stopwatch()..start()) : null;
    final changed = doc.finish();
    final finishUs = watch?.elapsedMicroseconds;
    _inkTrials?.complete(doc, changed);
    _pendingContacts = _processing.following.length;
    widget.inkProgress?.committed(_pendingContacts);
    _deskStroke.clear();
    if (!mounted) return;
    if (changed) widget.onChanged();
    if (watch != null) {
      debugPrint('InkWatch commit finishUs=$finishUs '
          'publishUs=${watch.elapsedMicroseconds - finishUs!} following=${_processing.following.length}');
    }
    _schedule();
    if (_processing.following.isNotEmpty) {
      _startFollowing(_processing.following.removeAt(0));
    } else if (_pendingTouch case final touch?) {
      _notifyDry(true);
      _pendingTouch = null;
      _beginPaperContact(touch.event, touch.point);
    } else {
      _notifyDry(true);
    }
  }

  void _startFollowing(FollowingStroke stroke) {
    final doc = widget.doc;
    final first = stroke.samples.first;
    final visible = _visibleDocumentRect();
    doc.strokeSpeed = first.speed;
    _inkTrials?.begin(doc, stroke.scale, first,
        visible.intersect(Offset.zero & doc.documentSize));
    _processing.contact(doc, first, (deadline) => doc.start(
      first.point, first.pressure, first.tilt, first.direction,
      canvasScale: stroke.scale, desk: _deskStroke, deadline: deadline,
    ));
    // Don't spawn a succession of stale preview workers for a backlog.
    if (doc.inkMode == InkMode.viewport &&
        _processing.following.isEmpty && stroke.samples.length <= 128) {
      _processing.previewViewport(doc, visible,
          base * zoom * View.of(context).devicePixelRatio, first);
    }
    if (_inkTrials != null) {
      if (stroke.samples.length <= 1024) {
        for (final sample in stroke.samples.resident.skip(1)) {
          _inkTrials!.moved(sample);
        }
      } else {
        _inkTrials!.cancel();
      }
    }
    _processing.adopt(doc, stroke);
    if (!stroke.lifted) return;
    final endpoint = stroke.endpoint;
    _inkTrials?.lift(endpoint);
    if (!_processing.pending && doc.awaitingBearing &&
        (endpoint == null || endpoint.point == doc.wetEndpoint)) {
      _processing.contact(doc, first, doc.stampTap);
    }
    if (!_processing.pending && endpoint != null) {
      _processing.add(doc, endpoint);
      _processing.release(_committedInk);
    } else if (_processing.pending) {
      _processing.release(_committedInk, endpoint: endpoint);
    } else {
      _processing.finish();
      _committedInk();
    }
  }

  void flushReleasedInk() {
    if (viewportPending) return;
    // Small, non-buffered contacts retain their synchronous command fence.
    while (_processing.releasing) _processing.finish();
  }

  void finishPenContact() {
    flushReleasedInk();
    final e = lastPenEvent;
    if (e != null && stylus && e.pointer == active) end(e, implicitLift: true);
  }

  bool performButton({
    required bool primary,
    required StylusDelivery via,
    required int timeMs,
  }) {
    final action = primary
        ? widget.gestures.primary
        : widget.gestures.secondary;
    if (action == PenShortcut.none) return false;
    // A button arriving on a move belongs to an existing contact. Keep
    // drawing through that sample instead of cancelling or splitting ink.
    if (action == PenShortcut.layerPicker && pointers.isNotEmpty) return false;
    if (presses.accept(primary: primary, via: via, timeMs: timeMs)) {
      if (action == PenShortcut.eraser || action == PenShortcut.nextTip) {
        finishPenContact();
      }
      if (action != PenShortcut.tipControls) abort();
      final point = lastPenPoint ?? const Offset(-1, -1);
      widget.onShortcut(action, point);
    }
    return action != PenShortcut.eraser && action != PenShortcut.tipControls;
  }

  bool barrelAction(PointerEvent e) {
    if (!pen(e)) return false;
    lastPenEvent = e;
    lastPenPoint = logical(e.localPosition);
    // Win32 can set PEN_FLAG_ERASER (Flutter's secondary button) and
    // PEN_FLAG_INVERTED together. The end must never also invoke Undo.
    if (TabletButtons.desktop && e.kind == PointerDeviceKind.invertedStylus) {
      barrel = 0;
      return false;
    }
    final pressed = e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton);
    final fresh = pressed & ~barrel;
    barrel = pressed;
    var consumed = false;
    if ((fresh & kPrimaryStylusButton) != 0)
      consumed = performButton(
        primary: true,
        via: StylusDelivery.pointer,
        timeMs: e.timeStamp.inMilliseconds,
      );
    if ((fresh & kSecondaryStylusButton) != 0)
      consumed =
          performButton(
            primary: false,
            via: StylusDelivery.pointer,
            timeMs: e.timeStamp.inMilliseconds,
          ) ||
          consumed;
    // A desktop pen may report a held shortcut before tip contact. Keep
    // that entire contact out of the brush, even if the action only switches
    // tools. Unassigned buttons continue to allow normal contact.
    if (TabletButtons.desktop && (e is PointerDownEvent || active == null)) {
      if ((pressed & kPrimaryStylusButton != 0 && widget.gestures.primary != PenShortcut.none) ||
          (pressed & kSecondaryStylusButton != 0 && widget.gestures.secondary != PenShortcut.none)) {
        return true;
      }
    }
    return consumed;
  }

  late int generation;
  bool navigating = false;
  Offset _navigationOrigin = Offset.zero;
  int? active;
  bool stylus = false, moving = false;
  final pointers = <int, Offset>{};
  final touchPointers = <int>{};
  final quickFit = QuickFitPinch();
  int? mousePanPointer;
  Offset mousePanPoint = Offset.zero;
  ({int pointer, double scale, double angle})? trackpad;
  Offset? anchor;
  Rect? draft;
  final lasso = <Offset>[];
  final polygonCorners = <Offset>[];
  final selectionModifiers = <int>{};
  Offset? selectionEnd;
  Rect get canvasBounds => Rect.fromLTWH(
    0,
    0,
    widget.doc.width.toDouble(),
    widget.doc.height.toDouble(),
  );
  void updateMarquee(Offset point) {
    final start = anchor;
    if (start == null) return;
    selectionEnd = point;
    var delta = point - start;
    if (selectionModifiers.isNotEmpty) {
      final side = math.max(delta.dx.abs(), delta.dy.abs());
      delta = Offset(delta.dx < 0 ? -side : side, delta.dy < 0 ? -side : side);
    }
    final end = start + delta;
    draft = widget.doc.clippedSelection(start, end);
    if (draft != null && widget.selectionShape == SelectionShape.ellipse) {
      draft = Rect.fromPoints(start, end);
    }
  }

  PixelSelection? get marquee {
    final box = draft;
    if (box == null) return null;
    return widget.selectionShape == SelectionShape.ellipse
        ? PixelSelection.ellipse(box, canvas: canvasBounds)
        : PixelSelection.rectangle(box);
  }

  bool get drawingMarquee =>
      widget.doc.tool == DrawingTool.select &&
      active != null &&
      !moving &&
      anchor != null &&
      shadow == null &&
      (widget.selectionShape == SelectionShape.rectangle ||
          widget.selectionShape == SelectionShape.ellipse);
  void polygonTap(Offset point) {
    if (polygonCorners.length >= 3 &&
        (point - polygonCorners.first).distance * base * zoom <= 18) {
      widget.doc.applySelection(
        PixelSelection.polygon(polygonCorners, canvasBounds),
        widget.selectionOperation,
      );
      polygonCorners.clear();
      widget.onSelection();
    } else {
      polygonCorners.add(point);
    }
  }

  Path? get selectionOutline {
    final preview = switch (widget.selectionShape) {
      SelectionShape.freehand when lasso.isNotEmpty =>
        Path()..addPolygon(lasso, false),
      SelectionShape.polygon when polygonCorners.isNotEmpty =>
        Path()..addPolygon(polygonCorners, false),
      _ => marquee?.path,
    };
    final retained = widget.doc.region?.path;
    if (preview == null) return retained;
    if (retained == null ||
        widget.selectionOperation == SelectionOperation.replace)
      return preview;
    return Path()
      ..addPath(retained, Offset.zero)
      ..addPath(preview, Offset.zero);
  }

  Offset pan = Offset.zero;
  PixelTransform? pickupPose, moveBase;
  bool pinchingMove = false;
  bool moveDragged = false, pickedUpPreviously = false;
  SelectionTransform? _movePreview;

  void _releaseMovePreview() {
    _movePreview?.dispose();
    _movePreview = null;
  }

  void dragMove(Offset point) {
    final start = anchor;
    if (start == null) return;
    final delta = point - start;
    if (!moveDragged) {
      final slop = widget.selectionShape == SelectionShape.wand ? kTouchSlop : 3.0;
      if (delta.distance * base * zoom < slop) return;
      if (!widget.doc.hasFloatingMove && !widget.doc.beginFloatingMove())
        return;
      _movePreview ??= SelectionTransform(
        widget.doc, floating: true, pathIndices: widget.doc.floatingPaths,
      );
      moveDragged = true;
      widget.onSelection();
    }
    final pose = moveBase ??= widget.doc.floatingPose!;
    final offset = pose.offset + delta;
    _movePreview!.moveSelection(PixelTransform(
      center: pose.center,
      offset: offset,
      scale: pose.scale,
      degrees: pose.degrees,
    ));
  }

  // Compose in document coordinates, keeping the pixels beneath the fingers
  // attached to the gesture even on a previously rotated canvas.
  void pinchMove(Offset oldCenter, Offset newCenter, double ratio, double angle) {
    final pose = widget.doc.floatingPose!;
    final anchor = logical(oldCenter);
    final center = logical(newCenter) +
        rotate(pose.center + pose.offset - anchor, angle) * ratio;
    _movePreview!.moveSelection(PixelTransform(
      center: pose.center,
      offset: center - pose.center,
      scale: pose.scale * ratio,
      degrees: pose.degrees + angle * 180 / math.pi,
    ));
  }

  bool placingMove = false;
  Future<bool> placeMove() async {
    if (!widget.doc.hasFloatingMove) return false;
    if (placingMove) return false;
    // Keep fractional movement under the pointer. Snap a translation only
    // when placing it, so a plain move preserves exact pixel colors.
    final pose = widget.doc.floatingPose!;
    final paths = widget.doc.floatingPaths != null;
    if (!paths && pose.translationOnly) widget.doc.previewFloatingMove(pose.offset);
    var changed = false;
    if (paths || widget.doc.floatingPhotos) {
      placingMove = true;
      widget.onPlacingPhotos(true);
      try {
        if (paths) {
          final doc = widget.doc;
          changed = await doc.commitFloatingPaths(
            stillOpen: () => mounted && identical(widget.doc, doc),
          );
          if (!mounted || !identical(widget.doc, doc) || doc.hasFloatingMove) return false;
          if (changed && _movePreview != null) holdPathPreview(_movePreview!);
        } else if (!await widget.doc.renderFloatingPhotos() || !mounted) {
          return false;
        }
      } catch (_) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(paths
                ? 'Could not place the SVG. Retry or cancel the move.'
                : 'Could not place the image. Retry or cancel the move.')),
          );
        return false;
      } finally {
        placingMove = false;
        if (mounted) widget.onPlacingPhotos(false);
      }
    }
    _releaseMovePreview();
    if (!paths) changed = widget.doc.commitFloatingMove();
    widget.doc.selection = null;
    moving = false;
    if (changed)
      widget.onChanged();
    else
      widget.onSelection();
    _schedule();
    return true;
  }

  bool cancelMove() {
    if (!widget.doc.hasFloatingMove) return false;
    _releaseMovePreview();
    widget.doc.cancelFloatingMove();
    moving = false;
    widget.onSelection();
    _schedule();
    return true;
  }

  double zoom = 1, base = 1, rotation = 0;
  late final fitAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_animateFit);
  ({double scale, double angle, Offset centerOffset, bool actualPixels})? fitStart;
  int? _fitTileStep, _fitTileFrame;
  int _fitTileRefinements = 0;
  bool _fitTilesDeferred = false;
  int? _reportedZoom;
  Offset origin = Offset.zero;
  Size area = Size.zero;
  Offset rotate(Offset p, double angle) {
    final c = math.cos(angle), s = math.sin(angle);
    return Offset(c * p.dx - s * p.dy, s * p.dx + c * p.dy);
  }

  Offset get sizeAnchor {
    final hover = hoverPoint.value;
    return hover == null ? area.center(Offset.zero) : origin + rotate(hover * (base * zoom), rotation);
  }

  Offset get scaledCenter =>
      Offset(widget.doc.width / 2, widget.doc.height / 2) * (base * zoom);
  Offset logical(Offset screen) =>
      rotate(screen - origin, -rotation) / (base * zoom);

  Rect _visibleDocumentRect() {
    final corners = [
      Offset.zero,
      Offset(area.width, 0),
      Offset(0, area.height),
      Offset(area.width, area.height),
    ].map(logical);
    final xs = corners.map((p) => p.dx), ys = corners.map((p) => p.dy);
    return Rect.fromLTRB(
      xs.reduce(math.min),
      ys.reduce(math.min),
      xs.reduce(math.max),
      ys.reduce(math.max),
    );
  }

  Timer? _opacityWarmDelay;
  int? _opacityWarmFrame;

  bool _tileOnScreen(int index, Rect visible) {
    final columns = widget.doc.columns;
    const side = Sketch.tileSize;
    return visible.overlaps(Rect.fromLTWH(
      (index % columns * side).toDouble(), (index ~/ columns * side).toDouble(),
      side.toDouble(), side.toDouble()));
  }

  @override
  void didChangeMetrics() => _blendPreview?.discardCache();

  @override
  void didHaveMemoryPressure() {
    _blendPreview?.discardCache();
    _svgDisplay.clear();
    fillFeedback.endRetraction();
    widget.doc.reportMemoryPressure();
    texturePressureEpoch++;
    _releaseMediaSources();
    _clearOpacityTextures();
    cancelOpacityWarmup();
    widget.doc.releaseOpacityPreviewCache();
    final visible = area.isEmpty ? Rect.zero : _visibleDocumentRect();
    images.removeWhere((index, image) {
      if (_tileOnScreen(index, visible)) return false;
      image.dispose();
      versions.remove(index);
      rawVersions.remove(index);
      return true;
    });
  }

  void queueOpacityWarmup() {
    cancelOpacityWarmup();
    if (!mounted) return;
    _opacityWarmDelay = Timer(const Duration(milliseconds: 170), () {
      if (!mounted || area.isEmpty) return;
      final doc = widget.doc;
      final layer = doc.activeLayer, id = doc.layerId(doc.activeLayer);
      final generation = doc.generation;
      final prepareTextures = doc.canInterpolateLayerOpacity(layer);
      if (prepareTextures) {
        _warmingOpacityLayer = layer;
        _setOpacityContext(layer);
      }
      final tiles = doc
          .opacityWarmTiles(layer, _visibleDocumentRect(), includeForeground: prepareTextures)
          .iterator;

      void next(Duration _) {
        _opacityWarmFrame = null;
        if (!mounted ||
            doc != widget.doc ||
            generation != doc.generation ||
            layer != doc.activeLayer ||
            id != doc.layerId(layer))
          return;
        final clock = Stopwatch()..start();
        for (var i = 0; i < 2 && clock.elapsedMicroseconds < 2000; i++) {
          if (!tiles.moveNext() || !doc.warmOpacityTile(layer, tiles.current))
            return;
          if (prepareTextures) {
            _setOpacityContext(layer);
            _preparedOpacityTiles = 0;
            final step = overviewStep(base * zoom * View.of(context).devicePixelRatio, Sketch.tileSize);
            _opacityTexturesFor(tiles.current, step);
            // Upload deduplication only lives for one paint or warmup callback.
            _uploadPixels = null;
            _uploadedImage = null;
            _waitingForUpload = null;
            break;
          }
        }
        _opacityWarmFrame = WidgetsBinding.instance.scheduleFrameCallback(next);
      }

      _opacityWarmFrame = WidgetsBinding.instance.scheduleFrameCallback(next);
    });
  }

  void cancelOpacityWarmup() {
    _warmingOpacityLayer = null;
    _opacityWarmDelay?.cancel();
    if (_opacityWarmFrame case final frame?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
      _opacityWarmFrame = null;
    }
  }

  int fittedTurns = 0;
  int get _viewTurns => (widget.doc.galleryRotationQuarterTurns +
      (widget.turnView ? 1 : 0)) % 4;
  void restoreOrientation() {
    fittedTurns = _viewTurns;
    rotation = fittedTurns * math.pi / 2;
  }

  void saveOrientation() {
    if (widget.turnView) return;
    if (_beforeGap != null || widget.replay != null) return;
    final turns = (rotation / (math.pi / 2)).round() % 4;
    if (widget.doc.galleryRotationQuarterTurns == turns) return;
    widget.doc.galleryRotationQuarterTurns = turns;
    widget.onOrientationChanged();
  }

  Rect get _fitViewport => widget.fitViewport ?? (Offset.zero & area);

  double _fitScale(int turns) => math
      .min(
        _fitViewport.width /
            (turns.isOdd ? widget.doc.height : widget.doc.width),
        _fitViewport.height /
            (turns.isOdd ? widget.doc.width : widget.doc.height),
      )
      .clamp(.01, 256 / View.of(context).devicePixelRatio);

  double get _fitAngle => _viewTurns * math.pi / 2;

  void _animateFit() {
    final start = fitStart;
    if (start == null) return;
    final remaining = math.pow(1 - fitAnimation.value, 3.2).toDouble();
    final progress = 1 - remaining;
    if (progress >= 1) {
      _finishFit(start.actualPixels);
      return;
    }
    setState(() {
      // Both original editors interpolate magnification by a ratio and move
      // the document point beneath the viewport center toward the paper center.
      final target = _targetScale(start.actualPixels);
      final scale = start.scale * math.exp(math.log(target / start.scale) * progress);
      zoom = scale / _fitScale(fittedTurns);
      rotation = _fitAngle + start.angle * remaining;
      pan = rotate(start.centerOffset * (remaining * scale), rotation);
    });
    _inlinePhoto?.cameraChanged(refreshTiles: false);
  }

  double _targetScale(bool actualPixels) => actualPixels
      ? 1 / View.of(context).devicePixelRatio
      : _fitScale(_viewTurns);

  void _finishFit(bool actualPixels) {
    fitStart = null;
    setState(() {
      restoreOrientation();
      zoom = 1;
      pan = Offset.zero;
      if (!actualPixels) return;
      final density = View.of(context).devicePixelRatio;
      zoom = 1 / (density * _fitScale(fittedTurns));
      // Center to the nearest physical pixel boundary, including odd-sized
      // artwork and the fractional logical offsets of the page viewport.
      final half = Offset(widget.doc.width / 2, widget.doc.height / 2);
      final box = context.findRenderObject() as RenderBox;
      final corner = box.localToGlobal(_fitViewport.center) * density -
          rotate(half, rotation);
      pan = (Offset(corner.dx.roundToDouble(), corner.dy.roundToDouble()) -
          corner) / density;
    });
    final photo = _inlinePhoto;
    if (photo != null) {
      photo.cameraChanged(refreshTiles: false);
      if (_refreshPhotoTiles) WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inlinePhoto == photo) photo.cameraChanged(refreshTiles: true);
      });
    }
  }

  void fit({bool actualPixels = false}) {
    if (area.isEmpty || MediaQuery.disableAnimationsOf(context)) {
      _finishFit(actualPixels);
      return;
    }
    fitStart = (
      actualPixels: actualPixels,
      scale: base * zoom,
      angle: math.atan2(math.sin(rotation - _fitAngle), math.cos(rotation - _fitAngle)),
      centerOffset: rotate(pan, -rotation) / (base * zoom),
    );
    _fitTileStep = overviewStep(
      _targetScale(actualPixels) * View.of(context).devicePixelRatio,
      Sketch.tileSize,
    );
    fitAnimation.forward(from: 0);
  }

  void _interruptFit() {
    if (fitStart == null) return;
    fitAnimation.stop();
    fitStart = null;
  }

  // Debug watchdog only. One sample per painted transform, even when
  // several pointer changes arrive before Flutter builds the frame.
  _ZoomSample? _zoomSample;

  void _navigate(
    Offset startCenter,
    Offset endCenter,
    double factor,
    double angle, {bool sizing = false}
  ) {
    if (kDebugMode && _inkTrials != null && factor != 1) {
      final sample = _zoomSample ??= _ZoomSample();
      sample.changes++;
    }
    final before = logical(startCenter);
    final physicalScale = base * View.of(context).devicePixelRatio;
    if (!sizing && factor != 1 && active == null && !widget.navigationOnly) {
      widget.board?.update(zoom * factor);
    }
    setState(() {
      zoom = (zoom * factor).clamp(.08 / physicalScale, 256 / physicalScale);
      // During Viewport release a resolution crossing can synchronously
      // replace every visible texture before the camera moves. Share fit's
      // four-per-paint refinement of *current* cached tiles. imageFor still
      // uses the live scale and paints changed or missing tiles immediately.
      if (factor != 1 && viewportPending && fitStart == null) {
        _fitTileStep = overviewStep(physicalScale * zoom, Sketch.tileSize);
      }
      if (!sizing && !widget.gestures.rotationLocked) {
        rotation += angle;
        rotation = math.atan2(math.sin(rotation), math.cos(rotation));
      }
      origin = endCenter - rotate(before * (base * zoom), rotation);
      if (_gapOpening case final opening?) {
        final center = origin + rotate(opening.center * (base * zoom), rotation);
        final bounds = _reviewBounds;
        // Keep the opening reachable even during an off-center pinch.
        final margin = math.min(40.0, bounds.shortestSide * .25);
        final safe = bounds.deflate(margin);
        origin += Offset(center.dx.clamp(safe.left, safe.right),
            center.dy.clamp(safe.top, safe.bottom)) - center;
      }
      pan = origin + rotate(scaledCenter, rotation) - _fitViewport.center;
    });
    _inlinePhoto?.cameraChanged(refreshTiles: _refreshPhotoTiles);
  }

  void _scrollCamera(PointerSignalEvent signal) {
    if (signal is! PointerScrollEvent || active != null || navigating) return;
    GestureBinding.instance.pointerSignalResolver.register(signal, (event) {
      _interruptFit();
      final keyboard = HardwareKeyboard.instance;
      final scroll = signal.scrollDelta;
      final cursor = signal.localPosition;
      final delta = keyboard.isShiftPressed && scroll.dx == 0
          ? Offset(scroll.dy, 0)
          : scroll;
      if (keyboard.isControlPressed || keyboard.isMetaPressed) {
        if (delta.dy != 0) {
          _navigate(cursor, cursor, math.exp(-delta.dy / 400), 0);
          widget.board?.wheel(widget.returnToBoard!);
        }
      } else {
        _navigate(cursor, cursor - delta, 1, 0);
      }
    });
  }

  void _trackpadStart(PointerPanZoomStartEvent event) {
    if (active != null || pointers.isNotEmpty) return;
    _interruptFit();
    trackpad = (pointer: event.pointer, scale: 1, angle: 0);
  }

  void _trackpadUpdate(PointerPanZoomUpdateEvent event) {
    final previous = trackpad;
    if (previous == null || previous.pointer != event.pointer) return;
    // Pan is a displacement. Transform the two global focal points so
    // the canvas layout offset is applied only once.
    final center = event.position + event.pan;
    _navigate(
      PointerEvent.transformPosition(event.transform, center - event.panDelta),
      PointerEvent.transformPosition(event.transform, center),
      event.scale / previous.scale,
      event.rotation - previous.angle,
    );
    trackpad = (
      pointer: event.pointer,
      scale: event.scale,
      angle: event.rotation,
    );
  }

  void _trackpadEnd(PointerPanZoomEndEvent event) {
    if (trackpad?.pointer != event.pointer) return;
    trackpad = null;
    saveOrientation();
    widget.board?.finish(widget.returnToBoard!);
  }

  // The preview decodes at most 1024 px per edge. Two source images retain
  // at most 8 MiB of RGBA, independent of the length of the animation.
  var _mediaSources = ClipPlacementFrames(onlyStills: true, maxEntries: 2);

  void _releaseMediaSources() {
    _mediaSources.dispose();
    _mediaSources = ClipPlacementFrames(onlyStills: true, maxEntries: 2);
  }

  ui.Image? mediaImage;
  VideoEdit? lastEdit;
  int lastPosition = -1, mediaRevision = 0;
  (int, int)? lastMediaSize;
  bool decodingMedia = false, hadTexture = false;
  List<String>? lastMediaLayerOrder;
  String? mediaError;

  void requestMedia() {
    final doc = widget.doc, edit = doc.previewEdit;
    final dims = (doc.width, doc.height);
    final useTexture = widget.clipPlayback.active != null;
    if (useTexture) {
      if (!hadTexture) {
        mediaRevision++;
        doc.previewBase = null;
        doc.previewMediaAbove = const {};
      }
      hadTexture = true;
      return;
    }
    final order = edit?.hasPaintLayerPlacement == true
        ? [for (int i = 0; i < doc.layerCount; i++) doc.layerId(i)] : null;
    final sameOrder = listEquals(order, lastMediaLayerOrder);
    lastMediaLayerOrder = order;
    if (!hadTexture && sameOrder && identical(edit, lastEdit) && lastMediaSize == dims) {
      if (lastPosition == doc.previewTimeUs) return;
      if (mediaImage != null &&
          !decodingMedia &&
          mediaError == null &&
          edit != null &&
          edit.sameStillFrame(lastPosition, doc.previewTimeUs)) {
        lastPosition = doc.previewTimeUs;
        return;
      }
    }
    hadTexture = false;
    lastEdit = edit;
    lastPosition = doc.previewTimeUs;
    lastMediaSize = dims;
    mediaRevision++;
    if (edit == null) {
      _releaseMediaSources();
      mediaImage?.dispose();
      mediaImage = null;
      doc.previewBase = null;
      doc.previewMediaAbove = const {};
      return;
    }
    if (!decodingMedia) unawaited(decodeMedia());
  }

  Future<void> decodeMedia() async {
    decodingMedia = true;
    try {
      while (mounted && !hadTexture && widget.doc.previewEdit != null) {
        final doc = widget.doc,
            edit = doc.previewEdit,
            revision = mediaRevision,
            dir = doc.videoDirectory;
        if (dir == null) break;
        final ratio = math.min(1.0, 1024 / math.max(doc.width, doc.height));
        final w = math.max(1, (ratio * doc.width).round()),
            h = math.max(1, (ratio * doc.height).round());
        bool canPresent() => mounted && !hadTexture && identical(doc, widget.doc) &&
            identical(edit, doc.previewEdit) && (revision == mediaRevision || widget.clipPlayback.playing);
        ui.Image? next;
        try {
          if (edit?.hasPaintLayerPlacement == true) {
            final layered = await layeredMediaPreview(doc, dir, edit!, doc.previewTimeUs, w, h, placementFrames: _mediaSources);
            if (!canPresent()) {
              layered.image.dispose();
              continue;
            }
            mediaImage?.dispose();
            mediaImage = layered.image;
            final base = layered.base;
            doc.previewBase = base == null ? null : (x,y) => Sketch.blend(doc.displayBackgroundAt(x, y), base(x,y), 1);
            doc.previewMediaAbove = layered.above;
            versions.clear();
            mediaError = null;
            setState(() {});
            if (revision == mediaRevision) break;
            continue;
          }
          next = await videoFrameImage(doc, dir, doc.previewTimeUs, w, h, editOverride: edit, placementFrames: _mediaSources);
          if (!canPresent()) {
            next?.dispose();
            continue;
          }
          final raw = await next?.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          if (!canPresent()) {
            next?.dispose();
            continue;
          }
          final frame = raw?.buffer.asUint8List(
            raw.offsetInBytes,
            raw.lengthInBytes,
          );
          mediaImage?.dispose();
          mediaImage = next;
          if (doc.previewMediaAbove.isNotEmpty) versions.clear();
          doc.previewMediaAbove = const {};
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
                  return Sketch.blend(doc.displayBackgroundAt(x, y), pixel, 1);
                };
          if (doc.displayNeedsBackgroundInTiles) versions.clear();
          mediaError = null;
          setState(() {});
        } catch (e) {
          if (!identical(next, mediaImage)) next?.dispose();
          if (mounted && !hadTexture && revision == mediaRevision) {
            // Paint and sampling must stop using the previous video position.
            mediaImage?.dispose();
            mediaImage = null;
            doc.previewBase = null;
            doc.previewMediaAbove = const {};
            versions.clear();
            final message = e.toString();
            if (message != mediaError) {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                const SnackBar(content: Text('Couldn’t load this video frame. Try a nearby frame.')),
              );
            }
            setState(() => mediaError = message);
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
    WidgetsBinding.instance.addObserver(this);
    widget.clipPlayback.addListener(_playbackChanged);
    initialPaintLayer = widget.doc.layerId(widget.doc.activeLayer);
    generation = widget.doc.generation;
    restoreOrientation();
    if (widget.pageCamera case final camera?) {
      zoom=camera.zoom; pan=camera.pan; rotation=camera.rotation; fittedTurns=camera.fittedTurns;
    }
    requestMedia();
  }

  @override
  void didUpdateWidget(_Paper old) {
    super.didUpdateWidget(old);
    if (old.turnView != widget.turnView) {
      _interruptFit();
      quickFit.cancel();
      restoreOrientation();
      zoom = 1;
      pan = Offset.zero;
      _edgeInputTransform = null;
    }
    if (_layerPickPointer != null &&
        (old.doc != widget.doc || generation != widget.doc.generation ||
            old.drawingAction != widget.drawingAction || widget.navigationOnly)) {
      _clearLayerPick();
    }
    if (old.doc != widget.doc || generation != widget.doc.generation) {
      _clearPathPreview();
      _svgDisplay.clear();
      _paths.reset();
      if (old.doc != widget.doc) _inkTrials = null;
      _inkTrials?.cancel();
      _notifyDry(false);
      _processing.discardFollowing();
      _processing.clear();
      _guideHead = null;
      _guideRevision.value++;
      _syncProgress();
      _deskStroke.clear();
      _deskDown = null;
      _pendingTouch = null;
    }
    if (_movePreview?.current == false || old.doc != widget.doc) _releaseMovePreview();
    if (!_showBrushHover) _clearStylusHover();
    if (old.fitViewport != widget.fitViewport) _edgeInputTransform = null;
    requestMedia();
    if (generation != widget.doc.generation) {
      _clearOpacityTextures();
      _interruptFit();
      quickFit.cancel();
      polygonCorners.clear();
      selectionModifiers.clear();
      fillFeedback.clear();
      for (final image in images.values) {
        image.dispose();
      }
      images.clear();
      versions.clear();
      rawVersions.clear();
      pending.clear();
      zoom = 1;
      restoreOrientation();
      pan = Offset.zero;
      generation = widget.doc.generation;
    }
  }

  void _playbackChanged() {
    if (!mounted) return;
    requestMedia();
    setState(() {});
  }

  void _syncProgress() {
    final count = (_processing.pending ? 1 : 0) + _processing.following.length;
    if (count == _pendingContacts) return;
    _pendingContacts = count;
    if (count == 0) {
      widget.inkProgress?.clear();
    } else {
      widget.inkProgress?.pending(count);
    }
  }

  void _schedule() {
    _syncProgress();
    paintRevision.value++;
  }

  // Pointer-only changes don't invalidate the paper or synchronously
  // composite any dirty tiles. Exact cursor turns still call _schedule.
  void _inkInput(Offset raw, {bool paperChanged = false}) {
    if ((_processing.pending || _processing.capturing != null) &&
        !widget.doc.canTraceInk) {
      _guideHead = raw;
      widget.diagnostics?.phases?.trailInput();
      if (!paperChanged) {
        _syncProgress();
        _guideRevision.value++;
        return;
      }
    }
    _schedule();
  }

  ({ui.Image image, double opacity})? filterOverlay;

  void setFilterOverlay(ui.Image? image, double opacity) {
    filterOverlay?.image.dispose();
    setState(() {
      filterOverlay = image == null ? null : (image: image.clone(), opacity: opacity);
    });
  }

  ({PhotoLayer pose, ui.Picture image, double opacity, ui.Picture? foreground})? motionOverlay;

  Future<ui.Picture> _recordPhotoForeground(int layer, Set<int> keys, bool Function() open) async {
    final doc = widget.doc;
    const edge = Sketch.tileSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..isAntiAlias = false;
    try {
      for (final key in keys) {
        if (!open()) break;
        final pixels = doc.photoForegroundTile(key, layer);
        if (pixels == null) continue;
        final result = Completer<ui.Image>();
        ui.decodeImageFromPixels(tileBgra(pixels, edge, 1), edge, edge,
            ui.PixelFormat.bgra8888, result.complete);
        final image = await result.future;
        canvas.drawImage(image, Offset(
          (key % doc.columns * edge).toDouble(),
          (key ~/ doc.columns * edge).toDouble(),
        ), paint);
        image.dispose();
      }
      return recorder.endRecording();
    } finally {
      if (recorder.isRecording) recorder.endRecording().dispose();
    }
  }

  Future<bool> recordMotion(int end, RecordingTiming timing) =>
      _photoGesture(end, timing);

  ClipCanvasEditor? _clipEditor;
  Completer<ClipKey?>? _clipResult;

  Future<ClipKey?> placeMediaClip(ClipCanvasEditor editor) {
    final current = _clipResult;
    if (current != null) return current.future;
    abort();
    _interruptFit();
    final result = _clipResult = Completer<ClipKey?>();
    setState(() => _clipEditor = editor);
    return result.future;
  }

  bool finishClipPlacement(ClipKey? key) {
    final result = _clipResult;
    if (result == null) return false;
    _clipResult = null;
    setState(() => _clipEditor = null);
    result.complete(key);
    return true;
  }

  PhotoTransformSession? _inlinePhoto;
  bool _refreshPhotoTiles = false;

  Future<bool> transformPhoto() =>
      _photoGesture(null, RecordingTiming.fitRange);

  Future<bool> _photoGesture(int? end, RecordingTiming timing) async {
    final doc = widget.doc, layer = doc.activeLayer;
    final original = doc.layerPhoto(layer);
    if (original == null) return false;
    abort();
    final artworkByFilter = <bool, ui.Picture>{};
    ui.Image? warpSource;
    ui.Picture? meshPicture;
    PhotoLayer? meshPose;
    var open = true;
    Future<void>? lastRender;
    ui.Picture? foreground;
    final keys = doc.activeLayerOnTop ? <int>{} : doc.photoForegroundKeys(layer);
    final retained =
        keys != null && doc.activeLayerVisible &&
        doc.layerClip(layer) == null &&
        !Iterable<int>.generate(
          doc.layerCount,
        ).any((i) => doc.layerClip(i) == layer) &&
        doc.layerBlendMode(layer) == LayerBlendMode.normal &&
        !original.coverageOnly;
    Future<void> preview(PhotoLayer pose, double opacity) async {
      if (!open || !mounted) return;
      final ui.Picture source;
      if (identical(pose.warp, original.warp)) {
        source = artworkByFilter[pose.filtered] ??= await pose.recordArtwork();
      } else if (meshPose?.hasSameArtwork(pose) == true) {
        source = meshPicture!;
      } else {
        if (pose.warp != null) warpSource ??= await original.prepareWarpSource();
        source = await pose.recordArtwork(warpSource: warpSource);
        meshPicture?.dispose();
        meshPicture = source;
        meshPose = pose;
      }
      if (!open || !mounted) return;
      if (retained) {
        if (motionOverlay == null) {
          if (keys.isNotEmpty) {
            foreground = await _recordPhotoForeground(layer, keys, () => mounted && open);
            if (!open || !mounted) return;
          }
          doc.previewPhotoTiles(layer, {}, separateForeground: foreground != null);
        }
        motionOverlay = (
          pose: pose,
          image: source,
          opacity: opacity * doc.groupOpacity(layer),
          foreground: foreground,
        );
        _schedule();
      } else {
        final tiles = await pose.render(
          doc.width,
          doc.height,
          Sketch.tileSize,
          artwork: source,
          clip: _visibleDocumentRect(),
        );
        if (!open || !mounted) return;
        if (end == null) {
          doc.previewLayerAppearance(layer, opacity, doc.layerBlendMode(layer));
        }
        doc.previewPhotoTiles(layer, tiles);
        _schedule();
      }
    }

    try {
      return await recordPhotoGesture(
        context,
        doc,
        end,
        timing,
        showInline: (session) async {
          session.panCanvas = (delta) {
            if (!mounted || _inlinePhoto != session) return;
            _interruptFit();
            _navigate(Offset.zero, delta, 1, 0);
          };
          session.fitCanvas = () {
            if (mounted && _inlinePhoto == session) fit();
          };
          _inlinePhoto = session;
          _refreshPhotoTiles = !retained;
          try {
            return await widget.showPhotoTransform(session);
          } finally {
            _inlinePhoto = null;
          }
        },
        camera: (child, session) => panelNavigation(context, photo: session, child: child),
        gestures: widget.gestures,
        saveGestures: widget.saveGestures,
        viewScale: () => base * zoom,
        toGlobal: (document) {
          final box = context.findRenderObject() as RenderBox;
          return box.localToGlobal(origin + rotate(document * (base * zoom), rotation));
        },
        toDocument: (global, {required starting}) {
          final box = context.findRenderObject() as RenderBox;
          final local = box.globalToLocal(global);
          if (starting && !(Offset.zero & area).contains(local)) return null;
          return logical(local);
        },
        preview: (pose, opacity) => lastRender = preview(pose, opacity),
      );
    } finally {
      open = false;
      doc.previewPhotoTiles(layer, null);
      if (!retained && end == null) doc.clearLayerAppearancePreview();
      motionOverlay = null;
      if (mounted) _schedule();
      // The control surface already reported rendering errors. Release the
      // picture after any outstanding tile rasterization has stopped using it.
      await lastRender?.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
      foreground?.dispose();
      warpSource?.dispose();
      meshPicture?.dispose();
      for (final picture in artworkByFilter.values) {
        picture.dispose();
      }
    }
  }

  double displayedTileOpacity(int index) {
    final layer = rawVersions[index]?.$1;
    if (layer == null || layer >= widget.doc.layerCount) return 1;
    final isolated = widget.doc.isolatedPaint;
    return isolated?.index == layer ? isolated!.opacity : widget.doc.effectiveLayerOpacity(layer);
  }

  // During a single paint, repeated tile buffers have identical pixels. Cloned
  // image handles let each canvas position keep its independent cache lifetime.
  Uint32List? _uploadPixels;
  int _uploadSide = 0;
  int? _uploadLinkedColor;
  ui.Image? _uploadedImage;
  List<void Function(ui.Image)>? _waitingForUpload;

  ui.Image? _uploadTile(
    Uint32List tile, int level, void Function(ui.Image) receive, {int? linkedColor}
  ) {
    final side = Sketch.tileSize ~/ level;
    if (identical(tile, _uploadPixels) && side == _uploadSide && linkedColor == _uploadLinkedColor) {
      if (_uploadedImage case final image?) return image.clone();
      if (_waitingForUpload case final listeners?) {
        listeners.add(receive);
        return null;
      }
    }
    _uploadPixels = tile;
    _uploadSide = side;
    _uploadLinkedColor = linkedColor;
    _uploadedImage = null;
    _waitingForUpload = null;
    if (widget.diagnostics case final measurements?) {
      measurements.textures++;
      measurements.textureBytes += side * side * 4;
      final watch = measurements.textureTime;
      final before = watch.elapsedMicroseconds;
      watch.start();
      try {
        return _submitTile(tile, level, side, linkedColor, receive);
      } finally {
        watch.stop();
        measurements.texturePeakUs = math.max(measurements.texturePeakUs, watch.elapsedMicroseconds - before);
      }
    }
    return _submitTile(tile, level, side, linkedColor, receive);
  }

  ui.Image? _submitTile(Uint32List tile, int level, int side, int? linkedColor,
      void Function(ui.Image) receive) {
    final bytes = linkedColor == null ? tileBgra(tile, Sketch.tileSize, level)
        : linkedTileBgra(tile, Sketch.tileSize, level, linkedColor);
    if (syncImagesSupported) {
      try {
        return _uploadedImage = ui.decodeImageFromPixelsSync(
          bytes, side, side, ui.PixelFormat.bgra8888,
        );
      } catch (reason) {
        if (!reason.toString().contains('not implemented on Skia')) rethrow;
        syncImagesSupported = false;
      }
    }
    final listeners = _waitingForUpload = [receive];
    ui.decodeImageFromPixels(bytes, side, side, ui.PixelFormat.bgra8888, (result) {
      for (final deliver in listeners) {
        deliver(result.clone());
      }
      result.dispose();
    });
    return null;
  }

  ui.Image? imageFor(int index, int step, bool includeBackground, int? isolatedLayer) {
    final isolated = isolatedLayer != null;
    final fitting = fitStart != null;
    final level = fitting ? _fitTileStep ?? step : step;
    final revision = widget.doc.revisions[index], side = Sketch.tileSize ~/ level;
    final contentRevision = widget.doc.contentRevision(index);
    final cached = images[index];
    final current = isolated
        ? rawVersions[index] == (isolatedLayer, contentRevision)
        : !rawVersions.containsKey(index) && (versions[index] ?? 0) == revision;
    if (current && isolated) {
      versions[index] = revision;
    }
    if (pending.contains(index) ||
        (current && (cached == null || cached.width == side || fitting))) {
      return cached;
    }
    if (_fitTileStep != null && !fitting && current && cached != null) {
      if (_fitTileRefinements >= 4) {
        _fitTilesDeferred = true;
        return cached;
      }
      _fitTileRefinements++;
    }
    final trace = widget.diagnostics?.phases;
    final composite = trace?.begin('composite');
    final tile = isolated ? widget.doc.rawPaintTile(index, isolatedLayer) : widget.doc.compositeTile(
      index,
      includeBackground: includeBackground,
      showOnions: true,
      showPhotoPreview: true,
      showAppearancePreview: true,
    );
    if (composite != null) trace!.end('composite', composite);
    void markReady() {
      if (isolated) {
        rawVersions[index] = (isolatedLayer, contentRevision);
      } else {
        rawVersions.remove(index);
      }
      versions[index] = revision;
    }
    ui.Image? image;
    if (tile != null) {
      final requestedGeneration = generation, pressureEpoch = texturePressureEpoch;
      final requestedFrame = widget.doc.frameId(widget.doc.selectedFrame);
      final covered = widget.doc.mediaDrawingActive;
      if (kDebugMode && _zoomSample != null) {
        if (current && cached != null) {
          _zoomSample!.tilesAtNewLevel++;
        } else {
          _zoomSample!.dirtyOrCold++;
        }
      }
      final requested = trace?.request(index);
      image = _uploadTile(tile, level, (result) {
        if (!mounted || requestedGeneration != generation) {
          result.dispose();
          return;
        }
        pending.remove(index);
        if (widget.doc.revisions[index] != revision &&
            (requestedFrame != widget.doc.frameId(widget.doc.selectedFrame) ||
             covered != widget.doc.mediaDrawingActive)) {
          result.dispose();
          _schedule();
          return;
        }
        if (pressureEpoch != texturePressureEpoch && !_tileOnScreen(index, _visibleDocumentRect())) {
          result.dispose();
          return;
        }
        images.remove(index)?.dispose();
        images[index] = result;
        if (requested != null) trace!.imageReady(requested, synchronous: false);
        markReady();
        _schedule();
      }, linkedColor: isolated ? widget.doc.layerLinkedColor(isolatedLayer) : null);
      if (image == null) {
        pending.add(index);
        return cached;
      }
      if (requested != null) trace!.imageReady(requested, synchronous: true);
    }
    images.remove(index)?.dispose();
    if (image != null) images[index] = image;
    markReady();
    return image;
  }

  void _setOpacityContext(int? layer) {
    final doc = widget.doc;
    final contextKey = layer == null ? null :
        (doc.generation, doc.artworkRevision, doc.effectiveBackground, layer);
    if (contextKey != _opacityContext) {
      _clearOpacityTextures();
      _opacityContext = contextKey;
    }
  }

  void _beginTilePaint() {
    if (kDebugMode && _zoomSample != null) {
      _zoomSample!.beginUs = _zoomSample!.clock.elapsedMicroseconds;
    }
    final doc = widget.doc;
    _setOpacityContext(doc.interpolatedOpacityLayer ?? _warmingOpacityLayer);
    _preparedOpacityTiles = 0;
    final measures = widget.diagnostics;
    if (measures != null) {
      final activity = fitStart != null ? 'Pinch to fit' :
        widget.doc.previewingLayerOpacity ? 'Layer opacity' :
        _inkTrials?.measuring == true && (active != null || _processing.pending) && !navigating
            ? 'Stroke · ${doc.inkMode.label}' :
        active != null && !navigating ? 'Stroke' : null;
      if (activity != null) {
        measures.markFrame(WidgetsBinding.instance.platformDispatcher.frameData.frameNumber, activity, View.of(context).display.refreshRate);
      }
    }
    _fitTileRefinements = 0;
    _fitTilesDeferred = false;
  }

  bool _paintSharpSvg(Canvas canvas, double physicalScale) {
    if (physicalScale <= 1) {
      _svgDisplay.clear();
      return false;
    }
    // Temporary paint and effect overlays own their native tile handoff.
    // Keep unchanged SVG planes warm until that handoff has finished.
    if (fillFeedback.preparing || fillFeedback.animation.isAnimating ||
        filterOverlay != null || motionOverlay != null ||
        _processing.pending || _processing.awaitingUpload) return false;
    final painted = _svgDisplay.paint(canvas, this, physicalScale);
    // The direct path is already at its committed position. An outstanding
    // native tile must not cause the old floating patch to paint over it.
    if (painted) _clearPathPreview();
    return painted;
  }

  // Only borrow already uploaded textures. Never call imageFor here: it can
  // composite a new tile or change the resolution used by the main canvas.
  void _paintPreviewStroke(Canvas canvas) {
    if (!mounted) return;
    final doc = widget.doc;
    final paper = Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble());
    final video = mediaImage;
    if (doc.videoEdit != null && video == null) return;
    final ink = Paint()..isAntiAlias = false..filterQuality = FilterQuality.low;
    final baked = doc.displayNeedsBackgroundInTiles;
    const side = Sketch.tileSize;
    for (final index in doc.strokeTileIndices) {
      if (!versions.containsKey(index)) continue;
      final image = images[index];
      final rect = Rect.fromLTWH((index % doc.columns * side).toDouble(),
          (index ~/ doc.columns * side).toDouble(), side.toDouble(), side.toDouble());
      if (!baked || image == null) {
        paintPaper(canvas, rect, doc.displaySurface, Color(doc.displayBackground));
        if (doc.displayBackground >>> 24 < 255) {
          canvas.drawRect(rect, Paint()
            ..color = const Color(0xff45464a)
            ..blendMode = BlendMode.dstOver);
        }
        if (video != null) {
          canvas.save();
          canvas.clipRect(rect, doAntiAlias: false);
          canvas.drawImageRect(video, Rect.fromLTWH(0, 0, video.width.toDouble(),
              video.height.toDouble()), paper, Paint());
          canvas.restore();
        }
      }
      if (image == null) continue;
      final layer = rawVersions[index]?.$1;
      ink.color = Colors.white.withValues(alpha: layer == null || layer >= doc.layerCount
          ? 1 : doc.effectiveLayerOpacity(layer));
      canvas.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(),
          image.height.toDouble()), rect, ink);
    }
  }

  ui.Picture? _pathPreview;
  int? _pathRevision;

  void holdPathPreview(SelectionTransform tool) {
    _clearPathPreview();
    if (syncImagesSupported && pending.isEmpty) return;
    _pathPreview = tool.pathPreview();
    _pathRevision = widget.doc.artworkRevision;
  }

  void _clearPathPreview() {
    _pathPreview?.dispose();
    _pathPreview = null;
    _pathRevision = null;
  }

  void _finishPathTiles(Canvas canvas, ui.Picture preview) {
    final doc = widget.doc;
    Path? stale;
    if (_pathRevision == doc.artworkRevision) {
      const side = Sketch.tileSize * 1.0;
      for (final i in pending) {
        if (versions[i] == doc.revisions[i]) continue;
        (stale ??= Path()).addRect(Rect.fromLTWH(
          i % doc.columns * side, i ~/ doc.columns * side, side, side,
        ));
      }
    }
    if (stale == null) {
      _clearPathPreview();
      return;
    }
    // Only cover old textures. Painting the preview again over a newly
    // uploaded, semitransparent path would darken the destination.
    canvas.save();
    canvas.clipPath(stale, doAntiAlias: false);
    canvas.drawPicture(preview);
    canvas.restore();
  }

  void _endTilePaint(Canvas canvas, bool sharpSvg) {
    if (_pathPreview case final preview?) _finishPathTiles(canvas, preview);
    if (kDebugMode && _zoomSample != null) {
      _zoomSample!.painted(_processing.queueLength, pending.length);
      _zoomSample = _fitTilesDeferred ? _ZoomSample() : null;
    }
    // Direct SVG display already includes all committed ink. The separate
    // composite cache can still be uploading without needing a second copy.
    _processing.afterTilePaint(widget.doc, sharpSvg ? const <int>{} : pending);
    widget.preview?.currentState?.paperPainted(_paintPreviewStroke);
    _uploadPixels = null;
    _uploadedImage = null;
    _waitingForUpload = null;
    if (_fitTileStep == null || fitStart != null) return;
    if (!_fitTilesDeferred) {
      _fitTileStep = null;
    } else {
      _fitTileFrame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
        _fitTileFrame = null;
        if (mounted) _schedule();
      });
    }
  }

  @override
  void dispose() {
    _cancelStrokeErase();
    _releaseMovePreview();
    _clipResult?.complete(null);
    _hoverExpiry?.cancel();
    if (_hoverPointer case final pointer?) {
      WidgetsBinding.instance.pointerRouter.removeRoute(pointer, _trackStylusExit);
    }
    WidgetsBinding.instance.removeObserver(this);
    widget.clipPlayback.removeListener(_playbackChanged);
    clearPushFrame();
    clearSmudgeFrame();
    cancelOpacityWarmup();
    hoverPoint.dispose();
    _notifyDry(false);
    _processing.discardFollowing();
    _processing.clear();
    _syncProgress();
    _clearPathPreview();
    _svgDisplay.clear();
    _paths.dispose();
    _laser.dispose();
    fingerSample.dispose();
    _layerSample.dispose();
    fillFeedback.dispose();
    _gapMotion.dispose();
    fitAnimation.dispose();
    if (_fitTileFrame case final frame?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    }
    widget.doc.previewBase = null;
    widget.doc.previewMediaAbove = const {};
    _clearOpacityTextures();
    filterOverlay?.image.dispose();
    _mediaSources.dispose();
    mediaImage?.dispose();
    holdTimer?.cancel();
    clearShape();
    _guideRevision.dispose();
    paintRevision.dispose();
    for (final im in images.values) {
      im.dispose();
    }
    super.dispose();
  }

  ShadowPull? shadow;
  Offset? pendingShadow;
  bool shadowFrameScheduled = false;
  void armShadowPull() {
    abort();
    shadow = widget.doc.captureShadow(widget.shadowOpacity);
    if (shadow != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Drag to place the shadow. Undo cancels.'),
        ),
      );
    }
    widget.onSelection();
  }

  bool cancelShadowPull() {
    if (shadow == null) return false;
    abort();
    widget.onSelection();
    return true;
  }

  void moveShadow(Offset delta) {
    pendingShadow = delta;
    if (shadowFrameScheduled) return;
    shadowFrameScheduled = true;
    WidgetsBinding.instance.scheduleFrameCallback((_) {
      shadowFrameScheduled = false;
      final source = shadow, delta = pendingShadow;
      if (!mounted || source == null || delta == null) return;
      widget.doc.previewShadow(source, delta);
      _schedule();
    });
  }

  Offset? pendingSmudge;
  int? smudgeFrame;

  void clearSmudgeFrame() {
    if (smudgeFrame case final id?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(id);
    }
    smudgeFrame = null;
    pendingSmudge = null;
  }

  void queueSmudge(Offset point) {
    pendingSmudge = point;
    smudgeFrame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
      smudgeFrame = null;
      final target = pendingSmudge;
      pendingSmudge = null;
      if (target == null) return;
      widget.doc.extend(target, _lastPressure, _lastTilt, _lastDirection);
      if (widget.doc.tool == DrawingTool.cloneStamp) widget.doc.cloneStamp.refresh();
      _schedule();
    });
  }

  LassoFillStroke? fillingLasso;
  bool pushing = false;
  int? pushFrame;
  Offset? pendingPush;
  void clearPushFrame() {
    if (pushFrame case final id?)
      WidgetsBinding.instance.cancelFrameCallbackWithId(id);
    pushFrame = null;
    pendingPush = null;
  }

  void pushTo(Offset p) {
    widget.doc.updateColorPush(
      p,
      diameter: widget.doc.size,
      strength: widget.doc.tipOpacity,
    );
    _schedule();
  }

  int? placingPointer;

  Rect? _contactViewport;
  bool _edgeHidden = false;
  Matrix4? _edgeInputTransform;

  void _updateStrokeEdge(Offset global) {
    final viewport = _contactViewport;
    if (viewport == null) return;
    const margin = 36.0;
    final near = widget.edgeAxis == Axis.horizontal
        ? global.dx <= viewport.left + margin || global.dx >= viewport.right - margin
        : global.dy <= viewport.top + margin || global.dy >= viewport.bottom - margin;
    if (near == _edgeHidden) return;
    _edgeHidden = near;
    widget.onStrokeEdge(near ? viewport : null);
  }

  void _finishStrokeEdge() {
    _contactViewport = null;
    if (!_edgeHidden) return;
    _edgeHidden = false;
    widget.onStrokeEdge(null);
  }

  // Flutter retains the hit-test transform from pointer down. Once the
  // controls move aside, the same contact still arrives in that coordinate
  // system. Map it to the current paper before interpreting the sample.
  T _paperEvent<T extends PointerEvent>(T e) {
    if (_contactViewport == null || widget.fitViewport == null) return e;
    final box = context.findRenderObject() as RenderBox;
    final transform = _edgeInputTransform ??= (box.getTransformTo(null)..invert());
    return e.transformed(transform) as T;
  }

  final _deskStroke = DeskStroke();
  InkTrials? _inkTrials;
  late final _processing = ProcessingTrail(_schedule,
      onPageError: _inkPageError, onStall: _inkStall);
  final _stallCooldown = Stopwatch();
  void _inkStall(String phase, int ms) {
    if (!mounted || widget.doc.inkMode != InkMode.viewport ||
        (_stallCooldown.isRunning && _stallCooldown.elapsed.inSeconds < 10)) return;
    _stallCooldown..reset()..start();
    final q = _processing;
    // Local diagnostic only. No gesture coordinates, image data or brush names.
    unawaited(recordEditorError('Viewport delay', '$phase ${ms}ms, '
      'pending ${q.queueLength}, following ${q.following.length}, '
      'peak raster ${q.peakTurnUs}us, released ${q.releasing}', StackTrace.empty));
  }

  void _inkPageError() {
    if (!mounted) return;
    _guideHead = null;
    _notifyDry(false);
    _inkTrials?.cancel();
    _deskStroke.clear();
    _pendingTouch = null;
    active = null;
    anchor = null;
    stylus = false;
    clearShape();
    _finishStrokeEdge();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
      content: Text('Could not read temporary pen input. Unfinished strokes were cancelled.'),
    ));
  }
  int get processingViewportFrames => _processing.viewportFrames;
  PointerEvent? _deskDown;

  StrokeErase? _strokeErase;
  bool _finishingErase = false;

  void _cancelStrokeErase() {
    _strokeErase?.cancel();
    _strokeErase = null;
    _finishingErase = false;
  }

  Future<void> _previewErase(StrokeErase erase) async {
    if (await erase.preview() && mounted && _strokeErase == erase) _schedule();
  }

  Future<void> _finishErase(StrokeErase erase, bool permanent) async {
    _finishingErase = true;
    final changed = await erase.finish();
    if (!mounted || _strokeErase != erase) return;
    _strokeErase = null;
    _finishingErase = false;
    if (changed) widget.onChanged();
    if (permanent) widget.onEraseEnd(changed: changed);
    _schedule();
  }

  void abort({bool preservePolygon = false}) {
    widget.board?.cancel();
    _pendingTouch = null;
    _clearLayerPick();
    if (viewportPending) {
      if (_processing.capturing != null) {
        _processing.following.removeLast().samples.clear();
        active = null;
        stylus = false;
        anchor = null;
        clearShape();
        _finishStrokeEdge();
        _schedule();
      }
      return;
    }
    flushReleasedInk();
    _inkTrials?.cancel();
    _cancelStrokeErase();
    _deskDown = null;
    _processing.clear();
    _guideHead = null;
    _guideRevision.value++;
    _syncProgress();
    _deskStroke.clear();
    _paths.cancel();
    widget.vector?.cancelStroke();
    _laserPointer = null;
    _laser.clear();
    fingerDragShortcut = null;
    fingerSample.value = null;
    _finishStrokeEdge();
    placingPointer = null;
    clearShape();
    clearPushFrame();
    clearSmudgeFrame();
    pushing = false;
    fillingLasso = null;
    shadow = null;
    pendingShadow = null;
    holdTimer?.cancel();
    pinchingMove = false;
    if (active != null && widget.doc.hasFloatingMove) {
      if (moving) {
        if (pickedUpPreviously) {
          _movePreview?.moveSelection(pickupPose!);
        } else {
          _releaseMovePreview();
          widget.doc.cancelFloatingMove();
        }
        widget.onSelection();
      }
    } else if (active != null) {
      widget.doc.cancel();
    }
    active = null;
    restoreTool();
    anchor = null;
    draft = null;
    selectionModifiers.clear();
    selectionEnd = null;
    if (!preservePolygon) polygonCorners.clear();
    lasso.clear();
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
  void recordTilt(PointerEvent e, double tilt) {
    if (pen(e) && tilt.isFinite) {
      widget.tiltDegrees.value = (tilt * 180 / math.pi)
          .clamp(0, 90)
          .round();
    }
  }

  double _lastPressure = 1, _lastTilt = 0, _lastDirection = 0;
  double get smoothMs {
    if (widget.doc.activeBrush case final brush?)
      return brush.stabilizationMs;
    if (widget.doc.tool != DrawingTool.pen || widget.doc.activePixelTip != null)
      return 0;
    return widget.doc.nib == InkNib.stabilized ? 48 : 0;
  }

  _PageCamera? _beforeGap;
  Rect? _gapOpening;
  Offset? _gapBridge;
  late Offset _gapFrom, _gapTo;
  late double _startZoom, _endZoom;
  late final AnimationController _gapMotion = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 260),
  )..addListener(() {
    final t = Curves.easeInOutCubic.transform(_gapMotion.value);
    setState(() {
      zoom = _startZoom + (_endZoom - _startZoom) * t;
      pan = Offset.lerp(_gapFrom, _gapTo, t)!;
    });
  });

  Rect get _reviewBounds {
    final turns = EditorDisplay.turnsOf(context);
    final panel = math.min(140.0, (turns.isOdd ? area.width : area.height) * .45);
    return switch (turns % 4) {
      1 => Rect.fromLTWH(panel, 0, area.width - panel, area.height),
      2 => Rect.fromLTWH(0, panel, area.width, area.height - panel),
      3 => Rect.fromLTWH(0, 0, area.width - panel, area.height),
      _ => Rect.fromLTWH(0, 0, area.width, area.height - panel),
    };
  }

  Widget _gapMarker(Rect opening) {
    final center = origin + rotate(opening.center * (base * zoom), rotation);
    final delta = rotate((_gapBridge ?? Offset.zero) * (base * zoom), rotation);
    final bounds = _reviewBounds;
    final space = math.min(math.min(center.dx - bounds.left, bounds.right - center.dx),
        math.min(center.dy - bounds.top, bounds.bottom - center.dy));
    final radius = math.max(28.0, math.min(space - 6, delta.distance / 2 + 20));
    return Positioned.fromRect(
      rect: Rect.fromCircle(center: center, radius: radius),
      child: IgnorePointer(child: CustomPaint(
        key: const ValueKey('fill-gap-marker'),
        painter: GapBridgePainter(delta),
      )),
    );
  }

  void _focusGap(Rect opening, Offset? bridge) {
    _gapBridge = bridge;
    _interruptFit();
    _beforeGap ??= (zoom: zoom, pan: pan, rotation: rotation, fittedTurns: fittedTurns);
    _gapOpening = opening;
    _gapFrom = pan;
    _startZoom = zoom;
    final scale = math.min(256 / View.of(context).devicePixelRatio,
        area.shortestSide / math.max(16.0, opening.size.longestSide * 3.5));
    _endZoom = scale / base;
    final focus = _reviewBounds.center;
    _gapTo = focus - _fitViewport.center -
        rotate((opening.center - widget.doc.documentSize.center(Offset.zero)) * scale, rotation);
    if (MediaQuery.disableAnimationsOf(context)) {
      _gapMotion.value = 1;
    } else {
      _gapMotion.forward(from: 0);
    }
  }

  void _restoreGap() {
    final camera = _beforeGap;
    if (camera == null) return;
    _gapMotion.stop();
    setState(() {
      _gapOpening = null;
      _gapBridge = null;
      _beforeGap = null;
      zoom = camera.zoom;
      pan = camera.pan;
      rotation = camera.rotation;
      fittedTurns = camera.fittedTurns;
    });
  }

  void _quickFitCanvas() {
    saveOrientation();
    fit();
  }

  // Panel backdrops have their own contacts, independent of paper strokes.
  Widget panelNavigation(BuildContext dialog, {
    bool review = false,
    VoidCallback? replayTap,
    VoidCallback? panelTap,
    PhotoTransformSession? photo,
    Widget? child,
  }) {
    final box = context.findRenderObject() as RenderBox;
    final transform = box.getTransformTo(null)..invert();
    final contacts = photo?.contacts ?? <int, Offset>{};
    Offset? tap;
    void finish(PointerEvent event) {
      if (contacts.remove(event.pointer) == null) return;
      photo?.touches.remove(event.pointer);
      if (contacts.length == 2 && photo?.pinchingImage == true) photo!.rebasePinch();
      if (contacts.isNotEmpty || review) return;
      if (photo != null) {
        if (mounted && photo.navigating && !photo.pinchingImage) saveOrientation();
        photo.resetContacts();
        return;
      }
      if (tap != null && event is PointerUpEvent && dialog.mounted) {
        final onTap = replayTap ?? panelTap;
        if (onTap != null) {
          onTap();
        } else {
          Navigator.of(dialog).maybePop();
        }
      } else if (mounted) {
        saveOrientation();
      }
      tap = null;
    }
    final navigation = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (!mounted) return;
        if (review) _gapMotion.stop();
        tap = contacts.isEmpty ? e.position : null;
        contacts[e.pointer] = e.position;
        if (e.kind == PointerDeviceKind.touch) photo?.touches.add(e.pointer);
        photo?.startContact();
      },
      onPointerMove: (e) {
        if (!mounted || !contacts.containsKey(e.pointer)) return;
        final p = box.globalToLocal(e.position);
        final old = box.globalToLocal(contacts[e.pointer]!);
        if (contacts.length == 1) {
          if (photo != null && !photo.panningOutside) {
            contacts[e.pointer] = e.position;
            return;
          }
          if (tap != null && (tap! - e.position).distance < kTouchSlop) return;
          tap = null;
          if (replayTap != null && e.kind == PointerDeviceKind.touch &&
              widget.gestures.drag == FingerDrag.disabled) return;
          _navigate(old, p, 1, 0);
        } else if (contacts.length == 2) {
          final other = box.globalToLocal(contacts.entries.firstWhere((v) => v.key != e.pointer).value);
          final a = old - other, b = p - other;
          if (photo?.pinchingImage == true) {
            contacts[e.pointer] = e.position;
            photo!.updatePinch();
            return;
          }
          if (a.distance > 1 && b.distance > 1) {
            _navigate((old + other) / 2, (p + other) / 2, b.distance / a.distance,
              review ? 0 : b.direction - a.direction);
          }
        }
        contacts[e.pointer] = e.position;
      },
      onPointerUp: finish,
      onPointerCancel: finish,
      onPointerSignal: (e) {
        if (review) _gapMotion.stop();
        _scrollCamera(e.transformed(transform) as PointerSignalEvent);
      },
      onPointerPanZoomStart: (e) {
        if (review) _gapMotion.stop();
        _trackpadStart(e.transformed(transform));
      },
      onPointerPanZoomUpdate: (e) => _trackpadUpdate(e.transformed(transform)),
      onPointerPanZoomEnd: _trackpadEnd,
      child: child,
    );
    return QuickFitSurface(
      interrupt: _interruptFit,
      fit: () {
        if (mounted && photo?.pinchingImage != true) _quickFitCanvas();
      },
      child: navigation,
    );
  }

  int? _hoverButtonPointer;
  // The first finger of a pinch can also be a Draw contact. While a lifted
  // stroke is draining, retain its original down until movement, tap or commit.
  ({PointerEvent event, Offset point})? _pendingTouch;

  bool _cameraTouch(PointerEvent e) {
    if (e.kind != PointerDeviceKind.touch || widget.vector != null ||
        widget.doc.tool != DrawingTool.pen || widget.onColorPoint != null ||
        widget.doc.aids.placing != null) return false;
    if (widget.navigationOnly || _hand) return true;
    if (widget.drawingAction != null) return false;
    return switch (widget.gestures.drag) {
      FingerDrag.navigate || FingerDrag.disabled || FingerDrag.draw => true,
      _ => false,
    };
  }

  void down(PointerEvent e) {
    if (_processing.releasing) _processing.noteInteraction();
    final mousePan = e.kind == PointerDeviceKind.mouse &&
        e.buttons & (kSecondaryMouseButton | kMiddleMouseButton) != 0;
    // A rejected palm must not fence a queued pen contact.
    if (_processing.capturing != null && e.kind == PointerDeviceKind.touch) return;
    final camera = viewportDraining && (mousePan || _cameraTouch(e));
    if (!viewportPending) flushReleasedInk();
    if (_finishingErase) return;
    if (TabletButtons.desktop && !widget.navigationOnly) {
      if ((e.kind == PointerDeviceKind.invertedStylus && widget.gestures.penEnd == PenEnd.disabled) ||
          (pen(e) && TabletButtons.holdingShortcut(widget.gestures))) {
        _shortcutContacts.add(e.pointer);
        return;
      }
      if (e.kind == PointerDeviceKind.mouse) {
        final button = TabletButtons.signal(e);
        final action = button == null ? null : widget.gestures.tabletButtons[button];
        if (action != null && action != PenShortcut.none) {
          _shortcutContacts.add(e.pointer);
          if (pointers.isEmpty) widget.onShortcut(action, logical(e.localPosition));
          return;
        }
        if (!mousePan && e.buttons & kPrimaryMouseButton == 0) return;
      }
    }
    if (TabletButtons.desktop && pen(e) && e.buttons & kStylusContact == 0) {
      _hoverButtonPointer = e.pointer;
      if (!widget.navigationOnly) barrelAction(e);
      return;
    }
    _interruptFit();
    trackpad = null;
    if (mousePan) {
      if (active == null && pointers.isEmpty) {
        mousePanPointer = e.pointer;
        mousePanPoint = e.localPosition;
      }
      return;
    }
    if (stylus && drawingMarquee &&
        e.kind == PointerDeviceKind.touch &&
        e.pointer != active) {
      selectionModifiers.add(e.pointer);
      if (selectionEnd case final point?) setState(() => updateMarquee(point));
      return;
    }
    if (stylus &&
        active != null &&
        e.kind == PointerDeviceKind.touch &&
        widget.doc.tool != DrawingTool.select) {
      if (shapeTarget case final at?) renderShapeAt(at);
      shapeHold.addArrowhead();
      return;
    }
    if (stylus && !pen(e) && widget.gestures.rejectPalm) return;
    if (pen(e) && !stylus && pointers.isNotEmpty) {
      abort();
      pointers.clear();
      touchPointers.clear();
      quickFit.cancel();
      chord.clear();
      navigating = false;
    }
    _clearStylusHover();
    if (!widget.navigationOnly && barrelAction(e)) {
      if (TabletButtons.desktop) _shortcutContacts.add(e.pointer);
      return;
    }
    var buffered = false;
    if (viewportPending && !camera && !widget.navigationOnly && !_hand && !_pointing && !_pickingLayer) {
      // Desk-only taps have no paint transaction. Decide admission on the
      // first drag, just as for an ordinary unqueued desk contact.
      if (canvasBounds.contains(logical(e.localPosition))) {
        if (!_bufferPenDown(e)) return;
        buffered = true;
      } else if (e.kind == PointerDeviceKind.touch ||
          (e.kind == PointerDeviceKind.invertedStylus && !_drawWithPenEnd(e)) || widget.drawingAction != null ||
          widget.onColorPoint != null || widget.vector != null ||
          widget.doc.aids.placing != null || widget.doc.hasFloatingMove) {
        return;
      }
    }
    if (e.kind == PointerDeviceKind.touch) {
      chord.down(e.pointer, e.position, e.timeStamp);
      holdTimer?.cancel();
      if (widget.vector == null && !_hand && !_pointing && !_pickingLayer && !widget.navigationOnly && chord.peak == 1 && widget.gestures.hold != PenShortcut.none) {
        holdTimer = Timer(Duration(milliseconds: widget.gestures.holdMs), () {
          if (!mounted || chord.moved || chord.peak != 1) return;
          abort();
          chord.moved = true;
          if (widget.gestures.hold == PenShortcut.pick) {
            fingerDragShortcut = (pointer: e.pointer, action: PenShortcut.pick);
            previewFingerSample(e.localPosition);
          } else if (widget.gestures.hold == PenShortcut.layerPicker) {
            final box = context.findRenderObject() as RenderBox;
            _startLayerPick(e.pointer, box.globalToLocal(pointers[e.pointer] ?? e.position));
          } else {
            widget.onShortcut(widget.gestures.hold, logical(e.localPosition));
          }
          setState(() {});
        });
      }
    }
    pointers[e.pointer] = e.position;
    if (e.kind == PointerDeviceKind.touch) touchPointers.add(e.pointer);
    if (pointers.length >= 2) {
      if (!navigating) {
        _navigationOrigin = _contactViewport?.topLeft ?? e.position - e.localPosition;
      }
      if (moving && moveDragged && active != null && widget.doc.hasFloatingMove &&
          pointers.length == 2 && touchPointers.length == 2) {
        pinchingMove = true;
        chord.moved = true;
        quickFit.cancel();
        return;
      }
      if (!navigating && pointers.length == 2 && touchPointers.length == 2) {
        quickFit.begin(
          (pointers.values.first - pointers.values.last).distance,
          e.timeStamp,
        );
      } else {
        quickFit.cancel();
      }
      // A pinch cancels only the in-flight tap. Accepted vertices already
      // belong to the document coordinate system and survive camera changes.
      if (camera) {
        _pendingTouch = null;
        _clearLayerPick();
      } else {
        abort(preservePolygon: true);
      }
      navigating = true;
      setState(() {});
      return;
    }
    if (navigating || widget.navigationOnly) return;
    if (_hand || _pointing || _pickingLayer) stylus = pen(e);
    if (_pickingLayer) {
      _startLayerPick(e.pointer, e.localPosition);
      return;
    }
    if (_hand) return;
    if (_pointing) {
      _laserPointer = e.pointer;
      _laser.start(e.localPosition);
      return;
    }
    if (widget.vector case final tools?) {
      if (e.kind == PointerDeviceKind.touch &&
          (widget.gestures.drag == FingerDrag.navigate || widget.gestures.drag == FingerDrag.disabled)) return;
      final p = logical(e.localPosition);
      if (canvasBounds.contains(p)) {
        stylus = pen(e);
        tools.down(e.pointer, p, base * zoom);
      }
      return;
    }
    if (widget.doc.aids.placing != null &&
        (e.kind != PointerDeviceKind.touch ||
            widget.gestures.drag == FingerDrag.draw)) {
      holdTimer?.cancel();
      placingPointer = e.pointer;
      return;
    }
    if (e.kind == PointerDeviceKind.touch &&
        widget.doc.tool != DrawingTool.select &&
        widget.onColorPoint == null) {
      final shortcut = switch (widget.gestures.drag) {
        FingerDrag.pick => PenShortcut.pick,
        FingerDrag.undo => PenShortcut.undo,
        FingerDrag.redo => PenShortcut.redo,
        _ => null,
      };
      if (shortcut != null) {
        fingerDragShortcut = (pointer: e.pointer, action: shortcut);
        return;
      }
      if (widget.gestures.drag == FingerDrag.navigate ||
          widget.gestures.drag == FingerDrag.disabled)
        return;
      if (widget.gestures.drag == FingerDrag.smudge) {
        if (widget.doc.hasReferenceLayer) return;
        useTemporaryTool(DrawingTool.smudge);
      }
    }
    final p = logical(e.localPosition);
    if (camera) {
      _pendingTouch = (event: e, point: p);
      return;
    }
    if (buffered) {
      _startContact(e, p, buffer: true);
      return;
    }
    _beginPaperContact(e, p);
  }

  void _beginPaperContact(PointerEvent e, Offset p) {
    if (!widget.doc.hasFloatingMove && !canvasBounds.contains(p)) {
      // Preserve desk taps, including those within a wide tip of the edge.
      if (widget.onColorPoint == null && widget.drawingAction == null &&
          shadow == null && (e.kind != PointerDeviceKind.invertedStylus || _drawWithPenEnd(e)) &&
          (widget.doc.tool == DrawingTool.pen || widget.doc.tool == DrawingTool.pencil)) {
        _deskDown = e;
        _lastTilt = _contactTilt(penAngles(e).tilt, start: true);
        stylus = pen(e);
      }
      return;
    }
    _startContact(e, p);
  }

  double _contactTilt(double raw, {bool start = false}) {
    if (widget.doc.activeBrush?.pencil != true) return raw;
    return start ? _pencilTilt.start(raw) : _pencilTilt.sample(raw);
  }

  void _startContact(PointerEvent e, Offset p, {bool fromDesk = false, bool buffer = false}) {
    if (widget.onColorPoint != null) {
      pointers.remove(e.pointer);
      touchPointers.remove(e.pointer);
      widget.onColorPoint!(p);
      return;
    }
    if (e.kind == PointerDeviceKind.invertedStylus &&
        (!TabletButtons.desktop || widget.gestures.penEnd == PenEnd.erase) &&
        widget.drawingAction == null &&
        (widget.doc.tool == DrawingTool.pen ||
            widget.doc.tool == DrawingTool.pencil)) {
      useTemporaryTool(DrawingTool.eraser);
    }
    active = e.pointer;
    stylus = pen(e);
    anchor = p;
    final angles = penAngles(e);
    recordTilt(e, angles.tilt);
    filter.start(p, e.timeStamp);
    shapeStart = e.timeStamp;
    _lastPressure = pressure(e);
    if (!fromDesk) _lastTilt = _contactTilt(angles.tilt, start: true);
    _lastDirection = angles.direction - rotation;
    if (buffer) {
      _processing.following.add(FollowingStroke(base * zoom, _shapeSample(p, e)));
      _processing.noteQueued();
      if (widget.edgeAxis != null) {
        final box = context.findRenderObject() as RenderBox;
        _contactViewport = box.localToGlobal(Offset.zero) & box.size;
        _updateStrokeEdge(e.position);
      }
      _inkInput(p);
      return;
    }
    widget.doc.strokeSpeed = 0;
    if (_beginPathInput(e, p)) return;
    if (temporaryOriginal == null && widget.drawingAction == DrawingAction.strokeEraser) {
      holdTimer?.cancel();
      final erase = _strokeErase = widget.doc.beginStrokeErase(p, canvasScale: base * zoom);
      if (erase == null) {
        active = null;
        final messenger = ScaffoldMessenger.of(context);
        messenger.removeCurrentSnackBar();
        messenger.showSnackBar(const SnackBar(
          content: Text('No editable strokes here. Choose a regular eraser for pixels.'),
          duration: Duration(seconds: 2),
        ));
      } else if (erase.changed) {
        _previewErase(erase);
      }
      return;
    }
    if (temporaryOriginal == null && widget.drawingAction != null) {
      if (widget.drawingAction == DrawingAction.lassoFill) {
        fillingLasso = widget.doc.beginLassoFill(p);
      } else {
        pushing = widget.doc.beginColorPush(p);
      }
      if (fillingLasso == null && !pushing) active = null;
      return;
    }
    if (shadow != null) {
      holdTimer?.cancel();
      return;
    }
    if (widget.doc.tool == DrawingTool.select) {
      pickedUpPreviously = widget.doc.hasFloatingMove;
      pickupPose = moveBase = widget.doc.floatingPose;
      moveDragged = false;
      // Inside an existing boundary, dragging moves any shape. Modify
      // temporarily reserves that gesture for drawing a new boundary.
      moving = pickedUpPreviously ||
          (!widget.modifyingSelection && polygonCorners.isEmpty &&
              widget.doc.canMoveSelection &&
              widget.doc.selectionContains(p.dx.floor(), p.dy.floor()));
      if (moving) holdTimer?.cancel();
      if (!moving) {
        draft = null;
        selectionEnd = null;
        lasso.clear();
        if (widget.selectionShape == SelectionShape.freehand) lasso.add(p);
      }
    } else {
      // Older Flutter copies can reopen directly on an image. Repair the
      // initial pen target at first contact, preserving a subsequent explicit
      // layer selection and allowing the eraser to edit image masks directly.
      if ((widget.doc.tool == DrawingTool.pen ||
              widget.doc.tool == DrawingTool.pencil) &&
          initialPaintLayer != null) {
        final stillInitial =
            initialPaintLayer == widget.doc.layerId(widget.doc.activeLayer);
        initialPaintLayer = null;
        if (stillInitial) {
          final target = prepareImageCopyForPainting(widget.doc);
          if (target.notice case final message?) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(message)));
          }
          if (!target.available) {
            active = null;
            return;
          }
        }
      }
      if (widget.doc.tool == DrawingTool.cloneStamp) {
        holdTimer?.cancel();
        if (!widget.doc.cloneStamp.picking && (widget.doc.isLayerLocked(widget.doc.activeLayer) ||
            !widget.doc.activeLayerVisible)) {
          active = null;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Choose an unlocked, visible layer to stamp on.')));
          return;
        }
      }
      final doc = widget.doc;
      void begin(bool Function()? deadline) => doc.start(
        p,
        pressure(e),
        _lastTilt,
        _lastDirection,
        canvasScale: base * zoom,
        desk: _deskStroke,
        deadline: deadline,
      );
      doc.inkViewport = doc.inkMode == InkMode.visible
          ? _visibleDocumentRect().intersect(Offset.zero & doc.documentSize)
          : null;
      _inkTrials?.begin(doc, base * zoom, _shapeSample(p, e),
          doc.inkViewport ?? _visibleDocumentRect().intersect(Offset.zero & doc.documentSize));
      if (doc.tool == DrawingTool.pen && doc.activeBrush?.dynamics != null &&
          (doc.sliceLargeStamps || (doc.activeBrush?.usesStamps == true &&
              doc.diameterAtScale(base * zoom) >= Sketch.guideDiameter)) &&
          !doc.liveRecording && !doc.revealArmed && !doc.aids.hasRuler &&
          doc.activePixelTip == null && !_processing.pending) {
        final first = _shapeSample(p, e);
        _processing.contact(doc, first, begin);
        if (doc.inkMode == InkMode.viewport && doc.wetStroke) {
          _processing.previewViewport(doc, _visibleDocumentRect(),
              base * zoom * View.of(context).devicePixelRatio, first);
        }
      } else {
        begin(null);
      }
      if (widget.edgeAxis != null && doc.wetStroke) {
        final box = context.findRenderObject() as RenderBox;
        _contactViewport = box.localToGlobal(Offset.zero) & box.size;
        _updateStrokeEdge(e.position);
      }
      if (doc.wetStroke &&
          !doc.erasingPhoto &&
          !doc.liveRecording &&
          !doc.aids.hasRuler &&
          !doc.tool.retouches &&
          doc.activePixelTip != PixelTip.line &&
          (doc.activeBrush?.dynamics == null || doc.aids.elasticLine)) {
        shapeHold.begin(
          _shapeSample(p, e),
          e.position,
          base * zoom,
          elastic: doc.aids.elasticLine,
        );
      }
      _inkInput(p, paperChanged: true);
    }
    setState(() {});
  }

  void _startPendingTouch() {
    final touch = _pendingTouch;
    if (touch == null) return;
    _pendingTouch = null;
    if (viewportPending && canvasBounds.contains(touch.point)) {
      if (_bufferPenDown(touch.event)) {
        _startContact(touch.event, touch.point, buffer: true);
      }
    } else {
      _beginPaperContact(touch.event, touch.point);
    }
  }

  void drag(PointerMoveEvent e) {
    if (_shortcutContacts.contains(e.pointer)) return;
    if (_processing.releasing) _processing.noteInteraction();
    if (_pendingTouch?.event.pointer == e.pointer) _startPendingTouch();
    if (_hoverButtonPointer == e.pointer) {
      if (e.buttons & kStylusContact != 0) {
        _hoverButtonPointer = null;
        down(e);
      } else if (!widget.navigationOnly) {
        barrelAction(e);
      }
      return;
    }
    if (TabletButtons.desktop && pen(e) && e.buttons & kStylusContact == 0 && pointers.containsKey(e.pointer)) {
      end(e);
      _hoverButtonPointer = e.pointer;
      return;
    }
    e = _paperEvent(e);
    if (e.pointer == mousePanPointer) {
      _navigate(mousePanPoint, e.localPosition, 1, 0);
      mousePanPoint = e.localPosition;
      return;
    }
    if (!pointers.containsKey(e.pointer)) return;
    if (!widget.navigationOnly && barrelAction(e)) return;
    if (e.kind == PointerDeviceKind.touch) {
      chord.move(e.pointer, e.position);
      if (chord.moved) holdTimer?.cancel();
    }
    final previousPoint = pointers[e.pointer]!;
    if ((navigating || pinchingMove) && pointers.length >= 2) {
      final previous = pointers.values.take(2).toList();
      pointers[e.pointer] = e.position;
      final now = pointers.values.take(2).toList();
      final oldCenter = (previous[0] + previous[1]) / 2;
      final newCenter = (now[0] + now[1]) / 2;
      final oldVector = previous[1] - previous[0], newVector = now[1] - now[0];
      if (pinchingMove) {
        if (oldVector.distance > 1 && newVector.distance > 1) {
          pinchMove(oldCenter - _navigationOrigin, newCenter - _navigationOrigin,
              newVector.distance / oldVector.distance,
              newVector.direction - oldVector.direction);
        }
        return;
      }
      quickFit.update(newVector.distance, e.timeStamp);
      if (oldVector.distance > 1 && newVector.distance > 1) {
        _navigate(
          oldCenter - _navigationOrigin,
          newCenter - _navigationOrigin,
          newVector.distance / oldVector.distance,
          newVector.direction - oldVector.direction,
        );
      }
      return;
    }
    pointers[e.pointer] = e.position;
    if (_layerPickPointer == e.pointer) {
      _layerSample.value = e.localPosition;
      return;
    }
    if (_laserPointer == e.pointer) {
      _laser.move(e.localPosition);
      return;
    }
    if (_hand && !navigating && pointers.length == 1) {
      _navigate(e.localPosition - (e.position - previousPoint), e.localPosition, 1, 0);
      return;
    }
    if (fingerDragShortcut?.pointer == e.pointer) {
      if (fingerDragShortcut?.action == PenShortcut.pick && chord.moved) {
        previewFingerSample(e.localPosition);
      }
      return;
    }
    if (active != e.pointer &&
        !navigating &&
        e.kind == PointerDeviceKind.touch &&
        (widget.navigationOnly || widget.gestures.drag == FingerDrag.navigate) &&
        pointers.length == 1) {
      final delta = e.position - previousPoint;
      setState(() {
        pan += delta;
        // A pinch or mouse pan can continue in the same input packet,
        // before build derives the new origin from the finger pan.
        if (viewportPending) {
          origin += delta;
        }
      });
      return;
    }
    if (widget.vector case final tools?) {
      tools.drag(e.pointer, logical(e.localPosition));
      return;
    }
    final start = _deskDown;
    if (start != null && start.pointer == e.pointer) {
      final at = logical(e.localPosition);
      final started = viewportPending ? start is PointerMoveEvent : _deskStroke.started;
      if (!started &&
          (e.position - start.position).distance <= _DrawingPageState._deskTapSlop &&
          !canvasBounds.contains(at)) return;
      final doc = widget.doc;
      // A desk-only gesture must not insert a video cel, arm a reveal
      // transaction, or prepare a new paint layer above an imported image.
      if (!doc.mediaDrawingActive || doc.revealArmed ||
          (initialPaintLayer != null && doc.layerPhoto(doc.activeLayer) != null)) {
        final from = logical(start.localPosition);
        if (!_deskStroke.crosses(canvasBounds, from, at)) {
          final dt = (e.timeStamp - start.timeStamp).inMicroseconds;
          final angles = penAngles(e);
          final fromTilt = _lastTilt;
          _lastTilt = _contactTilt(angles.tilt);
          // The released contact still owns the raster cursor and desk
          // footprints. Preserve the incoming segment without touching them.
          if (viewportPending) {
            _deskDown = e;
            return;
          }
          doc.previewDeskSegment(_deskStroke, from, at,
            scale: base * zoom,
            speed: dt > 0 ? (at - from).distance * 1000000 / dt : 0,
            fromPressure: pressure(start), pressure: pressure(e),
            fromTilt: fromTilt, tilt: _lastTilt,
            direction: angles.direction - rotation,
          );
          if (doc.activePixelTip != PixelTip.line) _deskDown = e;
          _schedule();
          return;
        }
      }
      _deskDown = null;
      if (viewportPending && !_bufferPenDown(start)) return;
      _startContact(start, logical(start.localPosition), fromDesk: true, buffer: viewportPending);
      if (!doc.wetStroke) {
        _deskStroke.clear();
        _schedule();
      }
    }
    if (active != e.pointer) return;
    _updateStrokeEdge(e.position);
    final angles = penAngles(e);
    widget.diagnostics?.sample(pressure(e), angles.tilt);
    recordTilt(e, angles.tilt);
    final raw = logical(e.localPosition);
    if (_paths.active) {
      if (shapeHold.fitted != null) {
        queueShapeAt(raw);
      } else {
        _paths.update(_paths.drawing ? filter.sample(raw, e.timeStamp, milliseconds: smoothMs) : raw);
        if (shapeHold.tracking) shapeHold.sampleInput(_shapeSample(raw, e), e.position);
      }
      return;
    }
    if (_strokeErase case final erase?) {
      if (erase.extend(raw)) _previewErase(erase);
      return;
    }
    if (moving) {
      dragMove(raw);
      return;
    }
    if (fillingLasso case final stroke?) {
      stroke.extend(raw);
      _schedule();
      return;
    }
    if (pushing) {
      pendingPush = raw;
      pushFrame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
        pushFrame = null;
        if (pushing && pendingPush != null) pushTo(pendingPush!);
        pendingPush = null;
      });
      return;
    }
    if (shadow != null) {
      moveShadow(raw - anchor!);
      return;
    }
    _lastPressure = pressure(e);
    _lastTilt = _contactTilt(angles.tilt);
    _lastDirection = angles.direction - rotation;
    final p = filter.sample(raw, e.timeStamp, milliseconds: smoothMs);
    if (_processing.capturing case final queued?) {
      queued.samples.add(_shapeSample(p, e));
      _processing.noteQueued();
      _inkInput(raw);
      return;
    }
    widget.doc.strokeSpeed = filter.speed;
    if (widget.doc.tool.retouches) {
      queueSmudge(p);
      return;
    }
    if (widget.doc.tool == DrawingTool.select) {
      if (widget.selectionShape == SelectionShape.freehand) {
        if (lasso.isEmpty || (p - lasso.last).distance * base * zoom >= 1)
          lasso.add(p);
      } else if (widget.selectionShape != SelectionShape.polygon && widget.selectionShape != SelectionShape.wand) {
        updateMarquee(p);
      }
      setState(() {});
    } else {
      var paperChanged = true;
      if (shapeHold.fitted != null) {
        queueShapeAt(raw);
      } else {
        final doc = widget.doc;
        if ((doc.tool == DrawingTool.pen || doc.tool == DrawingTool.pencil) &&
            !doc.liveRecording && !doc.revealArmed && !doc.aids.hasRuler &&
            doc.activePixelTip == null && doc.wetStroke) {
          final input = _shapeSample(p, e);
          _inkTrials?.moved(input);
          paperChanged = _processing.add(doc, input);
        } else {
          doc.extend(p, _lastPressure, _lastTilt, _lastDirection);
        }
        if (shapeHold.tracking)
          shapeHold.sampleInput(_shapeSample(raw, e), e.position);
      }
      _inkInput(raw, paperChanged: paperChanged);
    }
  }

  void end(PointerEvent e, {bool cancel = false, bool implicitLift = false}) {
    if (_shortcutContacts.remove(e.pointer)) {
      if (pen(e)) {
        barrel = cancel ? 0 : e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton);
        if (lastPenEvent?.pointer == e.pointer) lastPenEvent = null;
      }
      return;
    }
    // Resolve before starting a deferred contact or handling an empty
    // eraser tap. The ancestor dismisses the popup after this listener.
    if (e is PointerUpEvent && TipTapObserver.dismisses(context, e)) {
      cancel = true;
    }
    if (_pendingTouch?.event.pointer == e.pointer) {
      if (cancel) {
        _pendingTouch = null;
      } else {
        _startPendingTouch();
      }
    }
    if (_hoverButtonPointer == e.pointer) {
      _hoverButtonPointer = null;
      barrel = 0;
      return;
    }
    e = _paperEvent(e);
    if (e.pointer == mousePanPointer) {
      mousePanPointer = null;
      return;
    }
    if (e.pointer == _laserPointer) {
      _laserPointer = null;
      if (cancel) {
        _laser.clear();
      } else {
        _laser.release();
      }
    }
    if (selectionModifiers.remove(e.pointer)) {
      if (selectionEnd case final point?) setState(() => updateMarquee(point));
      return;
    }
    holdTimer?.cancel();
    if (cancel) widget.board?.cancel();
    if (cancel || widget.board?.pulling == true) quickFit.cancel();
    final didFit =
        !cancel &&
        navigating &&
        pointers.length == 2 &&
        touchPointers.length == 2 &&
        touchPointers.contains(e.pointer) &&
        quickFit.finish(e.timeStamp);
    if (didFit) {
      chord.moved = true;
      _quickFitCanvas();
    }
    final shortcut = fingerDragShortcut;
    if (shortcut != null && shortcut.pointer == e.pointer) {
      fingerDragShortcut = null;
      fingerSample.value = null;
      if (!cancel && chord.moved && chord.peak == 1) {
        widget.onShortcut(shortcut.action, logical(e.localPosition));
      }
    }
    final tapCount = e.kind == PointerDeviceKind.touch
        ? chord.up(e.pointer, e.timeStamp, cancelled: cancel)
        : 0;
    if (_layerPickPointer == e.pointer) {
      _clearLayerPick();
      if (!cancel && !navigating && !widget.navigationOnly) {
        widget.onShortcut(PenShortcut.layerPicker, logical(e.localPosition));
      }
    }
    // A finger assigned to navigation or a drag shortcut never starts
    // an erase stroke. A single tap on blank paper can still exit Eraser.
    if (!_pickingLayer && tapCount == 1 && active == null && !widget.navigationOnly &&
        temporaryOriginal == null && widget.doc.tool == DrawingTool.eraser &&
        (widget.gestures.drag == FingerDrag.navigate || shortcut != null)) {
      final p = logical(e.localPosition);
      if (canvasBounds.contains(p) && widget.doc.compositePixel(
            p.dx.floor(), p.dy.floor(), includeBackground: false,
          ) >>> 24 == 0) {
        widget.onEraseEnd();
      }
    }
    if (_deskDown?.pointer == e.pointer) {
      _deskDown = null;
      if (!viewportPending) _deskStroke.clear();
      _schedule();
    }
    widget.vector?.end(e.pointer, logical(e.localPosition), cancel: cancel);
    pointers.remove(e.pointer);
    touchPointers.remove(e.pointer);
    if (pinchingMove && pointers.length == 1) {
      pinchingMove = false;
      if (cancel) {
        abort();
      } else {
        active = pointers.keys.single;
        anchor = logical(pointers.values.single - _navigationOrigin);
        filter.start(anchor!, e.timeStamp);
        moveBase = widget.doc.floatingPose;
      }
      return;
    }
    if (!didFit &&
        !cancel &&
        navigating &&
        pointers.length == 1 &&
        touchPointers.length == 1 &&
        chord.moved &&
        (_hand || widget.gestures.drag == FingerDrag.navigate)) {
      saveOrientation();
      navigating = false;
    }
    if (pen(e)) {
      if (active == null) stylus = false;
      barrel = e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton);
      if (e.pointer == lastPenEvent?.pointer) lastPenEvent = null;
    }
    if (placingPointer == e.pointer) {
      placingPointer = null;
      if (cancel) {
        widget.doc.aids.placing = null;
      } else {
        widget.doc.aids.place(
          logical(e.localPosition),
          widget.doc.documentSize,
        );
      }
      _schedule();
      return;
    }
    if (active == e.pointer) {
      _guideHead = null;
      if (_processing.capturing case final queued?) {
        if (cancel) {
          _processing.following.removeLast().samples.clear();
        } else {
          queued.endpoint = smoothMs > 0 ? _shapeSample(logical(e.localPosition), e) : null;
          queued.lifted = true;
        }
        _finishStrokeEdge();
        active = null;
        stylus = false;
        anchor = null;
        clearShape();
        _schedule();
        setState(() {});
        return;
      }
      _inkTrials?.lift(smoothMs > 0 ? _shapeSample(logical(e.localPosition), e) : null);
      _finishStrokeEdge();
      // Only ordinary, captured stamp gestures may outlive their pointer.
      // Conflicting edits fence the transaction. Buffered pens queue in order.
      final canDefer = !cancel && (e is PointerUpEvent ||
          implicitLift && _buffersInk) &&
          pointers.isEmpty && tapCount < 2 && !navigating &&
          temporaryOriginal == null && shapeHold.fitted == null &&
          widget.doc.tool == DrawingTool.pen &&
          widget.doc.activeBrush?.usesStamps == true &&
          widget.doc.wetStroke && !widget.doc.liveRecording &&
          !widget.doc.revealArmed && !widget.doc.aids.hasRuler;
      if (canDefer && (widget.doc.sliceLargeStamps || _buffersInk) &&
          !_processing.pending && widget.doc.awaitingBearing &&
          (smoothMs == 0 || logical(e.localPosition) == widget.doc.wetEndpoint)) {
        _processing.contact(widget.doc, _shapeSample(widget.doc.wetEndpoint!, e),
            widget.doc.stampTap);
      }
      final queuedEndpoint = canDefer && _buffersInk &&
          widget.doc.activeBrush?.dynamics != null && !_processing.pending && smoothMs > 0;
      if (queuedEndpoint) {
        _processing.add(widget.doc, _shapeSample(logical(e.localPosition), e));
      }
      final deferInk = canDefer && _processing.sliced;
      final handOff = canDefer && _processing.awaitingUpload;
      if (!cancel && !deferInk && !handOff) _processing.finish();
      if (cancel) {
        abort();
      } else {
        bool changed = false, eraseStroke = false;
        if (deferInk) {
          final endpoint = !queuedEndpoint && smoothMs > 0 ? _shapeSample(logical(e.localPosition), e) : null;
          clearShape();
          _processing.release(_committedInk, endpoint: endpoint);
        } else if (_paths.active) {
          final at = logical(e.localPosition);
          if (shapeHold.fitted != null) renderShapeAt(at);
          clearShape();
          try {
            final command = _paths.release(widget.doc, at);
            if (command != null) _publishPath(command, erasing: command is ErasePaths && temporaryOriginal == null);
          } on FormatException catch (e) {
            _pathNotice(e.message);
          }
        } else if (_strokeErase case final erase?) {
          erase.extend(logical(e.localPosition));
          _finishErase(erase, temporaryOriginal == null);
        } else if (fillingLasso case final stroke?) {
          stroke.extend(logical(e.localPosition));
          changed = stroke.finish();
          fillingLasso = null;
        } else if (pushing) {
          clearPushFrame();
          pushTo(logical(e.localPosition));
          changed = widget.doc.finish();
          pushing = false;
        } else if (shadow case final source?) {
          widget.doc.previewShadow(source, logical(e.localPosition) - anchor!);
          shadow = null;
          pendingShadow = null;
          changed = widget.doc.finish();
          if (!changed) widget.onSelection();
        } else if (widget.doc.tool == DrawingTool.select) {
          if (moving) {
            dragMove(logical(e.localPosition));
            if (!moveDragged && pickedUpPreviously) {
              placeMove();
            } else if (!moveDragged && widget.selectionShape == SelectionShape.wand) {
              widget.onWand(anchor ?? logical(e.localPosition));
            }
          } else {
            final point = logical(e.localPosition);
            if (widget.selectionShape == SelectionShape.wand) {
              widget.onWand(point);
            } else if (widget.selectionShape == SelectionShape.polygon) {
              polygonTap(point);
            } else if (widget.selectionShape == SelectionShape.freehand) {
              widget.doc.applySelection(
                PixelSelection.polygon([...lasso, point], canvasBounds),
                widget.selectionOperation,
              );
              lasso.clear();
            } else {
              updateMarquee(point);
              widget.doc.applySelection(marquee, widget.selectionOperation);
            }
            selectionEnd = null;
            selectionModifiers.clear();
            widget.onSelection();
          }
        } else {
          if (shapeHold.fitted != null) {
            renderShapeAt(logical(e.localPosition));
          } else if (widget.doc.tool.retouches) {
            clearSmudgeFrame();
            widget.doc.extend(logical(e.localPosition), _lastPressure, _lastTilt, _lastDirection);
          } else if (smoothMs > 0 || widget.doc.activePixelTip != null) {
            widget.doc.extend(
              logical(e.localPosition),
              _lastPressure,
              _lastTilt,
              _lastDirection,
            );
          }
          clearShape();
          if (widget.doc.erasingPhoto) {
            widget.onPhotoErase(temporaryOriginal == null);
          } else {
            final erasing = temporaryOriginal == null &&
                widget.doc.tool == DrawingTool.eraser && widget.doc.wetStroke;
            changed = widget.doc.finish();
            eraseStroke = erasing;
          }
        }
        // Queued samples and the final stabilized point can still emit
        // off-page dabs during release. Clear them after the stroke finishes.
        if (!deferInk) {
          if (handOff) _processing.finish(keepFrame: changed);
          _inkTrials?.complete(widget.doc, changed);
          _deskStroke.clear();
        }
        active = null;
        stylus = false;
        draft = null;
        moving = false;
        anchor = null;
        if (changed) widget.onChanged();
        if (eraseStroke) widget.onEraseEnd(changed: changed);
        _schedule();
      }
      if (!viewportPending) _notifyDry(true);
      setState(() {});
    }
    if (pointers.isEmpty) {
      if ((navigating || _hand) && fitStart == null) saveOrientation();
      navigating = false;
      quickFit.cancel();
      restoreTool();
      final board = widget.board;
      if (board != null && board.pulling && !cancel) {
        // The parent contact listener must also observe the final pointer up.
        scheduleMicrotask(() {
          if (mounted && pointers.isEmpty && widget.board == board) {
            board.finish(widget.returnToBoard!);
          }
        });
        return;
      }
      if (!widget.navigationOnly && (tapCount == 2 || tapCount == 3))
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
      base = _fitScale(fittedTurns);
      origin = _fitViewport.center + pan - rotate(scaledCenter, rotation);
      final physicalZoom = base * zoom * View.of(ctx).devicePixelRatio;
      final percent = (physicalZoom * 100).round();
      if (_reportedZoom != percent) {
        _reportedZoom = percent;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_reportedZoom == percent) widget.zoomPercent.value = percent;
        });
      }
      if (widget.replay case final frame? when frame.value != null) {
        return RepaintBoundary(
          key: const ValueKey('drawing-surface'),
          child: Semantics(
            image: true,
            label: 'Drawing progress replay',
            child: CustomPaint(
              size: area,
              painter: _ReplayPainter(frame, widget.doc.documentSize, origin, base * zoom, rotation),
            ),
          ),
        );
      }
      if (_clipEditor case final editor?) {
        return editor((
          origin: origin,
          paper: Size(widget.doc.width * base * zoom, widget.doc.height * base * zoom),
          rotation: rotation, navigate: _navigate, finishNavigation: saveOrientation,
          interrupt: _interruptFit, fit: _quickFitCanvas,
        ), finishClipPlacement);
      }
      if (widget.replacement case final replacement?) {
        return Listener(
          key: const ValueKey('drawing-surface'),
          onPointerSignal: _scrollCamera,
          onPointerPanZoomStart: _trackpadStart,
          onPointerPanZoomUpdate: _trackpadUpdate,
          onPointerPanZoomEnd: _trackpadEnd,
          child: replacement((
            origin: origin, rotation: rotation, scale: base * zoom,
            logical: logical, navigate: _navigate, finish: saveOrientation,
            interrupt: _interruptFit, fit: () => fit(),
          )),
        );
      }
      final texture = widget.clipPlayback.active;
      final doc = widget.doc;
      final texturePose = widget.clipPlayback.activePose;
      final nativeVideo = texture != null && texturePose != null;
      final recording = doc.guides.recording;
      void guide(PointerEvent e, {bool start = false, bool end = false}) {
        final point = logical(e.localPosition);
        if (start && !canvasBounds.contains(point)) return;
        if (doc.guides.gesture case final take?) {
          final angles = penAngles(e);
          take.contact(e.pointer, point,
            e.timeStamp == Duration.zero ? doc.guides.elapsed : e.timeStamp.inMicroseconds,
            start: start, end: end, scale: base * zoom, pressure: pressure(e),
            tilt: angles.tilt, direction: angles.direction - rotation);
          return;
        }
        doc.guides.contact(e.pointer, point, start: start, end: end);
      }
      return Listener(
        key: const ValueKey('drawing-surface'),
        behavior: HitTestBehavior.opaque,
        onPointerHover: widget.transform == null ? _hoverStylus : null,
        onPointerDown: recording ? (e) => guide(e, start: true) : widget.transform == null ? down : (e) =>
            widget.transform!.down(e.pointer, logical(e.localPosition), base * zoom),
        onPointerMove: recording ? (e) => guide(e) : widget.transform == null ? drag : (e) =>
            widget.transform!.move(e.pointer, logical(e.localPosition)),
        onPointerCancel: recording ? (e) => guide(e, end: true) : widget.transform == null ? (e) => end(e, cancel: true) :
            (e) => widget.transform!.end(e.pointer, cancel: true),
        onPointerUp: recording ? (e) => guide(e, end: true) : widget.transform == null ? end : (e) => widget.transform!.end(e.pointer),
        onPointerSignal: _scrollCamera,
        onPointerPanZoomStart: _trackpadStart,
        onPointerPanZoomUpdate: _trackpadUpdate,
        onPointerPanZoomEnd: _trackpadEnd,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (nativeVideo)
              Positioned(
                left: origin.dx,
                top: origin.dy,
                width: doc.width * base * zoom,
                height: doc.height * base * zoom,
                child: Transform.rotate(
                  alignment: Alignment.topLeft,
                  angle: rotation,
                  child: ColoredBox(
                    color: Color(doc.effectiveBackground),
                    child: ClipTexture(player: texture, pose: texturePose),
                  ),
                ),
              ),
            RepaintBoundary(
              child: CustomPaint(
                size: area,
                painter: widget.vector?.painter(origin, base * zoom, rotation) ?? _CanvasPainter(
                  widget.doc,
                  _deskStroke,
                  _processing,
                  mediaImage,
                  nativeVideo,
                  () => motionOverlay,
                  filterOverlay,
                  imageFor,
                  _opacityTexturesFor,
                  (canvas) => _blendPreview?.paint(canvas) ?? false,
                  _paintSharpSvg,
                  (index) => rawVersions[index]?.$1,
                  _beginTilePaint,
                  _endTilePaint,
                  doc.guides.gesture?.mode == GestureMode.ink
                      ? Listenable.merge([repaint, doc.guides])
                      : repaint,
                  fillFeedback,
                  origin,
                  base * zoom,
                  View.of(context).devicePixelRatio,
                  rotation,
                  widget.transform == null && _movePreview == null && doc.guides.subject == null ? selectionOutline : null,
                  List.of(polygonCorners),
                  widget.diagnostics,
                ),
              ),
            ),
            if (doc.vectorSource(doc.activeLayer) case final source? when widget.replay == null && !widget.navigationOnly)
              IgnorePointer(child: RepaintBoundary(child: CustomPaint(
                key: const ValueKey('svg-input'),
                size: area,
                painter: PathInputPainter(_paths, source, origin, base * zoom, rotation, widget.pathDetail == PathDetail.nodes),
              ))),
            if (widget.vector == null)
              IgnorePointer(child: RepaintBoundary(child: CustomPaint(
                key: const ValueKey('pending-ink-guide'),
                size: area,
                painter: _PendingInkPainter(
                  this, _guidePaint, origin, rotation, base * zoom,
                ),
              ))),
            if (widget.glyphGuide case final glyph?)
              IgnorePointer(child: CustomPaint(
                painter: _GlyphGuide(glyph, origin, rotation, base * zoom),
              )),
            if (_gapOpening case final opening?) _gapMarker(opening),
            if (recording || doc.guides.takes.isNotEmpty || doc.guides.subject != null)
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _GuidePainter(doc, origin, rotation, base * zoom),
                  ),
                ),
              ),
            if (widget.transform ?? _movePreview case final tool?)
              RepaintBoundary(
                child: CustomPaint(
                  painter: SelectionTransformPainter(tool, origin, rotation, base * zoom),
                ),
              ),
            if (doc.tool == DrawingTool.cloneStamp && widget.vector == null && !_pickingLayer)
              IgnorePointer(child: RepaintBoundary(child: CustomPaint(
                painter: CloneCursor(doc, origin, rotation, base * zoom, hoverPoint),
              )))
            else if (_showBrushHover)
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: StylusHoverPainter(
                      hoverPoint, origin, rotation, base * zoom, doc.documentSize,
                      doc.diameterAtScale(base * zoom), View.of(context).devicePixelRatio,
                    ),
                  ),
                ),
              ),
            if (_pointing)
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(painter: LaserPainter(_laser)),
                ),
              ),
            ValueListenableBuilder<Offset?>(
              valueListenable: _layerSample,
              builder: (_, position, _) {
                if (position == null) return const SizedBox.shrink();
                final point = logical(position);
                if (!canvasBounds.contains(point)) return const SizedBox.shrink();
                return ColorPickLoupe.layer(
                  area: area, at: position, point: point, rotation: rotation,
                  sample: doc.layerPickerPixel,
                );
              },
            ),
            ValueListenableBuilder<({Offset at, int color})?>(
              valueListenable: fingerSample,
              builder: (context, sample, _) {
                if (sample == null) return const SizedBox.shrink();
                return ColorPickLoupe(
                  area: area, at: sample.at, color: Color(sample.color),
                );
              },
            ),
            ListenableBuilder(
              listenable: Listenable.merge([widget.tipValue, widget.tipName]),
              builder: (_, _) {
                final name = widget.tipName.value;
                if ((widget.tipValue.value == null && name == null) ||
                    active != null || widget.vector != null ||
                    _pickingLayer || _layerPickPointer != null) {
                  return const SizedBox.shrink();
                }
                // A hovering pen already shows the footprint at its pointer.
                return ValueListenableBuilder<Offset?>(
                  valueListenable: hoverPoint,
                  builder: (_, hover, _) => hover != null
                      ? const SizedBox.shrink()
                      : TipAdjustmentPreview(
                          key: ValueKey((name, doc.activeBrush?.id, doc.activePixelTip)),
                          doc: doc,
                          center: logical(area.center(Offset.zero)),
                          canvasScale: base * zoom,
                          viewport: area,
                          angle: rotation,
                        ),
                );
              },
            ),
          ],
        ),
      );
    },
  );
}

// These guides are editor-only. The glyph mask samples document ink.
class _GlyphGuide extends CustomPainter {
  const _GlyphGuide(this.glyph, this.origin, this.angle, this.scale);
  final String glyph;
  final Offset origin;
  final double angle, scale;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(angle);
    canvas.scale(scale);
    canvas.clipRect(const Rect.fromLTWH(0, 0, 240, 240));
    for (final y in [32.0, 80.0, 192.0]) {
      canvas.drawLine(Offset(0, y), Offset(240, y), Paint()
        ..color = y == 192 ? const Color(0x99ed6a5a) : const Color(0x557183ad)
        ..strokeWidth = 1 / scale);
    }
    final text = TextPainter(
      text: TextSpan(text: glyph, style: const TextStyle(
        color: Color(0x237183ad), fontSize: 210, fontFamily: 'Nunito')),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(120 - text.width / 2,
        192 - text.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    text.dispose();
    canvas.restore();
  }
  @override
  bool shouldRepaint(_GlyphGuide old) => glyph != old.glyph ||
      origin != old.origin || angle != old.angle || scale != old.scale;
}

class _GuidePainter extends CustomPainter {
  _GuidePainter(this.doc, this.origin, this.rotation, this.scale)
      : super(repaint: doc.guides);
  final Sketch doc;
  final Offset origin;
  final double rotation, scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(rotation);
    canvas.scale(scale);
    canvas.clipRect(Offset.zero & doc.documentSize);
    doc.guides.paint(canvas, doc.guideTime, scale);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GuidePainter oldDelegate) => true;
}

class _PendingInkPainter extends CustomPainter {
  _PendingInkPainter(this.paper, Listenable updates, this.origin, this.rotation, this.scale)
      : super(repaint: updates);

  final _PaperState paper;
  final Offset origin;
  final double rotation, scale;

  @override
  void paint(Canvas canvas, Size size) {
    final processing = paper._processing;
    final trace = paper.widget.diagnostics?.phases;
    if (!processing.pending && processing.following.isEmpty) {
      trace?.trailClear();
      return;
    }
    _applyPaperCamera(canvas, size, origin, rotation, scale);
    final drawn = processing.paintGuide(canvas, paper.widget.doc, scale, paper._guideHead);
    canvas.restore();
    if (drawn) {
      trace?.trailPaint();
    } else {
      trace?.trailClear();
    }
  }

  @override
  bool shouldRepaint(_PendingInkPainter old) => old.paper != paper ||
      old.origin != origin || old.scale != scale || old.rotation != rotation;
}

void _applyPaperCamera(Canvas canvas, Size size, Offset origin, double rotation, double scale) {
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  canvas.translate(origin.dx, origin.dy);
  canvas.rotate(rotation);
  canvas.scale(scale);
}

// The editor owns the camera. Playback invalidates only this paint layer.
class _ReplayPainter extends CustomPainter {
  _ReplayPainter(this.frame, this.paperSize, this.origin, this.scale, this.rotation)
      : super(repaint: frame);

  final ValueNotifier<ui.Image?> frame;
  final Size paperSize;
  final Offset origin;
  final double scale, rotation;

  @override
  void paint(Canvas canvas, Size size) {
    _applyPaperCamera(canvas, size, origin, rotation, scale);
    final paper = Offset.zero & paperSize;
    canvas.clipRect(paper);
    drawChecks(canvas, paper, scale: 1 / scale);
    if (frame.value case final image?) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        paper,
        Paint()..filterQuality = image.width < 256 ? FilterQuality.none : FilterQuality.low,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ReplayPainter old) => old.frame != frame || old.paperSize != paperSize ||
      old.origin != origin || old.scale != scale || old.rotation != rotation;
}

class _CanvasPainter extends CustomPainter {
  final DeskStroke deskStroke;
  final ProcessingTrail processing;
  _CanvasPainter(
    this.doc,
    this.deskStroke,
    this.processing,
    this.mediaImage,
    this.nativeVideo,
    this.motionOverlay,
    this.filterOverlay,
    this.imageFor,
    this.opacityTexturesFor,
    this.paintBlendPreview,
    this.paintSharpSvg,
    this.rawImageLayer,
    this.beginTilePaint,
    this.endTilePaint,
    Listenable repaint,
    this.fillFeedback,
    this.origin,
    this.scale,
    this.devicePixelRatio,
    this.rotation,
    this.selection,
    this.polygonCorners,
    this.diagnostics,
  ) : super(repaint: repaint);
  final ui.Image? mediaImage;
  final bool nativeVideo;
  final ({PhotoLayer pose, ui.Picture image, double opacity, ui.Picture? foreground})? Function() motionOverlay;
  final ({ui.Image image, double opacity})? filterOverlay;
  final FillFeedback fillFeedback;
  final Sketch doc;
  final ui.Image? Function(int, int, bool, int?) imageFor;
  final (ui.Image, ui.Image)? Function(int, int) opacityTexturesFor;
  final bool Function(Canvas) paintBlendPreview;
  final bool Function(Canvas, double) paintSharpSvg;
  final int? Function(int) rawImageLayer;
  final VoidCallback beginTilePaint;
  final void Function(Canvas, bool) endTilePaint;
  final Offset origin;
  final double scale, devicePixelRatio, rotation;
  final Path? selection;
  final List<Offset> polygonCorners;
  final CanvasMeasurements? diagnostics;
  @override
  void paint(Canvas canvas, Size size) {
    final trace = diagnostics?.phases;
    if (trace == null) return _paintPaper(canvas, size);
    final start = trace.begin('paperPaint');
    try {
      _paintPaper(canvas, size);
    } finally {
      trace.end('paperPaint', start);
    }
  }

  void _paintPaper(Canvas canvas, Size size) {
    if (diagnostics case final measurements?) measurements.paints++;
    _applyPaperCamera(canvas, size, origin, rotation, scale);
    final paper = Offset.zero & doc.documentSize;
    canvas.save();
    canvas.clipRect(paper);
    if (!nativeVideo)
      paintPaper(canvas, paper, doc.displaySurface, Color(doc.displayBackground));
    final video = mediaImage;
    if (video != null && !nativeVideo)
      canvas.drawImageRect(
        video,
        Rect.fromLTWH(0, 0, video.width.toDouble(), video.height.toDouble()),
        paper,
        Paint()..filterQuality = FilterQuality.low,
      );
    final step = overviewStep(scale * devicePixelRatio, Sketch.tileSize);
    final ink = Paint()
      ..isAntiAlias = false
      ..filterQuality = step > 1 ? FilterQuality.low : FilterQuality.none;
    var sharpSvg = false;
    void paintTile(ui.Image image, Offset offset) {
      // The picker, fill/undo animations and progress recorder still borrow
      // the ordinary tile cache. Keep it current, but never draw both copies.
      if (sharpSvg) return;
      final src = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final tileEdge = Sketch.tileSize.toDouble();
      canvas.drawImageRect(image, src, offset & Size(tileEdge, tileEdge), ink);
    }

    final includeBackground = doc.displayNeedsBackgroundInTiles;
    final isolated = doc.isolatedPaint;
    final rawTint = Colors.white.withValues(alpha: isolated?.opacity ?? 1);
    if (includeBackground) ink.blendMode = BlendMode.src;
    void drawTiles() {
      final visible = canvas.getLocalClipBounds().intersect(paper);
      if (visible.isEmpty) return;
      final firstX = (visible.left / Sketch.tileSize).floor();
      final firstY = (visible.top / Sketch.tileSize).floor();
      final lastX = (visible.right / Sketch.tileSize).ceil();
      final lastY = (visible.bottom / Sketch.tileSize).ceil();
      final undo = fillFeedback.undoClip(paper);
      final circle = fillFeedback.revealedCircle;
      final center = circle?.center ?? Offset.zero;
      final margin = 1 / (scale * devicePixelRatio);
      final radius = (circle?.width ?? 0) / 2;
      final inner = math.max(0.0, radius - margin), outer = radius + margin;
      final innerSquared = inner * inner, outerSquared = outer * outer;
      final inside = circle == null ? undo?.restored : (Path()..addOval(circle));
      final outside = circle == null
          ? undo?.oldInk
          : (Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(paper)
              ..addOval(circle));
      for (var y = firstY; y < lastY; y++) {
        final row = doc.touchedColumns(y);
        final end = math.min(lastX, row.end);
        for (var x = math.max(firstX, row.first); x < end; x++) {
          final index = y * doc.columns + x;
          // A zero revision means this tile has never contributed to a
          // displayed layer in this document generation. The paper and video
          // backdrop are already painted, including during quick-fit.
          final revision = doc.revisions[index];
          if (revision == 0) continue;
          final rawLayer = isolated != null && doc.isIsolatedPaintTile(index, isolated.index)
              ? isolated.index : null;
          final offset = Offset(
            (x * Sketch.tileSize).toDouble(),
            (y * Sketch.tileSize).toDouble(),
          );
          if (inside == null && rawLayer == null && isolated != null) {
            final endpoints = opacityTexturesFor(index, step);
            if (endpoints != null) {
              ink.color = Colors.white;
              paintTile(endpoints.$1, offset);
              ink.color = rawTint;
              paintTile(endpoints.$2, offset);
              continue;
            }
          }
          final image = imageFor(index, step, includeBackground, rawLayer);
          // On Skia a previous texture can remain visible during its asynchronous
          // replacement. Apply opacity only to images that actually hold raw ink.
          final previousLayer = rawImageLayer(index);
          ink.color = previousLayer == null ? Colors.white
              : previousLayer == isolated?.index ? rawTint
              : previousLayer < doc.layerCount ? Colors.white.withValues(alpha: doc.effectiveLayerOpacity(previousLayer))
              : Colors.white;
          final revealing =
              inside != null && outside != null && fillFeedback.affects(index, revision);
          if (image == null && !revealing) continue;
          if (revealing) {
            // Only tiles crossing the moving circle need a path clip. Keep a
            // device-pixel margin so the antialiased rim is always clipped.
            const halfTile = Sketch.tileSize / 2;
            final dx = (offset.dx + halfTile - center.dx).abs();
            final dy = (offset.dy + halfTile - center.dy).abs();
            final nearX = math.max(0.0, dx - halfTile);
            final nearY = math.max(0.0, dy - halfTile);
            final farX = dx + halfTile, farY = dy + halfTile;
            final fullyInside = farX * farX + farY * farY < innerSquared;
            final fullyOutside = undo == null && nearX * nearX + nearY * nearY > outerSquared;
            final old = fillFeedback.beforeTile(index);
            if (!fullyInside && old != null) {
              if (!fullyOutside) {
                canvas.save();
                canvas.clipPath(outside);
              }
              final currentColor = ink.color;
              ink.color = Colors.white.withValues(alpha: old.opacity);
              paintTile(old.image, offset);
              ink.color = currentColor;
              if (!fullyOutside) canvas.restore();
            }
            if (!fullyOutside && image != null) {
              if (!fullyInside) {
                canvas.save();
                canvas.clipPath(inside);
              }
              paintTile(image, offset);
              if (!fullyInside) canvas.restore();
            }
          } else if (image != null) {
            paintTile(image, offset);
          }
        }
      }
    }

    beginTilePaint();
    if (!paintBlendPreview(canvas)) {
      sharpSvg = paintSharpSvg(canvas, scale * devicePixelRatio);
      drawTiles();
    }
    endTilePaint(canvas, sharpSvg);
    if (!nativeVideo && doc.displayBackground >>> 24 < 255) {
      drawChecks(canvas, paper, scale: 1 / scale, mode: BlendMode.dstOver);
    }
    if (filterOverlay case final draft?) {
      final image = draft.image;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        paper,
        Paint()
          ..filterQuality = FilterQuality.low
          ..color = Colors.white.withValues(alpha: draft.opacity),
      );
    }
    final motion = motionOverlay();
    if (motion != null) {
      final photo = motion.pose;
      // A mesh already contains its source mask. Flat masked pictures still
      // need an isolated destination so their eraser preserves the artwork below.
      final isolate = motion.opacity != 1 || (photo.warp == null && (photo.masks.isNotEmpty || photo.retouch.isNotEmpty));
      if (isolate) {
        canvas.saveLayer(
          photo.documentBounds.inflate(1 / (scale * devicePixelRatio)).intersect(paper),
          Paint()..color = Colors.white.withValues(alpha: motion.opacity),
        );
      }
      photo.drawArtwork(canvas, motion.image);
      if (isolate) canvas.restore();
      if (motion.foreground case final front?) canvas.drawPicture(front);
    }
    processing.paint(canvas, scale, includeGuide: false);
    processing.paintFollowing(canvas, doc, scale);
    fillFeedback.drawPreparation(canvas, scale);
    final path = selection;
    if (path != null) {
      final outline = path;
      canvas.drawPath(outline, Paint()..color = AppAccents.selectionFill);
      canvas.drawPath(
        outline,
        Paint()
          ..color = AppAccents.selectionEdge
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / scale,
      );
    }
    for (var i = 0; i < polygonCorners.length; i++) {
      canvas.drawCircle(
        polygonCorners[i],
        (i == 0 ? 5 : 3) / scale,
        Paint()..color = AppAccents.selectionEdge,
      );
    }
    canvas.restore();
    // The desk guide belongs to the physical contact, not to delayed
    // raster work. Never leave full-size footprints outside the artwork.
    if ((doc.inkMode != InkMode.viewport && !processing.buffersGuide) ||
        (!processing.releasing && !processing.pending && doc.region == null)) {
      deskStroke.paint(canvas, paper, Color(doc.color), doc.tipOpacity);
    }
    doc.aids.drawGuides(canvas, paper.size, scale);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CanvasPainter old) => true;
}
