part of 'document_settings.dart';

/// Place the panel next to its toolbar button.
/// The transparent barrier lets artists compare their layers against the paper.
Future<void> showLayersPanel(
  BuildContext context,
  Sketch doc,
  VoidCallback onChanged, {
  BuildContext? anchor,
  ArtistColors? colors,
  WidgetBuilder? navigationSurface,
  Rect Function()? visibleDocumentRect,
  LayerThumbnailCache? thumbnails,
  VoidCallback? onPreview,
  BlendVisibility? onBlending,
  Future<void> Function(String layerId)? onCanvasTransform,
  Future<void> Function(String layerId)? onCanvasFilter,
  Future<void> Function(int)? onEditText,
  Future<void> Function()? onImportSvg,
  ValueChanged<int>? onTransformSvg,
  ValueChanged<int>? onEditSvg,
  ValueChanged<int>? onExportSvg,
  VoidCallback? onMediaTrack,
  ValueChanged<String>? onMediaClip,
  ValueChanged<String>? onMediaTransform,
}) {
  final scope = anchor?.getInheritedWidgetOfExactType<CanvasPanelScope>();
  Widget scoped(Widget child) => scope == null
      ? child
      : CanvasPanelScope(
          navigation: scope.navigation,
          panelSpace: scope.panelSpace,
          child: child,
        );
  final besideWheel = ValueNotifier(false);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: const Duration(milliseconds: 130),
    pageBuilder: (context, _, _) {
      final route = ModalRoute.of(context)!;
      final window = MediaQuery.sizeOf(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          if (navigationSurface != null) navigationSurface(context),
          ValueListenableBuilder<bool>(
            valueListenable: besideWheel,
            builder: (context, reserve, child) => EditorPanel(
              anchor: anchor,
              reserveBottomRight: reserve ? BlendButton.dockSize(context) : null,
              size: Size(
                (window.width * (window.width < 600 ? .90 : .78)).clamp(
                  276.0,
                  374.0,
                ),
                math.min(780, window.height * .90),
              ),
              child: child!,
            ),
            child: _PaperHost(anchor:anchor,colors:colors,child:scoped(
              LayoutBuilder(
                builder: (_, bounds) => _LayerControls(
                  doc: doc,
                  thumbnails: thumbnails,
                  onPreview: onPreview,
                  onBlending: (session, adjusting) {
                    // A tap outside pops Layers before preview cleanup.
                    // Keep its current bounds throughout the outgoing fade.
                    if (!adjusting && route.isActive) {
                      besideWheel.value = session != null;
                    }
                    onBlending?.call(session, adjusting);
                  },
                  onCanvasTransform: onCanvasTransform,
                  onCanvasFilter: onCanvasFilter,
                  onEditText: onEditText,
                  onImportSvg: onImportSvg,
                  onTransformSvg: onTransformSvg,
                  onEditSvg: onEditSvg,
                  onExportSvg: onExportSvg,
                  onMediaTrack: onMediaTrack,
                  onMediaClip: onMediaClip,
                  onMediaTransform: onMediaTransform,
                  onChanged: onChanged,
                  visibleDocumentRect: visibleDocumentRect,
                  floating: true,
                  height: bounds.maxHeight,
                ),
              ),
            )),
          ),
        ],
      );
    },
  ).whenComplete(besideWheel.dispose);
}

/// Keep the track and adjacent controls fixed as the percentage changes.
class _OpacityLabel extends StatelessWidget {
  const _OpacityLabel(this.value, this.style, {this.prefix = ''});
  final double value;
  final TextStyle style;
  final String prefix;

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: 1,
    alignment: AlignmentDirectional.centerStart,
    children: [
      Text('${prefix}100%', style: style),
      Text('$prefix${(value * 100).round()}%', style: style),
    ],
  );
}

// Reveal the canvas while keeping the held control in its original position.
class _ControlClip extends CustomClipper<RRect> {
  _ControlClip(this.track) : super(reclip: track);

  final ValueNotifier<Rect?> track;

  @override
  RRect getClip(Size size) => track.value == null
      ? RRect.fromRectAndRadius(Offset.zero & size, Radius.zero)
      : RRect.fromRectAndRadius(track.value!, const Radius.circular(15));

  @override
  bool shouldReclip(_ControlClip oldClipper) => track != oldClipper.track;
}

class _LayerControls extends StatefulWidget {
  const _LayerControls({
    required this.doc,
    required this.onChanged,
    this.thumbnails,
    this.onPreview,
    this.onBlending,
    this.onImporting,
    this.onCanvasTransform,
    this.onCanvasFilter,
    this.onEditText,
    this.onImportSvg,
    this.onTransformSvg,
    this.onEditSvg,
    this.onExportSvg,
    this.onMediaTrack,
    this.onMediaClip,
    this.onMediaTransform,
    this.visibleDocumentRect,
    this.floating = false,
    this.height = double.infinity,
  });
  final Sketch doc;
  final VoidCallback onChanged;
  final LayerThumbnailCache? thumbnails;
  final VoidCallback? onPreview;
  final BlendVisibility? onBlending;
  final ValueChanged<bool>? onImporting;
  final Future<void> Function(String layerId)? onCanvasTransform,
      onCanvasFilter;
  final Future<void> Function(int)? onEditText;
  final Future<void> Function()? onImportSvg;
  final ValueChanged<int>? onTransformSvg, onEditSvg, onExportSvg;
  final VoidCallback? onMediaTrack;
  final ValueChanged<String>? onMediaClip, onMediaTransform;
  final Rect Function()? visibleDocumentRect;
  final bool floating;
  final double height;

  @override
  State<_LayerControls> createState() => _LayerControlsState();
}

class _LayerControlsState extends State<_LayerControls>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const accent = AppAccents.layerActive;
  static const dropColor = AppAccents.moveBlue;
  double rowHeight = 58;
  bool get phone =>
      widget.floating && MediaQuery.sizeOf(context).shortestSide < 600;
  static const groupHeadingHeight = 44.0;
  Sketch get doc => widget.doc;
  static final _autoName = RegExp(r'^Layer [0-9]+$');
  String _rowName(int i) => _autoName.hasMatch(doc.layerName(i))
      ? 'Layer ${i + 1}'
      : doc.layerName(i);
  String _dragName(int i) => _autoName.hasMatch(doc.layerName(i))
      ? 'Layer ${layerNumber(i + 1)}'
      : doc.layerName(i);
  LayerThumbnailCache? _localThumbnails;
  LayerThumbnailCache get thumbnails =>
      widget.thumbnails ?? (_localThumbnails ??= LayerThumbnailCache());
  late final scroll = ScrollController(
    initialScrollOffset: _layerTop(doc.activeLayer),
  );
  final _rowKeys = <String, GlobalKey>{},
      _headingKeys = <String, GlobalKey>{},
      _thumbnailKeys = <String, GlobalKey>{};
  ScrollableState? _dragScroll;
  EdgeDraggingAutoScroller? _mediaScroll;
  late final Ticker _dragTicker;
  Duration _lastDragTick = Duration.zero;
  OverlayEntry? _dragOverlay;
  String? _dragging;
  int? _dragPointer;
  final _otherDragContacts = <int>{};
  bool _dragMoved = false;
  final _dropPreviewFrame = _LayerPreviewFrame();
  (String, bool, bool, bool)? _proposedDrop;
  bool _wholeGroup = false;
  Set<String> _movingIds = {}, _movingFolders = {};
  final _collapsed = <String>{};
  Offset _dragPoint = Offset.zero, _dragStart = Offset.zero;
  final draftOpacity = ValueNotifier<double?>(null);
  final blendDraft = ValueNotifier<LayerBlendMode?>(null);
  final _opacityFrame = _LayerPreviewFrame();
  final _focusedControl = ValueNotifier<Rect?>(null);
  String? opacityLayer;
  String? expandedLayer, expandedGroup, editableName;
  bool importing = false;
  String? importError;

  @override
  void initState() {
    super.initState();
    _dragTicker = createTicker(_scrollDrag);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scaler = MediaQuery.textScalerOf(context);
    rowHeight = math.max(
      phone ? 70 : 62,
      (scaler.scale(phone ? 18 : 16) + scaler.scale(12)) * 1.5 + 10,
    );
  }

  @override
  void didHaveMemoryPressure() {
    setState(doc.reportMemoryPressure);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clearDrag();
    _stopMediaScroll();
    _dragTicker.dispose();
    clearOpacity();
    doc.releaseOpacityPreviewCache();
    draftOpacity.dispose();
    blendDraft.dispose();
    _focusedControl.dispose();
    _localThumbnails?.dispose();
    scroll.dispose();
    super.dispose();
  }

  bool _startsGroup(int i) {
    final group = doc.layerGroup(i);
    return group != null &&
        (i + 1 == doc.layerCount || doc.layerGroup(i + 1) != group);
  }

  void _stopMediaScroll() {
    _mediaScroll?.stopAutoScroll();
    _mediaScroll = null;
  }

  double _layerTop(int index) {
    var top = 0.0;
    for (var i = doc.layerCount - 1; i > index; i--) {
      if (!_collapsed.contains(doc.layerGroup(i))) top += rowHeight;
      if (_startsGroup(i)) top += groupHeadingHeight;
    }
    return top;
  }

  Rect? _bounds(BuildContext? context) {
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  List<LayerDropRow> _dropRows() => [
    for (var i = doc.layerCount - 1; i >= 0; i--)
      (
        id: doc.layerId(i),
        group: doc.layerGroup(i),
        bounds: _bounds(_rowKeys[doc.layerId(i)]?.currentContext),
        heading: _bounds(_headingKeys[doc.layerId(i)]?.currentContext),
        thumbnail: _bounds(_thumbnailKeys[doc.layerId(i)]?.currentContext),
      ),
  ];

  int _findLayer(String id) =>
      List.generate(doc.layerCount, doc.layerId).indexOf(id);

  Rect? _dragViewport() => _bounds(_dragScroll?.context);

  void _startDrag(
    String id,
    ScrollableState scrollable,
    PointerDownEvent down, {
    bool wholeGroup = false,
  }) {
    if (_dragPointer != null) return;
    _wholeGroup = wholeGroup;
    final drag = doc.layerDragSet(_findLayer(id), wholeGroup: wholeGroup);
    _movingIds = drag.ids;
    _movingFolders = drag.folders;
    setState(() => _dragging = id);
    _dragPoint = _dragStart = down.position;
    _dragMoved = false;
    _dragScroll = scrollable;
    _dragPointer = down.pointer;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_dragEvent);
    final overlay = Overlay.of(context);
    final entry = OverlayEntry(builder: (_) => _dragFeedback(overlay));
    _dragOverlay = entry;
    overlay.insert(entry);
    _moveDrag(down.position);
  }

  // The held row can scroll out of the list and be disposed before release.
  void _dragEvent(PointerEvent event) {
    if (event.pointer != _dragPointer) {
      if (event is PointerDownEvent) {
        _otherDragContacts.add(event.pointer);
        _dropPreviewFrame.schedule(_previewDrag);
      }
      if (event is PointerUpEvent || event is PointerCancelEvent) {
        _otherDragContacts.remove(event.pointer);
      }
      return;
    }
    if (event is PointerMoveEvent) {
      _dragMoved |= (event.position - _dragStart).distance > 4;
      _moveDrag(event.position);
    } else if (event is PointerUpEvent) {
      if (_otherDragContacts.isNotEmpty) {
        _clearDrag();
      } else if (_dragMoved) {
        _finishDrag(event.position);
      } else {
        final layer = _findLayer(_dragging!);
        _clearDrag();
        if (layer >= 0) {
          if (_wholeGroup) {
            update(doc.selectLayerGroup(layer));
          } else {
            _showActions(layer);
          }
        }
      }
      if (mounted) setState(() {});
    } else if (event is PointerCancelEvent) {
      _clearDrag();
      if (mounted) setState(() {});
    }
  }

  void _moveDrag(Offset point) {
    _dragPoint = point;
    if (_dragMoved) _dropPreviewFrame.schedule(_previewDrag);
    _dragOverlay?.markNeedsBuild();
    if (_dragSpeed() == 0) {
      _dragTicker.stop();
    } else if (!_dragTicker.isActive) {
      _lastDragTick = Duration.zero;
      _dragTicker.start();
    }
  }

  double _dragSpeed() {
    final viewport = _dragViewport();
    // A held row can travel beyond the top or bottom while scrolling.
    // Leaving the list sideways stops scrolling; dropping still requires
    // a point inside the list.
    if (viewport == null ||
        viewport.isEmpty ||
        _dragPoint.dx < viewport.left ||
        _dragPoint.dx >= viewport.right)
      return 0;
    final edge = math.min(40.0, viewport.height / 2);
    final fromTop = _dragPoint.dy - viewport.top;
    final fromBottom = viewport.bottom - _dragPoint.dy;
    if (fromTop < edge) return -750 * (1 - fromTop / edge).clamp(0, 1);
    if (fromBottom < edge) return 750 * (1 - fromBottom / edge).clamp(0, 1);
    return 0;
  }

  void _scrollDrag(Duration elapsed) {
    final position = _dragScroll?.position;
    final speed = _dragSpeed();
    final seconds = (elapsed - _lastDragTick).inMicroseconds / 1000000;
    _lastDragTick = elapsed;
    if (position == null || speed == 0) {
      _dragTicker.stop();
    } else if (seconds > 0) {
      final next = (position.pixels + speed * seconds.clamp(0, .05)).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (next != position.pixels) {
        position.jumpTo(next);
        _dropPreviewFrame.schedule(_previewDrag);
        _dragOverlay?.markNeedsBuild();
      } else {
        _dragTicker.stop();
      }
    }
  }

  LayerDropTarget? _dragTarget(Offset point) {
    final id = _dragging, viewport = _dragViewport();
    if (id == null || viewport == null || _otherDragContacts.isNotEmpty)
      return null;
    return locateLayerDrop(
      _dropRows(),
      id,
      point,
      viewport,
      wholeGroup: _movingFolders.isNotEmpty,
      moving: _movingIds,
    );
  }

  void _previewDrag() {
    final id = _dragging;
    final target = _dragTarget(_dragPoint);
    final next = target == null
        ? null
        : (target.id, target.above, target.lineY == null, target.inside);
    if (_proposedDrop == next) return;
    _proposedDrop = next;
    final changed = next == null
        ? doc.clearLayerDropPreview()
        : doc.previewLayerDrop(
            _findLayer(id!),
            _findLayer(next.$1),
            above: next.$2,
            group: next.$3,
            inside: next.$4,
            wholeGroup: _wholeGroup,
          );
    if (changed) widget.onPreview?.call();
  }

  void _clearDrag() {
    _dropPreviewFrame.cancel();
    _proposedDrop = null;
    if (doc.clearLayerDropPreview()) widget.onPreview?.call();
    if (_dragPointer != null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_dragEvent);
    }
    _otherDragContacts.clear();
    _dragPointer = null;
    _dragTicker.stop();
    _dragScroll = null;
    _dragOverlay?.remove();
    _dragOverlay?.dispose();
    _dragOverlay = null;
    _dragging = null;
    _movingIds = {};
    _movingFolders = {};
  }

  void _finishDrag(Offset point) {
    final id = _dragging;
    final target = _dragTarget(point);
    _clearDrag();
    if (id == null || target == null) return;
    expandedGroup = null;
    update(
      doc.dropLayer(
        _findLayer(id),
        _findLayer(target.id),
        above: target.above,
        group: target.lineY == null,
        inside: target.inside,
        wholeGroup: _wholeGroup,
      ),
    );
  }

  Widget _dragFeedback(OverlayState overlay) {
    final id = _dragging, viewport = _dragViewport();
    final box = overlay.context.findRenderObject();
    if (id == null || viewport == null || box is! RenderBox || !box.hasSize) {
      return const SizedBox.shrink();
    }
    final from = _findLayer(id);
    if (from < 0) return const SizedBox.shrink();
    final target = _dragTarget(_dragPoint);
    var hint = _dragMoved
        ? 'Release to keep in place'
        : _wholeGroup
        ? 'Release to select group'
        : 'Release for actions';
    if (target != null) {
      final destination = _findLayer(target.id);
      final name = _dragName(destination);
      final group = doc.layerGroup(destination);
      if (target.lineY == null) {
        hint = group == null ? 'Group with $name' : "Add to $name’s group";
      } else {
        final unit = group != null && !target.inside ? '$name’s group' : name;
        hint = 'Move ${target.above ? 'above' : 'below'} $unit';
      }
    }
    final origin = box.localToGlobal(Offset.zero);
    final local = _dragPoint - origin;
    final line = target?.lineY;
    final highlight = target?.highlight?.shift(-origin);
    return IgnorePointer(
      child: Stack(
        children: [
          if (line != null)
            Positioned(
              key: const ValueKey('layer-insertion-line'),
              left: viewport.left - origin.dx + (target!.inside ? 24 : 8),
              right: box.size.width - viewport.right + origin.dx + 8,
              top: line - origin.dy - 1,
              height: 2,
              child: const ColoredBox(color: dropColor),
            ),
          if (highlight != null)
            Positioned.fromRect(
              key: const ValueKey('layer-group-target'),
              rect: highlight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: dropColor, width: 2),
                ),
              ),
            ),
          Positioned(
            left: (local.dx + 14).clamp(
              viewport.left - origin.dx,
              math.max(
                viewport.left - origin.dx,
                viewport.right - origin.dx - 156,
              ),
            ),
            top: (local.dy - 54).clamp(0, math.max(0, box.size.height - 54)),
            width: 156,
            child: Material(
              elevation: 5,
              color: const Color(0xff282930),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _movingIds.length > 1
                          ? '${_movingIds.length} layers'
                          : _dragName(from),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        hint,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: dropColor, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _focusControl(BuildContext? control) {
    if (!widget.floating || !mounted) return;
    if (control == null) {
      _focusedControl.value = null;
      return;
    }
    final box = control.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero, ancestor: context.findRenderObject());
    _focusedControl.value = origin & box.size;
  }

  void clearOpacity() {
    if (opacityLayer == null) return;
    _opacityFrame.cancel();
    opacityLayer = null;
    _focusedControl.value = null;
    draftOpacity.value = null;
    if (doc.clearLayerAppearancePreview()) widget.onPreview?.call();
  }

  void update(bool changed) {
    if (!changed) return;
    _collapsed.retainAll(
      List.generate(doc.layerCount, doc.layerGroup).whereType<String>(),
    );
    if (expandedGroup != null &&
        !List.generate(
          doc.layerCount,
          doc.layerGroup,
        ).contains(expandedGroup)) {
      expandedGroup = null;
    }
    widget.onChanged();
    if (mounted) setState(() {});
  }

  List<List<int>>? _order;

  void _arrangeLayers() {
    final units = <List<int>>[];
    for (var i = doc.layerCount - 1; i >= 0; i--) {
      if (doc.layerGroup(i) == null || _startsGroup(i)) units.add([]);
      units.last.add(i);
    }
    setState(() => _order = units);
  }

  void _endArrange(bool save) {
    final order = _order!;
    setState(() => _order = null);
    if (save &&
        doc.arrangeLayers(
          order.expand((unit) => unit).toList().reversed.toList(),
        )) {
      update(true);
      revealActive();
    }
  }

  void revealActive() {
    if (!widget.floating) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final top = _layerTop(doc.activeLayer);
      final extent = scroll.position.viewportDimension;
      final offset = top < scroll.offset
          ? top
          : math.max(scroll.offset, top + rowHeight - extent);
      scroll.jumpTo(offset.clamp(0, scroll.position.maxScrollExtent));
    });
  }

  void add() {
    expandedLayer = editableName = null;
    update(doc.addLayer());
    revealActive();
  }

  void addSvg() {
    if (!doc.addPathLayer()) return;
    expandedLayer = editableName = null;
    update(true);
    revealActive();
  }

  Future<void> importPhoto() async {
    if (importing) return;
    final changed = widget.onChanged;
    final onImporting = widget.onImporting;
    onImporting?.call(true);
    setState(() {
      importing = true;
      importError = null;
    });
    try {
      if (await importLayerPhoto(context, doc)) {
        changed();
        if (mounted) revealActive();
      }
    } catch (error) {
      if (mounted)
        setState(
          () => importError = error is FormatException
              ? error.message
              : 'Could not import the photo. $error',
        );
    } finally {
      onImporting?.call(false);
      if (mounted) setState(() => importing = false);
    }
  }

  void toggleSelection(int index) {
    final prior = doc.activeLayer;
    if (!doc.toggleLayerSelection(index)) return;
    if (doc.activeLayer != prior) widget.onChanged();
    setState(() {});
  }

  void _selectRow(int index, {bool expand = false}) {
    final id = doc.layerId(index);
    final open = expand && expandedLayer != id;
    clearOpacity();
    setState(() {
      expandedGroup = null;
      expandedLayer = open ? id : null;
      editableName = null;
    });
    update(doc.selectLayer(index));
    if (open) _revealSettings(id);
  }

  void _revealSettings(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _rowKeys[id]?.currentContext;
      if (mounted && row != null) {
        Scrollable.ensureVisible(
          row,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Widget actionIcon(
    String label,
    Widget icon,
    VoidCallback? action, {
    Color? color,
  }) => IconButton(
    tooltip: label,
    onPressed: action,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    padding: EdgeInsets.zero,
    icon: IconTheme.merge(
      data: IconThemeData(size: 19, color: color),
      child: icon,
    ),
  );

  int? _clipping;
  _SettingsDraft? _clipDraft;
  int? get _clipSource => _clipDraft != null
      ? _clipDraft!.clip
      : _clipping == null
      ? null
      : doc.layerClip(_clipping!);

  void _pickClip(int i, [_SettingsDraft? draft]) {
    clearOpacity();
    setState(() {
      _clipping = i;
      _clipDraft = draft;
      expandedGroup = null;
      editableName = null;
    });
  }

  void _finishClip([int? choice]) {
    final index = _clipping!;
    final draft = _clipDraft;
    setState(() {
      _clipping = null;
      _clipDraft = null;
    });
    if (draft != null) {
      settings(index, (
        name: draft.name,
        opacity: draft.opacity,
        locked: draft.locked,
        editLock: draft.editLock,
        reference: draft.reference,
        mode: draft.mode,
        clip: choice ?? draft.clip,
      ));
    } else if (choice != null) {
      update(doc.setLayerClip(index, choice < 0 ? null : choice));
    }
    _revealSettings(doc.layerId(index));
  }

  Future<LayerBlendMode?> _chooseBlend(
    BlendButtonState button,
    int index,
    LayerBlendMode mode,
    double opacity, {
    BuildContext? settings,
  }) async {
    clearOpacity();
    final target = doc;
    final id = target.layerId(index);
    final onBlending = widget.onBlending;
    final redraw = widget.onPreview;
    final panel = ModalRoute.of(context)!;
    final dialog = settings == null ? null : ModalRoute.of(settings);
    final session = BlendPreview(target, index, opacity, mode, () => redraw?.call());
    final frame = _LayerPreviewFrame();
    var latest = mode;
    var closeLayers = false;

    void adjusting(bool hide, LayerBlendMode value) {
      if (!mounted) return;
      if (!hide) blendDraft.value = value;
      panel.offstage = hide;
      dialog?.offstage = hide;
      onBlending?.call(session, hide);
    }

    // Wheel motion is synchronous. Of all the positions crossed before a
    // frame, only the newest centre needs to reach the artwork.
    void drawLatest() {
      if (mounted && _findLayer(id) == index) session.select(latest);
    }

    void preview(LayerBlendMode value) {
      latest = value;
      // A flick already runs on the frame tick. Waiting for another would
      // leave the canvas a mode behind the label during a fast coast.
      if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.transientCallbacks) {
        frame.cancel();
        drawLatest();
      } else {
        frame.schedule(drawLatest);
      }
    }

    if (settings != null) {
      target.previewLayerAppearance(index, opacity, mode);
      redraw?.call();
    }
    adjusting(true, mode);
    try {
      final result = await button.choose(
        mode, preview,
        panelSpace: context.getInheritedWidgetOfExactType<CanvasPanelScope>()?.panelSpace,
        onAdjusting: adjusting,
        onTapOutside: (point) {
          if (!mounted || !widget.floating || dialog != null) return;
          final box = context.findRenderObject() as RenderBox;
          closeLayers = panel.offstage ||
              !(Offset.zero & box.size).contains(box.globalToLocal(point));
        },
      );
      if (result != null && closeLayers && mounted && panel.isCurrent) {
        Navigator.pop(context);
      }
      return result;
    } finally {
      frame.cancel();
      if (panel.isActive) panel.offstage = false;
      if (dialog != null && dialog.isActive) dialog.offstage = false;
      if (mounted) blendDraft.value = null;
      onBlending?.call(null, false);
      session.dispose();
      target.clearLayerAppearancePreview();
      redraw?.call();
    }
  }

  Future<void> settings(int i, [_SettingsDraft? draft]) async {
    final next = await showDialog<_SettingsDraft>(
      context: context,
      builder: (_) => _LayerSettings(
        blendDraft: blendDraft,
        chooseBlend: (button, mode, opacity) =>
            _chooseBlend(button, i, mode, opacity, settings: button.context),
        doc: doc,
        index: i,
        draft: draft,
        onChanged: () => update(true),
        onPreview: widget.onPreview,
      ),
    );
    if (mounted && next != null) _pickClip(i, next);
  }

  Widget _groupHeading(int index) {
    final group = doc.layerGroup(index)!;
    final visible = doc.isGroupVisible(index);
    final open = expandedGroup == group;
    final collapsed = _collapsed.contains(group);
    var count = 0, selected = true;
    for (int i = 0; i < doc.layerCount; i++) {
      if (doc.layerGroup(i) != group) continue;
      count++;
      if (!doc.isLayerSelected(i)) selected = false;
    }
    if (_clipping != null) {
      return ListTile(
        dense: true,
        title: Text('Group · $count layers'),
        leading: TipIcon(collapsed ? Icons.chevron_right : Icons.expand_more),
        onTap: () => setState(() {
          if (!_collapsed.remove(group)) _collapsed.add(group);
        }),
      );
    }
    return SizedBox(
      key: _headingKeys.putIfAbsent(doc.layerId(index), GlobalKey.new),
      height: groupHeadingHeight,
      child: _LayerDragGesture(
        start: (scrollable, down) =>
            _startDrag(doc.layerId(index), scrollable, down, wholeGroup: true),
        dragging: _movingFolders.contains(group),
        select: () => update(doc.toggleLayerGroupSelection(index)),
        child: Row(
          children: [
            actionIcon(
              collapsed ? 'Expand group' : 'Collapse group',
              TipIcon(collapsed ? Icons.chevron_right : Icons.expand_more),
              () => setState(() {
                if (!_collapsed.remove(group)) _collapsed.add(group);
              }),
            ),
            Expanded(
              child: Semantics(
                selected: selected,
                child: Tooltip(
                  message: 'Select group',
                  triggerMode: TooltipTriggerMode.manual,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      alignment: AlignmentDirectional.centerStart,
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                    ),
                    onPressed: () => update(doc.selectLayerGroup(index)),
                    icon: TipIcon(
                      selected ? Icons.check : Icons.folder_outlined,
                      size: 16,
                    ),
                    label: LayoutBuilder(
                      builder: (context, bounds) => Text(
                        bounds.maxWidth <
                                MediaQuery.textScalerOf(context).scale(112)
                            ? 'Group ($count)'
                            : 'Group · $count layers',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            actionIcon(
              'Group opacity',
              Text(
                '${(doc.groupOpacity(index) * 100).round()}%',
                style: TextStyle(fontSize: 11, color: open ? accent : null),
              ),
              () {
                setState(() {
                  expandedGroup = open ? null : group;
                  expandedLayer = null;
                });
                if (!open) _revealSettings(doc.layerId(index));
              },
            ),
            actionIcon(
              visible ? 'Hide group' : 'Show group',
              TipIcon(
                visible
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              () => update(doc.setGroupAppearance(index, visible: !visible)),
            ),
            actionIcon(
              'Ungroup',
              const TipIcon(Icons.layers_clear_outlined),
              () {
                expandedGroup = null;
                update(doc.ungroup(index));
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget row(int i) {
    final id = doc.layerId(i);
    final collapsed = _collapsed.contains(doc.layerGroup(i));
    if (collapsed && !_startsGroup(i)) return const SizedBox.shrink();
    return Column(
      key: _order == null ? _rowKeys.putIfAbsent(id, GlobalKey.new) : null,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_startsGroup(i)) ...[
          _groupHeading(i),
          if (expandedGroup == doc.layerGroup(i))
            _opacitySlider(i, label: 'Group opacity', group: true),
        ],
        if (!collapsed)
          SizedBox(
            height: rowHeight,
            child: _clipping != null
                ? _layerRow(i)
                : _LayerDragGesture(
                    start: (scrollable, down) =>
                        _startDrag(id, scrollable, down),
                    dragging: _movingIds.contains(id),
                    select: () => toggleSelection(i),
                    child: _layerRow(i),
                  ),
          ),
        if (_clipping == null &&
            !collapsed &&
            doc.activeLayer == i &&
            expandedLayer == id)
          _inlineSettings(i),
      ],
    );
  }

  Widget _layerRow(int i) {
    final floating = widget.floating;
    final picking = _clipping != null;
    final eligible = !picking || doc.canClipLayer(_clipping!, i);
    final active = picking ? _clipSource == i : i == doc.activeLayer;
    final selected = picking ? active : doc.isLayerSelected(i);
    final scheme = Theme.of(context).colorScheme;
    final textColor = floating ? const Color(0xfff5f2ee) : scheme.onSurface;
    final secondary = floating
        ? const Color(0xffbdbbc1)
        : scheme.onSurfaceVariant;
    final marker = floating ? accent : scheme.primary;
    Widget opacityLabel(double value) => _OpacityLabel(
      value,
      TextStyle(color: active ? marker : secondary, fontSize: 12),
    );
    final linkedColor = doc.layerLinkedColor(i);
    final svg = doc.vectorSource(i) != null;
    final kind = svg
        ? 'SVG'
        : linkedColor != null
        ? 'Linked color'
        : doc.layerPhoto(i) == null
        ? 'Paint'
        : 'Image';
    final mode = doc.layerBlendMode(i);
    final indented = doc.layerGroup(i) != null;
    final selectionLabel =
        '${selected ? 'Remove' : 'Add'} ${_rowName(i)} ${selected ? 'from' : 'to'} selection';
    return Padding(
      padding: EdgeInsets.fromLTRB(indented ? 16 : 6, 2, 6, 2),
      child: Material(
        color: selected
            ? (floating ? AppAccents.layerSelection : scheme.secondaryContainer)
            : (floating ? Colors.transparent : Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(
            width: phone
                ? 1
                : active || selected
                ? 2
                : 1,
            color: active
                ? marker
                : selected
                ? dropColor
                : phone
                ? Colors.transparent
                : const Color(0xff414349),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: !eligible
              ? null
              : picking
              ? () => _finishClip(i)
              : () => _selectRow(i),
          child: Row(
            children: [
              Tooltip(
                message: picking ? _rowName(i) : selectionLabel,
                child: Semantics(
                  button: true,
                  label: picking ? _rowName(i) : selectionLabel,
                  child: InkWell(
                    onTap: picking ? null : () => toggleSelection(i),
                    child: SizedBox(
                      width: phone ? 64 : 46,
                      height: phone ? 62 : 48,
                      child: Center(
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            ClipRRect(
                              key: _thumbnailKeys.putIfAbsent(
                                doc.layerId(i),
                                GlobalKey.new,
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: LayerArtworkThumbnail(
                                doc: doc,
                                index: i,
                                size: phone ? 52 : layerThumbnailSize,
                                cache: thumbnails,
                              ),
                            ),
                            if (linkedColor != null)
                              Positioned(
                                left: 0,
                                bottom: 0,
                                child: Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(linkedColor),
                                    border: Border.all(color: Colors.white),
                                  ),
                                ),
                              ),
                            if (selected &&
                                (!phone || doc.selectedLayerCount > 1))
                              Positioned(
                                right: -3,
                                bottom: -3,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: marker,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const TipIcon(
                                    Icons.check,
                                    size: 13,
                                    color: Color(0xff201c1b),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (active && editableName == doc.layerId(i))
                      _InlineLayerName(
                        key: ValueKey(doc.layerId(i)),
                        name: doc.layerName(i),
                        color: textColor,
                        onCommit: (name) {
                          setState(() => editableName = null);
                          update(doc.renameLayer(i, name));
                        },
                      )
                    else
                      Row(
                        children: [
                          Text(
                            layerNumber(i + 1),
                            semanticsLabel:
                                'Layer ${i + 1} of ${doc.layerCount}',
                            style: TextStyle(
                              color: textColor,
                              fontSize: phone ? 18 : 16,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (!_autoName.hasMatch(doc.layerName(i))) ...[
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                doc.layerName(i),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: secondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    if (picking)
                      Text(
                        [
                          if (active) 'Clip source',
                          if (_clipping == i) 'Clipping',
                          if (!eligible && _clipping != i) 'Unavailable',
                          kind,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: secondary, fontSize: 11),
                      )
                    else
                      Tooltip(
                        message:
                            '${expandedLayer == doc.layerId(i) ? 'Collapse' : 'Expand'} settings for ${_rowName(i)}',
                        child: InkWell(
                          onTap: () => _selectRow(i, expand: true),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 25),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ValueListenableBuilder<LayerBlendMode?>(
                                      valueListenable: blendDraft,
                                      builder: (_, draft, _) => Text(
                                        '${(active && draft != null ? draft : mode).label} · ',
                                        style: TextStyle(
                                          color: active ? marker : secondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    if (active)
                                      ValueListenableBuilder<double?>(
                                        valueListenable: draftOpacity,
                                        builder: (_, draft, _) => opacityLabel(
                                          opacityLayer == doc.layerId(i) &&
                                                  draft != null
                                              ? draft
                                              : doc.layerOpacity(i),
                                        ),
                                      )
                                    else
                                      opacityLabel(doc.layerOpacity(i)),
                                    TipIcon(
                                      expandedLayer == doc.layerId(i)
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      size: 17,
                                      color: secondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (picking)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TipIcon(
                    !eligible
                        ? Icons.block
                        : active
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: active ? marker : secondary,
                    size: 20,
                  ),
                )
              else ...[
                if (svg)
                  const Tooltip(
                    message: 'SVG layer',
                    child: TipIcon(Icons.polyline_outlined, size: 16),
                  ),
                if (doc.lettering(i) != null)
                  const TipIcon(Icons.text_fields, size: 16),
                if (doc.isUserLocked(i))
                  TipIcon(Icons.lock_outline, size: 13, color: secondary),
                if (doc.layerClip(i) != null)
                  TipIcon(
                    Icons.subdirectory_arrow_right,
                    size: 15,
                    color: secondary,
                  ),
                actionIcon(
                  '${doc.isLayerVisible(i) ? 'Hide' : 'Show'} layer ${i + 1}',
                  TipIcon(
                    doc.isLayerVisible(i)
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  () => update(doc.setLayerVisible(i, !doc.isLayerVisible(i))),
                  color: doc.isLayerVisible(i) ? textColor : secondary,
                ),
                IconButton(
                  tooltip: 'Options for ${_rowName(i)}',
                  constraints: const BoxConstraints.tightFor(
                    width: 48, height: 48,
                  ),
                  onPressed: () => _showActions(i),
                  visualDensity: VisualDensity.standard,
                  icon: const TipIcon(Icons.more_horiz),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _inlineSettings(int i) {
    final photo = doc.layerPhoto(i);
    return Padding(
      padding: EdgeInsets.fromLTRB(doc.layerGroup(i) != null ? 16 : 6, 2, 6, 4),
      child: Material(
        borderRadius: BorderRadius.circular(15),
        // The floating panel already supplies the translucent slider background.
        color: widget.floating ? Colors.transparent : const Color(0xff292a2e),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (phone) _opacitySlider(i, label: 'Layer opacity'),
              BlendButton(
                style: TextButton.styleFrom(alignment: Alignment.centerLeft),
                open: (button) async {
                  final id = doc.layerId(i);
                  final next = await _chooseBlend(
                    button, i, doc.layerBlendMode(i), doc.layerOpacity(i),
                  );
                  if (!mounted || next == null || _findLayer(id) != i) return;
                  update(doc.setLayerBlendMode(i, next));
                },
                child: ValueListenableBuilder<LayerBlendMode?>(
                  valueListenable: blendDraft,
                  builder: (_, draft, _) {
                    final mode = draft ?? doc.layerBlendMode(i);
                    return Tooltip(
                      message: 'Choose blend mode',
                      child: Row(children: [
                        Expanded(child: Text('Blend · ${mode.label}')),
                        CustomPaint(size: const Size(24, 16), painter: BlendSample(mode)),
                      ]),
                    );
                  },
                ),
              ),
              if (!phone) _opacitySlider(i, label: 'Layer opacity'),
              if (photo != null)
                PhotoScaleSlider(
                  key: ValueKey(doc.layerId(i)),
                  doc: doc,
                  index: i,
                  visibleDocumentRect: widget.visibleDocumentRect,
                  onPreview: widget.onPreview,
                  onChanged: widget.onChanged,
                ),
              if (photo != null && photo.retouch.isNotEmpty)
                TextButton.icon(
                  onPressed: importing || doc.isLayerLocked(i)
                      ? null
                      : () => _restoreImageColors(i),
                  icon: const TipIcon(Icons.restore, size: 18),
                  label: const Text('Reset image retouching'),
                ),
              if (photo != null)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Original ${photo.width} × ${photo.height} px',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    actionIcon(
                      'Move, resize or rotate image',
                      const TipIcon(Icons.open_with),
                      doc.isLayerLocked(i) ? null : () => _transformPhoto(i),
                    ),
                  ],
                ),
              Wrap(
                children: [
                  Tooltip(
                    message: 'Clip to layer',
                    child: TextButton(
                      onPressed: () => _pickClip(i),
                      child: Text(
                        doc.layerClip(i) == null
                            ? 'Clip to layer…'
                            : 'Clip · ${layerNumber(doc.layerClip(i)! + 1)}',
                      ),
                    ),
                  ),
                  if (photo == null)
                    Tooltip(
                      message: doc.isReferenceLayer(i)
                          ? 'Turn off Reference strokes'
                          : 'Use as Reference strokes',
                      child: TextButton(
                        onPressed: () => update(
                          doc.setReferenceLayer(i, !doc.isReferenceLayer(i)),
                        ),
                        child: Text(
                          doc.isReferenceLayer(i) ? 'Reference ✓' : 'Reference',
                        ),
                      ),
                    ),
                  if (photo != null) ...[
                    TextButton(
                      onPressed: doc.isLayerLocked(i)
                          ? null
                          : () => _resizePhoto(i, fit: true),
                      child: const Text('Fit image to canvas'),
                    ),
                    TextButton(
                      onPressed: doc.isLayerLocked(i)
                          ? null
                          : () => _resizePhoto(i, fit: false),
                      child: const Text('Original image size'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _convertToPaint(int index) async {
    final id = doc.layerId(index);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Convert to paint?'),
        content: const Text(
          'Keep the pixels inside the canvas on every frame. '
          'The original photo, transforms and masks will only be available through Undo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Convert'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        index >= doc.layerCount ||
        doc.layerId(index) != id)
      return;
    update(doc.convertPhotoToPaint(index));
  }

  String _deleteLabel(int index, {bool footer = false}) {
    if (doc.isLayerSelected(index) && doc.selectedLayerCount > 1) {
      return 'Delete ${doc.selectedLayerCount} selected layers';
    }
    return footer ? 'Delete active layer' : 'Delete layer';
  }

  void _delete(int index) {
    if (!doc.deleteLayer(index)) return;
    expandedGroup = expandedLayer = editableName = null;
    update(true);
    revealActive();
  }

  bool _merging = false;

  // Only large merges need this route. Keep the original panel and selection
  // alive until the compressed undo data has been prepared or discarded.
  Future<bool> _mergeWithStorage(int? index) async {
    final source = doc;
    final owner = ModalRoute.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final status = ValueNotifier<({bool stopping, int? percent})>(
      (stopping: false, percent: null),
    );
    void stop() => status.value = (stopping: true, percent: null);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) stop();
        },
        child: ValueListenableBuilder(
          valueListenable: status,
          builder: (context, state, _) => AlertDialog(
            title: const Text('Merging layers'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Preparing the merged layer and its undo data.'),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: state.percent == null ? null : state.percent! / 100,
                  semanticsLabel: 'Merge progress',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: state.stopping ? null : stop,
                child: Text(state.stopping ? 'Stopping…' : 'Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
    bool canceled() =>
        !route.isCurrent ||
        status.value.stopping ||
        !mounted ||
        owner?.isActive == false ||
        !identical(source, doc);
    navigator.push(route);
    route.completed.whenComplete(status.dispose);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (canceled()) return false;
      thumbnails.releaseUnused();
      source.releaseOpacityPreviewCache();
      return await source.mergeWithStorage(
        index: index,
        canceled: canceled,
        progress: (done, total) {
          if (total > 0 && !canceled()) {
            status.value = (
              stopping: false,
              percent: (100 * done ~/ total).clamp(0, 100),
            );
          }
        },
      );
    } on FormatException {
      if (canceled()) return false;
      rethrow;
    } on Exception {
      if (canceled()) return false;
      throw const FormatException(
        'Could not prepare the undo copy. Your layers are unchanged. '
        'Try merging again when more memory is available.',
      );
    } finally {
      // A replacement route must never be popped by a late completion.
      if (route.isCurrent) {
        navigator.pop();
      } else if (route.isActive) {
        navigator.removeRoute(route);
      }
    }
  }

  Future<void> _merge([int? index]) async {
    if (_merging || importing) return;
    _merging = true;
    try {
      try {
        if (!(index == null
            ? doc.mergeSelectedLayers()
            : doc.mergeLayerDown(index))) {
          return;
        }
      } on MergeNeedsStorage {
        if (!await _mergeWithStorage(index) || !mounted) return;
      }
      expandedGroup = null;
      expandedLayer = editableName = null;
      update(true);
      revealActive();
    } on FormatException catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(index == null ? 'Merge selected layers' : 'Merge down'),
          content: Text(error.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } finally {
      _merging = false;
    }
  }

  Future<void> _transformPhoto(int index) async {
    final transform = widget.onCanvasTransform;
    if (transform == null) {
      if (await editPhotoTransform(context, doc, index) && mounted)
        update(true);
      return;
    }
    final id = doc.layerId(index);
    Navigator.pop(context);
    await transform(id);
  }

  Future<void> _restoreImageColors(int index) async {
    final photo = doc.layerPhoto(index);
    if (photo == null || photo.retouch.isEmpty || importing) return;
    setState(() => importing = true);
    try {
      if (await doc.resetPhotoRetouch(index) && mounted) {
        update(true);
      }
    } catch (error) {
      if (mounted)
        setState(() => importError = 'Could not restore image colors. $error');
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  Future<void> _resizePhoto(int index, {required bool fit}) async {
    final photo = doc.layerPhoto(index);
    if (photo == null || importing) return;
    final x = doc.width / 2, y = doc.height / 2;
    final scale = fit
        ? math.min(doc.width / photo.width, doc.height / photo.height)
        : 1.0;
    if (photo.x == x && photo.y == y && photo.scale == scale) return;
    setState(() => importing = true);
    try {
      if (await doc.placePhoto(
            index,
            photo.positioned(x, y, scale, photo.angle),
          ) &&
          mounted) {
        update(true);
      }
    } catch (error) {
      if (mounted)
        setState(() => importError = 'Could not resize the image. $error');
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  Future<void> _chooseLayerType(BuildContext button) async {
    final importSvg = widget.onImportSvg;
    if (importing || doc.layerCount >= Sketch.maxLayers) return;
    final choice = await showEditorPanel<String>(
      context,
      anchor: button,
      preferFullHeight: true,
      size: const Size(300, 326),
      builder: (ctx) {
        Widget option(
          String id,
          String label,
          IconData icon, {
          bool enabled = true,
        }) => TextButton(
          onPressed: enabled ? () => Navigator.pop(ctx, id) : null,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xfff3f2f1),
            minimumSize: const Size(0, 48),
            visualDensity: VisualDensity.standard,
            alignment: Alignment.centerLeft,
          ),
          child: Row(
            children: [
              TipIcon(icon, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(label)),
            ],
          ),
        );
        return Material(
          key: const ValueKey('layer-types'),
          color: const Color(0xec27282d),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Layer type',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close layer types',
                      constraints: const BoxConstraints.tightFor(
                        width: 48, height: 48,
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      icon: const TipIcon(Icons.close),
                    ),
                  ],
                ),
                const Divider(height: 8, color: Colors.white12),
                option('paint', 'Paint layer', Icons.brush_outlined),
                if (importSvg != null)
                  option('path', 'Add SVG layer', Icons.polyline_outlined),
                option(
                  'image',
                  'Import image',
                  Icons.add_photo_alternate_outlined,
                  enabled: doc.mediaDrawingActive,
                ),
                if (importSvg != null)
                  option(
                    'svg',
                    'Import SVG',
                    Icons.file_open_outlined,
                    enabled: doc.mediaDrawingActive,
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || importing || doc.layerCount >= Sketch.maxLayers) return;
    switch (choice) {
      case 'paint':
        add();
      case 'path':
        addSvg();
      case 'image' when doc.mediaDrawingActive:
        await importPhoto();
      case 'svg' when doc.mediaDrawingActive && importSvg != null:
        Navigator.pop(context);
        await importSvg();
    }
  }

  Widget _creationBar({
    required bool canAdd,
    required bool canImport,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 1, 12, 7),
    child: LayoutBuilder(
      builder: (button, bounds) {
        void choose() => _chooseLayerType(button);
        const shape = RoundedRectangleBorder(borderRadius: ChromeIsland.normal);
        return Row(
          children: [
            Expanded(
              child: Material(
                key: const ValueKey('layer-add-control'),
                color: canAdd
                    ? AppAccents.layerActive
                    : const Color(0xff34343b),
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onSecondaryTap: canAdd ? choose : null,
                        excludeFromSemantics: true,
                        child: TextButton(
                          onPressed: canAdd ? add : null,
                          onLongPress: canAdd ? choose : null,
                          style: TextButton.styleFrom(
                            foregroundColor: AppAccents.onAccent,
                            minimumSize: const Size(0, 48),
                            visualDensity: VisualDensity.standard,
                            shape: const RoundedRectangleBorder(),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const TipIcon(Icons.add, size: 20),
                              const SizedBox(width: 6),
                              const Flexible(
                                child: Text(
                                  'Add layer',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(
                      height: 24,
                      child: VerticalDivider(width: 1, color: Colors.black26),
                    ),
                    IconButton(
                      tooltip: 'Layer types',
                      constraints: const BoxConstraints.tightFor(
                        width: 48, height: 48,
                      ),
                      onPressed: canAdd ? choose : null,
                      color: AppAccents.onAccent,
                      visualDensity: VisualDensity.standard,
                      icon: const TipIcon(Icons.expand_more),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: math.max(48, (bounds.maxWidth - 6) / 5),
              height: 48,
              child: IconButton(
                tooltip: 'Import image',
                onPressed: canImport ? importPhoto : null,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xff34343b),
                  shape: shape,
                ),
                icon: const TipIcon(Icons.add_photo_alternate_outlined),
              ),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _showActions(int i) async {
    final id = doc.layerId(i);
    final photo = doc.layerPhoto(i) != null, locked = doc.isUserLocked(i);
    final text = doc.lettering(i) != null;
    final svg = doc.vectorSource(i) != null;
    final capabilities = doc.layerCapabilities(i);
    final copyBlocker = svg ? doc.paintCopyUnavailableReason(i) : null;
    final editable = !locked && doc.isLayerShown(i);
    final paint = doc.canEditPaint(i);
    final multiple = doc.isLayerSelected(i) && doc.selectedLayerCount > 1;
    final below = i > 0 && doc.layerClip(i) == i - 1;
    final action = await showEditorPanel<String>(
      context,
      anchor: _rowKeys[id]?.currentContext ?? context,
      preferFullHeight: true,
      size: const Size(424, 724),
      builder: (ctx) => LayoutBuilder(
        builder: (_, box) {
          final two = box.maxWidth >= MediaQuery.textScalerOf(ctx).scale(312);
          final width = (box.maxWidth - 24) / (two ? 2 : 1);
          Widget command(
            String key,
            String label,
            IconData icon, {
            bool enabled = true,
            bool checked = false,
            String? hint,
          }) {
            final ink = key == 'delete'
                ? const Color(0xffff9486)
                : checked
                ? accent
                : const Color(0xfff3f2f1);
            return SizedBox(
              width: width,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 48),
                  visualDensity: VisualDensity.standard,
                  alignment: Alignment.centerLeft,
                ),
                onPressed: enabled ? () => Navigator.pop(ctx, key) : null,
                child: Row(
                  children: [
                    TipIcon(checked ? Icons.check : icon, size: 18),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label),
                          if (hint != null)
                            Text(hint, style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          Widget section(String name, List<Widget> items) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 16, color: Colors.white12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xffc7c7cf),
                  ),
                ),
              ),
              Wrap(children: items),
            ],
          );
          final commands = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              section('EDIT', [
                if (svg) ...[
                  if (widget.onTransformSvg != null)
                    command(
                      'transform-svg',
                      'Transform SVG',
                      Icons.open_with,
                      enabled: editable && capabilities.canTransform,
                    ),
                  if (widget.onEditSvg != null)
                    command(
                      'edit-svg',
                      'Edit paths',
                      Icons.polyline_outlined,
                      enabled: editable && capabilities.canEditPaths,
                    ),
                  command(
                    'paint-svg',
                    'Make paint copy',
                    Icons.brush,
                    enabled: copyBlocker == null,
                    hint: copyBlocker ?? 'Keeps the SVG hidden',
                  ),
                  if (widget.onExportSvg != null)
                    command('export-svg', 'Export SVG', Icons.ios_share),
                ],
                if (text) ...[
                  if (widget.onEditText != null)
                    command(
                      'edit-text',
                      'Edit text',
                      Icons.text_fields,
                      enabled: editable,
                    ),
                  command(
                    'paint-text',
                    'Convert to paint',
                    Icons.brush,
                    enabled: !locked,
                  ),
                ],
                command('settings', 'Layer settings', Icons.tune),
                command('rename', 'Rename', Icons.edit_outlined),
                if (!photo && !svg) ...[
                  command('select', 'Select pixels', Icons.select_all),
                  command('clipboard', 'Copy', Icons.copy_outlined),
                ],
                if (doc.canPastePaint)
                  command('paste', 'Paste as layer', Icons.content_paste),
                command(
                  'copy',
                  multiple ? 'Duplicate selected layers' : 'Duplicate',
                  Icons.control_point_duplicate,
                  enabled:
                      doc.layerCount +
                          (multiple ? doc.selectedLayerCount : 1) <=
                      Sketch.maxLayers,
                ),
                if (!photo && !text && !svg) ...[
                  command(
                    'fill',
                    'Fill layer',
                    Icons.format_color_fill,
                    enabled: paint && doc.layerLinkedColor(i) == null,
                  ),
                  command(
                    'clear',
                    'Clear layer',
                    Icons.clear,
                    enabled: paint && !doc.isAlphaLocked(i),
                  ),
                  command(
                    'invert',
                    'Invert',
                    Icons.invert_colors,
                    enabled: paint && doc.layerLinkedColor(i) == null,
                  ),
                ],
                if (!svg) ...[
                  command('filter', 'Blur & bloom', Icons.blur_on),
                  command(
                    'colorize',
                    'Colorize from hints',
                    Icons.palette_outlined,
                  ),
                ],
                if (photo) ...[
                  command(
                    'photo',
                    'Transform image',
                    Icons.open_with,
                    enabled: !locked,
                  ),
                  command(
                    'convert-paint',
                    'Convert to paint',
                    Icons.brush,
                    enabled: doc.canConvertPhotoToPaint(i),
                  ),
                  if (widget.onCanvasTransform != null)
                    command(
                      'photo-details',
                      'Edit image values and mask',
                      Icons.tune,
                      enabled: !locked,
                    ),
                ],
              ]),
              section('MASKS & LOCKS', [
                command(
                  'lock',
                  'Lock layer',
                  Icons.lock_outline,
                  checked: locked,
                ),
                if (!photo && !svg)
                  command(
                    'alpha',
                    'Alpha lock',
                    Icons.grid_on,
                    checked: doc.isAlphaLocked(i),
                  ),
                command(
                  'mask',
                  'Add mask',
                  Icons.layers_outlined,
                  enabled:
                      !locked &&
                      doc.layerClip(i) == null &&
                      doc.layerCount < Sketch.maxLayers,
                ),
                command(
                  'below',
                  'Clipping mask',
                  Icons.subdirectory_arrow_right,
                  enabled: below || doc.canClipLayer(i, i - 1),
                  checked: below,
                ),
                if (!photo)
                  command(
                    'reference',
                    'Reference',
                    Icons.visibility_outlined,
                    checked: doc.isReferenceLayer(i),
                  ),
                command('clip', 'Clip to layer…', Icons.link),
              ]),
              section('ORGANIZE', [
                command(
                  'move',
                  'Move layer',
                  Icons.swap_vert,
                  enabled: doc.layerCount > 1,
                ),
                if (doc.layerGroup(i) != null)
                  command('ungroup', 'Ungroup', Icons.folder_off_outlined)
                else
                  command(
                    'groupSelected',
                    'Group layers',
                    Icons.folder_open,
                    enabled: doc.layerCount > 1,
                  ),
                if (!svg)
                  command(
                    'merge',
                    'Merge down',
                    Icons.merge_outlined,
                    enabled: doc.canMergeLayerDown(i),
                    hint: 'Flatten into layer below',
                  ),
                command(
                  'group',
                  'Combine down',
                  Icons.create_new_folder_outlined,
                  enabled:
                      i > 0 &&
                      (doc.layerGroup(i) == null ||
                          doc.layerGroup(i) != doc.layerGroup(i - 1)),
                  hint: 'Group with layer below',
                ),
              ]),
              const Divider(color: Colors.white12),
              Wrap(
                children: [
                  command(
                    'delete',
                    _deleteLabel(i),
                    Icons.delete_outline,
                    enabled: doc.canDeleteLayer(i),
                  ),
                ],
              ),
            ],
          );
          return Material(
            key: const ValueKey('layer-actions'),
            color: const Color(0xec27282d),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(
                    children: [
                      LayerArtworkThumbnail(
                        doc: doc,
                        index: i,
                        size: layerThumbnailSize,
                        cache: thumbnails,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _autoName.hasMatch(doc.layerName(i))
                              ? 'Layer ${layerNumber(i + 1)}'
                              : '${layerNumber(i + 1)} · ${doc.layerName(i)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close layer actions',
                        constraints: const BoxConstraints.tightFor(
                          width: 48, height: 48,
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        icon: const TipIcon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: commands,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (!mounted ||
        action == null ||
        i >= doc.layerCount ||
        doc.layerId(i) != id)
      return;
    void notice(String text) =>
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(text)));
    switch (action) {
      case 'transform-svg':
      case 'edit-svg':
      case 'export-svg':
        // Export is read-only and should preserve the active selection.
        if (action != 'export-svg') _selectRow(i);
        final run = switch (action) {
          'transform-svg' => widget.onTransformSvg,
          'edit-svg' => widget.onEditSvg,
          _ => widget.onExportSvg,
        };
        Navigator.pop(context);
        run!(i);
      case 'edit-text':
        _selectRow(i);
        Navigator.pop(context);
        await widget.onEditText!(i);
      case 'paint-svg':
        final reason = doc.paintCopyUnavailableReason(i);
        if (reason != null) {
          notice(reason);
        } else if (doc.makePaintCopy(i)) {
          expandedLayer = editableName = null;
          update(true);
          revealActive();
        }
      case 'paint-text':
        update(doc.convertTextToPaint(i));
      case 'rename':
        _selectRow(i);
        setState(() => editableName = id);
      case 'lock':
        update(doc.setLayerLocked(i, !locked));
      case 'alpha':
        update(doc.setAlphaLocked(i, !doc.isAlphaLocked(i)));
      case 'clipboard':
        final copied = doc.copyPaint(i);
        setState(() {});
        notice(
          copied
              ? 'Copied. Use Paste as layer in layer actions.'
              : 'No pixels to copy.',
        );
      case 'paste':
        _selectRow(i);
        update(doc.pastePaint());
        revealActive();
      case 'clear':
        _selectRow(i);
        update(doc.clear());
      case 'invert':
      case 'fill':
        _selectRow(i);
        if (action == 'fill' &&
            !doc.isAlphaLocked(i) &&
            doc.tileCount > doc.undoBudgetTiles) {
          notice('The full layer exceeds the undo memory budget.');
        } else {
          update(doc.recolorPaint(invert: action == 'invert'));
        }
      case 'mask':
        _selectRow(i);
        if (doc.addCoverageMask()) {
          update(true);
          revealActive();
          notice(
            'Erase on Mask to hide, paint to reveal. Mask applies across frames.',
          );
        } else {
          notice('The mask exceeds the undo memory budget.');
        }
      case 'select':
        _selectRow(i);
        try {
          if (doc.selectLayerPixels(i)) {
            update(true);
            if (widget.floating) Navigator.pop(context);
          } else {
            notice('No pixels to select.');
          }
        } on FormatException catch (e) {
          notice(e.message);
        }
      case 'below':
        update(doc.setLayerClip(i, below ? null : i - 1));
      case 'clip':
        _pickClip(i);
      case 'reference':
        update(doc.setReferenceLayer(i, !doc.isReferenceLayer(i)));
      case 'move':
        _arrangeLayers();
      case 'groupSelected':
        if (multiple && doc.canGroupSelection) {
          update(doc.groupSelectedLayers());
        } else {
          _selectRow(i);
          notice('Tap another thumbnail, then choose Group.');
        }

      case 'filter':
        if (widget.onCanvasFilter case final edit?) {
          final id = doc.layerId(i);
          Navigator.pop(context);
          await edit(id);
        } else if (await editFilter(context, doc, i) && mounted) {
          update(true);
        }
      case 'colorize':
        if (await editColorize(context, doc, i) && mounted) update(true);
      case 'photo':
        await _transformPhoto(i);
      case 'convert-paint':
        await _convertToPaint(i);
      case 'photo-details':
        if (await editPhotoTransform(context, doc, i) && mounted) update(true);
      case 'settings':
        await settings(i);
      case 'group':
        update(doc.groupWithBelow(i));
      case 'ungroup':
        update(doc.ungroup(i));
      case 'copy':
        update(doc.duplicateLayer(i));
      case 'merge':
        _merge(i);
      case 'delete':
        _delete(i);
    }
  }

  Widget _opacitySlider(
    int index, {
    required String label,
    bool group = false,
  }) {
    final layerId = doc.layerId(index);
    final groupId = group ? doc.layerGroup(index) : null;
    final id = group ? 'group:$groupId' : layerId;
    bool valid() =>
        index < doc.layerCount &&
        doc.layerId(index) == layerId &&
        (!group || doc.layerGroup(index) == groupId);
    final controls = ValueListenableBuilder<double?>(
      valueListenable: draftOpacity,
      builder: (context, draft, _) {
        final saved = group ? doc.groupOpacity(index) : doc.layerOpacity(index);
        final opacity = opacityLayer == id ? draft ?? saved : saved;
        final percentage = _OpacityLabel(
          opacity,
          const TextStyle(fontSize: 12, color: Color(0xffd5d3d5)),
          prefix: 'Opacity ',
        );
        Widget buildSlider(BuildContext sliderContext) => Semantics(
          label: label,
          child: Listener(
            onPointerCancel: (_) => clearOpacity(),
            child: FineSlider(
              value: opacity,
              activeColor: accent,
              inactiveColor: const Color(0xff49484e),
              onChangeStart: (_) {
                opacityLayer = id;
                _focusControl(sliderContext);
              },
              onChanged: (v) {
                if (opacityLayer != id || !valid()) return;
                draftOpacity.value = v;
                _opacityFrame.schedule(() {
                  final draft = draftOpacity.value;
                  if (opacityLayer != id || !valid() || draft == null) return;
                  if (group) {
                    doc.previewGroupOpacity(index, draft);
                  } else {
                    doc.previewLayerAppearance(
                      index,
                      draft,
                      doc.layerBlendMode(index),
                    );
                  }
                  widget.onPreview?.call();
                });
              },
              onChangeEnd: (v) {
                final target = opacityLayer;
                clearOpacity();
                if (target == id && valid()) {
                  update(
                    group
                        ? doc.setGroupAppearance(index, opacity: v)
                        : doc.setLayerOpacity(index, v),
                  );
                }
              },
            ),
          ),
        );
        final slider = Builder(builder: buildSlider);
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 3, 5, 0),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final labelSize = MediaQuery.textScalerOf(context).scale(12);
              if (bounds.maxWidth < labelSize * 'Opacity 100%'.length + 96) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [percentage, slider],
                );
              }
              return Row(
                children: [
                  percentage,
                  Expanded(child: slider),
                ],
              );
            },
          ),
        );
      },
    );
    return RepaintBoundary(
      key: ValueKey('opacity-track-$label'),
      child: controls,
    );
  }

  @override
  Widget build(BuildContext context) {
    final floating = widget.floating;
    final availableLayers = Sketch.maxLayers - doc.layerCount;
    final canAdd = !importing && availableLayers > 0;
    final selectedCount = doc.selectedLayerCount;
    final canImport = canAdd && doc.mediaDrawingActive;
    final title = Text(
      'Layers  ${doc.layerPosition}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: floating
          ? const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Color(0xfff7f5f2),
            )
          : Theme.of(context).textTheme.titleMedium,
    );
    void groupSelection() {
      expandedGroup = expandedLayer = null;
      update(doc.groupSelectedLayers());
      revealActive();
    }

    final mergeSelection = Tooltip(
      message: 'Merge selected layers',
      child: TextButton(
        onPressed: doc.canMergeSelectedLayers ? () => _merge() : null,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Merge')),
      ),
    );
    final picking = _clipping != null;
    final header = picking
        ? Row(
            children: [
              actionIcon(
                'Cancel clipping',
                const TipIcon(Icons.close),
                () => _finishClip(),
              ),
              Expanded(
                child: Text(
                  'Clip ${_rowName(_clipping!)} to…',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if ((_clipSource ?? -1) >= 0)
                actionIcon(
                  'Remove clip',
                  const TipIcon(Icons.link_off),
                  () => _finishClip(-1),
                ),
            ],
          )
        : Padding(
            padding: EdgeInsets.fromLTRB(
              floating ? 14 : 0,
              3,
              floating ? 4 : 0,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: phone && selectedCount == 1
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            children: [
                              const Text(
                                'Layers',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 19,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 8),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppAccents.layerSelection,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  child: Text(
                                    doc.layerPosition,
                                    style: const TextStyle(
                                      color: AppAccents.onAccentSurface,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : title,
                ),
                if (!floating && doc.canGroupSelection)
                  actionIcon(
                    'Group selected layers',
                    const TipIcon(Icons.create_new_folder_outlined),
                    groupSelection,
                  ),
                if (doc.selectedLayerCount > 1)
                  actionIcon(
                    'Duplicate ${doc.selectedLayerCount} selected layers',
                    const StudioIcon(StudioGlyph.duplicate),
                    selectedCount <= availableLayers
                        ? () => update(doc.duplicateLayer(doc.activeLayer))
                        : null,
                  ),
                if (floating)
                  IconButton(
                    tooltip: 'Canvas background',
                    icon: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white70),
                      ),
                      child: SizedBox.square(dimension: 20,child:PaperPreview(Color(doc.effectiveBackground),circle:true)),
                    ),
                    onPressed: () async {
                      final changed = await _editPaper(
                        context,
                        doc,
                        widget.onPreview,
                      );
                      if (mounted) update(changed);
                    },
                  ),
                if (floating)
                  actionIcon(
                    'Close layers',
                    const TipIcon(Icons.close),
                    () => Navigator.pop(context),
                  ),
                if (!floating) ...[
                  actionIcon(
                    'Import photo',
                    const TipIcon(Icons.add_photo_alternate_outlined),
                    canImport ? importPhoto : null,
                  ),
                  TextButton.icon(
                    onPressed: canAdd ? add : null,
                    icon: const TipIcon(Icons.add),
                    label: const Text('Add layer'),
                  ),
                ],
              ],
            ),
          );
    final actions = picking
        ? const SizedBox.shrink()
        : _creationBar(canAdd: canAdd, canImport: canImport);
    final active = doc.activeLayer;
    final compactHeight =
        350 +
        (doc.hasMemoryWarning ? 72 : 0) +
        (availableLayers == 0 || selectedCount > availableLayers ? 54 : 0);
    final cramped =
        widget.height <
        compactHeight * MediaQuery.textScalerOf(context).scale(1);
    final pinActions = widget.height >= 160;
    Widget footerButton(
      String tooltip,
      String label,
      IconData icon,
      VoidCallback? onTap,
    ) {
      if (selectedCount > 1) return actionIcon(tooltip, TipIcon(icon), onTap);
      return Expanded(
        child: Tooltip(
          message: tooltip,
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: label == 'Delete'
                  ? const Color(0xffff9486)
                  : const Color(0xfff5f2ee),
              padding: const EdgeInsets.symmetric(horizontal: 2),
            ),
            onPressed: onTap,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          ),
        ),
      );
    }

    final footerActions = picking
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Row(
              children: [
                footerButton(
                  'Arrange layers',
                  'Arrange',
                  Icons.reorder,
                  doc.layerCount > 1 ? _arrangeLayers : null,
                ),
                footerButton(
                  'Layer previews',
                  'Previews',
                  Icons.photo_library_outlined,
                  () => showDialog<void>(
                    context: context,
                    barrierColor: Colors.black87,
                    builder: (_) =>
                        LayerPreviewDialog(doc: doc, cache: thumbnails),
                  ),
                ),
                if (selectedCount > 1) ...[
                  if (doc.canGroupSelection)
                    Expanded(
                      child: Tooltip(
                        message: 'Group selected layers',
                        child: TextButton(
                          onPressed: groupSelection,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Group'),
                          ),
                        ),
                      ),
                    ),
                  Expanded(child: mergeSelection),
                ],
                footerButton(
                  'Active layer settings',
                  'Settings',
                  Icons.tune,
                  () => settings(active),
                ),
                footerButton(
                  _deleteLabel(active, footer: true),
                  'Delete',
                  Icons.delete_outline,
                  doc.canDeleteLayer(active) ? () => _delete(active) : null,
                ),
              ],
            ),
          );
    final footer = picking
        ? const SizedBox.shrink()
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(height: 1, color: Color(0xff3d3c41)),
              if (expandedLayer != doc.layerId(active) && expandedGroup == null)
                _opacitySlider(active, label: 'Active layer opacity'),
              if (!cramped || !pinActions) footerActions,
            ],
          );
    final feedback = picking
        ? <Widget>[]
        : [
            if (availableLayers == 0 || selectedCount > availableLayers)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    availableLayers == 0
                        ? 'All ${Sketch.maxLayers} layers are in use. You can keep drawing on existing layers.'
                        : 'Duplicating $selectedCount layers needs $selectedCount free slots. ${availableLayers == 1 ? '1 is' : '$availableLayers are'} available.',
                  ),
                ),
              ),
            if (doc.hasMemoryWarning)
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'Your device reported low memory. Photos and undo history also use memory.',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Dismiss memory warning',
                      icon: const TipIcon(Icons.close, size: 16),
                      onPressed: () =>
                          setState(() => doc.hasMemoryWarning = false),
                    ),
                  ],
                ),
              ),
            if (importing) const LinearProgressIndicator(minHeight: 2),
            if (importError != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    importError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
          ];
    if (!floating)
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: header),
          if (!picking && selectedCount > 1)
            SliverToBoxAdapter(child: mergeSelection),
          for (final message in feedback) SliverToBoxAdapter(child: message),
          SliverList.builder(
            itemCount: doc.layerCount,
            itemBuilder: (_, index) => row(doc.layerCount - 1 - index),
          ),
        ],
      );
    final edit = doc.videoEdit;
    Widget mediaRow(int index) {
      final clip = edit?.clips[index];
      final overlay = edit?.isOverlay(index) ?? false;
      final start = edit?.startUs(index) ?? 0;
      final reorderable = overlay && edit != null && doc.layerCount > 0;
      final tile = ListTile(
        leading: reorderable && clip != null
            ? Builder(
                builder: (handleContext) => Tooltip(
                  message: 'Drag to reorder ${clip.name}',
                  child: Draggable<VideoClip>(
                    data: clip,
                    maxSimultaneousDrags: 1,
                    onDragStarted: () {
                      _mediaScroll?.stopAutoScroll();
                      _mediaScroll = EdgeDraggingAutoScroller(
                        Scrollable.of(handleContext),
                        velocityScalar: 8,
                      );
                    },
                    onDragUpdate: (event) =>
                        _mediaScroll?.startAutoScrollIfNecessary(
                          Rect.fromCenter(
                            center: event.globalPosition,
                            width: 1,
                            height: 50,
                          ),
                        ),
                    onDragCompleted: _stopMediaScroll,
                    onDraggableCanceled: (_, _) => _stopMediaScroll(),
                    feedback: Material(
                      elevation: 4,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(clip.name),
                      ),
                    ),
                    child: const SizedBox.square(
                      dimension: 40,
                      child: TipIcon(Icons.drag_handle),
                    ),
                  ),
                ),
              )
            : TipIcon(overlay ? Icons.layers_outlined : Icons.movie_outlined),
        title: Text(
          clip?.name ?? 'Add timed media',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          clip == null
              ? 'Video, GIF or still image'
              : overlay
              ? '${(start / 1e6).toStringAsFixed(2)}–${((start + clip.durationUs) / 1e6).toStringAsFixed(2)} s'
              : 'Media track',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing:
            edit != null &&
                clip != null &&
                (overlay || widget.onMediaTransform != null)
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onMediaTransform != null)
                    IconButton(
                      tooltip: 'Transform ${clip.name}',
                      icon: const TipIcon(Icons.open_with),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onMediaTransform!(clip.id);
                      },
                    ),
                  if (overlay)
                    IconButton(
                      tooltip:
                          '${clip.overlayHidden ? 'Show' : 'Hide'} ${clip.name}',
                      icon: TipIcon(
                        clip.overlayHidden
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: () {
                        setState(
                          () => doc.setVideoEdit(
                            edit.replace(index, clip.toggleOverlayVisibility()),
                          ),
                        );
                        widget.onChanged();
                      },
                    ),
                ],
              )
            : const TipIcon(Icons.chevron_right),
        onTap: () {
          Navigator.pop(context);
          if (clip != null && widget.onMediaClip != null) {
            widget.onMediaClip!(clip.id);
          } else {
            widget.onMediaTrack?.call();
          }
        },
      );
      if (!reorderable || clip == null) return tile;
      return DragTarget<VideoClip>(
        onWillAcceptWithDetails: (details) => details.data.id != clip.id,
        onAcceptWithDetails: (details) {
          final current = doc.videoEdit;
          if (current == null) return;
          final from = current.clips.indexWhere((c) => c.id == details.data.id);
          final to = current.clips.indexWhere((c) => c.id == clip.id);
          if (from < current.sequenceLength ||
              to < current.sequenceLength ||
              from == to)
            return;
          final source = current.clips[from];
          final anchor = current.clips[to].abovePaintLayer;
          final aligned = source.abovePaintLayer == anchor
              ? current
              : current.replace(from, source.placedAbove(anchor));
          setState(() => doc.setVideoEdit(aligned.move(from, to)));
          widget.onChanged();
        },
        builder: (_, candidates, _) => ColoredBox(
          color: candidates.isEmpty
              ? Colors.transparent
              : dropColor.withValues(alpha: .2),
          child: tile,
        ),
      );
    }

    final anchors = <String?, List<int>>{};
    final paintIds = {for (var i = 0; i < doc.layerCount; i++) doc.layerId(i)};
    if (edit != null && widget.onMediaClip != null) {
      for (int i = edit.clips.length - 1; i >= edit.sequenceLength; i--) {
        final id = edit.clips[i].abovePaintLayer;
        (anchors[paintIds.contains(id) ? id : null] ??= []).add(i);
      }
    }
    Widget paintRow(int i) {
      final child = row(i);
      if (picking || anchors.isEmpty) return child;
      Widget dropHalf(bool above) {
        final anchor = above
            ? doc.layerId(i)
            : (i > 0 ? doc.layerId(i - 1) : null);
        return Expanded(
          child: DragTarget<VideoClip>(
            onWillAcceptWithDetails: (details) =>
                details.data.abovePaintLayer != anchor,
            onAcceptWithDetails: (details) {
              final current = doc.videoEdit;
              if (current == null) return;
              final from = current.clips.indexWhere(
                (c) => c.id == details.data.id,
              );
              if (from < current.sequenceLength) return;
              setState(
                () => doc.setVideoEdit(
                  current.replace(
                    from,
                    current.clips[from].placedAbove(anchor),
                  ),
                ),
              );
              widget.onChanged();
            },
            builder: (_, candidates, _) => IgnorePointer(
              child: Align(
                alignment: above ? Alignment.topCenter : Alignment.bottomCenter,
                child: candidates.isEmpty
                    ? null
                    : Container(height: 3, color: dropColor),
              ),
            ),
          ),
        );
      }

      return Stack(
        children: [
          child,
          Positioned.fill(
            child: Column(children: [dropHalf(true), dropHalf(false)]),
          ),
        ],
      );
    }

    final entries = <({int index, bool media})>[
      for (int i = doc.layerCount - 1; i >= 0; i--) ...[
        for (final m in anchors[doc.layerId(i)] ?? const <int>[])
          (index: m, media: true),
        (index: i, media: false),
      ],
      for (final m in anchors[null] ?? const <int>[]) (index: m, media: true),
      if (widget.onMediaTrack != null &&
          (edit == null || edit.sequenceLength > 0))
        (index: edit?.indexAt(doc.videoPositionUs) ?? 0, media: true),
    ];
    Widget entry(int i) => entries[i].media
        ? (picking ? const SizedBox.shrink() : mediaRow(entries[i].index))
        : paintRow(entries[i].index);
    final order = _order;
    final contents = order != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  actionIcon(
                    'Cancel arranging',
                    const TipIcon(Icons.close),
                    () => _endArrange(false),
                  ),
                  const Expanded(
                    child: Text('Arrange layers', textAlign: TextAlign.center),
                  ),
                  actionIcon(
                    'Save order',
                    const TipIcon(Icons.check),
                    () => _endArrange(true),
                  ),
                ],
              ),
              Flexible(
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  shrinkWrap: true,
                  scrollController: scroll,
                  padding: EdgeInsets.zero,
                  itemCount: order.length,
                  onReorderItem: (a, b) =>
                      setState(() => order.insert(b, order.removeAt(a))),
                  itemBuilder: (_, index) {
                    final unit = order[index];
                    return Stack(
                      key: ValueKey(doc.layerId(unit.first)),
                      alignment: Alignment.centerRight,
                      children: [
                        IgnorePointer(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final i in unit) ...[
                                for (final media
                                    in anchors[doc.layerId(i)] ?? const <int>[])
                                  mediaRow(media),
                                row(i),
                              ],
                            ],
                          ),
                        ),
                        ReorderableDragStartListener(
                          index: index,
                          child: Container(
                            key: ValueKey('drag-$index'),
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: canvasControlSurface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const TipIcon(Icons.drag_handle),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!cramped) ...[header, actions, ...feedback],
              Flexible(
                child: cramped
                    ? ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: [
                          header,
                          actions,
                          ...feedback,
                          for (int i = 0; i < entries.length; i++) entry(i),
                          footer,
                        ],
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        controller: scroll,
                        padding: EdgeInsets.zero,
                        itemCount: entries.length,
                        itemBuilder: (_, index) => entry(index),
                      ),
              ),
              if (!cramped) footer else if (pinActions) footerActions,
            ],
          );
    final panel = Theme(
      data: Theme.of(context).copyWith(
        brightness: Brightness.dark,
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: const Color(0xffdedce0),
            disabledForegroundColor: const Color(0xff59595f),
          ),
        ),
      ),
      child: PopScope(
        canPop: !importing && !picking && order == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && _clipping != null) _finishClip();
          if (!popped && _order != null) _endArrange(false);
        },
        child: AbsorbPointer(absorbing: importing, child: contents),
      ),
    );
    return ClipRRect(
      clipper: _ControlClip(_focusedControl),
      child: ChromeIsland(
        key: const ValueKey('layers-palette'),
        // Preserve the keyed rows when a resizable window crosses the
        // phone breakpoint while a blend preview is open.
        child: ValueListenableBuilder<Rect?>(
          valueListenable: _focusedControl,
          child: panel,
          builder: (_, track, child) => Material(
            animationDuration: Duration.zero,
            color: phone && track == null
                ? const Color(0xe6222328)
                : Colors.transparent,
            child: child!,
          ),
        ),
      ),
    );
  }
}

class _InlineLayerName extends StatefulWidget {
  const _InlineLayerName({
    super.key,
    required this.name,
    required this.color,
    required this.onCommit,
  });

  final String name;
  final Color color;
  final ValueChanged<String> onCommit;

  @override
  State<_InlineLayerName> createState() => _InlineLayerNameState();
}

class _InlineLayerNameState extends State<_InlineLayerName> {
  late final _text = TextEditingController(text: widget.name);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(_InlineLayerName oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && oldWidget.name != widget.name)
      _text.text = widget.name;
  }

  void _focusChanged() {
    if (_focus.hasFocus) return;
    final name = _text.text.trim();
    widget.onCommit(name.isEmpty ? widget.name : name);
  }

  @override
  void dispose() {
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Rename layer',
    child: TextField(
      controller: _text,
      focusNode: _focus,
      autofocus: true,
      textInputAction: TextInputAction.done,
      inputFormatters: [LengthLimitingTextInputFormatter(80)],
      onTapOutside: (_) => _focus.unfocus(),
      onEditingComplete: _focus.unfocus,
      cursorColor: _LayerControlsState.accent,
      style: TextStyle(
        color: widget.color,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      decoration: const InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
      ),
    ),
  );
}

class _LayerDragGesture extends StatefulWidget {
  const _LayerDragGesture({
    required this.start,
    required this.dragging,
    required this.select,
    required this.child,
  });

  final void Function(ScrollableState, PointerDownEvent) start;
  final bool dragging;
  final VoidCallback select;
  final Widget child;

  @override
  State<_LayerDragGesture> createState() => _LayerDragGestureState();
}

class _LayerDragGestureState extends State<_LayerDragGesture> {
  PointerDownEvent? down;
  double swipe = 0;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) => down ??= event,
      onPointerUp: (event) {
        if (down?.pointer == event.pointer) down = null;
      },
      onPointerCancel: (event) {
        if (down?.pointer == event.pointer) down = null;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPressStart: (_) {
          if (down case final event?) {
            widget.start(Scrollable.of(context), event);
          }
        },
        onHorizontalDragUpdate: (details) => setState(() {
          swipe = math.max(0, swipe + details.delta.dx);
        }),
        onHorizontalDragEnd: (_) {
          final select = swipe >= 34;
          setState(() => swipe = 0);
          if (select) widget.select();
        },
        onHorizontalDragCancel: () => setState(() => swipe = 0),
        child: Transform.translate(
          offset: Offset(math.min(34, swipe), 0),
          child: Opacity(
            opacity: widget.dragging ? .55 : 1,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
