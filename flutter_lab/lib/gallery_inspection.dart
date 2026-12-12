import 'dart:io';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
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
  const _GridImage(this.project);
  final GalleryProject project;
  @override
  Future<_GridImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_GridImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);
  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final folder = project.sketchFile.parent;
    final file = File('${folder.path}/thumbnail.png');
    final marker = File('${folder.path}/preview.palette');
    final fresh = project.book == null || (await marker.exists() && await marker.readAsString() == project.book!.paletteRevision);
    final buffer =
        fresh && await galleryAreaMarker(folder).exists() &&
            await file.exists()
        ? await ui.ImmutableBuffer.fromFilePath(file.path)
        : await ui.ImmutableBuffer.fromUint8List(
            await galleryArtworkFile(project.sketchFile, 144,book:project.book),
          );
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is _GridImage &&
      other.project.directory.path == project.directory.path &&
      other.project.modified == project.modified;
  @override
  int get hashCode => Object.hash(project.directory.path, project.modified);
}

Widget artworkImage(ImageProvider image, {BoxFit fit = BoxFit.contain}) => Image(
  image: image,
  fit: fit,
  errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.draw_outlined)),
);

/// The editor can hide the timeline without changing the saved artwork.
class InspectionCache {
  (String, DateTime, bool?)? _source;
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
    final key = (store.file.path, project.modified, preference);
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
  bool fromPinch = false,
}) {
  final preview = _Inspection(project: project, cache: cache);
  // The pinch overlay has already animated the artwork into view.
  return Navigator.push<void>(
    context,
    fromPinch
        ? PageRouteBuilder<void>(
            fullscreenDialog: true,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              child: preview,
            ),
          )
        : MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => preview,
          ),
  );
}

class _Inspection extends StatefulWidget {
  const _Inspection({required this.project, required this.cache});
  final GalleryProject project;
  final InspectionCache cache;
  @override
  State<_Inspection> createState() => _InspectionState();
}

class _InspectionState extends State<_Inspection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _playback;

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
    _playback.dispose();
    widget.cache.cancelPending();
    super.dispose();
  }

  double zoom = 1, initial = 1;
  Offset pan = Offset.zero, anchor = Offset.zero;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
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
                initial = zoom;
                anchor = (e.localFocalPoint - center - pan) / zoom;
              },
              onScaleUpdate: (e) => setState(() {
                zoom = (initial * e.scale).clamp(.15, 8);
                pan = zoom > 1
                    ? e.localFocalPoint - center - anchor * zoom
                    : Offset.zero;
              }),
              onScaleEnd: (_) {
                if (zoom < .5) {
                  Navigator.pop(context);
                } else if (zoom < 1) {
                  setState(() {
                    zoom = 1;
                    pan = Offset.zero;
                  });
                }
              },
              child: Transform.translate(
                offset: pan,
                child: Transform.scale(
                  scale: zoom,
                  child: _artwork(),
                ),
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
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: IconButton.filledTonal(
              tooltip: 'Close preview',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Track touches without enrolling single-finger drags in a scale recognizer.
/// The grid keeps its usual scroll gesture until an outward pinch begins.
class PinchArtwork extends StatefulWidget {
  const PinchArtwork({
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
  State<PinchArtwork> createState() => _PinchArtworkState();
}

class _PinchArtworkState extends State<PinchArtwork> {
  final points = <int, Offset>{};
  OverlayEntry? overlay;
  ScrollHoldController? hold;
  double startSpan = 0, initial = .2, zoom = .2;
  bool pinched = false;
  Rect origin = Rect.zero;

  void inspect({bool fromPinch = false}) {
    inspectDrawing(context, widget.project, widget.cache, fromPinch: fromPinch);
  }

  void clear() {
    overlay?.remove();
    overlay = null;
    hold?.cancel();
    hold = null;
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }

  void down(PointerDownEvent e) {
    if (!widget.enabled) return;
    if (points.isEmpty) pinched = false;
    points[e.pointer] = e.position;
    if (pinched) {
      // A third contact or a replacement finger ends this preview. Wait for
      // every finger to lift before starting another one on the same card.
      clear();
      return;
    }
    if (points.length != 2) return;
    final viewport = MediaQuery.sizeOf(context);
    final box = context.findRenderObject()! as RenderBox;
    origin = box.localToGlobal(Offset.zero) & box.size;
    initial = math
        .min(origin.width / viewport.width, origin.height / viewport.height)
        .clamp(.05, .95);
    zoom = initial;
    startSpan = (points.values.first - points.values.last).distance;
    pinched = true;
    hold = Scrollable.maybeOf(context)?.position.hold(() {});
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
                child: artworkImage(galleryThumbnail(widget.project)),
              ),
            ],
          ),
        );
      },
    );
    Overlay.of(context, rootOverlay: true).insert(overlay!);
  }

  void move(PointerMoveEvent e) {
    if (!points.containsKey(e.pointer)) return;
    points[e.pointer] = e.position;
    if (overlay != null && points.length == 2 && startSpan > 0) {
      zoom =
          (initial *
                  (points.values.first - points.values.last).distance /
                  startSpan)
              .clamp(.05, 8);
      overlay!.markNeedsBuild();
    }
  }

  void end(PointerEvent e, bool cancel) {
    if (points.remove(e.pointer) == null) return;
    if (cancel) {
      clear();
      return;
    }
    if (points.isNotEmpty || overlay == null) return;
    clear();
    if (zoom >= .5 && zoom > initial) inspect(fromPinch: true);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: down,
    onPointerMove: move,
    onPointerUp: (e) => end(e, false),
    onPointerCancel: (e) => end(e, true),
    child: Semantics(
      button: true,
      enabled: widget.enabled,
      label: 'Open ${widget.project.name}',
      onTap: widget.enabled ? widget.open : null,
      customSemanticsActions: widget.enabled
          ? {const CustomSemanticsAction(label: 'Inspect drawing'): inspect}
          : null,
      excludeSemantics: true,
      child: InkWell(
        onTap: widget.enabled
            ? () {
                if (!pinched) widget.open();
              }
            : null,
        child: artworkImage(
          galleryThumbnail(widget.project, maxEdge: widget.thumbnailEdge),
          fit: BoxFit.cover,
        ),
      ),
    ),
  );
}
