import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';

import 'video_renderer.dart';
import 'soundtrack.dart';
import 'clip_strip.dart';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/gestures.dart'
    show
        DragStartBehavior,
        GestureDisposition,
        HitTestResult,
        OneSequenceGestureRecognizer,
        PointerDeviceKind;
import 'package:flutter/rendering.dart' show BoxHitTestEntry, RenderMetaData;
import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'frame_rate.dart';
import 'tip_icon.dart';
import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'studio_icon.dart';
import 'package:flutter/scheduler.dart';
import 'frame_thumbnail.dart';
import 'media_import.dart';
import 'sketch.dart';

part 'motion_panel.dart';
part 'media_lane.dart';
part 'timeline_controls.dart';

class _FrameChipId extends ValueKey<String> {
  const _FrameChipId(super.value, this.index);
  final int index;
}

class TimelinePanel extends StatefulWidget {
  const TimelinePanel({
    super.key,
    required this.doc,
    required this.change,
    required this.preview,
    required this.playing,
    this.landscape = false,
    this.bottomDocked = false,
    this.thumbnails,
    this.editClips,
    this.recordMotion,
    this.close,
  });
  final bool landscape, bottomDocked;
  final Sketch doc;
  final FrameThumbnailCache? thumbnails;
  final VoidCallback change, preview;
  final ValueChanged<BuildContext>? editClips;
  final VoidCallback? close;
  final Future<bool> Function(int, RecordingTiming)? recordMotion;
  final ValueChanged<bool> playing;
  @override
  State<TimelinePanel> createState() => TimelinePanelState();
}

class TimelinePanelState extends State<TimelinePanel>
    with TickerProviderStateMixin, _MediaEditing {
  late final Ticker ticker = createTicker(onTick);
  int startTick = 0, videoStart = 0;
  bool expanded = false, scrubber = true, motion = false;
  final _stripKey = PageStorageKey(Object());
  late final _extent = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 210),
  )..addStatusListener((status) {
      if (status == AnimationStatus.dismissed) setState(() {});
    });
  final _bodyKey = GlobalKey();
  bool _draggingSize = false;

  // Keep the controller linear so a drag can take over a tap animation
  // without remapping its current on-screen position.
  void _settleSize(bool open) {
    setState(() {
      _draggingSize = false;
      expanded = open;
      if (!open) _finishEdit();
      if (MediaQuery.disableAnimationsOf(context)) {
        _extent.value = open ? 1 : 0;
      } else if (open) {
        _extent.animateTo(1, curve: Curves.easeInOutCubic);
      } else {
        _extent.animateBack(0, curve: Curves.easeInOutCubic);
      }
    });
  }

  double get _openingSign => widget.bottomDocked ? -1 : 1;

  double get _travel {
    final body = _bodyKey.currentContext?.size;
    final video = doc.videoEdit != null;
    final roomy = MediaQuery.sizeOf(context).shortestSide >= 600;
    // The clip lays its child out at full height, even midway through a drag.
    // Only the first movement out of compact mode needs an estimate.
    if (body != null) return body.height + (video ? (roomy ? 16 : 0) : 4);
    if (video) return widget.landscape ? 78 : 160;
    final inline = context.size!.width >= (widget.landscape ? 500 : 600);
    return (roomy ? 64.0 : 58.0) + (!inline && doc.totalTicks > 1 ? 32 : 0);
  }

  void _dragSize(DragUpdateDetails event) {
    final hadDetails = _details;
    _extent.value += _openingSign * event.primaryDelta! / _travel;
    if (!hadDetails && _details) setState(() {});
  }

  // Keep one full-size strip mounted until the closing clip reaches zero.
  bool get _details => !_extent.isDismissed || (expanded && !_draggingSize);

  Widget _reveal(Widget child) => AnimatedBuilder(
    animation: _extent,
    child: KeyedSubtree(key: _bodyKey, child: child),
    builder: (_, content) {
      final hidden = !_extent.isCompleted;
      return ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: _extent.value,
          child: ExcludeFocus(
            excluding: hidden,
            child: ExcludeSemantics(
              excluding: hidden,
              child: IgnorePointer(ignoring: hidden, child: content),
            ),
          ),
        ),
      );
    },
  );

  Set<String>? _marked;
  int? _rangeAnchor;

  // A stationary long press marks an endpoint. Dragging still moves the block.
  // A tapped frame follows the canvas. Only explicit range holds pin edit bounds.
  bool _singleOpen = false;
  (int, int)? _range;
  (int, int)? get _selection =>
      _singleOpen ? (doc.selectedFrame, doc.selectedFrame) : _range;
  int? _endpoint;
  int? _durationPreview, _fpsPreview, _liveFps;
  int _initialRate = 0;
  (int, int) _savedOnion = (1, 1);
  bool get _onionEnabled => doc.onionBefore > 0 || doc.onionAfter > 0;
  final _rateOverlay = OverlayPortalController();
  final _rateAnchor = LayerLink();
  (Duration, double)? _sample;

  bool get hasFrameMenu =>
      _details &&
      (_selection != null || _chosen.isNotEmpty) &&
      !motion &&
      !running;

  void dismissFrameMenu() {
    if (_chosen.isNotEmpty) {
      _switch(_Lane.drawing);
      return;
    }
    if (_selection == null) return;
    setState(_clearSelection);
  }

  void _clearSelection() {
    _singleOpen = false;
    _range = null;
    _endpoint = null;
    _durationPreview = null;
  }

  void _markEndpoint(int index) {
    final anchor = _endpoint;
    setState(() {
      _loop = null;
      _endpoint = anchor == null ? index : null;
      _singleOpen = false;
      _range = anchor == null
          ? (index, index)
          : (math.min(anchor, index), math.max(anchor, index));
    });
  }

  void _commit(bool changed) {
    if (!changed) return;
    _playhead.value = null;
    setState(() {
      _clearSelection();
      _loop = null;
    });
    widget.change();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealFrame(doc.selectedFrame);
    });
  }

  void _duplicate() {
    final range = _selection;
    _commit(
      range == null
          ? doc.addFrame(duplicate: true)
          : doc.duplicateFrames(range.$1, range.$2),
    );
  }

  void _sampleSpeed(double tick) {
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final previous = _sample;
    if (previous != null) {
      final micros = (now - previous.$1).inMicroseconds;
      if (micros < 40000) return;
      _liveFps = ((tick - previous.$2).abs() * 1000000 / micros).round();
    }
    _sample = (now, tick);
  }

  Future<void> _editRate() async {
    final rate = await showDialog<int>(
      context: context,
      builder: (_) => _TimelineNumber('Frames per second', doc.fps, 60),
    );
    if (mounted && rate != null && doc.setFps(rate)) {
      setState(() {});
      widget.change();
    }
  }

  Widget _rateButton() {
    final rate = _liveFps ?? doc.fps;
    return CompositedTransformTarget(
      link: _rateAnchor,
      child: OverlayPortal(
        controller: _rateOverlay,
        overlayChildBuilder: (_) => IgnorePointer(
          child: Align(
            alignment: Alignment.topLeft,
            child: CompositedTransformFollower(
              link: _rateAnchor,
              showWhenUnlinked: false,
              targetAnchor: Alignment.topCenter,
              followerAnchor: Alignment.bottomCenter,
              offset: const Offset(0, -4),
              child: ChromeIsland(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    '${_fpsPreview ?? doc.fps} FPS',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        child: GestureDetector(
          key: const ValueKey('timeline-fps'),
          behavior: HitTestBehavior.opaque,
          onTap: running ? null : _editRate,
          onLongPressStart: running
              ? null
              : (_) => setState(() {
                  _rateOverlay.show();
                  _initialRate = doc.fps;
                  _fpsPreview = doc.fps;
                }),
          onLongPressMoveUpdate: running
              ? null
              : (d) => setState(() {
                  _fpsPreview =
                      (_initialRate - (d.localOffsetFromOrigin.dy / 6).round())
                          .clamp(1, 60);
                }),
          onLongPressCancel: () {
            _rateOverlay.hide();
            setState(() => _fpsPreview = null);
          },
          onLongPressEnd: running
              ? null
              : (_) {
                  _rateOverlay.hide();
                  final value = _fpsPreview;
                  setState(() => _fpsPreview = null);
                  if (value != null && doc.setFps(value)) widget.change();
                },
          child: SizedBox(
            width: 76,
            height: 42,
            child: Center(
              child: FittedBox(
                child: Text(
                  '$rate FPS',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _fpsPreview != null || _liveFps != null
                        ? canvasAccent
                        : Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _playMode(BuildContext anchor) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final box = anchor.findRenderObject()! as RenderBox;
    final mode = await showMenu<PlaybackMode>(
      context: context,
      position: RelativeRect.fromRect(
        MatrixUtils.transformRect(
          box.getTransformTo(overlay),
          Offset.zero & box.size,
        ),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final m in PlaybackMode.values)
          CheckedPopupMenuItem(
            value: m,
            checked: m == doc.playbackMode,
            child: Text(switch (m) {
              PlaybackMode.loop => 'Loop',
              PlaybackMode.once => 'Once',
              PlaybackMode.pingPong => 'Ping-pong',
            }),
          ),
      ],
    );
    if (mounted && mode != null && doc.setPlaybackMode(mode)) {
      _playhead.value = null;
      widget.change();
    }
  }

  Widget _frameMenu(int first, int last) {
    final count = last - first + 1;
    final hold = doc.frameHoldTicks(first);
    final busy = loadingDrawing || draggedFrame != null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const SizedBox(width: 8),
          Text(
            _endpoint != null
                ? 'Hold last frame'
                : count == 1
                ? 'Frame ${first + 1}'
                : '$count frames',
          ),
          if (count == 1)
            IconButton(
              tooltip: 'Insert blank after frame',
              icon: const TipIcon(Icons.add_box_outlined),
              onPressed: busy
                  ? null
                  : () => _commit(doc.addFrame(after: first)),
            ),
          if (_endpoint == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '×${_durationPreview ?? hold}',
                style: const TextStyle(color: canvasAccent),
              ),
            ),
          IconButton(
            tooltip: count == 1 ? 'Delete frame' : 'Delete $count frames',
            icon: const TipIcon(Icons.delete_outline, color: canvasAccent),
            onPressed: busy || count == doc.frameCount
                ? null
                : () => _commit(
                    doc.deleteFrames({
                      for (var i = first; i <= last; i++) doc.frameId(i),
                    }),
                  ),
          ),
          IconButton(
            tooltip: 'Clear frame selection',
            onPressed: dismissFrameMenu,
            icon: const TipIcon(Icons.close),
          ),
        ],
      ),
    );
  }

  double _holdDrag = 0;
  Offset? _railOrigin;

  int _displayHold(int i) {
    final range = _selection;
    if (_durationPreview != null &&
        range != null &&
        i >= range.$1 &&
        i <= range.$2) {
      return _durationPreview!;
    }
    return doc.frameHoldTicks(i);
  }

  Widget _durationHandle(int first, int last) {
    final hold = doc.frameHoldTicks(first);
    void finish(int? value) {
      setState(() => _durationPreview = null);
      if (value != null && doc.setFrameDurations(first, last, value)) {
        widget.change();
      }
    }

    return PositionedDirectional(
      end: 0,
      top: 0,
      bottom: 0,
      width: math.min(21.0, _chipWidth * .42),
      child: Semantics(
        label: 'Frame duration',
        value: '${_durationPreview ?? hold} ticks',
        increasedValue: hold < 600 ? '${hold + 1} ticks' : null,
        decreasedValue: hold > 1 ? '${hold - 1} ticks' : null,
        onIncrease: hold < 600 ? () => finish(hold + 1) : null,
        onDecrease: hold > 1 ? () => finish(hold - 1) : null,
        child: GestureDetector(
          key: const ValueKey('frame-duration'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (_) {
            _holdDrag = 0;
            setState(() => _durationPreview = hold);
          },
          onHorizontalDragUpdate: (d) {
            _holdDrag += d.primaryDelta!;
            final step = _exposures && hold <= 5 ? _chipWidth : 12.0;
            final next = (hold + (_holdDrag / step).round()).clamp(1, 600);
            if (next != _durationPreview)
              setState(() => _durationPreview = next);
          },
          onHorizontalDragEnd: (_) => finish(_durationPreview),
          onHorizontalDragCancel: () => finish(null),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Container(
              width: 13,
              height: 32,
              decoration: BoxDecoration(
                color: canvasAccent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.drag_indicator,
                color: Colors.white,
                size: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _exposures = true;
  RangeValues? _loop;

  // Preview bounds are inclusive frame numbers. Convert to ticks at playback
  // so editing a hold never leaves an endpoint in the middle of a drawing.
  (int, int)? get _loopTicks {
    final selection = _selection;
    if (selection != null &&
        selection.$1 != selection.$2 &&
        doc.videoEdit == null) {
      return (doc.tickAtFrame(selection.$1), doc.tickAtFrame(selection.$2 + 1));
    }
    final range = _loop;
    if (range == null || doc.videoEdit != null) return null;
    return (
      doc.tickAtFrame(range.start.round()),
      doc.tickAtFrame(range.end.round() + 1),
    );
  }

  double _frameWidth(int i) => _exposures && _details && doc.videoEdit == null
      ? _chipWidth * _displayHold(i).clamp(1, 5)
      : _chipWidth;

  void _beginSelection() {
    _frameRequest = null;
    _loadingFrame = null;
    _nextDecode = null;
    setState(() {
      _clearSelection();
      _marked = {};
      _rangeAnchor = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealFrame(doc.selectedFrame);
    });
  }

  void _deleteMarked() {
    if (!doc.deleteFrames(_marked!)) return;
    _playhead.value = null;
    setState(() => _marked = null);
    widget.change();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealFrame(doc.selectedFrame);
    });
  }

  @override
  void didUpdateWidget(TimelinePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.doc != doc) {
      _finishEdit();
      _lane = null;
      _marked = null;
      _manualWidth = null;
      _fitAll = false;
    }
    if (oldWidget.doc != doc || doc.videoEdit != null || (_selection?.$2 ?? -1) >= doc.frameCount) {
      _clearSelection();
    }
    if (oldWidget.doc != doc || doc.videoEdit != null || doc.frameCount < 2 ||
        (_loop?.end ?? -1) >= doc.frameCount) {
      _loop = null;
    }
    if (_marked != null) {
      _marked!.retainAll({for (var i = 0; i < doc.frameCount; i++) doc.frameId(i)});
      if (_rangeAnchor != null && _rangeAnchor! >= doc.frameCount) _rangeAnchor = null;
    }
  }

  final _motionKey = GlobalKey<_MotionPanelState>();

  void finishMotion() {
    final panel = _motionKey.currentState;
    if (panel != null && panel.running) panel.stop();
  }
  double? scrubTick;
  final _playhead = ValueNotifier<int?>(null);
  int get _currentTick {
    final tick = _playhead.value;
    if (tick != null && doc.frameAtPlaybackTick(tick) == doc.selectedFrame) {
      return tick;
    }
    return doc.tickAtFrame(doc.selectedFrame);
  }
  static const _stripPadding = 8.0;
  bool get _roomy => _details && MediaQuery.sizeOf(context).shortestSide >= 600;
  double get _chipHeight => _roomy ? 54 : 48;
  // Default sizing preserves readable previews. At the pinch-out limit the
  // whole sequence stays in view, even as the user adds or removes frames.
  static const _appendWidth = 48.0;
  double? _manualWidth;
  bool _fitAll = false;
  double _fitWidth = 0;
  double _startWidth = 0, _anchorUnits = 0;
  int _anchorGaps = 0;

  bool get _drawingStrip =>
      _details && doc.videoEdit == null && _marked == null;
  double get _chipWidth {
    if (!_drawingStrip) return _chipHeight;
    return _manualWidth ??
        (_fitAll ? _fitWidth : math.max(_fitWidth, _chipHeight));
  }

  double get _normalGap => _roomy ? 6 : 4;
  double get _chipGap => math.min(_normalGap, _chipWidth * .12);

  double _widthToFit(double viewport) {
    final available = math.max(
      1.0,
      viewport - 2 * _stripPadding - _appendWidth,
    );
    final count = doc.frameCount;
    var units = count;
    if (_exposures && doc.totalTicks != count) {
      // Use committed holds while a grip is moving so its scale stays steady.
      units = 0;
      for (var i = 0; i < count; i++) {
        units += doc.frameHoldTicks(i).clamp(1, 5);
      }
    }
    // One gap per frame, including the gap before the append button.
    return math.max(
      (available - _normalGap * count) / units,
      available / (units + .12 * count),
    );
  }

  void _startPinch(double center) {
    _startWidth = _chipWidth;
    // Keep the gaps out of the scaling calculation. They stay at their
    // normal size until the previews are too narrow for that spacing.
    final position = _frameStrip.offset + center - _stripPadding;
    var x = 0.0;
    _anchorGaps = 0;
    while (_anchorGaps < doc.frameCount) {
      x += _frameWidth(_anchorGaps) + _chipGap;
      if (x > position) break;
      _anchorGaps++;
    }
    _anchorUnits = (position - _anchorGaps * _chipGap) / _startWidth;
  }

  void _updatePinch(double center, double scale) {
    final requested = _startWidth * scale;
    final fit = scale <= 1 && requested <= _fitWidth + .001;
    final width = fit
        ? null
        : math.min(
            requested,
            math.max(_startWidth, math.max(_chipHeight, _fitWidth) * 3),
          );
    if (_manualWidth != width || _fitAll != fit) {
      setState(() {
        _manualWidth = width;
        _fitAll = fit;
      });
    }
    final target = fit
        ? 0.0
        : _stripPadding +
              _anchorUnits * _chipWidth +
              _anchorGaps * _chipGap -
              center;
    // The resized list has its new scroll limits only after layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_frameStrip.hasClients ||
          !_drawingStrip ||
          _manualWidth != width)
        return;
      final position = _frameStrip.position;
      final offset = target.clamp(0.0, position.maxScrollExtent);
      if (position.pixels != offset) _frameStrip.jumpTo(offset);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  final _frameStrip = ScrollController();
  (double, int, double)? _stripLayout;

  // Rotation and expanding the timeline can both change the width available
  // for frames. Follow the active frame after layout, never during a free scroll.
  bool _onStripMetrics(ScrollMetricsNotification event) {
    final layout = (event.metrics.viewportDimension, doc.frameCount, _chipHeight);
    if (_stripLayout != layout) {
      _stripLayout = layout;
      if (draggedFrame == null && doc.mediaDrawingActive) {
        _revealFrame(doc.selectedFrame);
      }
    }
    return false;
  }

  void _revealFrame(int index) {
    if (!_frameStrip.hasClients) return;
    final position = _frameStrip.position;
    if (!position.hasContentDimensions) return;
    var start = _stripPadding + index * (_chipWidth + _chipGap);
    if (_exposures && _details && doc.videoEdit == null) {
      for (int i = 0; i < index; i++) {
        start += _frameWidth(i) - _chipWidth;
      }
    }
    final end = start + _frameWidth(index);
    final offset = position.pixels;
    final target = start < offset ? start : math.max(offset, end - position.viewportDimension);
    if (target != offset) {
      _frameStrip.jumpTo(target.clamp(position.minScrollExtent, position.maxScrollExtent));
    }
  }

  void _showVideoSeek(bool changed, VoidCallback update) {
    if (!changed) return;
    if (doc.mediaDrawingActive) _revealFrame(doc.selectedFrame);
    update();
  }

  String? draggedFrame, dropFrame;
  Offset? dragPoint;
  EdgeDraggingAutoScroller? dragScroll;

  _FrameChipId? frameAt(Offset global) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, global, View.of(context).viewId);
    for (final entry in hit.path.whereType<BoxHitTestEntry>()) {
      if (entry.target case final RenderMetaData box) {
        if (box.metaData case final _FrameChipId id) return id;
      }
    }
    return null;
  }

  void updateDrop() {
    final point = dragPoint, scroller = dragScroll;
    if (!mounted || point == null || scroller == null) return;
    final id = frameAt(point)?.value;
    final next = id == draggedFrame ? null : id;
    if (dropFrame != next) setState(() => dropFrame = next);
    final box = scroller.scrollable.context.findRenderObject()! as RenderBox;
    scroller.startAutoScrollIfNecessary(
      Rect.fromCenter(
        center: point,
        width: math.min(88, box.size.width),
        height: 1,
      ),
    );
  }

  void leaveDrop() {
    dragPoint = null;
    dragScroll?.stopAutoScroll();
    if (mounted && dropFrame != null) setState(() => dropFrame = null);
  }

  void endDrop() {
    leaveDrop();
    dragScroll = null;
    if (mounted && draggedFrame != null) setState(() => draggedFrame = null);
  }

  Future<void> _onionSettings(BuildContext anchor) async {
    final original = (doc.onionBefore, doc.onionAfter, doc.onionOpacity);
    await showEditorPanel<void>(
      context,
      anchor: anchor,
      size: const Size(350, 370),
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          void preview(int before, int after, double opacity) {
            if ((before, after, opacity) ==
                (doc.onionBefore, doc.onionAfter, doc.onionOpacity))
              return;
            doc.setOnionSettings(before, after, opacity);
            widget.preview();
            update(() {});
          }
          Widget count(String name, int value, ValueChanged<int> change) => Row(
            children: [
              Expanded(child: Text(name)),
              IconButton(
                tooltip: 'Fewer ${name.toLowerCase()}',
                icon: const TipIcon(Icons.remove),
                onPressed: value == 0 ? null : () => change(value - 1),
              ),
              Text('$value'),
              IconButton(
                tooltip: 'More ${name.toLowerCase()}',
                icon: const TipIcon(Icons.add),
                onPressed: value == 6 ? null : () => change(value + 1),
              ),
            ],
          );
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Onion skins',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Semantics(
                        label: 'Show onion skins',
                        child: Switch(
                          value: doc.onionBefore > 0 || doc.onionAfter > 0,
                          onChanged: (enabled) => preview(
                            enabled ? 1 : 0,
                            enabled ? 1 : 0,
                            doc.onionOpacity,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Done',
                        onPressed: () => Navigator.pop(context),
                        icon: const TipIcon(Icons.check),
                      ),
                    ],
                  ),
                  count(
                    'Previous frames',
                    doc.onionBefore,
                    (n) => preview(n, doc.onionAfter, doc.onionOpacity),
                  ),
                  count(
                    'Next frames',
                    doc.onionAfter,
                    (n) => preview(doc.onionBefore, n, doc.onionOpacity),
                  ),
                  Row(
                    children: [
                      const Text('Opacity'),
                      Expanded(
                        child: FineSlider(
                          value: doc.onionOpacity,
                          semanticFormatterCallback: (v) =>
                              '${(v * 100).round()}%',
                          onChanged: (v) =>
                              preview(doc.onionBefore, doc.onionAfter, v),
                        ),
                      ),
                      Text('${(doc.onionOpacity * 100).round()}%'),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted &&
        original != (doc.onionBefore, doc.onionAfter, doc.onionOpacity))
      widget.change();
  }
  FrameThumbnailCache? _localThumbnails;
  FrameThumbnailCache get thumbnails =>
      widget.thumbnails ?? (_localThumbnails ??= FrameThumbnailCache());
  Sketch get doc => widget.doc;
  bool get running => ticker.isActive;
  Object? _frameRequest;
  String? _loadingFrame;
  bool get loadingDrawing => _loadingFrame != null;
  double get _scrubberPosition {
    if (scrubTick case final position?) return position;
    final tick = _playhead.value;
    if (!running && tick != null && _loadingFrame == doc.frameId(doc.frameAtPlaybackTick(tick))) {
      return doc.playbackPosition(tick).toDouble();
    }
    return doc.playbackPosition(_currentTick).toDouble();
  }
  VoidCallback? _afterFrame;
  bool _decodingFrame = false;
  VoidCallback? _nextDecode;

  void showFrame(int index, VoidCallback changed, {bool playback = false, bool last = false}) {
    final source = doc, id = source.frameId(index);
    if (_loadingFrame != null && (playback || _loadingFrame == id)) {
      if (!playback) _afterFrame = changed;
      return;
    }
    _afterFrame = changed;
    if (_loadingFrame == null && index == source.selectedFrame) {
      if (last) stop();
      return;
    }
    final previous = source.frameId(source.selectedFrame);
    final request = _frameRequest = Object();
    _loadingFrame = null;
    _nextDecode = null;
    bool current() => mounted && identical(doc, source) && _frameRequest == request &&
        index < source.frameCount && source.frameId(index) == id &&
        source.frameId(source.selectedFrame) == previous;
    void display() {
      if (!current()) return;
      if (source.selectFrame(index)) _afterFrame?.call();
      if (last) stop();
    }

    if (index == source.selectedFrame) {
      if (last) stop();
      return;
    }
    void prepare() {
      if (!current()) {
        if (_frameRequest == request) _loadingFrame = null;
        return;
      }
      final loading = source.prepareFrame(index, current);
      if (loading == null) {
        _loadingFrame = null;
        display();
        return;
      }
      _decodingFrame = true;
      loading.then((_) {
        if (_frameRequest == request) _loadingFrame = null;
        display();
      }, onError: (Object error, StackTrace stack) {
        if (_frameRequest == request) _loadingFrame = null;
        if (!current()) return;
        if (running) stop();
        setState(() {});
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not load animation frame: $error')),
        );
      }).whenComplete(() {
        _decodingFrame = false;
        final next = _nextDecode;
        _nextDecode = null;
        next?.call();
      });
    }

    _loadingFrame = id;
    if (_decodingFrame) {
      // A worker can finish its current tile batch. Keep just the newest
      // destination when the finger crosses several frames in that time.
      _nextDecode = prepare;
    } else {
      prepare();
    }
  }

  void pausePlayback() {
    if (doc.guides.recording) return;
    finishMotion();
    if (running && !doc.liveRecording) stop();
  }

  void stop() {
    _sound.stop();
    _audioTailStart = null;
    _startDelay = Duration.zero;
    _frameRequest = null;
    _loadingFrame = null;
    _nextDecode = null;
    ticker.stop();
    doc.guides.seek(null);
    _revealFrame(doc.selectedFrame);
    doc.stopLiveRecording();
    widget.playing(false);
    widget.change();
  }

  Duration? _startDelay = Duration.zero;
  void onTick(Duration elapsed) {
    if (_startDelay == null) {
      // Avoid losing the attack of a short sound to the initial decode.
      if (_sound.preparingCycle && elapsed.inMilliseconds < 1500) return;
      _startDelay = elapsed;
    }
    elapsed -= _startDelay!;
    if (doc.liveRecording) {
      if (doc.advanceLiveRecording(elapsed)) widget.preview();
      if (doc.selectedFrame >= 9999) stop();
      return;
    }
    if (_audioTailStart case final start?) {
      final time = start + elapsed.inMicroseconds;
      final end = doc.sounds.fold(_end, (v, e) => math.max(v, e.end));
      if (time >= end) {
        _cursor = end - 1;
        stop();
      } else {
        setState(() => _cursor = time);
        _seekArtwork(math.min(time, _end - 1));
        _sound.follow(time);
      }
      return;
    }
    if (_recorder != null && _recordAt + elapsed.inMicroseconds >= _end) {
      _seekArtwork(_end - 1);
      stop();
      return;
    }
    if (doc.videoEdit case final media?) {
      final time = videoStart + elapsed.inMicroseconds;
      final mode = doc.playbackMode;
      if (_recorder == null) {
        final ping = mode == PlaybackMode.pingPong && media.durationUs > 1;
        _sound.follow(
          ping
              ? time % (2 * (media.durationUs - 1))
              : mode.position(time, media.durationUs),
        );
      }
      if (doc.seekVideo(mode.position(time, media.durationUs))) widget.preview();
      if (mode == PlaybackMode.once && time >= media.durationUs - 1) stop();
      return;
    }
    var tick = startTick + elapsed.inMicroseconds * doc.fps ~/ 1000000;
    final loop = _loopTicks;
    if (loop != null) {
      final (first, end) = loop;
      tick = first + (tick - first) % (end - first);
    }
    if (_recorder == null) {
      final ping =
          doc.playbackMode == PlaybackMode.pingPong && doc.totalTicks > 1;
      final us =
          (ping
              ? tick % (2 * (doc.totalTicks - 1))
              : doc.playbackPosition(tick)) *
          1000000 ~/
          doc.fps;
      final sub = (elapsed.inMicroseconds * doc.fps % 1000000) ~/ doc.fps;
      _sound.follow(us + sub);
    }
    if (audio && _details && tick != _playhead.value) setState(() {});
    _playhead.value = tick;
    if (doc.guides.takes.isNotEmpty) doc.guides.seek(doc.playbackPosition(tick) * 1000000 ~/ doc.fps);
    showFrame(doc.frameAtPlaybackTick(tick), widget.preview,
      playback: true, last: loop == null && doc.playbackMode == PlaybackMode.once && tick >= doc.totalTicks);
  }

  void play() {
    if (running) {
      stop();
      return;
    }
    if (audio &&
        _recorder == null &&
        doc.sounds.any((s) => s.end > _end) &&
        doc.playbackMode != PlaybackMode.pingPong) {
      final at = _cursor ?? _now;
      final last = doc.sounds.fold(_end, (v, e) => math.max(v, e.end));
      _audioTailStart = at >= last - 1 ? 0 : at;
    } else {
      _audioTailStart = null;
    }
    _cursor = null;
    videoStart =
        doc.videoEdit != null &&
            doc.videoPositionUs >= doc.videoEdit!.durationUs - 1
        ? 0
        : doc.videoPositionUs;
    startTick =
        doc.playbackMode == PlaybackMode.once &&
            _currentTick >= doc.totalTicks - 1
        ? 0
        : _currentTick;
    if (_loopTicks case (final first, final end)) {
      final current = doc.playbackPosition(_currentTick);
      startTick = current >= first && current < end ? current : first;
    }
    _sound.stop();
    _startDelay = _recorder == null && _sound.preparingCycle ? null : Duration.zero;
    widget.playing(true);
    ticker.start();
  }

  @override
  void dispose() {
    _sound.dispose();
    _recorder?.dispose();
    dragScroll?.stopAutoScroll();
    _extent.dispose();
    _frameStrip.dispose();
    ticker.dispose();
    _playhead.dispose();
    _localThumbnails?.dispose();
    super.dispose();
  }

  @override
  void _seekArtwork(int time) {
    if (doc.videoEdit != null) {
      _showVideoSeek(doc.seekVideo(time), widget.preview);
    } else {
      final tick = time * doc.fps ~/ 1000000;
      _playhead.value = tick;
      showFrame(doc.frameAtPlaybackTick(tick), widget.preview);
    }
  }

  @override
  Widget build(BuildContext context) {
    _sound.prepare(doc, auditionTail: audio, range: _loopTicks != null);
    if (_recorder != null)
      return ChromeIsland(
        child: Row(
          children: [
            const SizedBox(width: 16),
            const Icon(Icons.mic, color: canvasAccent),
            const Expanded(child: Text(' Recording…', maxLines: 1)),
            TextButton.icon(
              onPressed: () => _command('record'),
              icon: const Icon(Icons.stop, color: canvasAccent),
              label: const Text('Stop'),
            ),
          ],
        ),
      );
    void openMotion() {
      if (running) stop();
      _frameRequest = null;
      _loadingFrame = null;
      _nextDecode = null;
      doc.guides.mute(false);
      setState(() => motion = true);
    }
    if (motion) {
      return _MotionPanel(
        key: _motionKey,
        doc: doc, change: widget.change, playing: widget.playing, preview: widget.preview,
        close: () {
          _playhead.value = null;
          setState(() => motion = false);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _revealFrame(doc.selectedFrame);
          });
          widget.preview();
        },
      );
    }
    Widget action(String label, Widget icon, bool Function() callback) =>
        IconButton(
          tooltip: label,
          icon: UprightControl(child: icon),
          onPressed: running
              ? null
              : () {
                  if (callback()) widget.change();
                },
        );
    final holdTicks = doc.frameHoldTicks(doc.selectedFrame);
    Widget holdStep(int delta) => IconButton(
      tooltip: delta < 0 ? 'Shorten drawing hold' : 'Extend drawing hold',
      icon: UprightControl(child: TipIcon(delta < 0 ? Icons.remove : Icons.add)),
      onPressed: running || !doc.mediaDrawingActive ||
              (delta < 0 ? holdTicks <= 1 : holdTicks >= 600)
          ? null
          : () {
              final ticks = (holdTicks + delta).clamp(1, 600);
              final changed = doc.videoEdit == null
                  ? doc.setExposure(ticks)
                  : doc.setMediaDurationTicks(ticks);
              if (changed) widget.change();
            },
    );
    final coverage = doc.videoEdit == null ? null : doc.drawingCoverage;
    final nextUndrawn = coverage?.nextUndrawn(doc.videoPositionUs, doc.fps);
    final marked = _marked;
    Widget frameStrip(
      double chipWidth,
      double chipHeight,
      double chipGap,
      bool overview,
    ) => SizedBox(
      height: chipHeight + 4,
      child: ListView.separated(
        key: _stripKey,
        controller: _frameStrip,
        padding: const EdgeInsets.symmetric(horizontal: _stripPadding),
        scrollDirection: Axis.horizontal,
        itemCount: overview
            ? 2
            : doc.frameCount + (coverage == null && marked == null ? 1 : 0),
        separatorBuilder: (_, __) => SizedBox(width: chipGap),
        itemBuilder: (context, i) {
          if (overview && i == 0) {
            var x = -chipGap;
            final ends = List.generate(
              doc.frameCount,
              (j) => x += _frameWidth(j) + chipGap,
            );
            return GestureDetector(
              key: const ValueKey('frame-overview'),
              behavior: HitTestBehavior.opaque,
              onTapUp: running
                  ? null
                  : (event) {
                      final index = ends.indexWhere(
                        (end) => end >= event.localPosition.dx,
                      );
                      if (index >= 0) {
                        _playhead.value = doc.tickAtFrame(index);
                        showFrame(index, widget.change);
                      }
                    },
              child: CustomPaint(
                size: Size(ends.last, chipHeight),
                painter: _FrameOverview(
                  ends,
                  chipGap,
                  doc.selectedFrame,
                  _range,
                ),
              ),
            );
          }
          if (overview || i == doc.frameCount) {
            // A drop on the append button moves the block to the end.
            return MetaData(
              metaData: _FrameChipId(
                doc.frameId(doc.frameCount - 1),
                doc.frameCount - 1,
              ),
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                width: _appendWidth,
                child: IconButton(
                  tooltip: 'Add blank frame',
                  icon: const TipIcon(Icons.add),
                  onPressed: running || loadingDrawing
                      ? null
                      : () => _commit(doc.addFrame(after: doc.frameCount - 1)),
                ),
              ),
            );
          }
          final id = doc.frameId(i);
          final hold = _displayHold(i);
          final width = _frameWidth(i);
          final selection = _selection;
          final inRange = _range != null && i >= _range!.$1 && i <= _range!.$2;
          final selected = marked?.contains(id) ??
              (doc.mediaDrawingActive && doc.selectedFrame == i);
          final painted = coverage?.painted.contains(id);
          Widget preview() => FrameThumbnail(
            doc: doc,
            index: i,
            cache: thumbnails,
            // Keep the cache resolution stable. BoxFit.contain handles narrow cells.
            size: chipHeight - 10,
          );
          Widget label() => SizedBox(
            width: width - 4,
            height: chipHeight - 4,
            child: Stack(
              children: [
                Center(child: preview()),
                if (width > chipWidth)
                  Positioned(
                    left: 5, right: 5, bottom: 3,
                    child: Container(height: 3, color: canvasAccent),
                  ),
                if (selected && _details && coverage == null && marked == null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ValueListenableBuilder<int?>(
                        valueListenable: _playhead,
                        builder: (_, __, ___) {
                          final tick = _scrubberPosition - doc.tickAtFrame(i);
                          return Align(
                            alignment: Alignment(2 * ((tick + .5) / hold).clamp(0, 1) - 1, 0),
                            child: Container(width: 2, color: canvasAccent),
                          );
                        },
                      ),
                    ),
                  ),
                if (marked != null && selected)
                  const Positioned(
                    top: 1, right: 1,
                    child: CircleAvatar(
                      radius: 9, backgroundColor: canvasAccent,
                      child: Icon(Icons.check, color: Colors.white, size: 14),
                    ),
                  ),
                if (painted != null)
                  PositionedDirectional(
                    start: 3,
                    top: 3,
                    child: TipIcon(
                      painted ? Icons.circle : Icons.circle_outlined,
                      size: 10,
                      color: Colors.white,
                      semanticLabel: painted ? 'Painted' : 'Undrawn',
                    ),
                  ),
                PositionedDirectional(
                  end: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Color(0xe6202125),
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(4),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Text(
                        hold == 1 ? '${i + 1}' : '${i + 1} ×$hold',
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
          final content = SizedBox(width: width, child: ChoiceChip(
            showCheckmark: false,
            padding: EdgeInsets.zero,
            labelPadding: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(7),
            ),
            side: BorderSide(
              width: selected ? 2 : 1,
              color: selected ? canvasAccent
                  : inRange ? const Color(0xffffb3a5) : const Color(0xff555760),
            ),
            label: label(),
            selected: selected,
            onSelected: running
                ? null
                : (_) {
                    if (marked != null) {
                      setState(() {
                        if (!marked.remove(id)) marked.add(id);
                        _rangeAnchor = i;
                      });
                      return;
                    }
                    if (doc.videoEdit != null) {
                      doc.seekVideo(doc.frameSourceTimeUs(i) ?? 0);
                      widget.change();
                    } else {
                      setState(() {
                        _endpoint = null;
                        _range = null;
                        _singleOpen = true;
                        _loop = null;
                      });
                      _playhead.value = doc.tickAtFrame(i);
                      showFrame(i, widget.change);
                    }
                  },
          ));
          if (marked != null) {
            return GestureDetector(
              key: ValueKey('select-frame-$i'),
              onLongPress: () => setState(() {
                final anchor = _rangeAnchor ?? i;
                for (var j = math.min(i, anchor); j <= math.max(i, anchor); j++) {
                  marked.add(doc.frameId(j));
                }
                _rangeAnchor = i;
              }),
              child: Semantics(
                label: 'Frame ${i + 1}',
                hint: 'Tap to toggle. Hold to select a range.',
                child: content,
              ),
            );
          }
          if (doc.videoEdit != null || running) {
            return content;
          }
          final source = draggedFrame;
          final target = dropFrame == id ? _frameBefore(source, id) : null;
          return MetaData(
            key: ValueKey(id),
            metaData: _FrameChipId(id, i),
            behavior: HitTestBehavior.opaque,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                LongPressDraggable<_FrameChipId>(
                  data: _FrameChipId(id, i),
                  maxSimultaneousDrags: doc.frameCount > 1 && (source == null || source == id) ? 1 : 0,
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  onDragStarted: () {
                    dragScroll = EdgeDraggingAutoScroller(
                      Scrollable.of(context),
                      velocityScalar: 9,
                      onScrollViewScrolled: updateDrop,
                    );
                    setState(() => draggedFrame = id);
                  },
                  onDraggableCanceled: (_, _) => endDrop(),
                  feedback: Material(
                    color: const Color(0xff34363c),
                    borderRadius: BorderRadius.circular(7),
                    clipBehavior: Clip.antiAlias,
                    child: label(),
                  ),
                  child: Semantics(
                    hint: 'Hold and release to select a range. Hold and drag to reorder.',
                    label: 'Frame ${i + 1}, hold $hold',
                    child: Opacity(
                      opacity: source == id ? .3 : 1,
                      child: content,
                    ),
                  ),
                ),
                if (selection != null && selection.$2 == i && _endpoint == null &&
                    !loadingDrawing && source == null)
                  _durationHandle(selection.$1, selection.$2),
                if (target != null)
                  PositionedDirectional(
                    key: const ValueKey('frame-drop-indicator'),
                    top: 3,
                    bottom: 3,
                    start: target ? null : 0,
                    end: target ? 0 : null,
                    width: 3,
                    child: const IgnorePointer(
                      child: ColoredBox(color: Color(0xff75a7ff)),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    final frameList = LayoutBuilder(
      builder: (_, bounds) {
        if (_drawingStrip) _fitWidth = _widthToFit(bounds.maxWidth);
        return frameStrip(
          _chipWidth,
          _chipHeight,
          _chipGap,
          _drawingStrip && _chipWidth < 12,
        );
      },
    );
    if (marked != null) {
      final all = marked.length == doc.frameCount;
      return ChromeIsland(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            IconButton(
              tooltip: 'Cancel frame selection',
              onPressed: () => setState(() => _marked = null),
              icon: const TipIcon(Icons.close),
            ),
            Expanded(child: FittedBox(
              fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
              child: Text('${marked.length} selected'),
            )),
            IconButton(
              tooltip: all ? 'Deselect all frames' : 'Select all frames',
              onPressed: () => setState(() {
                _rangeAnchor = null;
                if (all) {
                  marked.clear();
                } else {
                  marked.addAll(List.generate(doc.frameCount, doc.frameId));
                }
              }),
              icon: TipIcon(all ? Icons.deselect : Icons.select_all),
            ),
            IconButton(
              tooltip: 'Delete selected frames',
              onPressed: all || marked.isEmpty ? null : _deleteMarked,
              icon: const TipIcon(Icons.delete_outline),
            ),
          ]),
          frameList,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              all ? 'Keep at least one frame.' : 'Tap frames or hold the last frame of a range.',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ]),
      );
    }
    final frames = Listener(
      onPointerCancel: (_) => endDrop(),
      child: DragTarget<_FrameChipId>(
        onWillAcceptWithDetails: (d) => !running && doc.videoEdit == null,
        onMove: (d) {
          dragPoint = d.offset;
          updateDrop();
        },
        onLeave: (_) => leaveDrop(),
        onAcceptWithDetails: (d) {
          final destination = frameAt(d.offset)?.value;
          endDrop();
          if (destination == null) return;
          var from = -1, to = -1;
          for (var i = 0; i < doc.frameCount; i++) {
            final id = doc.frameId(i);
            if (id == d.data.value) from = i;
            if (id == destination) to = i;
          }
          if (from < 0 || to < 0) return;
          if (from == to) {
            _markEndpoint(from);
            return;
          }
          final range = _selection;
          if (range != null && from >= range.$1 && from <= range.$2) {
            _commit(doc.moveFrames(range.$1, range.$2, to));
          } else {
            _commit(doc.moveFrame(from,to));
          }
        },
        builder: (_, _, _) => NotificationListener<ScrollMetricsNotification>(
          onNotification: _onStripMetrics,
          child: frameList,
        ),
      ),
    );
    final playButton = Builder(
      builder: (anchor) => Tooltip(
        message: running ? 'Pause animation' : 'Play animation',
        triggerMode: TooltipTriggerMode.manual,
        child: GestureDetector(
          onLongPress: running ? null : () => _playMode(anchor),
          child: IconButton(
            onPressed: play,
            icon: UprightControl(
              child: TipIcon(running ? Icons.pause : Icons.play_arrow),
            ),
          ),
        ),
      ),
    );
    final expandButton = IconButton(
      tooltip: expanded ? 'Collapse timeline' : 'Expand timeline',
      icon: UprightControl(
        child: TipIcon(
          expanded == widget.bottomDocked
              ? Icons.expand_more
              : Icons.expand_less,
        ),
      ),
      onPressed: () => _settleSize(!expanded),
    );

    void cancelSizeDrag() {
      if (_draggingSize) _settleSize(expanded);
    }

    Widget resizable(Widget child) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) {
        _extent.stop();
        _draggingSize = true;
      },
      onVerticalDragUpdate: _dragSize,
      onVerticalDragEnd: (event) {
        if (!_draggingSize) return;
        final speed = _openingSign * event.primaryVelocity!;
        _settleSize(speed.abs() >= 450 ? speed > 0 : _extent.value >= .5);
      },
      onVerticalDragCancel: cancelSizeDrag,
      // After the drag wins, Flutter can report a cancelled pointer as an
      // ordinary drag end. Restore the original target before that happens.
      child: Listener(onPointerCancel: (_) => cancelSizeDrag(), child: child),
    );
    final menu = Builder(
      builder: (anchor) => PopupMenuButton<String>(
        tooltip: 'Timeline options',
        icon: const UprightControl(child: TipIcon(Icons.more_vert)),
        onSelected: (choice) {
          if (choice == 'record' ||
              choice == 'importSound' ||
              choice == 'sound' ||
              choice == 'video')
            _command(choice);
          if (choice == 'select') _beginSelection();
          if (choice == 'motion') openMotion();
          if (choice == 'scrub') setState(() => scrubber = !scrubber);
          if (choice == 'edit') widget.editClips?.call(anchor);

          if (choice == 'close') widget.close?.call();
        },
        itemBuilder: (_) => [
          if (!running) ...[
            if (doc.videoEdit != null)
              const PopupMenuItem(value: 'video', child: Text('Video clips')),
            if (doc.sounds.isNotEmpty)
              const PopupMenuItem(value: 'sound', child: Text('Audio clips')),
            const PopupMenuItem(value: 'record', child: Text('Record audio')),
            const PopupMenuItem(
              value: 'importSound',
              child: Text('Import audio'),
            ),
          ],
          if (!running && doc.frameCount > 1)
            const PopupMenuItem(value: 'select', child: Text('Select frames')),
          if (!running)
            const PopupMenuItem(value: 'motion', child: Text('Motion guides')),
          if (coverage == null && doc.totalTicks > 1)
            PopupMenuItem(
              value: 'scrub',
              child: Text(scrubber ? 'Hide scrubber' : 'Show scrubber'),
            ),
          if (widget.editClips != null)
            const PopupMenuItem(
              value: 'edit',
              child: Text('Import photo or video'),
            ),

          if (widget.close != null)
            const PopupMenuItem(value: 'close', child: Text('Close timeline')),
        ],
      ),
    );
    List<Widget> timing() => [
      holdStep(-1),
      Builder(builder: (anchor) => TextButton(
        onPressed: running
            ? null
            : () async {
                final result =
                    await showEditorPanel<(int, int?, PlaybackMode)>(
                      context,
                      anchor: anchor,
                      size: const Size(380, 420),
                      builder: (context) => _Timing(doc),
                    );
                if (result != null && mounted) {
                  doc.setFps(result.$1);
                  final hold = result.$2;
                  if (hold != null) {
                    if (doc.videoEdit == null) {
                      doc.setExposure(hold);
                    } else {
                      doc.setMediaDurationTicks(hold);
                    }
                  }
                  doc.setPlaybackMode(result.$3);
                  widget.change();
                }
              },
        child: Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: EditorDisplay.turnsOf(context).isOdd ? 0 : 1,
              child: UprightControl(child: Text(
                doc.mediaDrawingActive
                    ? '${doc.fps} fps · Hold $holdTicks'
                    : '${doc.fps} fps · No drawing here',
              )),
            ),
            if (EditorDisplay.turnsOf(context).isOdd)
              const UprightControl(child: TipIcon(Icons.speed, semanticLabel: 'Animation timing')),
          ],
        ),
      )),
      holdStep(1),
      Builder(
        builder: (anchor) => IconButton(
          tooltip: 'Onion skins',
          icon: const UprightControl(child: StudioIcon(StudioGlyph.onion)),
          onPressed: running ? null : () => _onionSettings(anchor),
        ),
      ),
    ];

    final frameActions = PopupMenuButton<String>(
      tooltip: 'Frame actions',
      icon: const UprightControl(child: TipIcon(Icons.more_vert)),
      enabled: !running,
      onSelected: (action) async {
        if ([
          'sound',
          'video',
          'importSound',
          'record',
          'precision',
        ].contains(action))
          return _command(action);
        if (action == 'guides') return openMotion();
        if (action == 'close') {
          widget.close?.call();
          return;
        }
        if (action == 'import') {
          widget.editClips?.call(context);
          return;
        }
        if (action == 'mute') {
          setState(() => doc.guides.mute(!doc.guides.muted));
          return;
        }
        if (action == 'width') {
          setState(() => _exposures = !_exposures);
          return;
        }
        if (action == 'loop') {
          setState(() {
            _clearSelection();
            _loop = _loop == null ? RangeValues(0, doc.frameCount - 1.0) : null;
          });
          return;
        }
        if (action == 'select') return _beginSelection();
        if (action == 'liveInk') {
          if (doc.startLiveRecording()) {
            widget.playing(true);
            ticker.start();
            widget.change();
          }
          return;
        }
        if (action == 'copyCel' || action == 'moveCel') {
          if (doc.copyCelToLayer(move: action == 'moveCel')) widget.change();
          return;
        }
        if (action == 'copySelection' || action == 'moveSelection') {
          if (doc.copySelectionToLayer(cut: action == 'moveSelection')) {
            widget.change();
          }
          return;
        }
        if (action == 'background') {
          doc.setTimelineBackground(
            doc.activeLayer,
            !doc.isTimelineBackground(doc.activeLayer),
          );
          widget.change();
          return;
        }
        if (action == 'cancel') {
          doc.cancelReveal();
          widget.preview();
          return;
        }
        final range = await showDialog<(int, RecordingTiming)>(
          context: context,
          builder: (_) => _RecordRange(doc, motion: action == 'motion'),
        );
        if (!mounted || range == null) return;
        if (action == 'reveal') {
          doc.armStrokeReveal(range.$1, range.$2);
          widget.preview();
        } else if (action == 'motion') {
          final changed = await widget.recordMotion?.call(range.$1, range.$2);
          if (mounted && changed == true) widget.change();
        }
      },
      itemBuilder: (_) => [
        if (doc.videoEdit != null) ...[
          const PopupMenuItem(value: 'video', child: Text('Video clips')),
          const PopupMenuItem(
            value: 'precision',
            child: Text('Precision trim'),
          ),
        ],
        if (doc.sounds.isNotEmpty)
          const PopupMenuItem(value: 'sound', child: Text('Audio clips')),
        const PopupMenuItem(value: 'record', child: Text('Record audio')),
        const PopupMenuItem(value: 'importSound', child: Text('Import audio')),
        const PopupMenuItem(value: 'guides', child: Text('Motion guides')),
        if (coverage == null) ...[
          if (doc.guides.takes.any((take) => take.visible))
            PopupMenuItem(
              value: 'mute',
              child: Text(
                doc.guides.muted ? 'Show motion guides' : 'Hide motion guides',
              ),
            ),
          if (widget.editClips != null)
            const PopupMenuItem(
              value: 'import',
              child: Text('Import photo or video'),
            ),
          PopupMenuItem(
            value: 'width',
            child: Text(
              _exposures ? 'Equal frame widths' : 'Show hold lengths',
            ),
          ),
          if (doc.frameCount > 1)
            PopupMenuItem(
              value: 'loop',
              child: Text(
                _loop == null ? 'Loop a frame range' : 'Clear preview loop',
              ),
            ),
          if (widget.close != null)
            const PopupMenuItem(value: 'close', child: Text('Close timeline')),
        ],
        if (doc.frameCount > 1)
          const PopupMenuItem(value: 'select', child: Text('Select frames')),
        if (doc.layerPhoto(doc.activeLayer) == null) ...[
          PopupMenuItem(
            enabled:
                doc.layerCount < Sketch.maxLayers && doc.mediaDrawingActive,
            value: 'copyCel',
            child: Text('Copy cel to new layer'),
          ),
          PopupMenuItem(
            enabled:
                doc.layerCount < Sketch.maxLayers &&
                doc.mediaDrawingActive &&
                !doc.isLayerLocked(doc.activeLayer),
            value: 'moveCel',
            child: const Text('Move cel to new layer'),
          ),
          if (doc.region != null) ...[
            PopupMenuItem(
              value: 'copySelection',
              enabled: !doc.hasFloatingMove && doc.canCopySelection,
              child: const Text('Copy selection to new layer'),
            ),
            PopupMenuItem(
              value: 'moveSelection',
              enabled:
                  !doc.hasFloatingMove &&
                  doc.canCopySelection &&
                  doc.canTransformSelection(),
              child: const Text('Move selection to new layer'),
            ),
          ],
        ],
        PopupMenuItem(
          value: 'background',
          child: Text(
            doc.isTimelineBackground(doc.activeLayer)
                ? 'Stop showing layer on all frames'
                : 'Show layer on all frames',
          ),
        ),
        if (doc.videoEdit == null && doc.layerPhoto(doc.activeLayer) == null)
          PopupMenuItem(
            value: 'liveInk',
            enabled:
                doc.layerCount < Sketch.maxLayers &&
                (doc.tool == DrawingTool.pen || doc.tool == DrawingTool.pencil),
            child: const Text('Record permanent ink at project FPS'),
          ),
        if (doc.revealArmed)
          const PopupMenuItem(
            value: 'cancel',
            child: Text('Cancel stroke recording'),
          )
        else if (doc.canRecordStrokeReveal)
          const PopupMenuItem(
            value: 'reveal',
            child: Text('Record stroke reveal'),
          ),
        if (widget.recordMotion != null &&
            doc.mediaDrawingActive &&
            doc.activeLayerVisible &&
            !doc.isLayerLocked(doc.activeLayer) &&
            doc.selectedFrame + 1 < doc.frameCount &&
            doc.layerPhoto(doc.activeLayer) != null)
          const PopupMenuItem(
            value: 'motion',
            child: Text('Record image motion'),
          ),
      ],
    );

    Widget controls() => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: _roomy ? 4 : 0,
            children: [
              playButton,
              mediaButton(),
              IconButton(
                tooltip: doc.liveRecording ? 'Stop live drawing' : 'Motion guides',
                onPressed: running ? (doc.liveRecording ? stop : null) : openMotion,
                icon: UprightControl(child: TipIcon(
                  doc.liveRecording ? Icons.stop_circle_outlined : Icons.fiber_manual_record_outlined,
                  color: const Color(0xffff8270),
                )),
              ),
              IconButton(
                tooltip: 'Select frames',
                onPressed: running || doc.frameCount <= 1 ? null : _beginSelection,
                icon: const UprightControl(child: TipIcon(Icons.checklist)),
              ),
              if (doc.guides.takes.any((take) => take.visible))
                IconButton(
                  tooltip: doc.guides.muted ? 'Show motion guides' : 'Hide motion guides',
                  onPressed: () => setState(() => doc.guides.mute(!doc.guides.muted)),
                  icon: UprightControl(child: TipIcon(doc.guides.muted
                      ? Icons.visibility_off_outlined : Icons.visibility_outlined)),
                ),
              if (coverage != null)
                for (final forward in [false, true])
                  IconButton(
                    tooltip: forward ? 'Next drawing step' : 'Previous drawing step',
                    onPressed: running || (forward
                        ? doc.videoPositionUs >= coverage.durationUs - 1
                        : doc.videoPositionUs == 0)
                        ? null
                        : () {
                            _showVideoSeek(doc.stepVideoDrawing(forward: forward), widget.change);
                          },
                    icon: UprightControl(child: TipIcon(forward ? Icons.navigate_next : Icons.navigate_before)),
                  ),
              if (widget.editClips != null)
                Builder(
                  builder: (anchor) => IconButton(
                    tooltip: 'Edit clips and keyframes',
                    onPressed: running ? null : () => widget.editClips?.call(anchor),
                    icon: const UprightControl(child: TipIcon(Icons.video_settings)),
                  ),
                ),
              if (widget.close != null)
                IconButton(
                  tooltip: 'Close timeline',
                  onPressed: widget.close,
                  icon: const UprightControl(child: TipIcon(Icons.close)),
                ),
              action(
                'Add blank frame',
                const TipIcon(Icons.add_box_outlined),
                () => doc.videoEdit == null
                    ? doc.addFrame()
                    : doc.addMediaDrawing(),
              ),
              action(
                'Duplicate frame',
                const StudioIcon(StudioGlyph.duplicate),
                () => doc.videoEdit == null
                    ? doc.addFrame(duplicate: true)
                    : doc.addMediaDrawing(duplicate: true),
              ),
              IconButton(
                tooltip: 'Delete frame',
                onPressed:
                    running ||
                        doc.frameCount == 1 ||
                        !doc.mediaDrawingActive
                    ? null
                    : () {
                        if (doc.deleteFrame()) widget.change();
                      },
                icon: const UprightControl(child: TipIcon(Icons.delete_outline)),
              ),
              frameActions,
              ...timing(),
            ],
          ),
        );

    Widget mediaScrubber(DrawingCoverage coverage) => Row(
          children: [
            if (!_details) playButton,
            if (!_details)
              action(
                'Add drawing here',
                const TipIcon(Icons.add_box_outlined),
                () => doc.addMediaDrawing(),
              ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: 'Scrub video',
                    child: FineSlider(
                      min: 0,
                      max: (coverage.durationUs - 1)
                          .clamp(1, 1 << 52)
                          .toDouble(),
                      value: doc.videoPositionUs.toDouble(),
                      semanticFormatterCallback: (v) =>
                          "${(v / 1000000).toStringAsFixed(2)} seconds",
                      onChangeStart: (_) {
                        if (running) stop();
                      },
                      onChanged: (v) {
                        _sound.follow(v.round(),scrub:true);
                        _showVideoSeek(doc.seekVideo(v.round()), widget.preview);
                      },
                      onChangeEnd: (_) => widget.change(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Semantics(
                      label: 'Drawing coverage. Solid spans are painted. Hatched spans are undrawn.',
                      child: SizedBox(
                        height: 10,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            RepaintBoundary(
                              child: CustomPaint(
                                painter: _CoveragePainter(
                                  coverage,
                                  Theme.of(context).colorScheme,
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment(
                                2 * doc.videoPositionUs / coverage.durationUs - 1,
                                0,
                              ),
                              child: Container(
                                width: 2,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if ((!widget.landscape || !_details) && MediaQuery.sizeOf(context).width > 380 * MediaQuery.textScalerOf(context).scale(14) / 14) Text(_details
                ? '${(doc.videoPositionUs / 1000000).toStringAsFixed(2)} / ${(coverage.durationUs / 1000000).toStringAsFixed(2)} s'
                : '${(doc.videoPositionUs / 1000000).toStringAsFixed(2)} s'),
            IconButton(
              tooltip: nextUndrawn == null ? 'All drawn' : 'Next undrawn',
              onPressed: running || nextUndrawn == null
                  ? null
                  : () {
                      _showVideoSeek(doc.seekVideo(nextUndrawn), widget.change);
                    },
              icon: TipIcon(
                nextUndrawn == null ? Icons.done_all : Icons.skip_next,
              ),
            ),
          ],
        );

    Widget clipTrack() => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            Expanded(child: ClipStrip(
              doc: doc, index: doc.videoEdit!.indexAt(doc.videoPositionUs),
              enabled: !running, preview: widget.preview,
              commit: (next, at) {
                if (doc.setVideoEdit(next, positionUs: at)) {
                  setState(() {});
                  widget.change();
                }
              },
            )),
            action('Append drawing after media', const TipIcon(Icons.post_add), () {
              final added = doc.appendMediaDrawing();
              if (added) {
                setState(() {});
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _revealFrame(doc.selectedFrame);
                });
              }
              return added;
            }),
          ]),
        );

    Widget timeSlider() {
      if (_loop case final range? when _details) {
        return Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  'Loop ${range.start.round() + 1}–${range.end.round() + 1}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: RangeSlider(
                key: const ValueKey('preview-loop'),
                activeColor: const Color(0xffffce72),
                values: range,
                max: doc.frameCount - 1.0,
                divisions: doc.frameCount - 1,
                semanticFormatterCallback: (v) => 'Frame ${v.round() + 1}',
                onChanged: running
                    ? null
                    : (next) {
                        final frame =
                            (next.start != range.start ? next.start : next.end)
                                .round();
                        setState(() => _loop = next);
                        _playhead.value = doc.tickAtFrame(frame);
                        _revealFrame(frame);
                        showFrame(frame, widget.preview);
                      },
              ),
            ),
          ],
        );
      }
      return Listener(
        // Material starts a seek on tap-down, even before a slow vertical
        // swipe has won. Wait for horizontal movement or a completed tap.
        onPointerDown: (event) {
          _railOrigin = event.localPosition;
          pausePlayback();
        },
        onPointerMove: (event) {
          if (_railOrigin case final origin?) {
            final offset = event.localPosition - origin;
            if (offset.dx.abs() > 8 && offset.dx.abs() > offset.dy.abs()) {
              _railOrigin = null;
            }
          }
        },
        onPointerCancel: (_) => _railOrigin = null,
        onPointerUp: (_) => _railOrigin = null,
        child: ValueListenableBuilder<int?>(
          valueListenable: _playhead,
          builder: (_, __, ___) => _TickRail(
            doc: doc,
            compact: !_details,
            tick: _currentTick,
            position: _scrubberPosition,
            child: FineSlider(
              sliderKey: const ValueKey('animation-time-scrubber'),
              value: _scrubberPosition.clamp(0, doc.totalTicks - 1).toDouble(),
              max: (doc.totalTicks - 1).toDouble(),
              divisions: running || scrubTick != null
                  ? null
                  : doc.totalTicks - 1,
              semanticFormatterCallback: (v) =>
                  'Frame ${doc.frameAtPlaybackTick(v.round()) + 1} of ${doc.frameCount}',
              onChangeStart: (v) {
                pausePlayback();
                _sample = null;
                _sampleSpeed(v);
                if (_railOrigin == null) setState(() => scrubTick = v);
              },
              onChanged: doc.liveRecording
                  ? null
                  : (v) {
                      if (_railOrigin != null) return;
                      _sound.follow(v * 1000000 ~/ doc.fps, scrub: true);
                      _sampleSpeed(v);
                      setState(() => scrubTick = v);
                      final frame = doc.frameAtPlaybackTick(v.round());
                      _revealFrame(frame);
                      showFrame(frame, widget.preview);
                    },
              onChangeEnd: (v) {
                if (_railOrigin != null) return;
                if (scrubTick == null) {
                  final frame = doc.frameAtPlaybackTick(v.round());
                  _revealFrame(frame);
                  showFrame(frame, widget.preview);
                }
                _playhead.value = v.round();
                setState(() {
                  scrubTick = null;
                  _liveFps = null;
                  _sample = null;
                });
                if (_loadingFrame ==
                    doc.frameId(doc.frameAtPlaybackTick(v.round()))) {
                  _afterFrame = widget.change;
                } else {
                  widget.change();
                }
              },
            ),
          ),
        ),
      );
    }

    final showTime =
        coverage == null && (_details || scrubber) && doc.totalTicks > 1;
    final wide = widget.landscape;
    Widget split(Widget left, Widget right) => Row(
      children: [
        Expanded(flex: 3, child: left),
        Expanded(flex: 2, child: right),
      ],
    );

    if (_details && (lane == _Lane.video || lane == _Lane.sound)) {
      return resizable(
        ChromeIsland(child: _clipRow(playButton, expandButton, frameActions)),
      );
    }
    if (coverage != null) {
      return resizable(
        ChromeIsland(
          child: AnimatedBuilder(
            animation: _extent,
            builder: (_, child) => Padding(
              padding: EdgeInsets.all(_roomy ? 8 * _extent.value : 0),
              child: child,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: !_details
                          ? mediaScrubber(coverage)
                          : wide
                          ? split(controls(), mediaScrubber(coverage))
                          : controls(),
                    ),
                    expandButton,
                  ],
                ),
                if (doc.revealArmed)
                  const Text('Draw one stroke to record its reveal.'),
                if (_details)
                  _reveal(Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: _roomy ? 6 : 0,
                    children: [
                      if (_roomy) const SizedBox.shrink(),
                      if(!wide)mediaScrubber(coverage),
                      if(doc.sounds.isNotEmpty)_SoundMarks(doc.sounds,_end),
                      if(lane==_Lane.precision)clipTrack()else frames,
                    ],
                  )),
              ],
            ),
          ),
        ),
      );
    }
    final onion = Builder(
      builder: (anchor) => Tooltip(
        message: 'Onion skins',
        triggerMode: TooltipTriggerMode.manual,
        child: GestureDetector(
          onLongPress: running ? null : () => _onionSettings(anchor),
          child: IconButton(
            onPressed: running
                ? null
                : () {
                    if (_onionEnabled) {
                      _savedOnion = (doc.onionBefore, doc.onionAfter);
                      doc.setOnionSettings(0, 0, doc.onionOpacity);
                    } else {
                      doc.setOnionSettings(
                        _savedOnion.$1,
                        _savedOnion.$2,
                        doc.onionOpacity,
                      );
                    }
                    setState(() {});
                    widget.change();
                  },
            icon: IconTheme.merge(
              data: IconThemeData(
                color: _onionEnabled ? canvasAccent : Colors.white54,
              ),
              child: const StudioIcon(StudioGlyph.onion),
            ),
          ),
        ),
      ),
    );
    final selection = _selection;
    final actions = hasFrameMenu && selection != null
        ? _frameMenu(selection.$1, selection.$2)
        : null;
    final quick = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        onion,
        IconButton(
          tooltip: selection != null && selection.$1 != selection.$2
              ? 'Duplicate selected frames'
              : 'Duplicate frame',
          onPressed: running || loadingDrawing ? null : _duplicate,
          icon: const StudioIcon(StudioGlyph.duplicate),
        ),
        _rateButton(),
        if (doc.sounds.isNotEmpty || MediaQuery.sizeOf(context).width >= 380)
          mediaButton(),
      ],
    );
    final quickControls = AnimatedBuilder(
      animation: _extent,
      child: quick,
      builder: (_, child) => ExcludeFocus(
        excluding: !_extent.isCompleted,
        child: ExcludeSemantics(
          excluding: !_extent.isCompleted,
          child: IgnorePointer(
            ignoring: !_extent.isCompleted,
            child: Opacity(opacity: _extent.value, child: child),
          ),
        ),
      ),
    );
    // Short strips have no scrolling gesture of their own. Let a swipe across
    // the thumbnails seek directly. An overflowing ListView keeps its pan.
    final strip = GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragUpdate: (event) {
        final index = frameAt(event.globalPosition)?.index;
        if (index == null || index == doc.selectedFrame && !loadingDrawing)
          return;
        _playhead.value = doc.tickAtFrame(index);
        showFrame(index, widget.change);
      },
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          _TimelinePinch: GestureRecognizerFactoryWithHandlers<_TimelinePinch>(
            _TimelinePinch.new,
            (pinch) => pinch
              ..start = _startPinch
              ..update = _updatePinch,
          ),
        },
        child: frames,
      ),
    );
    return resizable(
      ChromeIsland(
        child: LayoutBuilder(
          builder: (_, bounds) {
            // Rotated phone timelines can fit the transport and scrubber
            // beside one another even when the editor reserves side rails.
            final inline = bounds.maxWidth >= (wide ? 500 : 600);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (doc.revealArmed)
                  const Text('Draw one stroke to record its reveal.'),
                AnimatedBuilder(
                  animation: _extent,
                  builder: (_, _) {
                    final amount = _extent.value;
                    final rail = showTime
                        ? timeSlider()
                        : doc.totalTicks == 1 && !_details
                        ? const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12),
                            child: Divider(thickness: 5),
                          )
                        : const SizedBox.shrink();
                    return SizedBox(
                      height: 44 + 4 * amount,
                      child: Row(
                        children: [
                          playButton,
                          if (inline && _details)
                            ClipRect(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                widthFactor: amount,
                                child: quickControls,
                              ),
                            ),
                          Expanded(
                            child: !inline && _details
                                ? SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: quickControls,
                                  )
                                : rail,
                          ),
                          if (!_details && scrubTick != null)
                            SizedBox(
                              width: 96,
                              child: Center(
                                child: FittedBox(
                                  child: Text('${_liveFps ?? doc.fps} FPS'),
                                ),
                              ),
                            )
                          else ...[
                            expandButton,
                            expanded ? frameActions : menu,
                          ],
                        ],
                      ),
                    );
                  },
                ),
                if (_details)
                  _reveal(Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if(doc.sounds.isEmpty)const SizedBox(height: 2)else
                        _SoundMarks(doc.sounds,_end),
                      Row(
                        children: [
                          Expanded(child: strip),
                          if (inline && actions != null)
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: bounds.maxWidth * .5,
                              ),
                              child: actions,
                            ),
                        ],
                      ),
                      if (!inline && (actions != null || showTime))
                        Row(
                          children: [
                            if (showTime) Expanded(child: timeSlider()),
                            if (actions != null)
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: bounds.maxWidth * (showTime ? .68 : 1),
                                ),
                                child: actions,
                              ),
                          ],
                        ),
                    ],
                  )),
              ],
            );
          },
        ),
      ),
    );
  }

  bool? _frameBefore(String? source, String target) {
    if (source == null || source == target) return null;
    for (var i = 0; i < doc.frameCount; i++) {
      final id = doc.frameId(i);
      if (id == source) return true;
      if (id == target) return false;
    }
    return null;
  }
}

class _CoveragePainter extends CustomPainter {
  const _CoveragePainter(this.coverage, this.colors);
  final DrawingCoverage coverage;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()..color = colors.surfaceContainerHighest;
    canvas.drawRect(Offset.zero & size, brush);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    brush.color = colors.outline;
    for (double x = -size.height; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), brush);
    }
    brush.color = colors.primary;
    final scale = size.width / coverage.durationUs;
    for (final span in coverage.spans) {
      canvas.drawRect(
        Rect.fromLTRB(
          span.startUs * scale,
          0,
          math.max(span.endUs * scale, span.startUs * scale + 1),
          size.height,
        ),
        brush,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoveragePainter old) =>
      old.coverage != coverage || old.colors != colors;
}

class _Timing extends StatefulWidget {
  const _Timing(this.doc);
  final Sketch doc;
  @override
  State<_Timing> createState() => _TimingState();
}

class _TimingState extends State<_Timing> {
  late final fps = TextEditingController(text: widget.doc.fps.toString());
  late final originalHold = widget.doc.frameHoldTicks(widget.doc.selectedFrame);
  late final hold = TextEditingController(text: originalHold.toString());
  late final sources = [
    if (widget.doc.videoEdit case final edit?)
      for (final id in edit.clips.map((clip) => clip.assetId).toSet())
        if (edit.assets[id] case final asset? when asset.kind != 'image') asset,
  ];

  late var mode = widget.doc.playbackMode;
  final key = GlobalKey<FormState>();
  bool matchingRate = false;
  String? sourceFeedback;

  String _sourceLabel(VideoAsset asset, [double? measured]) {
    final rate = measured ?? asset.frameRate;
    if (rate == null) return asset.name;
    final display = rate == rate.roundToDouble() ? rate.toStringAsFixed(0) : rate.toStringAsFixed(2);
    return '${asset.name} · $display fps';
  }

  Future<void> _matchSource(VideoAsset asset) async {
    setState(() {
      matchingRate = true;
      sourceFeedback = null;
    });
    double? rate = asset.frameRate;
    try {
      if (widget.doc.videoDirectory case final project? when rate == null) {
        final file = widget.doc.pendingVideoSources[asset.fileName] ??
            File('${project.path}/media/${asset.fileName}');
        rate = (await ImportedClip.read(file, asset.fileName)).asset.frameRate;
      }
    } catch (error) {
      debugPrint('Reading source frame rate failed: $error');
    }
    if (!mounted) return;
    setState(() {
      matchingRate = false;
      if (rate == null) {
        sourceFeedback = 'Frame rate unavailable for ${asset.name}';
      } else {
        final supported = rate.clamp(1, 60).round();
        fps.text = '$supported';
        sourceFeedback = supported == rate
            ? asset.name
            : '${_sourceLabel(asset, rate)} · using $supported fps';
      }
    });
  }
  @override
  void dispose() {
    fps.dispose();
    hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget field(
      String label,
      TextEditingController c,
      int max, {
      int min = 1,
    }) => TextFormField(
      controller: c,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      validator: (v) {
        final n = int.tryParse(v ?? '');
        if (c == hold && n == originalHold) return null;
        return n == null || n < min || n > max ? 'Enter $min–$max' : null;
      },
    );
    return AlertDialog(
      insetPadding: EdgeInsets.zero,
      scrollable: true,
      title: const Text('Animation timing'),
      content: SingleChildScrollView(
        child: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FrameRateField(controller: fps, onChanged: () => setState(() => sourceFeedback = null)),
              if (sources.length == 1)
                TextButton(
                  onPressed: matchingRate ? null : () => _matchSource(sources.single),
                  child: const Text('Match source frame rate'),
                )
              else if (sources.length > 1)
                PopupMenuButton<VideoAsset>(
                  enabled: !matchingRate,
                  onSelected: _matchSource,
                  itemBuilder: (_) => [
                    for (final asset in sources)
                      PopupMenuItem(value: asset, child: Text(_sourceLabel(asset))),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Match source frame rate'),
                  ),
                ),
              if (sourceFeedback case final feedback?) Text(feedback),
              if (widget.doc.mediaDrawingActive)
                field('Hold this frame (ticks)', hold, 600),
              DropdownButton<PlaybackMode>(
                isExpanded: true,
                value: mode,
                items: [
                  for (final m in PlaybackMode.values)
                    DropdownMenuItem(
                      value: m,
                      child: Text(switch (m) {
                        PlaybackMode.loop => 'Loop',
                        PlaybackMode.once => 'Once',
                        PlaybackMode.pingPong => 'Ping-pong',
                      }),
                    ),
                ],
                onChanged: (m) {
                  if (m != null) setState(() => mode = m);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate())
              Navigator.pop(context, (
                int.parse(fps.text),
                widget.doc.mediaDrawingActive &&
                        int.parse(hold.text) != originalHold
                    ? int.parse(hold.text)
                    : null,
                mode,
              ));
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _RecordRange extends StatefulWidget {
  const _RecordRange(this.doc, {required this.motion});
  final bool motion;
  final Sketch doc;
  @override
  State<_RecordRange> createState() => _RecordRangeState();
}

class _RecordRangeState extends State<_RecordRange> {
  late final end = TextEditingController(
    text: widget.doc.frameCount.toString(),
  );
  var timing = RecordingTiming.fitRange;
  String? error;
  @override
  void dispose() {
    end.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Recording range'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('From frame ${widget.doc.selectedFrame + 1}'),
        TextField(
          controller: end,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Through frame',
            errorText: error,
          ),
        ),
        DropdownButton<RecordingTiming>(
          value: timing,
          items: const [
            DropdownMenuItem(
              value: RecordingTiming.fitRange,
              child: Text('Fit range'),
            ),
            DropdownMenuItem(
              value: RecordingTiming.realTime,
              child: Text('Real time'),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => timing = v);
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final n = int.tryParse(end.text);
          if (n == null ||
              n <= widget.doc.selectedFrame + (widget.motion ? 1 : 0) ||
              n > widget.doc.frameCount) {
            setState(() => error = 'Enter a frame within this timeline');
            return;
          }
          Navigator.pop(context, (n - 1, timing));
        },
        child: const Text('Record'),
      ),
    ],
  );
}
