import 'gallery_loop.dart';
import 'gallery_facts.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show BoxHitTestEntry, RenderMetaData;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'gallery_resample.dart' show decodePreviewPixels;
import 'gallery_store.dart';
import 'progress_recording.dart';
import 'motion_export.dart';
import 'sketch.dart';
import 'sketch_store.dart';
import 'gallery_thumbnail.dart';

ImageProvider galleryThumbnail(GalleryProject project, {int? maxEdge}) {
  final image = _GridImage(project);
  return maxEdge == null
      ? image
      : ResizeImage(
          image,
          width: maxEdge,
          height: maxEdge,
          policy: ResizeImagePolicy.fit,
        );
}

/// The image cache keys on the saved revision. Legacy projects that predate
/// gallery thumbnails render a small image lazily as they scroll into view.
class _GridImage extends ImageProvider<_GridImage> {
  _GridImage(this.project)
      : file = project.sketchFile, palette = project.book?.paletteRevision;
  final File file;
  final String? palette;
  final GalleryProject project;
  @override
  Future<_GridImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_GridImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);
  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      await loadGalleryCover(file, book: project.book),
    );
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is _GridImage &&
      other.file.path == file.path &&
      other.palette == palette &&
      other.project.artworkRevision == project.artworkRevision &&
      other.project.modified == project.modified;
  @override
  int get hashCode => Object.hash(file.path, palette, project.artworkRevision, project.modified);
}

Widget artworkImage(ImageProvider image, {BoxFit fit = BoxFit.contain}) =>
    Image(
      image: image,
      fit: fit,
      errorBuilder: (_, __, ___) =>
          const Center(child: TipIcon(Icons.draw_outlined)),
    );

/// The editor can hide the timeline without changing the saved artwork.
class InspectionCache {
  (String, DateTime, String, String?, bool?)? _source;
  Future<ImageProvider>? _image;

  Object? _pending;

  void cancelPending() {
    if (_pending == null) return;
    _source = null;
    _image = null;
    _pending = null;
  }

  Future<ImageProvider> load(
    GalleryProject project, {
    bool Function()? closed,
  }) async {
    final store = SketchStore(project.sketchFile);
    final preference = await store.readTimelinePreference();
    if (closed?.call() == true) return galleryThumbnail(project);
    final key = (store.file.path, project.modified, project.artworkRevision, project.book?.paletteRevision, preference);
    if (_source != key) {
      _source = key;
      final token = _pending = Object();
      _image = store
          .withAnimationFrames<ImageProvider>((doc, readFrame) async {
            final book = project.book;
            book?.resolveColors(doc);
            if (doc.frameCount > 1 &&
                (preference ?? doc.hasAnimationTimeline)) {
              try {
                final bytes = await withExportPhotoFrames(
                  (frames) => encodePreviewGif(
                    timelineSource(
                      doc,
                      project: store.file.parent,
                      timing: VideoExportTiming.drawing,
                      readFrame: readFrame == null || book == null
                          ? readFrame
                          : (i) async {
                              final frame = await readFrame(i);
                              book.resolveColors(frame);
                              return frame;
                            },
                      photoFrames: frames,
                    ),
                    cancelled: () => _pending != token,
                  ),
                );
                return MemoryImage(bytes);
              } catch (_) {
                if (_pending != token) rethrow;
                // A missing dormant cel should not prevent inspecting the still.
              }
            }
            return MemoryImage(
              await renderGalleryCover(doc, store.file.parent, 2048),
            );
          })
          .whenComplete(() {
            if (_pending == token) _pending = null;
          });
    }
    return _image!;
  }
}

Future<void> inspectDrawing(
  BuildContext context,
  GalleryProject project,
  InspectionCache cache, {
  Rect? origin,
}) {
  final box = context.findRenderObject() as RenderBox?;
  final preview = _Inspection(
    project: project,
    cache: cache,
    origin: origin ?? (box!.localToGlobal(Offset.zero) & box.size),
  );
  // The pinch overlay has already animated the artwork into view.
  return Navigator.push<void>(
    context,
    PageRouteBuilder<void>(
      opaque: false,
      fullscreenDialog: true,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: preview,
      ),
    ),
  );
}

class _Inspection extends StatefulWidget {
  const _Inspection({
    required this.project,
    required this.cache,
    required this.origin,
  });
  final Rect origin;
  final GalleryProject project;
  final InspectionCache cache;
  @override
  State<_Inspection> createState() => _InspectionState();
}

class _InspectionState extends State<_Inspection>
    with TickerProviderStateMixin {
  late final AnimationController _playback;
  late final _return = AnimationController(vsync: this)
    ..addListener(() => setState(() {}));
  bool _pulling = false;
  bool _cancelled = false;
  double _distance = 0;

  Future<void> _settle(bool close) async {
    _pulling = false;
    if (!MediaQuery.disableAnimationsOf(context)) {
      try {
        await _return
            .animateTo(
              close ? 1 : 0,
              duration: const Duration(milliseconds: 210),
              curve: Curves.easeOutCubic,
            )
            .orCancel;
      } on TickerCanceled {
        return;
      }
    } else {
      _return.value = close ? 1 : 0;
    }
    if (close && mounted && ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context);
    }
  }

  @override
  void initState() {
    super.initState();
    _playback = AnimationController(vsync: this);
  }

  bool _preparing = false;
  List<ui.Image>? _replay;

  Future<void> _playProgress() async {
    if (_preparing || _replay != null) return;
    setState(() => _preparing = true);
    final file = widget.project.sketchFile;
    final recording = ProgressRecording(Directory('${file.path}.progress'));
    final frames = <ui.Image>[];
    try {
      try {
        await recording.openForReplay();
        if (!mounted) return;
        if (recording.count < 2) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No drawing progress to play.')),
          );
          return;
        }
        final clip = progressSource(
          recording,
          recording.width,
          recording.height,
          turns: await SketchStore(file).readOrientation(),
        );
        await for (final frame in progressPreviewFrames(clip)) {
          if (!mounted) return;
          frames.add(await decodePreviewPixels(frame.rgba, frame.w, frame.h));
          if (!mounted) return;
        }
      } finally {
        await recording.closePlayback();
      }
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _replay = frames;
      });
      _playback.duration = Duration(
        milliseconds: math.max(1200, frames.length * 125),
      );
      await _playback.forward(from: 0).orCancel;
    } on TickerCanceled {
      // The preview closed during playback.
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not play drawing progress.')),
        );
    } finally {
      if (mounted)
        setState(() {
          _preparing = false;
          _replay = null;
        });
      for (final image in frames) {
        image.dispose();
      }
    }
  }

  Widget _artwork() {
    final frames = _replay;
    if (frames == null) {
      return FutureBuilder<ImageProvider>(
        future: source,
        builder: (_, s) =>
            artworkImage(s.data ?? galleryThumbnail(widget.project)),
      );
    }
    return AnimatedBuilder(
      animation: _playback,
      builder: (_, _) => RawImage(
        key: const ValueKey('gallery-progress-replay'),
        image:
            frames[math.min(
              frames.length - 1,
              (_playback.value * frames.length).floor(),
            )],
        fit: BoxFit.contain,
      ),
    );
  }

  late final source = widget.cache.load(widget.project, closed: () => !mounted);

  @override
  void dispose() {
    _return.dispose();
    _playback.dispose();
    widget.cache.cancelPending();
    super.dispose();
  }

  double zoom = 1, initial = 1;
  Offset pan = Offset.zero, anchor = Offset.zero;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black.withValues(alpha: 1 - _return.value),
    body: IgnorePointer(
      ignoring: _return.isAnimating,
      child: Listener(
        onPointerCancel: (_) => _cancelled = true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, c) {
                final center = c.biggest.center(Offset.zero);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.pop(context),
                  onLongPress: _playProgress,
                  onScaleStart: (e) {
                    _cancelled = false;
                    _distance = 0;
                    _pulling = zoom == 1 && e.pointerCount == 1;
                    initial = zoom;
                    anchor = (e.localFocalPoint - center - pan) / zoom;
                  },
                  onScaleUpdate: (e) => setState(() {
                    if (_pulling && e.pointerCount == 1) {
                      _distance = math.max(0, _distance + e.focalPointDelta.dy);
                      _return.value = (_distance / c.maxHeight).clamp(0, .6);
                      return;
                    }
                    _pulling = false;
                    _return.value = 0;
                    zoom = (initial * e.scale).clamp(.15, 8);
                    pan = zoom > 1
                        ? e.localFocalPoint - center - anchor * zoom
                        : Offset.zero;
                  }),
                  onScaleEnd: (e) {
                    if (_pulling && _distance > 0) {
                      _settle(
                        !_cancelled &&
                            e.pointerCount == 0 &&
                            (_distance > math.min(120, c.maxHeight * .16) ||
                                e.velocity.pixelsPerSecond.dy > 650),
                      );
                    } else if (zoom < .5) {
                      Navigator.pop(context);
                    } else if (zoom < 1) {
                      setState(() {
                        zoom = 1;
                        pan = Offset.zero;
                      });
                    }
                  },
                  child: Stack(
                    children: [
                      Positioned.fromRect(
                        rect: Rect.lerp(
                          Offset.zero & c.biggest,
                          widget.origin,
                          _return.value,
                        )!,
                        child: Transform.translate(
                          offset: pan,
                          child: Transform.scale(
                            scale: zoom,
                            child: _artwork(),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            if (_preparing)
              const IgnorePointer(
                child: Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Loading drawing progress',
                  ),
                ),
              ),
            Opacity(
              opacity: 1 - _return.value,
              child: SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: IconButton.filledTonal(
                    tooltip: 'Close preview',
                    icon: const TipIcon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A single contact stays available to taps, scrolling and hold-to-drag.
/// Claim the pair before either contact can open or move a drawing.
class _Pair extends OneSequenceGestureRecognizer {
  final points = <int, Offset>{};
  late void Function(Offset, Offset) begin;
  late void Function(double) change;
  late void Function(bool) finish;
  bool active = false;
  bool blocked = false;

  @override
  String get debugDescription => 'gallery pinch';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    points[event.pointer] = event.position;
    if (points.length < 2) return;
    resolve(GestureDisposition.accepted);
    if (blocked || points.length > 2) {
      if (active) finish(true);
      active = false;
      blocked = true;
      return;
    }
    active = true;
    begin(points.values.first, points.values.last);
  }

  @override
  void rejectGesture(int pointer) {
    if (points.remove(pointer) != null) stopTrackingPointer(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && active && points.length == 2) {
      points[event.pointer] = event.position;
      change((points.values.first - points.values.last).distance);
    }
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      points.remove(event.pointer);
      if (active && (points.isEmpty || event is PointerCancelEvent)) {
        active = false;
        finish(event is PointerCancelEvent);
      }
      blocked = true;
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    if (active) finish(true);
    active = blocked = false;
    points.clear();
    resolve(GestureDisposition.rejected);
  }
}

class GalleryPinch extends StatefulWidget {
  const GalleryPinch({
    super.key,
    required this.child,
    required this.cache,
    required this.enabled,
    this.allowInspection = true,
    this.onStart,
    this.onScale,
    this.onEnd,
  });
  final Widget child;
  final InspectionCache cache;
  final bool enabled;
  final bool allowInspection;
  final ValueChanged<Offset>? onStart;
  final ValueChanged<double>? onScale;
  final ValueChanged<bool>? onEnd;

  @override
  State<GalleryPinch> createState() => _GalleryPinchState();
}

class _GalleryPinchState extends State<GalleryPinch> {
  OverlayEntry? overlay;
  GalleryProject? project;
  bool? preview;
  double startSpan = 0, initial = .2, zoom = .2;
  Rect origin = Rect.zero;
  Size viewport = Size.zero;
  Offset focal = Offset.zero;

  @override
  void dispose() {
    overlay?.remove();
    super.dispose();
  }

  void begin(Offset a, Offset b) {
    project = null;
    preview = null;
    startSpan = math.max(1, (a - b).distance);
    viewport = MediaQuery.sizeOf(context);
    focal = (context.findRenderObject()! as RenderBox).globalToLocal(
      (a + b) / 2,
    );
    // In the drawing-info preview, a two-finger gesture always sizes the
    // grid, even when both fingers are on one drawing.
    if (!widget.allowInspection) return;
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, a, View.of(context).viewId);
    for (final entry in hit.path.whereType<BoxHitTestEntry>()) {
      if (entry.target case final RenderMetaData box) {
        if (box.metaData case final GalleryProject drawing) {
          origin = box.localToGlobal(Offset.zero) & box.size;
          if (origin.contains(b)) project = drawing;
          break;
        }
      }
    }
  }

  void change(double span) {
    if (preview == null) {
      if ((span - startSpan).abs() < 6) return;
      preview = span > startSpan && project != null;
      if (preview!) {
        showPreview();
      } else {
        widget.onStart?.call(focal);
      }
    }
    if (preview!) {
      // Even a very small thumbnail should reach preview with a natural
      // spread. A reversal before release still returns to the grid.
      final spread = span / startSpan;
      zoom = math
          .max(initial * spread, initial + (spread - 1) * (1 - initial))
          .clamp(.05, 8);
      overlay?.markNeedsBuild();
    } else {
      widget.onScale?.call(span / startSpan);
    }
  }

  void finish(bool cancelled) {
    overlay?.remove();
    overlay = null;
    if (preview == false) widget.onEnd?.call(cancelled);
    if (!cancelled && preview == true && zoom >= .5 && zoom > initial) {
      inspectDrawing(context, project!, widget.cache, origin: origin);
    }
    preview = null;
  }

  void showPreview() {
    initial = math
        .min(origin.width / viewport.width, origin.height / viewport.height)
        .clamp(.05, .95);
    overlay = OverlayEntry(
      builder: (_) {
        final fraction = ((zoom - initial) / (1 - initial))
            .clamp(0, 1)
            .toDouble();
        final bounds = Rect.lerp(origin, Offset.zero & viewport, fraction)!;
        return IgnorePointer(
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: zoom.clamp(.4, 1)),
                ),
              ),
              Positioned.fromRect(
                rect: bounds,
                child: artworkImage(galleryThumbnail(project!)),
              ),
            ],
          ),
        );
      },
    );
    Overlay.of(context, rootOverlay: true).insert(overlay!);
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    gestures: {
      if (widget.enabled)
        _Pair: GestureRecognizerFactoryWithHandlers<_Pair>(
          _Pair.new,
          (pair) => pair
            ..begin = begin
            ..change = change
            ..finish = finish,
        ),
    },
    child: widget.child,
  );
}

class PinchArtwork extends StatelessWidget {
  final Future<GalleryFacts>? facts;
  const PinchArtwork({
    this.facts,
    super.key,
    required this.project,
    required this.cache,
    required this.open,
    required this.enabled,
    this.thumbnailEdge,
  });
  final GalleryProject project;
  final InspectionCache cache;
  final VoidCallback open;
  final bool enabled;
  final int? thumbnailEdge;
  @override
  Widget build(BuildContext context) => MetaData(
    metaData: project,
    child: Semantics(
      button: true,
      enabled: enabled,
      label: 'Open ${project.name}',
      onTap: enabled ? open : null,
      customSemanticsActions: enabled
          ? {
              const CustomSemanticsAction(label: 'Inspect drawing'): () =>
                  inspectDrawing(context, project, cache),
            }
          : null,
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? open : null,
        child: galleryMotion(project,facts,artworkImage(
          galleryThumbnail(project, maxEdge: thumbnailEdge),
          fit: BoxFit.cover,
        )),
      ),
    ),
  );
}

Widget galleryMotion(GalleryProject project, Future<GalleryFacts>? facts, Widget still) {
  if (facts == null || project.book != null) return still;
  return FutureBuilder<GalleryFacts>(future:facts,builder:(_,data) =>
    (data.data?.frames ?? 0)>1 ? GalleryLoop(file:project.sketchFile,
      revision:'${project.artworkRevision}:${project.modified.microsecondsSinceEpoch}',child:still) : still);
}
