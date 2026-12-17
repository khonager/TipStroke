import 'dart:typed_data';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'tip_icon.dart';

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
    required this.onRemove,
  });

  final Sketch doc;
  final Listenable changes;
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
  Offset _origin = const Offset(12, 76);
  double? _width;
  bool? _rightEdge;
  _PreviewDrag? _drag;
  bool _moving = false;
  bool _overTrash = false;
  bool? _dropEdge;
  double _pull = 0;

  final _stroke = ValueNotifier<ui.Picture?>(null);
  Timer? _throttle;
  bool _queued = false, _dirty = false;
  int? _strokeRevision;

  // Paint callbacks arrive after the canvas has used its texture cache.
  // Coalesce them outside paint so only this small boundary needs repainting.
  void paperPainted(void Function(Canvas) draw) {
    if (_rightEdge != null || _queued ||
        (!widget.doc.wetStroke && _stroke.value == null)) return;
    if (_throttle != null) {
      _dirty = true;
      return;
    }
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _queued = false;
      void update() {
        if (!mounted || _rightEdge != null) return;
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
    widget.changes.addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(CanvasPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.changes != oldWidget.changes) {
      oldWidget.changes.removeListener(_schedule);
      widget.changes.addListener(_schedule);
    }
    if (widget.doc != oldWidget.doc) {
      _clearStroke();
      _releaseSources();
      _work?.cancel();
      _image?.dispose();
      _image = null;
      _schedule();
    }
  }

  void _schedule() {
    _pending = true;
    if (_rendering || _scheduled || _rightEdge != null) return;
    _scheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) unawaited(_refresh());
    });
    binding.ensureVisualUpdate();
  }

  Future<void> _refresh() async {
    if (!_pending || _rightEdge != null) return;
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
      if (!mounted || work.cancelled) {
        image.dispose();
        return;
      }
      if (!doc.wetStroke && doc.artworkRevision == revision) _clearStroke();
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
    widget.changes.removeListener(_schedule);
    _work?.cancel();
    _image?.dispose();
    super.dispose();
  }

  void _restore() {
    setState(() => _rightEdge = null);
    _schedule();
  }

  void _finish({bool cancelled = false}) {
    final remove = !cancelled && _moving && _overTrash;
    final edge = cancelled ? null : _dropEdge;
    setState(() {
      _drag = null;
      _pull = 0;
      _moving = _overTrash = false;
      _dropEdge = null;
      if (edge != null) _rightEdge = edge;
    });
    if (edge != null) {
      _clearStroke();
      _work?.cancel();
      _releaseSources();
    }
    if (remove) widget.onRemove();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final area = constraints.biggest;
      if (area.width < 48 || area.height < 48) return const SizedBox.shrink();
      final ratio = (widget.doc.pageWidth / widget.doc.pageHeight).clamp(.4, 2.5);
      final limit = math.min(420.0, math.min(area.width, area.height * ratio));
      final minWidth = math.min(limit, math.max(64.0, 56 * ratio));
      final width =
          (_width ?? math.min(area.width * .32, math.min(180.0, 180 * ratio)))
              .clamp(minWidth, limit);
      final height = width / ratio;
      final left = _origin.dx.clamp(0.0, area.width - width);
      final top = _origin.dy.clamp(0.0, area.height - height);
      final frame = Rect.fromLTWH(left, top, width, height);
      final tucked = _rightEdge != null;
      final handle = Rect.fromLTWH(
        _rightEdge == true ? area.width - 44 : 0,
        (frame.center.dy - 24).clamp(0.0, area.height - 48),
        44,
        48,
      );
      final target = Offset(area.width / 2, area.height - 36);
      final bounds = tucked ? handle : frame;
      final duration = _drag == null && !MediaQuery.disableAnimationsOf(context)
          ? const Duration(milliseconds: 210)
          : Duration.zero;
      return Stack(
        children: [
          if (_moving)
            Positioned(
              left: target.dx - 26,
              top: target.dy - 26,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: _overTrash
                        ? const Color(0xffd54b40)
                        : const Color(0xee353538),
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(
                    dimension: 52,
                    child: TipIcon(Icons.delete_outline, color: Colors.white),
                  ),
                ),
              ),
            ),
          AnimatedPositioned(
            duration: duration,
            curve: Curves.easeOutCubic,
            left: bounds.left,
            top: bounds.top,
            width: bounds.width,
            height: bounds.height,
            child: Semantics(
              label: tucked ? 'Tucked canvas preview' : 'Canvas preview',
              onTap: tucked ? _restore : null,
              child: GestureDetector(
                key: const ValueKey('canvas-preview-window'),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onTap: tucked ? _restore : null,
                onPanStart: (details) {
                  final p = details.localPosition;
                  final corner = math.min(18.0, math.min(width, height) / 4);
                  final fromLeft = p.dx < corner;
                  final fromTop = p.dy < corner;
                  _drag = _PreviewDrag(
                    pointer: details.globalPosition,
                    local: p,
                    frame: frame,
                    handle: handle,
                    edge: _rightEdge,
                    horizontal: fromLeft ? -1 : (p.dx > width - corner ? 1 : 0),
                    vertical: fromTop ? -1 : (p.dy > height - corner ? 1 : 0),
                  );
                },
                onPanUpdate: (details) {
                  final drag = _drag;
                  if (drag == null) return;
                  final delta = details.globalPosition - drag.pointer;
                  final original = drag.frame;
                  if (drag.resizing) {
                    final roomX = drag.horizontal < 0
                        ? original.right
                        : area.width - original.left;
                    final roomY = drag.vertical < 0
                        ? original.bottom
                        : area.height - original.top;
                    final max = math.max(
                      minWidth,
                      math.min(limit, math.min(roomX, roomY * ratio)),
                    );
                    final growth =
                        (delta.dx * drag.horizontal +
                            delta.dy * drag.vertical / ratio) /
                        (1 + 1 / (ratio * ratio));
                    final next = (original.width + growth).clamp(minWidth, max);
                    setState(() {
                      _width = next;
                      _origin = Offset(
                        drag.horizontal < 0
                            ? original.right - next
                            : original.left,
                        drag.vertical < 0
                            ? original.bottom - next / ratio
                            : original.top,
                      );
                    });
                    return;
                  }
                  final edge = drag.edge;
                  if (_rightEdge != null) {
                    final inward = edge == true ? -delta.dx : delta.dx;
                    if (inward < 36) {
                      final pull = (inward / 36).clamp(0.0, 1.0);
                      if (pull != _pull) setState(() => _pull = pull);
                      return;
                    }
                    _restore();
                  }
                  final finger =
                      (edge == null ? original : drag.handle).topLeft +
                      drag.local +
                      delta;
                  final rawX = edge == null
                      ? original.left + delta.dx
                      : finger.dx - width / 2;
                  setState(() {
                    _moving = true;
                    _overTrash = (finger - target).distance <= 34;
                    _origin = Offset(
                      rawX.clamp(0.0, area.width - width),
                      (original.top + delta.dy).clamp(
                        0.0,
                        area.height - height,
                      ),
                    );
                    _dropEdge = rawX < -10 && delta.dx < 0
                        ? false
                        : rawX + width > area.width + 10 && delta.dx > 0
                        ? true
                        : null;
                  });
                },
                onPanEnd: (_) => _finish(),
                onPanCancel: () => _finish(cancelled: true),
                child: AnimatedSwitcher(
                  duration: duration,
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  child: tucked
                      ? TweenAnimationBuilder<double>(
                          key: const ValueKey('canvas-preview-paint'),
                          duration: duration,
                          tween: Tween(begin: 1, end: _pull),
                          curve: Curves.easeOutBack,
                          builder: (_, pull, _) => CustomPaint(
                            painter: _EdgePaint(_rightEdge!, pull),
                          ),
                        )
                      : Material(
                          key: const ValueKey('canvas-preview-artwork'),
                          color: const Color(0xff45464a),
                          elevation: 3,
                          borderRadius: BorderRadius.circular(7),
                          clipBehavior: Clip.antiAlias,
                          child: RotatedBox(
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
                        ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The contact line stays on the glass as the rounded end pulls away.
/// Only the existing dock transition and direct pointer input move the paint.
class _EdgePaint extends CustomPainter {
  const _EdgePaint(this.right, this.pull);
  final bool right;
  final double pull;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(right ? size.width : 0, size.height / 2);
    if (right) canvas.scale(-1, 1);
    final x = 12 + 23 * pull;
    final y = 2 + 2 * pull;
    final neck = 6 - 4 * pull;
    final mid = 3 + 13 * pull;
    final paint = Path()
      ..moveTo(-1, -24)
      ..cubicTo(3, -21, 0, y - neck, mid, y - neck)
      ..cubicTo(mid + x * .16, y - neck, x - 6, y - 7, x - 5, y - 7)
      ..cubicTo(x - 1, y - 7, x, y - 4, x, y)
      ..cubicTo(x, y + 5, x - 2, y + 7, x - 6, y + 7)
      ..cubicTo(x - 7, y + 7, mid + x * .12, y + neck, mid, y + neck)
      ..cubicTo(1, y + neck, 4, 22, -1, 24)
      ..close();
    canvas.drawShadow(paint, const Color(0xbb090b11), 2, false);
    canvas.drawPath(paint, Paint()..shader = ui.Gradient.radial(
      Offset(x * .7, y - 3), x * .65 + 4,
      const [Color(0xff93959f), Color(0xff656771), Color(0xff363841)],
      const [0, .54, 1],
    ));
    canvas.drawPath(paint, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = const Color(0x99dddfe7));
    canvas.drawPath(
      Path()..moveTo(x - 5, y - 5)..quadraticBezierTo(x - 2, y - 5, x - 2, y - 1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.3
        ..color = const Color(0xcfffffff),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EdgePaint old) => old.right != right || old.pull != pull;
}

class _PreviewDrag {
  const _PreviewDrag({
    required this.pointer,
    required this.local,
    required this.frame,
    required this.handle,
    required this.edge,
    required this.horizontal,
    required this.vertical,
  });

  final Offset pointer, local;
  final Rect frame, handle;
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
