import 'app_accents.dart' show AppAccents;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'fine_slider.dart';
import 'tip_icon.dart';
import 'photo_layer.dart';
import 'gesture_options.dart';
import 'photo_snapping.dart';
import 'sketch.dart';
import 'warp_mesh.dart';

enum _PhotoTool {
  move('Move', Icons.open_with),
  crop('Crop', Icons.crop),
  stretch('Stretch', Icons.aspect_ratio),
  distort('Distort', Icons.crop_free),
  warp('Warp', Icons.grid_4x4),
  push('Push', Icons.swipe),
  bulge('Bulge', Icons.zoom_out_map),
  pinch('Pinch', Icons.zoom_in_map);

  const _PhotoTool(this.label, this.icon);
  final String label;
  final IconData icon;
  bool get brush => this == push || this == bulge || this == pinch;
  bool get grid => this == distort || this == warp;
}

/// Mounted in the workspace between the paper and the editor controls.
/// The paper owns the camera and the lifetime of the retained preview.
class PhotoTransformSession {
  final _key = GlobalKey<_PhotoMotionState>();
  final _result = Completer<bool>();
  Future<bool> get result => _result.future;
  late final Widget child;
  final contacts = <int, Offset>{};
  final touches = <int>{};
  late final ValueChanged<Offset> panCanvas;
  late final VoidCallback fitCanvas;
  bool navigating = false, panningOutside = false;
  Offset? _span;
  bool get pinchingImage => _span != null;

  void startContact() {
    final state = _key.currentState;
    if (state == null || state.applying) return;
    if (contacts.length == 1) {
      final point = contacts.values.single;
      final frame = state.frame(state.widget.toGlobal);
      panningOutside =
          state.tool == _PhotoTool.move &&
          !frame.contains(point) &&
          (point - frame.rotate).distance > 22 &&
          frame.points.every((p) => (point - p).distance >= frame.handleRadius);
      navigating = panningOutside;
      return;
    }
    navigating = true;
    final outside = panningOutside;
    panningOutside = false;
    if (contacts.length != 2) return;
    _span = null;
    if (outside || touches.length != 2) return;
    final a = contacts.values.first, b = contacts.values.last;
    final frame = state.frame(state.widget.toGlobal);
    if (!frame.contains(a) || !frame.contains(b) || (b - a).distance <= 1)
      return;
    rebasePinch();
  }

  // A third finger may lift leaving a different pair. Preserve the target
  // but measure from the current pose and span to avoid a jump.
  void rebasePinch() {
    final state = _key.currentState!;
    final a = contacts.values.first, b = contacts.values.last;
    state.initial = state.pose;
    state.down = state.widget.toDocument((a + b) / 2, starting: false);
    _span = b - a;
  }

  void updatePinch() {
    final state = _key.currentState;
    if (state == null || state.applying) return;
    final a = contacts.values.first, b = contacts.values.last;
    final span = b - a;
    if (_span!.distance <= 1) return rebasePinch();
    if (span.distance <= 1) return;
    final focal = state.widget.toDocument((a + b) / 2, starting: false);
    if (focal == null || state.down == null) return;
    state.transformImage(
      state.down!,
      focal,
      span.distance / _span!.distance,
      span.direction - _span!.direction,
    );
  }

  void resetContacts() {
    _span = null;
    navigating = panningOutside = false;
  }

  void cancel() {
    if (_key.currentState?.applying != true && !_result.isCompleted) {
      _result.complete(false);
    }
  }

  Future<bool> finish() async {
    final state = _key.currentState;
    if (state == null || state.applying || _result.isCompleted) return false;
    await state.apply();
    if (!_result.isCompleted) return false;
    await result;
    return true;
  }

  void cameraChanged({required bool refreshTiles}) {
    final state = _key.currentState;
    if (state == null || state.applying) return;
    state.guideRevision.value++;
    if (refreshTiles) {
      state.queued = state.pose;
      state.showLatest();
    }
  }
}

Future<bool> recordPhotoGesture(
  BuildContext context,
  Sketch doc,
  int? end,
  RecordingTiming timing, {
  required GestureOptions gestures,
  required Future<void> Function() saveGestures,
  required double Function() viewScale,
  required Offset Function(Offset document) toGlobal,
  required Offset? Function(Offset global, {required bool starting}) toDocument,
  required Future<void> Function(PhotoLayer pose, double opacity) preview,
  required Future<bool> Function(PhotoTransformSession) showInline,
  required Widget Function(Widget, PhotoTransformSession) camera,
}) async {
  final session = end == null ? PhotoTransformSession() : null;
  final editor = _PhotoMotion(
    doc,
    end,
    timing,
    toDocument,
    toGlobal,
    preview,
    gestures,
    saveGestures,
    viewScale,
    session,
    camera,
    key: session?._key,
  );
  if (session != null) {
    session.child = editor;
    return showInline(session);
  }
  return await showGeneralDialog<bool>(
        context: context,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => editor,
      ) ??
      false;
}

class _PhotoMotion extends StatefulWidget {
  const _PhotoMotion(
    this.doc,
    this.end,
    this.timing,
    this.toDocument,
    this.toGlobal,
    this.preview,
    this.gestures,
    this.saveGestures,
    this.viewScale,
    this.session,
    this.camera, {
    super.key,
  });
  final PhotoTransformSession? session;
  final Widget Function(Widget, PhotoTransformSession) camera;
  final GestureOptions gestures;
  final Future<void> Function() saveGestures;
  final double Function() viewScale;
  final Sketch doc;
  final int? end;
  final RecordingTiming timing;
  final Offset? Function(Offset global, {required bool starting}) toDocument;
  final Offset Function(Offset document) toGlobal;
  final Future<void> Function(PhotoLayer pose, double opacity) preview;
  @override
  State<_PhotoMotion> createState() => _PhotoMotionState();
}

class _PhotoMotionState extends State<_PhotoMotion>
    with WidgetsBindingObserver {
  late final start = widget.doc.selectedFrame;
  late final original = widget.doc.layerPhoto(widget.doc.activeLayer)!;
  late PhotoLayer pose = original;
  late final initialOpacity = widget.doc.layerOpacity(widget.doc.activeLayer);
  late double opacity = initialOpacity;
  bool showOpacity = false;
  Offset? cropAnchor;
  Rect? movingCrop;
  Rect cropBox(PhotoLayer photo) {
    final points = photo.crop;
    if (points == null) return const Rect.fromLTWH(0, 0, 1, 1);
    var bounds = Rect.fromPoints(
      Offset(points[0], points[1]),
      Offset(points[2], points[3]),
    );
    for (var i = 4; i < 8; i += 2) {
      final pt = Offset(points[i], points[i + 1]);
      bounds = bounds.expandToInclude(Rect.fromPoints(pt, pt));
    }
    final clipped = bounds.intersect(const Rect.fromLTWH(0, 0, 1, 1));
    return clipped.isEmpty ? const Rect.fromLTWH(0, 0, 1, 1) : clipped;
  }

  void beginCrop(Offset global) {
    final rect = cropBox(initial);
    movingCrop = null;
    cropAnchor = anchorUV;
    var nearest = 23.0;
    for (final corner in [
      rect.topLeft,
      rect.topRight,
      rect.bottomRight,
      rect.bottomLeft,
    ]) {
      final distance =
          (widget.toGlobal(initial.documentCoordinates(corner)) - global)
              .distance;
      if (distance < nearest) {
        nearest = distance;
        cropAnchor = rect.center * 2 - corner;
      }
    }
    if (nearest == 23 && initial.crop != null && rect.contains(anchorUV!)) {
      movingCrop = rect;
    }
  }

  void cropTo(Offset focal) {
    final uv = initial.imageCoordinates(focal);
    final rect = movingCrop;
    final Rect next;
    if (rect != null) {
      final delta = uv - anchorUV!;
      next = rect.shift(
        Offset(
          delta.dx.clamp(-rect.left, 1 - rect.right),
          delta.dy.clamp(-rect.top, 1 - rect.bottom),
        ),
      );
    } else {
      final box = Rect.fromPoints(cropAnchor!, uv);
      next = box.intersect(const Rect.fromLTWH(0, 0, 1, 1));
      if (next.width * initial.width < 1 || next.height * initial.height < 1)
        return;
    }
    previewAction(initial.withCrop(next));
  }

  bool get changed => widget.end == null
      ? !identical(pose, original) || opacity != initialOpacity
      : samples.length >= 2;
  late final targets = PhotoSnapping(
    Rect.fromLTWH(
      0,
      0,
      widget.doc.width.toDouble(),
      widget.doc.height.toDouble(),
    ),
    [
      for (var i = 0; i < widget.doc.layerCount; i++)
        if (i != widget.doc.activeLayer && widget.doc.isLayerShown(i))
          if (widget.doc.photoAtFrame(i, start) case final photo?) photo,
    ],
  );
  late PhotoLayer initial;
  bool rotating = false, scaling = false;
  late Offset rotationCenter;

  // Paint and hit-test the very same frame in screen coordinates. A flip
  // changes the artwork inside the frame, never the side with the handle.
  _MoveFrame frame(Offset Function(Offset) project) {
    var rect = mesh.bounds;
    if (pose.crop != null) {
      final clipped = rect.intersect(cropBox(pose));
      if (!clipped.isEmpty) rect = clipped;
    }
    final top = pose.stretchY < 0 ? rect.bottom : rect.top;
    final bottom = pose.stretchY < 0 ? rect.top : rect.bottom;
    return _MoveFrame([
      for (final y in [top, bottom])
        for (final x in [rect.left, rect.right])
          project(pose.documentCoordinates(Offset(x, y))),
    ]);
  }

  Offset? down;
  _PhotoTool tool = _PhotoTool.move;
  int grid = 4;
  double radius = .25;
  late WarpMesh mesh = original.warp == null
      ? WarpMesh.identity()
      : WarpMesh.fromCoordinates(original.warp!);
  (int, int)? control;
  Offset? anchorUV, lastPoint;
  int get divisions => tool == _PhotoTool.warp ? grid : 1;

  Offset screenPoint(int col, int row) {
    final uv = mesh.map(Offset(col / divisions, row / divisions));
    return widget.toGlobal(pose.documentCoordinates(uv));
  }

  Offset overlayPoint(Offset document) {
    final overlay = context.findRenderObject() as RenderBox;
    return overlay.globalToLocal(widget.toGlobal(document));
  }

  void chooseTool(_PhotoTool next) => setState(() {
    tool = next;
    mesh = pose.warp == null
        ? WarpMesh.identity()
        : WarpMesh.fromCoordinates(pose.warp!);
    lastPoint = null;
  });
  final guideRevision = ValueNotifier(0);
  final clock = Stopwatch();
  final samples = <MotionSample>[];
  PhotoLayer? queued;
  bool rendering = false, applying = false;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.end == null ||
        widget.doc.photoAtFrame(widget.doc.activeLayer, start) == null) {
      refreshAfterLayout();
    }
  }

  void refreshAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || applying) return;
      queued = pose;
      showLatest();
    });
  }

  @override
  void didChangeMetrics() => refreshAfterLayout();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock.stop();
    guideRevision.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!applying &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused) &&
        ModalRoute.of(context)?.isCurrent == true) {
      cancel();
    }
  }

  Future<void> showLatest() async {
    if (rendering) return;
    rendering = true;
    try {
      while (mounted && queued != null) {
        final next = queued!;
        queued = null;
        await widget.preview(next, opacity);
      }
    } catch (_) {
      if (mounted)
        setState(() => error = 'The image preview could not be rendered.');
    } finally {
      rendering = false;
    }
  }

  void cancel() {
    if (widget.session case final session?) {
      session.cancel();
    } else {
      Navigator.pop(context);
    }
  }

  bool get navigating => widget.session?.navigating ?? false;
  Offset? contact;
  void begin(ScaleStartDetails details) {
    if (widget.session != null && (navigating || details.pointerCount != 1))
      return;
    // ScaleStartDetails reports the position after touch slop. Keep the
    // initial contact for handle hit testing and the first movement.
    final start = details.pointerCount == 1 && widget.end == null
        ? contact ?? details.focalPoint
        : details.focalPoint;
    contact = null;
    down = widget.toDocument(start, starting: true);
    if (down == null) return;
    initial = pose;
    anchorUV = pose.imageCoordinates(down!);
    lastPoint = down;
    control = null;
    if (tool == _PhotoTool.crop) beginCrop(start);
    rotating = scaling = false;
    if (widget.session != null && tool == _PhotoTool.move) {
      final box = frame(widget.toGlobal);
      rotating = (start - box.rotate).distance <= 22;
      if (rotating) {
        rotationCenter =
            widget.toDocument(box.center, starting: false) ??
            Offset(initial.x, initial.y);
      }
      // Leave the center of small images available for dragging.
      final hit = box.handleRadius;
      scaling = !rotating && box.points.any((p) => (start - p).distance < hit);
    }
    if (tool.grid) {
      var nearest = 36.0;
      for (var row = 0; row <= divisions; row++) {
        for (var col = 0; col <= divisions; col++) {
          final distance = (screenPoint(col, row) - start).distance;
          if (distance < nearest) {
            control = (col, row);
            nearest = distance;
          }
        }
      }
    }
    if (widget.end != null) {
      if (samples.isEmpty) samples.add((micros: 0, pose: pose));
      clock.start();
    }
  }

  void update(ScaleUpdateDetails details) {
    if (widget.session != null && (navigating || details.pointerCount != 1))
      return;
    final anchor = down,
        focal = widget.toDocument(details.focalPoint, starting: false);
    if (anchor == null || focal == null) return;
    if (rotating || scaling) {
      final center = rotating ? rotationCenter : Offset(initial.x, initial.y);
      final from = anchor - center, to = focal - center;
      if (from.distance < 1e-6 || to.distance < 1e-6) return;
      final degrees = (to.direction - from.direction) * 180 / math.pi;
      final raw = initial.angle + degrees;
      final angle = raw + ((pose.angle - raw) / 360).round() * 360;
      final scale = (initial.scale * to.distance / from.distance).clamp(
        .001,
        1000.0,
      );
      var next = initial.positioned(
        initial.x,
        initial.y,
        scaling ? scale : initial.scale,
        rotating ? angle : initial.angle,
      );
      if (widget.gestures.imageSnapping) {
        final aligned = targets.align(
          next,
          widget.gestures.imageSnapAngle,
          widget.gestures.imageSnapStrength,
          widget.viewScale(),
        );
        next = rotating
            ? next.positioned(next.x, next.y, next.scale, aligned.angle)
            : aligned;
      }
      if (rotating) {
        // Keep the visible center fixed even for an off-center crop or mesh.
        final pivot = initial.imageCoordinates(center);
        final shift = center - next.documentCoordinates(pivot);
        next = next.positioned(
          next.x + shift.dx,
          next.y + shift.dy,
          next.scale,
          next.angle,
        );
      }
      previewAction(next);
      return;
    }
    if (tool != _PhotoTool.move && details.pointerCount == 1) {
      final previous = lastPoint;
      lastPoint = focal;
      if (previous == null || previous == focal) return;
      if (tool == _PhotoTool.crop) {
        cropTo(focal);
      } else if (tool == _PhotoTool.stretch) {
        previewAction(pose.stretchFrom(anchorUV!, previous, focal));
      } else {
        final from = pose.imageCoordinates(previous);
        final delta = pose.imageCoordinates(focal) - from;
        final WarpMesh next;
        if (tool.grid) {
          final handle = control;
          if (handle == null) return;
          next = tool == _PhotoTool.distort
              ? mesh.distortCorner(handle.$1, handle.$2, delta)
              : mesh.moveControl(handle.$1, handle.$2, grid, delta);
        } else {
          final mode = switch (tool) {
            _PhotoTool.push => SelectionTransformMode.push,
            _PhotoTool.bulge => SelectionTransformMode.bulge,
            _ => SelectionTransformMode.pinch,
          };
          next = mesh.deform(
            mode,
            tool == _PhotoTool.push ? from : anchorUV!,
            delta,
            radius,
            (pose.width * pose.stretchX / (pose.height * pose.stretchY)).abs(),
          );
        }
        if (!identical(next, mesh)) {
          mesh = next;
          previewAction(pose.withMesh(mesh));
        }
      }
      return;
    }
    transformImage(anchor, focal, details.scale, details.rotation);
  }

  void transformImage(
    Offset anchor,
    Offset focal,
    double factor,
    double rotation,
  ) {
    final scale = (initial.scale * factor).clamp(.001, 1000.0);
    final arm =
        (Offset(initial.x, initial.y) - anchor) * (scale / initial.scale);
    final c = math.cos(rotation), s = math.sin(rotation);
    final center =
        focal + Offset(c * arm.dx - s * arm.dy, s * arm.dx + c * arm.dy);
    final rawAngle = initial.angle + rotation * 180 / math.pi;
    final angle = rawAngle + ((pose.angle - rawAngle) / 360).round() * 360;
    final previouslyChanged = changed;
    pose = initial.positioned(center.dx, center.dy, scale, angle);
    final settings = widget.gestures;
    if (widget.end == null && settings.imageSnapping) {
      pose = targets.align(
        pose,
        settings.imageSnapAngle,
        settings.imageSnapStrength,
        widget.viewScale(),
      );
    }
    if (widget.end != null) {
      if (samples.length >= 2048) {
        final reduced = [
          for (var i = 0; i < samples.length; i += 2) samples[i],
        ];
        samples
          ..clear()
          ..addAll(reduced);
      }
      samples.add((micros: clock.elapsedMicroseconds, pose: pose));
    }
    queued = pose;
    showLatest();
    if (changed != previouslyChanged) {
      setState(() {});
    } else if (widget.end == null) {
      guideRevision.value++;
    }
  }

  void previewAction(PhotoLayer next) {
    final rebuild =
        !changed ||
        identical(next, original) ||
        error != null ||
        tool.brush ||
        tool.grid ||
        next.filtered != pose.filtered ||
        (pose.crop == null) != (next.crop == null) ||
        (pose.stretchX == 1) != (next.stretchX == 1) ||
        (pose.stretchY == 1) != (next.stretchY == 1);
    if (!identical(next.warp, pose.warp) &&
        (identical(next, original) || next.warp == null)) {
      mesh = next.warp == null
          ? WarpMesh.identity()
          : WarpMesh.fromCoordinates(next.warp!);
    }
    pose = next;
    error = null;
    if (rebuild) {
      setState(() {});
    } else {
      guideRevision.value++;
    }
    queued = pose;
    showLatest();
  }

  void fitToCanvas() {
    final bounds = pose.documentBounds;
    if (bounds.isEmpty) return;
    final factor = math.min(
      widget.doc.width / bounds.width,
      widget.doc.height / bounds.height,
    );
    previewAction(
      pose.positioned(
        widget.doc.width / 2 + (pose.x - bounds.center.dx) * factor,
        widget.doc.height / 2 + (pose.y - bounds.center.dy) * factor,
        pose.scale * factor,
        pose.angle,
      ),
    );
  }

  Future<void> snappingSettings() async {
    final settings = widget.gestures;
    final save = widget.saveGestures;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Image snapping'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Snap to canvas and images'),
                  value: settings.imageSnapping,
                  onChanged: (v) => change(() => settings.imageSnapping = v),
                ),
                const Text('Angle spacing'),
                Wrap(
                  children: [
                    for (final angle in GestureOptions.snapAngles)
                      ChoiceChip(
                        label: Text('$angle°'),
                        selected: angle == settings.imageSnapAngle,
                        onSelected: (_) =>
                            change(() => settings.imageSnapAngle = angle),
                      ),
                  ],
                ),
                Text(
                  'Snap strength ${(settings.imageSnapStrength * 100).round()}%',
                ),
                FineSlider(
                  value: settings.imageSnapStrength,
                  onChanged: (v) =>
                      change(() => settings.imageSnapStrength = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
    await save();
  }

  Future<void> apply() async {
    if (applying || error != null) return;
    final session = widget.session;
    if (!changed) return cancel();
    setState(() => applying = true);
    try {
      final end = widget.end;
      final result = end == null
          ? await widget.doc.placePhoto(
              widget.doc.activeLayer,
              pose,
              opacity: opacity,
            )
          : await widget.doc.recordImageMotion(
              samples,
              start,
              end,
              widget.timing,
            );
      if (!result) {
        throw StateError('The recording range changed.');
      }
      if (session != null) {
        session._result.complete(true);
      } else if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (!mounted) {
        session?.cancel();
        return;
      }
      setState(() {
        applying = false;
        error = widget.end == null
            ? 'The image transform could not be applied.'
            : 'Motion could not be recorded.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final gestures = Listener(
      onPointerDown: (event) => contact = event.position,
      onPointerUp: (_) => contact = null,
      onPointerCancel: (_) => contact = null,
      child: GestureDetector(
        key: ValueKey(
          session == null
              ? 'record-photo-on-canvas'
              : 'transform-photo-on-canvas',
        ),
        behavior: HitTestBehavior.opaque,
        onScaleStart: applying ? null : begin,
        onScaleUpdate: applying ? null : update,
        onScaleEnd: applying
            ? null
            : (_) {
                clock.stop();
                if (!navigating) down = null;
                if (tool.brush) setState(() => lastPoint = null);
              },
      ),
    );
    return PopScope(
      canPop: !applying,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (session == null) gestures else widget.camera(gestures, session),
          if (session != null &&
              (tool == _PhotoTool.move || tool == _PhotoTool.stretch))
            IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('photo-transform-guides'),
                painter: _MoveGuides(
                  guideRevision,
                  () => frame(overlayPoint),
                  tool == _PhotoTool.move,
                ),
              ),
            ),
          if (tool == _PhotoTool.crop)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _CropGuides(guideRevision, () {
                    final rect = cropBox(pose);
                    return [
                      for (final corner in [
                        rect.topLeft,
                        rect.topRight,
                        rect.bottomRight,
                        rect.bottomLeft,
                      ])
                        overlayPoint(pose.documentCoordinates(corner)),
                    ];
                  }),
                ),
              ),
            ),
          if (widget.end == null &&
              (tool.grid || (tool.brush && lastPoint != null)))
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('photo-transform-guides'),
                  painter: _PhotoGuides(
                    guideRevision,
                    mesh,
                    divisions,
                    tool.grid,
                    (uv) => overlayPoint(pose.documentCoordinates(uv)),
                    tool == _PhotoTool.push
                        ? lastPoint
                        : (anchorUV == null
                              ? null
                              : pose.documentCoordinates(anchorUV!)),
                    overlayPoint,
                    () =>
                        radius *
                        pose.height *
                        pose.scale *
                        pose.stretchY.abs() *
                        widget.viewScale(),
                  ),
                ),
              ),
            ),
          if (session != null && !applying)
            _CanvasStick(
              session: session,
              changes: guideRevision,
              frame: () => frame(overlayPoint),
            ),
          if (session != null)
            dock(context)
          else
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ChromeIsland(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          error ??
                              'Drag, pinch or turn the image on the canvas.',
                        ),
                        if (applying) const LinearProgressIndicator(),
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: applying ? null : cancel,
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: applying || !changed || error != null
                                  ? null
                                  : apply,
                              child: const Text('Apply motion'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget moreActions() => CanvasMenuButton<VoidCallback>(
    tooltip: 'More image actions',
    icon: const TipIcon(Icons.more_horiz),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      for (final (icon, label, action) in <(IconData, String, VoidCallback)>[
        for (final mode in [
          if (tool.brush ||
              tool == _PhotoTool.stretch ||
              tool == _PhotoTool.distort)
            _PhotoTool.warp,
          _PhotoTool.stretch,
          _PhotoTool.distort,
          _PhotoTool.push,
          _PhotoTool.bulge,
          _PhotoTool.pinch,
        ])
          (mode.icon, mode.label, () => chooseTool(mode)),
        (
          widget.gestures.imageSnapping ? Icons.grid_on : Icons.grid_off,
          'Image snapping',
          snappingSettings,
        ),
        (
          Icons.flip,
          'Flip image horizontally',
          () => previewAction(pose.withTransformOptions(flipX: true)),
        ),
        (
          Icons.swap_vert,
          'Flip image vertically',
          () => previewAction(pose.withTransformOptions(flipY: true)),
        ),
        (
          Icons.rotate_right,
          'Rotate image 45°',
          () => previewAction(
            pose.positioned(pose.x, pose.y, pose.scale, pose.angle + 45),
          ),
        ),
        (Icons.fit_screen_outlined, 'Fit image to canvas', fitToCanvas),
        (
          Icons.texture,
          pose.filtered ? 'Bilinear sampling' : 'Nearest pixel sampling',
          () => previewAction(
            pose.withTransformOptions(filtered: !pose.filtered),
          ),
        ),
        if (pose.warp != null || pose.stretchX != 1 || pose.stretchY != 1)
          (
            Icons.grid_off,
            'Reset image shape',
            () => previewAction(pose.resetShape()),
          ),
        (
          Icons.restore,
          'Reset image transform',
          () {
            opacity = initialOpacity;
            previewAction(original);
          },
        ),
      ])
        PopupMenuItem(
          value: action,
          child: Row(
            children: [
              TipIcon(icon, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(label)),
            ],
          ),
        ),
    ],
  );

  Widget opacityControl() => Row(
    children: [
      const TipIcon(Icons.opacity),
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: canvasAccent,
            thumbColor: Colors.white,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: FineSlider(
            sliderKey: const ValueKey('transform-photo-opacity'),
            value: opacity,
            inactiveColor: Colors.white24,
            onChanged: (v) {
              setState(() => opacity = v);
              queued = pose;
              showLatest();
            },
          ),
        ),
      ),
      Text(
        '${(opacity * 100).round()}%',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
    ],
  );

  Widget modeButton(_PhotoTool item, bool labels) {
    final active = tool == item;
    return Tooltip(
      message: '${item.label} image',
      child: Semantics(
        button: true,
        selected: active,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => chooseTool(item),
          child: Container(
            height: 44,
            constraints: const BoxConstraints(minWidth: 44),
            padding: EdgeInsets.symmetric(horizontal: labels ? 12 : 4),
            decoration: BoxDecoration(
              color: active ? canvasAccent.withValues(alpha: .28) : null,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TipIcon(
                  item.icon,
                  color: active ? AppAccents.photoMotionActive : Colors.white,
                ),
                if (labels) ...[const SizedBox(width: 6), Text(item.label)],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget actionBar({
    required bool wide,
    required bool labels,
    required bool compactOpacity,
  }) {
    final third = tool == _PhotoTool.move || tool == _PhotoTool.crop
        ? _PhotoTool.warp
        : tool;
    const divider = SizedBox(
      height: 24,
      child: VerticalDivider(width: 14, color: Colors.white24),
    );
    return ChromeIsland(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Cancel',
                icon: const TipIcon(Icons.close),
                onPressed: cancel,
              ),
              if (wide) divider,
              for (final item in [_PhotoTool.move, _PhotoTool.crop, third])
                modeButton(item, labels),
              if (wide) divider,
              if (compactOpacity)
                IconButton(
                  tooltip: 'Image opacity',
                  icon: const TipIcon(Icons.opacity),
                  isSelected: showOpacity,
                  onPressed: () => setState(() => showOpacity = !showOpacity),
                )
              else
                SizedBox(width: 220, child: opacityControl()),
              moreActions(),
              if (applying)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox.square(
                    dimension: 32,
                    child: CircularProgressIndicator(),
                  ),
                )
              else
                IconButton.filled(
                  tooltip: 'Apply transform',
                  style: IconButton.styleFrom(
                    backgroundColor: canvasAccent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: error != null ? null : apply,
                  icon: const TipIcon(Icons.check),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget dock(BuildContext context) => Padding(
    // The editor header stays on the same edge of the glass.
    padding: EdgeInsets.only(top: EditorDisplay.turnsOf(context) == 0 ? 0 : 68),
    child: UprightPanel(
      child: SafeArea(
        minimum: const EdgeInsets.fromLTRB(6, 0, 6, 10),
        child: LayoutBuilder(
          builder: (context, box) {
            final textSize = MediaQuery.textScalerOf(context).scale(13);
            final wide = box.maxWidth >= 700;
            final labels = box.maxWidth >= 800 && textSize <= 16;
            final compactOpacity = !wide || textSize > 21;
            return Align(
              alignment: Alignment.bottomCenter,
              child: AbsorbPointer(
                absorbing: applying,
                child: SingleChildScrollView(
                  reverse: true,
                  primary: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (error != null)
                        ChromeIsland(
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(error!),
                          ),
                        ),
                      if (tool == _PhotoTool.crop && pose.crop != null)
                        ChromeIsland(
                          child: IconButton(
                            tooltip: 'Clear crop',
                            icon: const TipIcon(Icons.crop_original),
                            onPressed: () => previewAction(pose.withCrop(null)),
                          ),
                        ),
                      if (tool == _PhotoTool.warp)
                        ChromeIsland(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final count in [1, 2, 4, 8])
                                TextButton(
                                  onPressed: () => setState(() => grid = count),
                                  style: TextButton.styleFrom(
                                    foregroundColor: grid == count
                                        ? canvasAccent
                                        : Colors.white,
                                  ),
                                  child: Text('$count×$count'),
                                ),
                            ],
                          ),
                        ),
                      if (tool.brush)
                        ChromeIsland(
                          child: SizedBox(
                            width: 300,
                            child: Row(
                              children: [
                                const SizedBox(width: 12),
                                Text('Area ${(radius * 100).round()}%'),
                                Expanded(
                                  child: FineSlider(
                                    value: radius,
                                    min: .08,
                                    max: 1,
                                    onChanged: (v) =>
                                        setState(() => radius = v),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (showOpacity && compactOpacity)
                        ChromeIsland(
                          child: Container(
                            width: 300,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: opacityControl(),
                          ),
                        ),
                      const SizedBox(height: 6),
                      actionBar(
                        wide: wide,
                        labels: labels,
                        compactOpacity: compactOpacity,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _CanvasStick extends StatefulWidget {
  const _CanvasStick({
    required this.session,
    required this.changes,
    required this.frame,
  });
  final PhotoTransformSession session;
  final Listenable changes;
  final _MoveFrame Function() frame;

  @override
  State<_CanvasStick> createState() => _CanvasStickState();
}

class _CanvasStickState extends State<_CanvasStick>
    with SingleTickerProviderStateMixin {
  late final Ticker ticker = createTicker(tick);
  Duration previous = Duration.zero;
  Offset offset = Offset.zero;
  bool visible = false, pending = false;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(checkVisibility);
  }

  @override
  void dispose() {
    widget.changes.removeListener(checkVisibility);
    ticker.dispose();
    super.dispose();
  }

  // Measure after both the paper and the overlay have laid out. Sample the
  // rotated frame itself so a thin diagonal image won't cover the screen.
  void checkVisibility() {
    if (pending) return;
    pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      pending = false;
      if (!mounted || ticker.isActive) return;
      final size = context.size!;
      final image = widget.frame();
      var inside = 0;
      for (var x = 1; x < 10; x += 2) {
        for (var y = 1; y < 10; y += 2) {
          if (image.contains(Offset(size.width * x / 10, size.height * y / 10)))
            inside++;
        }
      }
      final show = inside >= (visible ? 15 : 18);
      if (show != visible) setState(() => visible = show);
    });
  }

  void tick(Duration elapsed) {
    final seconds = ((elapsed - previous).inMicroseconds / 1e6).clamp(0.0, .05);
    previous = elapsed;
    if (offset.distance > 1) widget.session.panCanvas(offset * (40 * seconds));
  }

  void stop() {
    ticker.stop();
    setState(() => offset = Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    checkVisibility();
    if (!visible) return const SizedBox.expand();
    return SafeArea(
      minimum: const EdgeInsets.all(16),
      child: Align(
        alignment: const Alignment(1, .24),
        child: Semantics(
          label: 'Pan canvas',
          hint: 'Drag to move the canvas or tap to fit',
          button: true,
          child: GestureDetector(
            key: const ValueKey('canvas-thumbstick'),
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTap: widget.session.fitCanvas,
            onPanDown: (_) {
              previous = Duration.zero;
              ticker.start();
            },
            onPanUpdate: (details) {
              final delta = details.localPosition - const Offset(34, 34);
              setState(
                () => offset = delta * (16 / math.max(16, delta.distance)),
              );
            },
            onPanCancel: stop,
            onPanEnd: (_) => stop(),
            child: ChromeIsland(
              corners: BorderRadius.circular(34),
              child: SizedBox.square(
                dimension: 68,
                child: Center(
                  child: Transform.translate(
                    offset: offset,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white24,
                      ),
                      child: SizedBox.square(
                        dimension: 36,
                        child: Center(child: TipIcon(Icons.open_with)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MoveFrame {
  _MoveFrame(this.points);
  // Top left, top right, bottom left, bottom right in image space.
  final List<Offset> points;
  Offset get center => (points.first + points.last) / 2;
  double get handleRadius =>
      math.min(22.0, (points.first - center).distance * .55);

  bool contains(Offset point) {
    final delta = point - points.first;
    for (final end in [points[1], points[2]]) {
      final axis = end - points.first;
      final dot = delta.dx * axis.dx + delta.dy * axis.dy;
      if (dot < 0 || dot > axis.distanceSquared) return false;
    }
    return true;
  }

  Offset get bottom => (points[2] + points[3]) / 2;
  Offset get rotate {
    final arm = bottom - center;
    return bottom + arm * (36 / math.max(arm.distance, 1e-6));
  }
}

class _MoveGuides extends CustomPainter {
  _MoveGuides(Listenable changes, this.frame, this.rotate)
    : super(repaint: changes);
  final _MoveFrame Function() frame;
  final bool rotate;

  @override
  void paint(Canvas canvas, Size size) {
    final box = frame(), p = box.points;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = canvasAccent
      ..strokeWidth = 1.5;
    final white = Paint()..color = Colors.white;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.black87
      ..strokeWidth = 1;
    canvas.drawPath(Path()..addPolygon([p[0], p[1], p[3], p[2]], true), line);
    for (final point in p) {
      canvas.drawCircle(point, 3, white);
      canvas.drawCircle(point, 3, edge);
    }
    if (!rotate) return;
    final handle = box.rotate;
    canvas.drawLine(box.bottom, handle, line);
    canvas.drawCircle(handle, 12, white);
    canvas.drawCircle(handle, 12, edge);
    canvas.drawArc(
      Rect.fromCircle(center: handle, radius: 5.8),
      0,
      math.pi * 1.6,
      false,
      edge
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      Path()..addPolygon([
        handle + const Offset(0, -9),
        handle + const Offset(5, -5),
        handle + const Offset(0, -2),
      ], true),
      Paint()..color = Colors.black87,
    );
  }

  @override
  bool shouldRepaint(_MoveGuides oldDelegate) => true;
}

class _PhotoGuides extends CustomPainter {
  _PhotoGuides(
    Listenable repaint,
    this.mesh,
    this.divisions,
    this.grid,
    this.screen,
    this.brushCenter,
    this.toGlobal,
    this.radius,
  ) : super(repaint: repaint);
  final WarpMesh mesh;
  final int divisions;
  final bool grid;
  final Offset Function(Offset) screen, toGlobal;
  final Offset? brushCenter;
  final double Function() radius;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final outline = Paint()
      ..color = Colors.black87
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    if (!grid) {
      if (brushCenter case final center?) {
        canvas.drawCircle(toGlobal(center), radius(), outline);
        canvas.drawCircle(toGlobal(center), radius(), line);
      }
      return;
    }
    final origin = screen(Offset.zero);
    final xAxis = screen(const Offset(1, 0)) - origin;
    final yAxis = screen(const Offset(0, 1)) - origin;
    Offset project(Offset uv) => origin + xAxis * uv.dx + yAxis * uv.dy;
    final path = Path();
    for (var i = 0; i <= divisions; i++) {
      for (final horizontal in [true, false]) {
        for (var j = 0; j <= WarpMesh.cells; j++) {
          final across = j / WarpMesh.cells, fixed = i / divisions;
          final point = project(
            mesh.map(
              horizontal ? Offset(across, fixed) : Offset(fixed, across),
            ),
          );
          if (j == 0) {
            path.moveTo(point.dx, point.dy);
          } else {
            path.lineTo(point.dx, point.dy);
          }
        }
      }
    }
    canvas.drawPath(path, outline);
    canvas.drawPath(path, line);
    final handle = Paint()..color = Colors.white;
    final edge = Paint()
      ..color = Colors.black87
      ..style = PaintingStyle.stroke;
    for (var y = 0; y <= divisions; y++) {
      for (var x = 0; x <= divisions; x++) {
        final point = project(mesh.map(Offset(x / divisions, y / divisions)));
        canvas.drawCircle(point, 3.5, handle);
        canvas.drawCircle(point, 3.5, edge);
      }
    }
  }

  @override
  bool shouldRepaint(_PhotoGuides oldDelegate) => true;
}

class _CropGuides extends CustomPainter {
  _CropGuides(Listenable changes, this.corners) : super(repaint: changes);
  final List<Offset> Function() corners;

  @override
  void paint(Canvas canvas, Size size) {
    final points = corners();
    final path = Path()..addPolygon(points, true);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        path,
      ),
      Paint()..color = Colors.black38,
    );
    final edge = Paint()..style = PaintingStyle.stroke;
    canvas.drawPath(
      path,
      edge
        ..color = Colors.black87
        ..strokeWidth = 3,
    );
    canvas.drawPath(
      path,
      edge
        ..color = Colors.white
        ..strokeWidth = 1.5,
    );
    for (final point in points) {
      canvas.drawCircle(point, 3, Paint()..color = Colors.white);
      canvas.drawCircle(point, 3, edge..color = Colors.black87);
    }
  }

  @override
  bool shouldRepaint(_CropGuides oldDelegate) => true;
}
