import 'dart:typed_data';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'gallery_resample.dart';
import 'sketch.dart';
import 'video_renderer.dart';

/// A separate view of the current artwork. Moving this window never changes
/// the camera or the document.
class CanvasPreview extends StatefulWidget {
  const CanvasPreview({
    super.key,
    required this.doc,
    required this.changes,
    this.palette,
    this.onPullDirty,
    this.dock,
    this.onHandleBounds,
    required this.onRemove,
  });

  final VoidCallback? onPullDirty;
  final PreviewDock? dock;
  final Sketch doc;
  final Listenable changes;
  final ValueChanged<Rect?>? onHandleBounds;
  final ValueListenable<List<int>>? palette;
  final VoidCallback onRemove;

  @override
  State<CanvasPreview> createState() => CanvasPreviewState();
}

class CanvasPreviewState extends State<CanvasPreview>
    with WidgetsBindingObserver {
  var _sourceFrames = ClipPlacementFrames(onlyStills: true, maxEntries: 2);
  ui.Image? _image;
  bool _scheduled = false;
  PreviewWork? _work;
  bool _rendering = false;
  bool _pending = false;
  bool _tucked = false;

  final _stroke = ValueNotifier<ui.Picture?>(null);
  Timer? _throttle;
  bool _queued = false, _dirty = false;
  int? _strokeRevision;

  // Paint callbacks arrive after the canvas has used its texture cache.
  // Coalesce them outside paint so only this small boundary needs repainting.
  void paperPainted(void Function(Canvas) draw) {
    if (_tucked || _queued || (!widget.doc.wetStroke && _stroke.value == null))
      return;
    if (_throttle != null) {
      _dirty = true;
      return;
    }
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _queued = false;
      void update() {
        if (!mounted || _tucked) return;
        _dirty = false;
        final doc = widget.doc;
        if (!doc.wetStroke) {
          if (_strokeRevision == doc.artworkRevision) _clearStroke();
          return;
        }
        final recorder = ui.PictureRecorder();
        draw(Canvas(recorder));
        _strokeRevision = doc.artworkRevision;
        _stroke.value?.dispose();
        _stroke.value = recorder.endRecording();
        _throttle = Timer(const Duration(milliseconds: 50), () {
          _throttle = null;
          if (_dirty) update();
        });
      }

      update();
    });
  }

  void _clearStroke() {
    _throttle?.cancel();
    _throttle = null;
    _stroke.value?.dispose();
    _stroke.value = null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.changes.addListener(_invalidate);
    _schedule();
  }

  @override
  void didUpdateWidget(CanvasPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.changes != oldWidget.changes) {
      oldWidget.changes.removeListener(_invalidate);
      widget.changes.addListener(_invalidate);
    }
    if (widget.doc != oldWidget.doc) {
      _clearStroke();
      _releaseSources();
      _work?.cancel();
      _image?.dispose();
      _image = null;
      _invalidate();
    }
  }

  bool _opening = false;
  int _generation = 0;
  int? _published;
  void _invalidate() {
    _generation++;
    _schedule();
  }

  void _schedule() {
    _pending = true;
    if (_rendering || _scheduled || (_tucked && !_opening)) return;
    _scheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) unawaited(_refresh());
    });
    binding.ensureVisualUpdate();
  }

  Future<void> _refresh() async {
    if (!_pending || (_tucked && !_opening)) return;
    final generation = _generation;
    _pending = false;
    _rendering = true;
    final doc = widget.doc;
    final work = _work = PreviewWork();
    // Capture only the displayed cel. Committed sparse tile buffers can be
    // shared with the compositor while it yields between batches of rows.
    try {
      final revision = doc.artworkRevision;
      final still = doc.snapshotForCanvasPreview();
      final scale = math.min(1.0, 384 / math.max(still.width, still.height));
      final w = math.max(1, (still.width * scale).round());
      final h = math.max(1, (still.height * scale).round());
      final directory = doc.videoDirectory;
      final Uint8List? rgba;
      if (directory != null && doc.videoEdit?.hasPaintLayerPlacement == true) {
        rgba = await resampleLayeredPreview(
          doc,
          directory,
          still,
          w,
          h,
          previewWork: work,
          placementFrames: _sourceFrames,
        );
      } else {
        final video = directory == null || doc.videoEdit == null
            ? null
            : await videoFrameRgba(
                doc,
                directory,
                doc.videoPositionUs,
                w,
                h,
                placementFrames: _sourceFrames,
              );
        if (!mounted) return;
        rgba = await resamplePreview(still, w, h, video, previewWork: work);
      }
      if (!mounted || rgba == null) return;
      final image = await decodePreviewPixels(rgba, w, h);
      if (!mounted || work.cancelled || generation != _generation) {
        image.dispose();
        return;
      }
      if (!doc.wetStroke && doc.artworkRevision == revision) _clearStroke();
      _published = revision;
      final previous = _image;
      setState(() => _image = image);
      previous?.dispose();
    } catch (error) {
      debugPrint('Canvas preview failed: $error');
    } finally {
      _rendering = false;
      _work = null;
      if (mounted && _pending) _schedule();
    }
  }

  void _releaseSources() {
    _sourceFrames.dispose();
    _sourceFrames = ClipPlacementFrames(onlyStills: true, maxEntries: 2);
  }

  @override
  void didHaveMemoryPressure() {
    _clearStroke();
    _releaseSources();
  }

  @override
  void dispose() {
    _clearStroke();
    _stroke.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _sourceFrames.dispose();
    widget.changes.removeListener(_invalidate);
    _work?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PreviewWindow(
    aspectRatio: widget.doc.pageWidth / widget.doc.pageHeight,
    dock: widget.dock,
    palette: widget.palette,
    paper: Color(widget.doc.effectiveBackground),
    ink: Color(widget.doc.color),
    onHandleBounds: widget.onHandleBounds,
    onRemove: widget.onRemove,
    onOpening: (active) {
      _opening = active;
      if (!active) {
        if (_rendering) {
          _pending = true;
          _work?.cancel();
        }
        return;
      }
      if (_pending || _published != widget.doc.artworkRevision) {
        widget.onPullDirty?.call();
        _image?.dispose();
        setState(() => _image = null);
        _invalidate();
      }
    },
    onTucked: (tucked) {
      _opening = false;
      _tucked = tucked;
      if (tucked) {
        _clearStroke();
        if (_rendering) _pending = true;
        _work?.cancel();
        _releaseSources();
      } else if (_pending || (!_rendering && _published != widget.doc.artworkRevision)) {
        _schedule();
      }
    },
    artwork: RotatedBox(
      quarterTurns: widget.doc.galleryRotationQuarterTurns,
      child: Center(
        child: AspectRatio(
          aspectRatio: widget.doc.width / widget.doc.height,
          child: RepaintBoundary(
            child: CustomPaint(
              foregroundPainter: _LiveInk(_stroke, widget.doc),
              child: _image == null
                  ? ColoredBox(color: Color(widget.doc.effectiveBackground))
                  : RawImage(image: _image, fit: BoxFit.fill),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Reserve whole touch targets in docking order, independent of widget order.
class PreviewDock {
  final _slots = <Object, ({bool right, int row})>{};
  int _rows = 0;
  bool _singleColumn = false;
  int _cascade = 0;

  int? _nearest(bool right, int preferred) {
    final used = {
      for (final slot in _slots.values)
        if (_singleColumn || slot.right == right) slot.row,
    };
    for (var delta = 0; delta < _rows; delta++) {
      final above = preferred - delta, below = preferred + delta;
      if (above >= 0 && !used.contains(above)) return above;
      if (below < _rows && !used.contains(below)) return below;
    }
    return null;
  }

  Rect? _place(Object owner, bool right, Rect desired, Size area) {
    final rows = area.height ~/ desired.height;
    final singleColumn = area.width < 2 * desired.width;
    if (rows != _rows || singleColumn != _singleColumn) {
      // Reassign both edges together on resize. When the two columns would
      // intersect, opposite edges must also avoid each other's rows.
      final previous = Map.of(_slots);
      _slots.clear();
      final oldRows = _rows;
      _rows = rows;
      _singleColumn = singleColumn;
      _cascade = 0;
      for (final entry in previous.entries) {
        final slot = entry.value;
        final preferred = ((slot.row + .5) * rows / oldRows).floor();
        final row = _nearest(slot.right, preferred);
        if (row != null) _slots[entry.key] = (right: slot.right, row: row);
      }
    }
    final preferred = (desired.center.dy * rows / area.height).floor();
    final row = _slots[owner]?.row ?? _nearest(right, preferred);
    if (row == null) return null;
    _slots[owner] = (right: right, row: row);
    // Align to whole logical pixels so adjacent hit boxes never overlap
    // because of rounding when the height is not a multiple of the row size.
    final pitch = area.height / rows;
    final top = ((row + .5) * pitch - desired.height / 2).floorToDouble();
    return Offset(desired.left, top) & desired.size;
  }
}

/// Shared gestures, animation and chrome for live artwork and still references.
class PreviewWindow extends StatefulWidget {
  const PreviewWindow({
    super.key,
    required this.aspectRatio,
    required this.artwork,
    required this.ink,
    this.paper,
    required this.onRemove,
    this.dock,
    this.palette,
    this.onTucked,
    this.onOpening,
    this.onHandleBounds,
    this.initialOrigin = const Offset(12, 76),
    this.label = 'Canvas preview',
  });

  final double aspectRatio;
  final Widget artwork;
  final Color ink;
  final Color? paper;
  final VoidCallback onRemove;
  final PreviewDock? dock;
  final ValueListenable<List<int>>? palette;
  final ValueChanged<bool>? onTucked;
  final ValueChanged<bool>? onOpening;
  final ValueChanged<Rect?>? onHandleBounds;
  final Offset initialOrigin;
  final String label;

  @override
  State<PreviewWindow> createState() => _PreviewWindowState();
}

class _PreviewWindowState extends State<PreviewWindow> {
  late Offset _origin = widget.initialOrigin;
  double? _width;
  bool? _rightEdge;
  _PreviewDrag? _drag;
  bool _moving = false;
  bool _overTrash = false;
  bool? _dropEdge;
  Offset _pull = Offset.zero;
  Rect? _pullFrame;
  int _switchGeneration = 0;
  Size? _lastArea;

  // Measure in the stable overlay, even as the hit box moves or rotates.
  Offset _point(PointerEvent event) =>
      (context.findRenderObject() as RenderBox).globalToLocal(event.position);

  void _down(PointerDownEvent event, Rect frame, Rect handle) {
    if (event.buttons != kPrimaryButton) return;
    final point = _point(event);
    final drag = _drag;
    if (drag != null) {
      if (drag.edge != null ||
          drag.points.length != 1 ||
          drag.pinching ||
          event.kind != ui.PointerDeviceKind.touch ||
          !drag.touch)
        return;
      setState(() {
        drag.points[event.pointer] = point;
        drag.pinching = true;
        drag.frame = frame;
        _moving = _overTrash = false;
        _dropEdge = null;
      });
      return;
    }
    if (_rightEdge != null) widget.onOpening?.call(true);
    final local = point - frame.topLeft;
    final corner = math.min(28.0, frame.shortestSide * .32);
    _drag = _PreviewDrag(
      pointer: point,
      points: {event.pointer: point},
      touch: event.kind == ui.PointerDeviceKind.touch,
      frame: frame,
      handle: handle,
      edge: _rightEdge,
      horizontal: local.dx < corner
          ? -1
          : local.dx > frame.width - corner
          ? 1
          : 0,
      vertical: local.dy < corner
          ? -1
          : local.dy > frame.height - corner
          ? 1
          : 0,
    );
  }

  void _update(
    PointerMoveEvent event,
    Size area,
    double ratio,
    double minWidth,
    double limit,
    Offset target,
  ) {
    final drag = _drag;
    if (drag == null || !drag.points.containsKey(event.pointer)) return;
    final point = _point(event);
    final original = drag.frame;
    final span = drag.span;
    drag.points[event.pointer] = point;
    Rect fit(double width, Offset origin) {
      final height = math.min(area.height, width / ratio);
      return Rect.fromLTWH(
        origin.dx.clamp(0.0, area.width - width),
        origin.dy.clamp(0.0, area.height - height),
        width,
        height,
      );
    }

    if (drag.pinching) {
      // Ignore the trailing finger until lift. Never reinterpret it as a
      // window drag, even if the pinch started on a corner or over the bin.
      if (drag.points.length != 2 || span < 1) return;
      final width = (original.width * drag.span / span).clamp(minWidth, limit);
      final next = fit(
        width,
        original.center - Offset(width, width / ratio) / 2,
      );
      setState(() {
        drag.frame = next;
        _width = width;
        _origin = next.topLeft;
      });
      return;
    }
    final delta = point - drag.pointer;
    if (!drag.moved && delta.distance < 4) return;
    drag.moved = true;
    if (drag.resizing) {
      // Follow the stronger axis. Even a purely horizontal pull works on
      // tall artwork. Slide the opposite corner only when it runs out of room.
      final dx = delta.dx * drag.horizontal;
      final dy = delta.dy * drag.vertical * ratio;
      final growth = dx * dy < 0
          ? dx + dy
          : dx.abs() >= dy.abs()
          ? dx
          : dy;
      final width = (original.width + growth).clamp(minWidth, limit);
      final next = fit(
        width,
        Offset(
          drag.horizontal < 0 ? original.right - width : original.left,
          drag.vertical < 0 ? original.bottom - width / ratio : original.top,
        ),
      );
      setState(() {
        _width = width;
        _origin = next.topLeft;
        if (width == limit || width == minWidth) {
          drag.frame = next;
          drag.pointer = point;
        }
      });
      return;
    }
    if (drag.edge case final right?) {
      final inward = right ? -delta.dx : delta.dx;
      final reveal = math.min(56.0, area.width * .28);
      final travel = math.max(reveal + 1, math.min(limit, area.width * .82));
      final progress = ((inward - reveal) / (travel - reveal)).clamp(0.0, 1.0);
      final width = minWidth + (limit - minWidth) * progress;
      final next = fit(
        width,
        Offset(
          right ? area.width - width - 12 : 12,
          drag.handle.center.dy + delta.dy - width / ratio / 2,
        ),
      );
      setState(() {
        // Both views paint the same frame at the handoff. Discard the
        // outgoing switcher child immediately in either direction.
        if ((_pull.dx == 1) != (inward >= reveal)) _switchGeneration++;
        _pull = Offset(
          (inward / reveal).clamp(0.0, 1.0),
          (delta.dy * .58).clamp(-12.0, 10.0),
        );
        _pullFrame = next;
      });
      return;
    }
    final raw = original.topLeft + delta;
    final next = fit(original.width.clamp(minWidth, limit), raw);
    final overflow = raw.dx - next.left;
    setState(() {
      _moving = true;
      _overTrash = (point - target).distance <= 34;
      _origin = next.topLeft;
      _dropEdge =
          !_overTrash &&
              overflow.abs() >= 36 &&
              delta.dx.abs() > delta.dy.abs() &&
              overflow * delta.dx > 0
          ? overflow > 0
          : null;
    });
  }

  void _reportHandle(Rect? handle) {
    final report = widget.onHandleBounds;
    if (report == null) return;
    if (handle == null) {
      report(null);
      return;
    }
    final ratio = View.of(context).devicePixelRatio;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _rightEdge == null) return;
      final box = context.findRenderObject() as RenderBox;
      report(
        Rect.fromPoints(
          box.localToGlobal(handle.topLeft) * ratio,
          box.localToGlobal(handle.bottomRight) * ratio,
        ),
      );
    });
  }

  @override
  void dispose() {
    widget.dock?._slots.remove(this);
    widget.onHandleBounds?.call(null);
    super.dispose();
  }

  void _restore() {
    setState(() => _rightEdge = null);
    widget.dock?._slots.remove(this);
    widget.onTucked?.call(false);
  }

  void _floatOverflow(PreviewDock dock, Size area, Size frame, Size grab) {
    // Restore after layout so the live canvas can safely resume rendering.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _rightEdge == null || dock._slots.containsKey(this))
        return;
      final step = 24.0 * (dock._cascade++ % 8);
      final room = math.max(0.0, area.width - frame.width);
      final inset = math.min(room / 2, grab.width + 12 + step);
      _origin = Offset(
        _rightEdge! ? room - inset : inset,
        (76 + step) % math.max(1.0, area.height - frame.height),
      );
      _drag = null;
      _pull = Offset.zero;
      _pullFrame = null;
      _restore();
    });
  }

  void _finish(PointerEvent event, {bool cancelled = false}) {
    final drag = _drag;
    if (drag == null ||
        drag.points.remove(event.pointer) == null ||
        drag.points.isNotEmpty)
      return;
    final restore =
        !cancelled && drag.edge != null && (!drag.moved || _pull.dx == 1);
    if (restore && drag.moved) {
      _width = _pullFrame!.width;
      _origin = _pullFrame!.topLeft;
    }
    final remove = !cancelled && _moving && _overTrash;
    final edge = cancelled ? null : _dropEdge;
    setState(() {
      _drag = null;
      _pull = Offset.zero;
      _moving = _overTrash = false;
      _dropEdge = null;
      if (edge != null) _rightEdge = edge;
    });
    if (edge != null) {
      widget.onTucked?.call(true);
    }
    if (drag.edge != null && !restore) widget.onOpening?.call(false);
    if (restore) _restore();
    if (remove) widget.onRemove();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final area = constraints.biggest;
      final resized = _lastArea != null && _lastArea != area;
      _lastArea = area;
      if (resized) {
        if (_drag?.edge != null) widget.onOpening?.call(false);
        // A host resize invalidates pointer anchors and pending drop targets.
        _drag = null;
        _pullFrame = null;
        _pull = Offset.zero;
        _moving = _overTrash = false;
        _dropEdge = null;
      }
      if (area.width < 48 || area.height < 48) {
        _reportHandle(null);
        final dock = widget.dock;
        if (_rightEdge != null && dock != null) {
          dock._slots.remove(this);
          _floatOverflow(dock, area, area, Size.zero);
        }
        return const SizedBox.shrink();
      }
      final ratio = widget.aspectRatio.clamp(.4, 2.5);
      final limit = math.min(
        420.0,
        math.min(area.width - 24, (area.height - 24) * ratio),
      );
      final minWidth = math.min(limit, math.max(64.0, 56 * ratio));
      final width =
          (_width ?? math.min(area.width * .32, math.min(180.0, 180 * ratio)))
              .clamp(minWidth, limit);
      final height = math.min(area.height, width / ratio);
      final left = _origin.dx.clamp(0.0, area.width - width);
      final top = _origin.dy.clamp(0.0, area.height - height);
      final frame = Rect.fromLTWH(left, top, width, height);
      final tucked = _rightEdge != null;
      // Some Android launchers still intercept the outer edge even when
      // the host requests a Back exclusion. Leave room to grab farther in.
      final android = widget.onHandleBounds != null;
      final grabWidth = math.min(area.width, android ? 64.0 : 44.0);
      final grabHeight = android ? 60.0 : 48.0;
      final desired = Rect.fromLTWH(
        _rightEdge == true ? area.width - grabWidth : 0,
        (frame.center.dy - grabHeight / 2).clamp(
          0.0,
          math.max(0.0, area.height - grabHeight),
        ),
        grabWidth,
        grabHeight,
      );
      final dock = widget.dock;
      final placed = tucked && dock != null
          ? dock._place(this, _rightEdge!, desired, area)
          : desired;
      if (placed == null) {
        _reportHandle(null);
        _floatOverflow(dock!, area, frame.size, desired.size);
        return const SizedBox.shrink();
      }
      final handle = placed;
      _reportHandle(tucked ? handle : null);
      final target = Offset(area.width / 2, area.height - 36);
      final forming = tucked && _pull.dx == 1;
      final bounds = forming
          ? _pullFrame!
          : tucked
          ? handle
          : frame;
      final duration =
          !resized && _drag == null && !MediaQuery.disableAnimationsOf(context)
          ? const Duration(milliseconds: 210)
          : Duration.zero;
      final artwork = widget.artwork;
      return Stack(
        children: [
          AnimatedPositioned(
            duration: duration,
            curve: Curves.easeOutCubic,
            left: bounds.left,
            top: bounds.top,
            width: bounds.width,
            height: bounds.height,
            child: Semantics(
              label: tucked
                  ? 'Tucked ${widget.label.toLowerCase()}'
                  : widget.label,
              onTap: tucked ? _restore : null,
              child: Listener(
                key: const ValueKey('canvas-preview-window'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) => _down(event, frame, handle),
                onPointerMove: (event) =>
                    _update(event, area, ratio, minWidth, limit, target),
                onPointerUp: (event) => _finish(event),
                onPointerCancel: (event) => _finish(event, cancelled: true),
                child: _TrashPull(
                  active: _overTrash,
                  target: target - bounds.center,
                  child: AnimatedSwitcher(
                    key: ValueKey(_switchGeneration),
                    duration: duration,
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: tucked && !forming
                        ? _PreviewTab(
                            key: const ValueKey('canvas-preview-paint'),
                            right: _rightEdge!,
                            pull: _pull,
                            destination: _pullFrame?.shift(-handle.topLeft),
                            artwork: artwork,
                            animate: duration != Duration.zero,
                            palette: widget.palette,
                            paper: widget.paper,
                            ink: widget.ink,
                          )
                        : Material(
                            key: const ValueKey('canvas-preview-artwork'),
                            color: const Color(0xff45464a),
                            elevation: 3,
                            borderRadius: BorderRadius.circular(7),
                            clipBehavior: Clip.antiAlias,
                            child: artwork,
                          ),
                  ),
                ),
              ),
            ),
          ),
          if (_moving)
            Positioned(
              left: target.dx - 26,
              top: target.dy - 26,
              child: IgnorePointer(child: _TrashTarget(active: _overTrash)),
            ),
        ],
      );
    },
  );
}

/// Keep the pointer's original coordinate system while the artwork flows
/// toward the bin. Leaving the target reverses the same transition.
class _TrashPull extends StatelessWidget {
  const _TrashPull({
    required this.active,
    required this.target,
    required this.child,
  });
  final bool active;
  final Offset target;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 230),
    curve: Curves.easeOutCubic,
    tween: Tween(begin: 0, end: active ? 1 : 0),
    child: child,
    builder: (_, t, content) {
      if (t == 0) return content!;
      return LayoutBuilder(
        builder: (_, bounds) {
          final size = bounds.biggest;
          return Transform.translate(
            offset: target * t,
            transformHitTests: false,
            child: Transform.scale(
              scaleX: 1 + (52 / size.width - 1) * t,
              scaleY: 1 + (52 / size.height - 1) * t,
              child: ClipRRect(
                borderRadius: BorderRadius.all(
                  Radius.elliptical(size.width * t / 2, size.height * t / 2),
                ),
                child: content,
              ),
            ),
          );
        },
      );
    },
  );
}

/// The preview itself fills the circle. A light scrim keeps the white
/// icon legible over paper, and the lid hinges around its left edge.
class _TrashTarget extends StatelessWidget {
  const _TrashTarget({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 230),
    curve: Curves.easeOutCubic,
    tween: Tween(begin: 0, end: active ? 1 : 0),
    builder: (_, t, _) => DecoratedBox(
      key: const ValueKey('canvas-preview-trash'),
      decoration: BoxDecoration(
        color: Color.lerp(const Color(0xee353538), const Color(0x60000000), t),
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: .75 * t),
          width: 1.5,
        ),
      ),
      child: SizedBox.square(
        dimension: 52,
        child: Center(
          child: CustomPaint(size: const Size.square(24), painter: _BinIcon(t)),
        ),
      ),
    ),
  );
}

class _BinIcon extends CustomPainter {
  const _BinIcon(this.open);
  final double open;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2;
    canvas.drawPath(
      Path()
        ..moveTo(5, 8)
        ..lineTo(6, 20)
        ..quadraticBezierTo(6, 21, 8, 21)
        ..lineTo(16, 21)
        ..quadraticBezierTo(18, 21, 18, 20)
        ..lineTo(19, 8),
      stroke,
    );
    canvas.drawLine(const Offset(10, 11), const Offset(10, 17), stroke);
    canvas.drawLine(const Offset(14, 11), const Offset(14, 17), stroke);
    canvas.save();
    canvas.translate(4, 5 - 1.5 * open);
    canvas.rotate(-.53 * open);
    canvas.drawPath(
      Path()
        ..moveTo(-1, 0)
        ..lineTo(17, 0)
        ..moveTo(5, 0)
        ..lineTo(6, -2.5)
        ..lineTo(10, -2.5)
        ..lineTo(11, 0),
      stroke,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BinIcon old) => open != old.open;
}

/// Damped surface motion. Stops after the dock or release transition.
class _TabReturn extends Curve {
  const _TabReturn();

  @override
  double transformInternal(double t) =>
      1 - math.exp(-5.4 * t) * (math.cos(10 * t) + .54 * math.sin(10 * t));
}

class _PreviewTab extends StatelessWidget {
  const _PreviewTab({
    required super.key,
    required this.right,
    required this.pull,
    required this.destination,
    required this.artwork,
    required this.animate,
    required this.palette,
    this.paper,
    required this.ink,
  });

  final bool right, animate;
  final Rect? destination;
  final Widget artwork;
  final Offset pull;
  final ValueListenable<List<int>>? palette;
  final Color ink;
  final Color? paper;

  @override
  Widget build(BuildContext context) {
    final colors = palette;
    return colors == null
        ? _paint(context, const [])
        : ValueListenableBuilder<List<int>>(
            valueListenable: colors,
            builder: (context, samples, _) => _paint(context, samples),
          );
  }

  Widget _paint(BuildContext context, List<int> samples) {
    final main = samples.isEmpty ? ink.withAlpha(255) : Color(samples.first);
    final base = paper == null
        ? null
        : Color.alphaBlend(paper!, const Color(0xff808080));
    // Keep the entire tab one flat color, even on a single-color canvas.
    final luminance = main.computeLuminance();
    final color =
        base != null && (luminance - base.computeLuminance()).abs() < .15
        ? Color.lerp(main, luminance < .35 ? Colors.white : Colors.black, .32)!
        : main;
    return TweenAnimationBuilder<Color?>(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      tween: ColorTween(begin: color, end: color),
      builder: (_, tint, _) => TweenAnimationBuilder<Offset>(
        duration: animate ? const Duration(milliseconds: 490) : Duration.zero,
        tween: Tween(begin: animate ? const Offset(.29, -9) : pull, end: pull),
        curve: const _TabReturn(),
        builder: (_, offset, _) => LayoutBuilder(
          builder: (_, constraints) {
            final size = constraints.biggest;
            final progress = offset.dx.clamp(0.0, 1.0);
            final stretch = (offset.dx / .33).clamp(-.2, 1.0);
            final form = Curves.easeInOut.transform(
              ((progress - .33) / .67).clamp(0.0, 1.0),
            );
            final end = destination;
            final bead = CustomPaint(
              painter: _EdgePaint(right, Offset(stretch, offset.dy), tint!),
            );
            if (end == null || form == 0) return bead;
            // Start at the tip of the tab. Its center and outline become
            // the exact frame that takes over when the gesture detaches.
            final x = 34 + (size.width - 44).clamp(0.0, 20.0) * .65;
            final start = Rect.fromCircle(
              center: Offset(
                right ? size.width - x : x,
                size.height / 2 + (offset.dy + 2).clamp(-12.0, 12.0),
              ),
              radius: 7,
            );
            final rect = Rect.lerp(start, end, form)!;
            final radius = 7 + math.sin(math.pi * form) * 24;
            // Even opaque artwork would leave a rectangular cut across a
            // diagonal neck. Morph the entire connected surface first, then
            // reveal the image once the neck has pinched shut. Both stages
            // follow drag distance, including on reversal and reduced motion.
            const split = .87;
            // The contour already tapers cubically. Easing twice leaves a
            // long subpixel thread with only antialiased outline visible.
            final taper = ((progress - .33) / (split - .33)).clamp(0.0, 1.0);
            final frame = RRect.fromRectAndRadius(rect, Radius.circular(radius));
            final outline = progress >= split
                ? (Path()..addRRect(frame))
                : _fluidOutline(size, rect, radius, right, taper);
            final blend = Curves.easeInOut.transform(
              ((progress - .70) / (split - .70)).clamp(0.0, 1.0),
            );
            final surface = Color.lerp(tint, const Color(0xff45464a), blend)!;
            final reveal = Curves.easeInOut.transform(
              ((progress - split) / (.98 - split)).clamp(0.0, 1.0),
            );
            return CustomPaint(
              painter: _FluidPaint(outline, surface, form, false, frame: frame),
              foregroundPainter: _FluidPaint(outline, surface, form, true),
              child: Stack(
                clipBehavior: Clip.none,
                fit: StackFit.expand,
                children: [
                  Positioned.fromRect(
                    rect: rect,
                    child: Opacity(
                      key: const ValueKey('canvas-preview-forming'),
                      opacity: reveal,
                      child: ClipPath(
                        clipper: _FrameClip(outline, rect.topLeft),
                        child: artwork,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// Work inward from either edge. Leave the near side open between the
// two joins, including when the emerging frame is still a circle.
Path _fluidOutline(Size size, Rect frame, double radius, bool right, double t) {
  final x = right ? size.width - frame.right : frame.left;
  final y = size.height / 2;
  final r = math.min(radius, frame.shortestSide / 2);
  final far = x + frame.width;
  final top = frame.top, bottom = frame.bottom;
  final mid = y.clamp(top + r, bottom - r);
  final neck = (6.912 + 4 * t) * (1 - t * t * t);
  final opening = math.min(r, 7 + 5 * t) * (1 - t * t * t);
  final arc = Radius.circular(r);
  final path = Path()..moveTo(0, y - neck);

  // Join the straight side or its corner with the exact tangent there.
  void join(bool upper) {
    final sign = upper ? -1.0 : 1.0;
    final cy = upper ? top + r : bottom - r;
    // A steep pull needs room on the facing corner. Spread the join
    // around that arc so the two curves do not collapse to a hairline.
    final rise = (sign * (y - cy)).clamp(0.0, r);
    final reach = opening + (r - opening) * .94 * (rise / r) * (1 - t * t * t * t);
    final gap = (reach - (cy - mid).abs()).clamp(0.0, r);
    final sine = gap / r;
    final cosine = math.sqrt(math.max(0.0, 1 - sine * sine));
    final px = x + r * (1 - cosine), py = mid + sign * reach;
    final control = math.min(px * .45, opening * .9);
    final cx = px - control * sine, by = py - sign * control * cosine;
    final edge = y + sign * neck;
    final end = upper ? top : bottom;
    if (upper) {
      path.cubicTo(px * .38, edge, cx, by, px, py);
      if (gap == 0) path.lineTo(x, cy);
      if (gap < r) path.arcToPoint(Offset(x + r, end), radius: arc);
    } else {
      if (gap < r) {
        path.arcToPoint(Offset(px, gap == 0 ? cy : py), radius: arc);
      }
      if (gap == 0) path.lineTo(px, py);
      path.cubicTo(cx, by, px * .38, edge, 0, edge);
    }
  }

  join(true);
  path
    ..lineTo(far - r, top)
    ..arcToPoint(Offset(far, top + r), radius: arc)
    ..lineTo(far, bottom - r)
    ..arcToPoint(Offset(far - r, bottom), radius: arc)
    ..lineTo(x + r, bottom);
  join(false);
  return right
      ? path.transform((Matrix4.identity()
          ..setEntry(0, 0, -1)
          ..setEntry(0, 3, size.width)).storage)
      : path;
}

// The overlay lives in frame coordinates, the border in handle coordinates.
// Reuse the actual contour, including its fractional positions and joins.
class _FrameClip extends CustomClipper<Path> {
  const _FrameClip(this.outline, this.origin);
  final Path outline;
  final Offset origin;

  @override
  Path getClip(Size size) => outline.shift(-origin);

  @override
  bool shouldReclip(_FrameClip old) =>
      outline != old.outline || origin != old.origin;
}

class _FluidPaint extends CustomPainter {
  const _FluidPaint(this.path, this.color, this.t, this.stroke, {this.frame});
  final RRect? frame;
  final Path path;
  final Color color;
  final double t;
  final bool stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (stroke) {
      final line = color.computeLuminance() < .35 ? Colors.white24 : Colors.black26;
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = line.withValues(alpha: line.a * (1 - t * t));
    }
    if (!stroke && t > .75) {
      canvas.drawShadow(Path()..addRRect(frame!), Colors.black, 3 * (t - .75) * 4, false);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_FluidPaint old) => old.path != path || old.color != color;
}

class _EdgePaint extends CustomPainter {
  const _EdgePaint(this.right, this.pull, this.color);
  final bool right;
  final Offset pull;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(right ? size.width : 0, size.height / 2);
    if (right) canvas.scale(-1, 1);

    final stretch = pull.dx.clamp(0.0, 1.0);
    final squash = (-pull.dx * 5).clamp(0.0, 1.0);
    final extra = (size.width - 44).clamp(0.0, 20.0);
    final x = 7 + extra * .65 + 27 * stretch - 3 * squash;
    final y =
        (pull.dy + 2 * stretch).clamp(-12.0, 12.0) * (.63 + .37 * stretch);
    final rx = 8.5 + extra * .25 * (1 - stretch) - 1.5 * stretch - 2 * squash;
    final ry = 10 + extra * .16 * (1 - stretch) - 2.8 * stretch + 2 * squash;
    // A narrow neck opens into a round bead. Keep the nose tangent to
    // both arcs as the neck stretches toward the emerging artwork.
    final neck = ry * (.56 + .4 * stretch);
    final front = x + rx;
    const k = .55228475; // Quarter-circle cubic control distance.
    final path = Path()
      ..moveTo(0, -neck)
      ..cubicTo(x * .38, -neck, x * .45, y - ry, x, y - ry)
      ..cubicTo(x + k * rx, y - ry, front, y - k * ry, front, y)
      ..cubicTo(front, y + k * ry, x + k * rx, y + ry, x, y + ry)
      ..cubicTo(x * .45, y + ry, x * .38, neck, 0, neck);
    canvas.drawPath(path, Paint()..color = color);
    // Keep near-black and white drops visible over matching artwork.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color.computeLuminance() < .35
            ? Colors.white24
            : Colors.black26,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_EdgePaint old) =>
      old.right != right || old.pull != pull || old.color != color;
}

class _PreviewDrag {
  _PreviewDrag({
    required this.pointer,
    required this.points,
    required this.touch,
    required this.frame,
    required this.handle,
    required this.edge,
    required this.horizontal,
    required this.vertical,
  });

  Offset pointer;
  final Map<int, Offset> points;
  final bool touch;
  bool pinching = false, moved = false;
  double get span => (points.values.first - points.values.last).distance;
  Rect frame;
  final Rect handle;
  final bool? edge;
  final int horizontal, vertical;

  bool get resizing => edge == null && horizontal != 0 && vertical != 0;
}

class _LiveInk extends CustomPainter {
  _LiveInk(this.stroke, this.doc) : super(repaint: stroke);
  final ValueNotifier<ui.Picture?> stroke;
  final Sketch doc;

  @override
  void paint(Canvas canvas, Size size) {
    final picture = stroke.value;
    if (picture == null) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / doc.width, size.height / doc.height);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiveInk old) => stroke != old.stroke || doc != old.doc;
}
