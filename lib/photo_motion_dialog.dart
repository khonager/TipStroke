import 'dart:math' as math;

import 'package:flutter/material.dart';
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

/// Record over the existing canvas. It retains its pan, zoom, rotation and
/// selected frame, and the route intercepts tools while the pose is provisional.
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
}) async =>
    await showGeneralDialog<bool>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => _PhotoMotion(
        doc,
        end,
        timing,
        toDocument,
        toGlobal,
        preview,
        gestures,
        saveGestures,
        viewScale,
      ),
    ) ??
    false;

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
  );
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
  late PhotoLayer initial, unsnapped;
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
      Navigator.pop(context);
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

  Offset? contact;
  void begin(ScaleStartDetails details) {
    // ScaleStartDetails reports the position after touch slop. Keep the
    // initial contact for handle hit testing and the first movement.
    final start = details.pointerCount == 1 && widget.end == null
        ? contact ?? details.focalPoint
        : details.focalPoint;
    contact = null;
    down = widget.toDocument(start, starting: true);
    if (down == null) return;
    initial = unsnapped = pose;
    anchorUV = pose.imageCoordinates(down!);
    lastPoint = down;
    control = null;
    if (tool == _PhotoTool.crop) beginCrop(start);
    if (widget.end == null && (tool.grid || tool == _PhotoTool.move)) {
      // Leave the center of small images available for dragging.
      var nearest = tool.grid
          ? 36.0
          : math.min(
              22.0,
              math.min(
                    (screenPoint(1, 0) - screenPoint(0, 0)).distance,
                    (screenPoint(0, 1) - screenPoint(0, 0)).distance,
                  ) *
                  .28,
            );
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
    final anchor = down,
        focal = widget.toDocument(details.focalPoint, starting: false);
    if (anchor == null || focal == null) return;
    if (widget.end == null &&
        tool == _PhotoTool.move &&
        details.pointerCount == 1 &&
        control != null) {
      final previous = lastPoint!;
      lastPoint = focal;
      if (previous == focal) return;
      final delta =
          unsnapped.imageCoordinates(focal) -
          unsnapped.imageCoordinates(previous);
      final factor = math.exp(
        delta.dx.abs() > delta.dy.abs()
            ? delta.dx * (control!.$1 == 0 ? -2 : 2)
            : delta.dy * (control!.$2 == 0 ? -2 : 2),
      );
      unsnapped = unsnapped.positioned(
        unsnapped.x,
        unsnapped.y,
        (unsnapped.scale * factor).clamp(.001, 1000),
        unsnapped.angle,
      );
      var next = unsnapped;
      if (widget.gestures.imageSnapping) {
        next = targets.align(
          next,
          widget.gestures.imageSnapAngle,
          widget.gestures.imageSnapStrength,
          widget.viewScale(),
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
    final scale = (initial.scale * details.scale).clamp(.001, 1000.0);
    final arm =
        (Offset(initial.x, initial.y) - anchor) * (scale / initial.scale);
    final c = math.cos(details.rotation), s = math.sin(details.rotation);
    final center =
        focal + Offset(c * arm.dx - s * arm.dy, s * arm.dx + c * arm.dy);
    final rawAngle = initial.angle + details.rotation * 180 / math.pi;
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
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        setState(() {
          applying = false;
          error = widget.end == null
              ? 'The image transform could not be applied.'
              : 'Motion could not be recorded.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !applying,
    child: Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerDown: (event) => contact = event.position,
            onPointerUp: (_) => contact = null,
            onPointerCancel: (_) => contact = null,
            child: GestureDetector(
              key: ValueKey(
                widget.end == null
                    ? 'transform-photo-on-canvas'
                    : 'record-photo-on-canvas',
              ),
              behavior: HitTestBehavior.opaque,
              onScaleStart: applying ? null : begin,
              onScaleUpdate: applying ? null : update,
              onScaleEnd: applying
                  ? null
                  : (_) {
                      clock.stop();
                      down = null;
                      if (tool.brush) setState(() => lastPoint = null);
                    },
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
            (tool.grid ||
                tool == _PhotoTool.move ||
                (tool.brush && lastPoint != null)))
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('photo-transform-guides'),
                painter: _PhotoGuides(
                  guideRevision,
                  mesh,
                  divisions,
                  tool.grid || tool == _PhotoTool.move,
                  (uv) => overlayPoint(pose.documentCoordinates(uv)),
                  tool == _PhotoTool.push
                      ? lastPoint
                      : (anchorUV == null
                            ? null
                            : pose.documentCoordinates(anchorUV!)),
                  overlayPoint,
                  radius *
                      pose.height *
                      pose.scale *
                      pose.stretchY.abs() *
                      widget.viewScale(),
                ),
              ),
            ),
          ),
        if (widget.end == null)
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showOpacity)
                      Row(
                        children: [
                          const SizedBox(width: 12),
                          Text('Opacity ${(opacity * 100).round()}%'),
                          Expanded(
                            child: FineSlider(
                              sliderKey: const ValueKey('transform-photo-opacity'),
                              value: opacity,
                              onChanged: applying
                                  ? null
                                  : (value) {
                                      setState(() => opacity = value);
                                      queued = pose;
                                      showLatest();
                                    },
                            ),
                          ),
                        ],
                      ),
                    if (tool == _PhotoTool.warp)
                      Wrap(
                        spacing: 4,
                        children: [
                          for (final count in [1, 2, 4, 8])
                            ChoiceChip(
                              label: Text('${count}×$count'),
                              selected: grid == count,
                              onSelected: applying
                                  ? null
                                  : (_) => setState(() => grid = count),
                            ),
                        ],
                      ),
                    if (tool.brush)
                      Row(
                        children: [
                          Text('Area ${(radius * 100).round()}%'),
                          Expanded(
                            child: FineSlider(
                              value: radius,
                              min: .08,
                              max: 1,
                              onChanged: applying
                                  ? null
                                  : (v) => setState(() => radius = v),
                            ),
                          ),
                        ],
                      ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final item in _PhotoTool.values)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: Tooltip(
                                message: '${item.label} image',
                                child: ChoiceChip(
                                  avatar: TipIcon(item.icon, size: 18),
                                  label: Text(item.label),
                                  selected: item == tool,
                                  showCheckmark: false,
                                  onSelected: applying
                                      ? null
                                      : (_) => chooseTool(item),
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
          ),
        SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(12),
              color: Theme.of(context).colorScheme.surface,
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
                          switch (tool) {
                            _PhotoTool.crop =>
                              'Drag to crop. Move the box or pull its corners.',
                            _PhotoTool.stretch =>
                              'Drag a side or corner to stretch the image.',
                            _PhotoTool.distort || _PhotoTool.warp =>
                              'Drag a grid handle to reshape the image.',
                            _PhotoTool.push ||
                            _PhotoTool.bulge ||
                            _PhotoTool.pinch =>
                              'Drag over the image to reshape it.',
                            _ => 'Drag, pinch or turn the image on the canvas.',
                          },
                    ),
                    if (applying) const LinearProgressIndicator(),
                    if (widget.end == null)
                      Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Image opacity',
                            isSelected: showOpacity,
                            icon: const TipIcon(Icons.opacity),
                            onPressed: applying
                                ? null
                                : () => setState(
                                    () => showOpacity = !showOpacity,
                                  ),
                          ),
                          if (tool == _PhotoTool.crop)
                            IconButton(
                              tooltip: 'Clear crop',
                              icon: const TipIcon(Icons.crop_original),
                              onPressed: applying || pose.crop == null
                                  ? null
                                  : () => previewAction(pose.withCrop(null)),
                            ),
                          IconButton(
                            tooltip: pose.filtered
                                ? 'Bilinear sampling'
                                : 'Nearest pixel sampling',
                            isSelected: pose.filtered,
                            icon: const TipIcon(Icons.texture),
                            onPressed: applying
                                ? null
                                : () => previewAction(
                                    pose.withTransformOptions(
                                      filtered: !pose.filtered,
                                    ),
                                  ),
                          ),
                          for (final (icon, label, action)
                              in <(IconData, String, VoidCallback)>[
                                (
                                  Icons.flip,
                                  'Flip image horizontally',
                                  () => previewAction(
                                    pose.withTransformOptions(flipX: true),
                                  ),
                                ),
                                (
                                  Icons.swap_vert,
                                  'Flip image vertically',
                                  () => previewAction(
                                    pose.withTransformOptions(flipY: true),
                                  ),
                                ),
                                (
                                  Icons.rotate_right,
                                  'Rotate image 45°',
                                  () => previewAction(
                                    pose.positioned(
                                      pose.x,
                                      pose.y,
                                      pose.scale,
                                      pose.angle + 45,
                                    ),
                                  ),
                                ),
                                (
                                  Icons.fit_screen_outlined,
                                  'Fit image to canvas',
                                  fitToCanvas,
                                ),
                                if (pose.warp != null ||
                                    pose.stretchX != 1 ||
                                    pose.stretchY != 1)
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
                            IconButton(
                              tooltip: label,
                              icon: TipIcon(icon),
                              onPressed: applying ? null : action,
                            ),
                        ],
                      ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (widget.end == null)
                          IconButton(
                            tooltip: 'Image snapping',
                            isSelected: widget.gestures.imageSnapping,
                            icon: const TipIcon(Icons.grid_off),
                            selectedIcon: const TipIcon(Icons.grid_on),
                            onPressed: applying ? null : snappingSettings,
                          ),
                        TextButton(
                          onPressed: applying
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: applying || !changed || error != null
                              ? null
                              : apply,
                          child: Text(
                            widget.end == null
                                ? 'Apply transform'
                                : 'Apply motion',
                          ),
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
  final double radius;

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
        canvas.drawCircle(toGlobal(center), radius, outline);
        canvas.drawCircle(toGlobal(center), radius, line);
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
      canvas.drawCircle(point, 6, Paint()..color = Colors.white);
      canvas.drawCircle(point, 6, edge..color = Colors.black87);
    }
  }

  @override
  bool shouldRepaint(_CropGuides oldDelegate) => true;
}
