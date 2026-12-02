import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'photo_layer.dart';
import 'sketch.dart';

/// Record over the existing canvas. It retains its pan, zoom, rotation and
/// selected frame, and the route intercepts tools while the pose is provisional.
Future<bool> recordPhotoGesture(
  BuildContext context,
  Sketch doc,
  int? end,
  RecordingTiming timing, {
  required Offset? Function(Offset global, {required bool starting}) toDocument,
  required Future<void> Function(PhotoLayer pose) preview,
}) async =>
    await showGeneralDialog<bool>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) =>
          _PhotoMotion(doc, end, timing, toDocument, preview),
    ) ??
    false;

class _PhotoMotion extends StatefulWidget {
  const _PhotoMotion(
    this.doc,
    this.end,
    this.timing,
    this.toDocument,
    this.preview,
  );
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
  late PhotoLayer pose = widget.doc.layerPhoto(widget.doc.activeLayer)!;
  late PhotoLayer initial;
  Offset? down;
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
    if (samples.isEmpty) samples.add((micros: 0, pose: pose));
    clock.start();
  }

  void update(ScaleUpdateDetails details) {
    final anchor = down,
        focal = widget.toDocument(details.focalPoint, starting: false);
    if (anchor == null || focal == null) return;
    final scale = (initial.scale * details.scale).clamp(.001, 1000.0);
    final arm =
        (Offset(initial.x, initial.y) - anchor) * (scale / initial.scale);
    final c = math.cos(details.rotation), s = math.sin(details.rotation);
    final center =
        focal + Offset(c * arm.dx - s * arm.dy, s * arm.dx + c * arm.dy);
    final rawAngle = initial.angle + details.rotation * 180 / math.pi;
    final angle = rawAngle + ((pose.angle - rawAngle) / 360).round() * 360;
    pose = initial.positioned(center.dx, center.dy, scale, angle);
    if (samples.length >= 2048) {
      final reduced = [for (var i = 0; i < samples.length; i += 2) samples[i]];
      samples
        ..clear()
        ..addAll(reduced);
    }
    samples.add((micros: clock.elapsedMicroseconds, pose: pose));
    queued = pose;
    showLatest();
    if (samples.length == 2) setState(() {});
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
                      error ?? 'Drag, pinch or turn the image on the canvas.',
                    ),
                    if (applying) const LinearProgressIndicator(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: applying
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed:
                              applying || samples.length < 2 || error != null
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
