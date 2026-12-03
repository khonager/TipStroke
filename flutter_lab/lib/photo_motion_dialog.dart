import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'photo_layer.dart';
import 'gesture_options.dart';
import 'photo_snapping.dart';
import 'sketch.dart';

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
  required Offset? Function(Offset global, {required bool starting}) toDocument,
  required Future<void> Function(PhotoLayer pose) preview,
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
  final Future<void> Function(PhotoLayer pose) preview;
  @override
  State<_PhotoMotion> createState() => _PhotoMotionState();
}

class _PhotoMotionState extends State<_PhotoMotion>
    with WidgetsBindingObserver {
  late final start = widget.doc.selectedFrame;
  late final original = widget.doc.layerPhoto(widget.doc.activeLayer)!;
  late PhotoLayer pose = original;
  bool get changed =>
      widget.end == null ? !identical(pose, original) : samples.length >= 2;
  late final targets = PhotoSnapping(
    Rect.fromLTWH(
      0,
      0,
      widget.doc.width.toDouble(),
      widget.doc.height.toDouble(),
    ),
    [
      for (var i = 0; i < widget.doc.layerCount; i++)
        if (i != widget.doc.activeLayer && widget.doc.isLayerVisible(i))
          if (widget.doc.photoAtFrame(i, start) case final photo?) photo,
    ],
  );
  late PhotoLayer initial;
  Offset? down;
  bool stretching = false;
  Offset? stretchAnchor, lastStretchPoint;
  final clock = Stopwatch();
  final samples = <MotionSample>[];
  PhotoLayer? queued;
  bool rendering = false, applying = false;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.doc.photoAtFrame(widget.doc.activeLayer, start) == null) {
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
        await widget.preview(next);
      }
    } catch (_) {
      if (mounted)
        setState(() => error = 'The image preview could not be rendered.');
    } finally {
      rendering = false;
    }
  }

  void begin(ScaleStartDetails details) {
    down = widget.toDocument(details.focalPoint, starting: true);
    if (down == null) return;
    initial = pose;
    stretchAnchor = pose.imageCoordinates(down!);
    lastStretchPoint = down;
    if (widget.end != null) {
      if (samples.isEmpty) samples.add((micros: 0, pose: pose));
      clock.start();
    }
  }

  void update(ScaleUpdateDetails details) {
    final anchor = down,
        focal = widget.toDocument(details.focalPoint, starting: false);
    if (anchor == null || focal == null) return;
    if (stretching && details.pointerCount == 1) {
      final previous = lastStretchPoint;
      lastStretchPoint = focal;
      if (previous != null && previous != focal) {
        previewAction(pose.stretchFrom(stretchAnchor!, previous, focal));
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
    if (changed != previouslyChanged) setState(() {});
  }

  void previewAction(PhotoLayer next) {
    setState(() {
      pose = next;
      error = null;
    });
    queued = pose;
    showLatest();
  }

  void fitToCanvas() {
    final bounds = PhotoSnapping.documentBounds(pose);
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
                Slider(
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
          ? await widget.doc.placePhoto(widget.doc.activeLayer, pose)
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
                  },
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
                      error ?? (stretching ? 'Drag a side or corner to stretch the image.' : 'Drag, pinch or turn the image on the canvas.'),
                    ),
                    if (applying) const LinearProgressIndicator(),
                    if (widget.end == null)
                      Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Stretch image',
                            icon: const Icon(Icons.aspect_ratio),
                            isSelected: stretching,
                            onPressed: applying ? null : () => setState(() => stretching = !stretching),
                          ),
                          IconButton(
                            tooltip: pose.filtered
                                ? 'Bilinear sampling'
                                : 'Nearest pixel sampling',
                            isSelected: pose.filtered,
                            icon: const Icon(Icons.texture),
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
                                (
                                  Icons.restore,
                                  'Reset image transform',
                                  () => previewAction(original),
                                ),
                              ])
                            IconButton(
                              tooltip: label,
                              icon: Icon(icon),
                              onPressed: applying ? null : action,
                            ),
                        ],
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.end == null)
                          IconButton(
                            tooltip: 'Image snapping',
                            isSelected: widget.gestures.imageSnapping,
                            icon: const Icon(Icons.grid_off),
                            selectedIcon: const Icon(Icons.grid_on),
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
