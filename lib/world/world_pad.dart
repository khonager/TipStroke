import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../linux_pen.dart' show penAngles;
import '../app_accents.dart';
import '../quick_fit_pinch.dart';
import '../gesture_options.dart' show TouchChord;
import '../brush_catalog.dart';
import '../paint_presets.dart';
import '../viewport_ink.dart';
import '../sketch.dart' show RevealPoint;
import 'paint_patch.dart';
import 'world_book.dart';

final _wash = paintPresets().singleWhere((tip) => tip.id == 'paint-wash-v1');

// A cheap guard band for the next pinch. These pixels are derived from
// committed artwork only and are never used by the brush, gallery or export.
class _EdgeMap {
  _EdgeMap(this.area, this.density);
  final Rect area;
  final double density;
  ui.Image? wash, paths;

  bool covers(Rect r) => area.intersect(r) == r;
  void dispose() {
    wash?.dispose();
    paths?.dispose();
  }
}

class _ViewSuperseded implements Exception {}

/// Experimental drawing surface. The book is owned by the caller. Width and
/// camera position are in world units; zoom is logical pixels per world unit.
class WorldPad extends StatefulWidget {
  const WorldPad({
    super.key,
    required this.book,
    required this.wash,
    this.brush,
    required this.color,
    required this.width,
    this.rectangle = false,
    this.screenWidth = false,
    this.onCamera,
    this.onChord,
    this.onFirstView,
    this.initialCenter = Offset.zero,
    this.initialZoom = 1,
    this.onEvent,
    this.onError,
    this.layerPreview,
    this.onHiddenLayer,
  }) : assert(!wash || !rectangle),
       assert(width > 0 && width < double.infinity),
       assert(initialZoom > 0 && initialZoom < double.infinity);

  final ValueNotifier<WorldLayers?>? layerPreview;
  final VoidCallback? onHiddenLayer;
  final WorldBook book;
  final bool wash, rectangle, screenWidth;
  final LibraryBrush? brush;
  LibraryBrush get pigmentTip =>
      book.adaptive && wash && brush != null ? brush! : _wash;
  final ValueChanged<int>? onChord;
  final VoidCallback? onCamera, onFirstView;
  final int color;
  final double width;
  final Offset initialCenter;
  final double initialZoom;

  /// Optional test hooks. Paint events are Dart paint callbacks, not scanout.
  final void Function(String event, int contact)? onEvent;
  final void Function(Object error)? onError;

  @override
  WorldPadState createState() => WorldPadState();
}

class WorldPadState extends State<WorldPad> {
  late Offset _center = widget.initialCenter;
  late double _zoom = widget.initialZoom;
  Size _size = Size.zero;
  double _dpr = 1;
  final _scene = ValueNotifier<int>(0), _ink = ValueNotifier<int>(0);
  final _fit = QuickFitPinch();
  final _touches = <int, Offset>{};
  int? _drag, _trackpad;
  double _trackScale = 1;
  Offset _trackFocus = Offset.zero;
  late int _number = widget.book.length;
  _Contact? _drawing;
  final _pending = <_Contact>[];
  final _visible = <int>[];
  bool _requested = false, _scheduled = false, _rendering = false;
  ui.Picture? _pigment, _lines;
  bool get _hasView => _pigment != null || _lines != null;
  Offset _origin = Offset.zero;
  double _density = 1;
  Rect _detail = Rect.zero;
  Timer? _prefetch, _refine;
  _EdgeMap? _edges;
  bool _warming = false;
  int _placed = -1;

  @visibleForTesting
  int get edgeBytes => [_edges?.wash, _edges?.paths].fold<int>(
    0,
    (n, image) => n + (image == null ? 0 : image.width * image.height * 4),
  );

  Offset get center => _center;
  double get zoom => _zoom;
  bool get drawing => _drawing != null;

  @visibleForTesting
  bool get liveWashVisible => (_drawing?.lastUpdate ?? -1) >= 0;

  @visibleForTesting
  bool get liveWashReady {
    final c = _drawing;
    return c != null &&
        c.lastUpdate >= 0 &&
        (c.live?.caughtUp(c.samples.length) ?? false);
  }

  bool get pending => drawing || _pending.isNotEmpty;

  /// Only discard the contact still under the pointer. Lifted contacts are
  /// owned by the book and must finish before closing or exporting.
  void cancelContact() => _cancelInk();

  // A hidden app may never receive the terminal pointer events.
  void interrupt() {
    if (!mounted) return;
    _touches.clear();
    _chord.clear();
    _drag = _trackpad = null;
    _cancelInk();
  }

  void resetView() {
    if (drawing || _touches.isNotEmpty || _trackpad != null || _drag != null)
      return;
    _fitArtwork();
  }

  void _fitArtwork() {
    final r = widget.book.contentBounds;
    _center = r?.center ?? Offset.zero;
    _zoom = r == null || _size.isEmpty
        ? 1
        : math.min(
            4096.0,
            math.min(_size.width / r.width, _size.height / r.height) * .78,
          );
    _cameraChanged();
  }

  /// Derived gallery cover. Never draw the uncommitted input guide.
  Future<Uint8List?> thumbnail({bool fitBounds = false}) async {
    final book = widget.book;
    final bounds = book.contentBounds;
    if (drawing || book.busy || bounds == null || _touches.isNotEmpty)
      return null;
    return renderCover(book, fitBounds: fitBounds);
  }

  static Future<Uint8List?> renderCover(
    WorldBook book, {
    bool fitBounds = false,
  }) async {
    final bounds = book.contentBounds;
    if (bounds == null) return null;
    final area = Rect.fromCenter(
      center: bounds.center,
      width: (fitBounds ? bounds.width : bounds.longestSide) * 1.12,
      height: (fitBounds ? bounds.height : bounds.longestSide) * 1.12,
    );
    final scale = 240 / area.longestSide;
    final art = await book.view(area, scale);
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawColor(const Color(0xffffffff), BlendMode.src)
      ..drawPicture(art);
    final picture = recorder.endRecording();
    art.dispose();
    try {
      final image = await picture.toImage(
        (area.width * scale).ceil().clamp(1, 240),
        (area.height * scale).ceil().clamp(1, 240),
      );
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  bool get refreshing =>
      _requested || _rendering || (_refine?.isActive ?? false);
  Rect get visibleArea => Rect.fromCenter(
    center: center,
    width: _size.width / zoom,
    height: _size.height / zoom,
  );
  Offset toWorld(Offset local) =>
      center + (local - _size.center(Offset.zero)) / zoom;
  Offset _toView(Offset world) =>
      _size.center(Offset.zero) + (world - center) * zoom;

  @override
  void initState() {
    super.initState();
    widget.book.addListener(_changed);
  }

  @override
  void didUpdateWidget(WorldPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.book, oldWidget.book)) {
      oldWidget.book.removeListener(_changed);
      _disposeLive();
      _pigment?.dispose();
      _lines?.dispose();
      _pigment = _lines = null;
      _number = widget.book.length;
      _pending.clear();
      _drawing = null;
      _visible.clear();
      _touches.clear();
      _chord.clear();
      _drag = _trackpad = null;
      widget.book.addListener(_changed);
      _changed();
    }
  }

  @override
  void dispose() {
    widget.book.removeListener(_changed);
    _discardEdges();
    _disposeLive();
    _pigment?.dispose();
    _lines?.dispose();
    _scene.dispose();
    _ink.dispose();
    super.dispose();
  }

  void _disposeLive() {
    _drawing?.handoff?.finish(null);
    _drawing?.live?.dispose();
    for (final c in _pending) {
      c.handoff?.finish(null);
      c.live?.dispose();
    }
  }

  void _retire(int count) {
    for (final c in _pending.take(count)) {
      c.live?.dispose();
    }
    _pending.removeRange(0, count);
    _ink.value++;
  }

  // A completed preview can supply the very next wash before the disk
  // checkpoint lands. Bound this to one predecessor and one successor.
  // Further contacts stay ordered in the book and keep their input traces.
  Future<void> _startLive() async {
    final book = widget.book;
    if (book.adaptive) {
      // A view can be superseded by another commit before publication.
      // Never retain a full live texture plane per queued contact.
      if (_pending.where((c) => c.live != null).take(2).length == 2) return;
      final c = _drawing;
      if (c == null || c.starting || !c.wash || c.live != null) return;
      final w = c.window!;
      // Only overlap the writer for a screen-filling, magnified contact.
      // Small contacts use their existing scheduling and dirty-tile path.
      final overscreen =
          c.width >= visibleArea.longestSide &&
          w.pitch > 1 &&
          w.pitch * zoom * _dpr >= 2;
      if (!overscreen && book.busy) return;
      final previous = _pending.where((p) => !p.done).lastOrNull;
      if (previous == null && book.busy) return;
      c.starting = true;
      bool cancelled() =>
          !mounted ||
          widget.book != book ||
          c.done ||
          (_drawing != c && !_pending.contains(c));
      try {
        final WetHandoff? handoff;
        if (previous == null) {
          handoff = await book.prepareWash(w, cancelled);
        } else {
          if (!overscreen || previous.refit) return;
          handoff = previous.handoff?.follow(w);
          if (handoff != null) c.previewParent = previous.id;
        }
        if (handoff == null || cancelled()) return;
        c.handoff = handoff;
        c.live = ViewportInk.world(
          grid: w.grid,
          brush: c.brush,
          diameter: c.width / w.pitch,
          color: c.color,
          seed: c.id,
          pigment: handoff.base,
          relative:
              !overscreen &&
              handoff.base.isNotEmpty &&
              book.hasOtherPitch(w, visibleArea),
          crop: overscreen
              ? WetCrop.inside(
                  w.grid,
                  Rect.fromPoints(
                    visibleArea.topLeft / w.pitch,
                    visibleArea.bottomRight / w.pitch,
                  ),
                  relative: book.hasOtherPitch(w, visibleArea),
                )
              : null,
          samples: c.projected,
          repaint: () {
            final live = c.live;
            if (live == null || live.closed) {
              c.handoff?.finish(null);
              return;
            }
            if (live.hasPigment) {
              c.handoff?.finish(live.pigmentFor(w.grid));
              if (overscreen && !cancelled()) unawaited(_startLive());
            }
            if (!cancelled()) _ink.value++;
          },
        );
        if (c != _drawing) c.live!.advanceWorld(lifted: true);
        _ink.value++;
      } catch (_) {
        c.handoff?.finish(null);
        widget.onEvent?.call('previewError', c.id);
      } finally {
        c.starting = false;
      }
      return;
    }
    final previous = _pending.firstOrNull;
    final c = _pending.length > 1 ? _pending[1] : _drawing;
    if (c == null ||
        !c.wash ||
        c.live != null ||
        c.starting ||
        c.done ||
        book.isClosed)
      return;
    c.starting = true;
    bool cancelled() =>
        !mounted ||
        widget.book != book ||
        c.done ||
        (_drawing != c && !_pending.contains(c));
    try {
      final grid = ViewportGrid.world(visibleArea, zoom * _dpr, c.width);
      final Map<int, Uint32List>? pigment;
      if (previous != null) {
        pigment = previous.live?.pigmentFor(grid);
        if (pigment == null) return;
        c.previewParent = previous.id;
      } else {
        if (book.busy) return;
        pigment = book.paintedCells == 0
            ? <int, Uint32List>{}
            : await book.previewPigment(grid, cancelled);
        if (cancelled() || pigment == null) return;
      }
      c.live = ViewportInk.world(
        grid: grid,
        brush: c.brush,
        diameter: c.width,
        color: c.color,
        seed: c.id,
        pigment: pigment,
        samples: c.samples,
        repaint: () {
          if (!mounted || (_drawing != c && !_pending.contains(c))) return;
          _ink.value++;
          if (c.live?.closed == true) {
            c.live = null;
            c.lastUpdate = -1;
            widget.onEvent?.call('previewError', c.id);
          } else if (c == _pending.firstOrNull && c.live?.hasPigment == true) {
            unawaited(_startLive());
          }
        },
      );
      if (c != _drawing) c.live!.advanceWorld(lifted: true);
      _ink.value++;
    } catch (error) {
      // Do not abort a real stroke if the disposable preview is unavailable.
      // The commit reports any storage failure through the editor's handler.
      widget.onEvent?.call('previewError', c.id);
    } finally {
      c.starting = false;
    }
  }

  int _revision = 0;
  void _changed() {
    _discardEdges();
    _revision++;
    _request();
  }

  void _discardEdges() {
    _refine?.cancel();
    _prefetch?.cancel();
    _edges?.dispose();
    _edges = null;
  }

  // One low-resolution pair, at most 384 x 384 per plane. Use the same
  // world-space paint sampling and vector tile renderer as a real camera.
  // Do not build a mip pyramid or replay a single brush contact.
  Future<void> _prepareEdges(Rect target) async {
    final book = widget.book, rev = _revision;
    if (!book.adaptive ||
        pending ||
        book.busy ||
        book.isClosed ||
        target.isEmpty ||
        _warming)
      return;
    var outer = Rect.fromCenter(
      center: target.center,
      width: target.width * 6,
      height: target.height * 6,
    );
    // A fast contraction can exceed the sixfold surround in one event.
    // Vector overview cost follows paths, independent of their world size.
    final bounds = book.contentBounds;
    if (book.paintedCells == 0 && bounds != null) {
      outer = outer.expandToInclude(bounds.inflate(bounds.longestSide * .02));
    }
    if (!outer.isFinite || !book.inkOutside(_detail, outer)) return;
    final d = math.min(384 / outer.longestSide, zoom * _dpr / 2);
    final width = (outer.width * d).ceil().clamp(1, 384);
    final height = (outer.height * d).ceil().clamp(1, 384);
    final map = _EdgeMap(outer, d);
    // Give a visible request priority even if the prefetch had already
    // started. The budgets are checked between reads and uploads. A dense
    // neighborhood that runs out of time simply uses normal refinement.
    final work = Stopwatch()..start(), waiting = Stopwatch();
    void check() {
      if ((_rendering || _requested) && !waiting.isRunning) waiting.start();
      if (!mounted ||
          book.isClosed ||
          rev != _revision ||
          pending ||
          book.busy ||
          !map.covers(visibleArea) ||
          work.elapsedMilliseconds > 800 ||
          waiting.elapsedMilliseconds > 45) {
        throw _ViewSuperseded();
      }
    }

    _warming = true;
    try {
      final (wash, paths) = await book.editorView(
        outer,
        d,
        checkView: check,
        overview: true,
      );
      try {
        check();
        map.wash = await wash?.toImage(width, height);
        check();
        map.paths = await paths?.toImage(width, height);
        check();
      } finally {
        wash?.dispose();
        paths?.dispose();
      }
      _edges?.dispose();
      _edges = map;
      if (!_detailContainsView) _scene.value++;
      widget.onEvent?.call('edgeReady', edgeBytes);
    } on _ViewSuperseded {
      // A fresh view or new stroke owns the next request.
    } catch (error) {
      // A speculative read outside the viewport must never prevent editing.
      // The real visible-region load still reports errors via _report.
      if (mounted) widget.onEvent?.call('edgeUnavailable', 0);
    } finally {
      if (!identical(_edges, map)) map.dispose();
      _warming = false;
      if (mounted && _requested && !_rendering) _request();
    }
  }

  bool get _detailContainsView => _detail.intersect(visibleArea) == visibleArea;

  void _warmWhenIdle() {
    if (!widget.book.adaptive ||
        pending ||
        widget.book.length == 0 ||
        (_edges?.covers(visibleArea.inflate(visibleArea.shortestSide * .5)) ??
            false))
      return;
    _prefetch?.cancel();
    _prefetch = Timer(
      widget.book.paintedCells == 0
          ? Duration.zero
          : const Duration(milliseconds: 90),
      () {
        if (mounted && !_requested && !_rendering && !pending) {
          unawaited(_prepareEdges(visibleArea));
        }
      },
    );
  }

  // One view in flight and one request for the latest viewport. While a
  // replacement is prepared, transform the last picture at input speed.
  void _request() {
    _refine?.cancel();
    _prefetch?.cancel();
    _requested = true;
    if (_scheduled || _rendering || _warming) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      if (mounted) unawaited(_refresh());
    });
  }

  Future<void> _refresh() async {
    _requested = false;
    if (_size.isEmpty || widget.book.isClosed) return;
    _rendering = true;
    final book = widget.book;
    final revision = _revision;
    final ready = _pending.takeWhile((c) => c.done).length;
    try {
      if (book.adaptive &&
          _placed == revision &&
          _hasView &&
          !pending &&
          !_detailContainsView &&
          !(_edges?.covers(visibleArea) ?? false) &&
          (_detail.intersect(visibleArea).size.isEmpty ||
              visibleArea.width > _detail.width * 1.3)) {
        await _prepareEdges(visibleArea);
        if (!mounted || book.isClosed || revision != _revision) return;
        _requested = false;
      }
      final area = visibleArea, density = zoom * _dpr;
      void checkView() {
        if (!mounted ||
            revision != _revision ||
            book.isClosed ||
            (_requested &&
                ready == 0 &&
                !pending &&
                ((_edges?.covers(visibleArea) ?? false) ||
                    !area.overlaps(visibleArea) ||
                    visibleArea.width > area.width * 1.3))) {
          throw _ViewSuperseded();
        }
      }

      final (pigment, lines) = await book.editorView(
        area,
        density,
        checkView: book.adaptive ? checkView : null,
      );
      if (!mounted || book.isClosed || _revision != revision) {
        pigment?.dispose();
        lines?.dispose();
        return;
      }
      final first = !_hasView;
      _pigment?.dispose();
      _lines?.dispose();
      _pigment = pigment;
      _lines = lines;
      _origin = area.topLeft;
      _detail = area;
      _placed = revision;
      _density = density;
      if (ready > 0) {
        if (widget.onEvent != null) {
          _visible.addAll(_pending.take(ready).map((c) => c.id));
        }
        _retire(ready);
      }
      _scene.value++;
      unawaited(_startLive());
      if (first) widget.onFirstView?.call();
      if (!_requested) _warmWhenIdle();
    } on _ViewSuperseded {
      // The latest camera or revision is already queued.
    } catch (error, stack) {
      if (mounted &&
          !book.isClosed &&
          identical(widget.book, book) &&
          !_requested) {
        _retire(ready);
        _report(error, stack);
      }
    } finally {
      _rendering = false;
      if (mounted && _requested) _request();
    }
  }

  void _report(Object error, StackTrace stack) {
    final handler = widget.onError;
    if (handler != null) {
      handler(error);
    } else {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }

  bool get canSizeCamera =>
      !pending && _touches.isEmpty && _trackpad == null && _drag == null;

  void sizeCamera(double scale) {
    if (!canSizeCamera) return;
    final anchor = _size.center(Offset.zero);
    _camera(anchor, anchor, scale / zoom);
  }

  void _camera(Offset from, Offset to, double scale) {
    if (!scale.isFinite || scale <= 0 || !to.isFinite) return;
    final focus = toWorld(from);
    _zoom = (zoom * scale).clamp(math.min(zoom, 1 / 4096), 4096);
    _center = focus - (to - _size.center(Offset.zero)) / zoom;
    _cameraChanged();
  }

  void _cameraChanged() {
    widget.onCamera?.call();
    _scene.value++;
    if (pending) _ink.value++;
    // With a verified surround ready, input can advance both pictures
    // immediately. Do not build and discard a full view per pinch sample.
    if (!pending &&
        !_requested &&
        !_rendering &&
        !_warming &&
        (_touches.length == 2 || _trackpad != null || _drag != null) &&
        zoom * _dpr <= _density &&
        (_edges?.covers(visibleArea) ?? false)) {
      _refine?.cancel();
      _refine = Timer(const Duration(milliseconds: 42), _request);
      return;
    }
    _request();
  }

  final _chord = TouchChord();
  void _down(PointerDownEvent e) {
    if (_drag != null || _trackpad != null) return;
    if (e.kind == PointerDeviceKind.touch) {
      if (_drawing != null && _touches.isEmpty) return; // Palm during pen.
      if (widget.onChord != null) {
        _chord.down(e.pointer, e.position, e.timeStamp);
      }
      _touches[e.pointer] = e.localPosition;
      if (_touches.length > 1) {
        if (_touches.length == 2) {
          _fit.begin(
            (_touches.values.first - _touches.values.last).distance,
            e.timeStamp,
          );
        } else {
          _fit.cancel();
        }
        _cancelInk();
        return;
      }
    } else {
      if (_touches.isNotEmpty || _drawing != null) return;
      if (e.kind == PointerDeviceKind.mouse &&
          e.buttons & (kSecondaryMouseButton | kMiddleMouseButton) != 0) {
        _drag = e.pointer;
        return;
      }
      if (e.buttons != kPrimaryButton) return;
    }
    if (widget
            .book
            .layers[widget.wash ? WorldPlane.pigment : WorldPlane.paths]
            .alpha ==
        0) {
      widget.onHiddenLayer?.call();
      return;
    }
    final c = _drawing = _Contact(
      ++_number,
      e,
      widget,
      widget.screenWidth ? widget.width / zoom : widget.width,
    );
    widget.onEvent?.call('down', c.id);
    if (widget.book.adaptive && c.wash) {
      c.window = AdaptiveWindow.fit(visibleArea, zoom * _dpr, c.width);
    }
    c.add(e, toWorld(e.localPosition));
    if (c.wash) unawaited(_startLive());
    _ink.value++;
  }

  void _move(PointerMoveEvent e) {
    if (_drag == e.pointer) {
      _camera(e.localPosition - e.localDelta, e.localPosition, 1);
      return;
    }
    if (_touches.containsKey(e.pointer)) {
      _chord.move(e.pointer, e.position);
      final before = _touches[e.pointer]!;
      _touches[e.pointer] = e.localPosition;
      if (_drawing == null && _touches.length == 2) {
        final other = _touches.entries
            .firstWhere((t) => t.key != e.pointer)
            .value;
        final distance = (before - other).distance;
        _fit.update((e.localPosition - other).distance, e.timeStamp);
        _camera(
          (before + other) / 2,
          (e.localPosition + other) / 2,
          distance > 0 ? (e.localPosition - other).distance / distance : 1,
        );
        return;
      }
    }
    final c = _drawing;
    if (c == null || c.pointer != e.pointer) return;
    c.add(e, toWorld(e.localPosition));
    c.live?.advanceWorld();
    _ink.value++;
  }

  void _cancelInk() {
    final c = _drawing;
    if (c == null) return;
    _drawing = null;
    c.handoff?.finish(null);
    c.live?.dispose();
    _ink.value++;
    widget.onEvent?.call('cancel', c.id);
  }

  void _end(PointerEvent e) {
    if (_refine?.isActive ?? false) _request();
    final fit =
        _touches.length == 2 &&
        _touches.containsKey(e.pointer) &&
        e is PointerUpEvent &&
        _fit.finish(e.timeStamp);
    if (_touches.remove(e.pointer) != null) {
      _chord.move(e.pointer, e.position);
      final n = _chord.up(
        e.pointer,
        e.timeStamp,
        cancelled: fit || e is PointerCancelEvent,
      );
      if (n == 2 || n == 3) widget.onChord?.call(n);
    }
    if (fit) _fitArtwork();
    if (_drag == e.pointer) _drag = null;
    final c = _drawing;
    if (c == null || c.pointer != e.pointer) return;
    if (e is PointerCancelEvent) {
      _cancelInk();
      return;
    }
    final last = toWorld(e.localPosition);
    if (last != c.samples.last.point) c.add(e, last);
    _drawing = null;
    _pending.add(c);
    c.live?.advanceWorld(lifted: true);
    _ink.value++;
    unawaited(_commit(widget.book, c));
  }

  Future<void> _commit(WorldBook book, _Contact c) async {
    try {
      if (c.wash) {
        final stroke = WorldStroke(
          brush: c.brush,
          samples: c.samples,
          seed: c.id,
          color: c.color,
          width: c.width,
        );
        c.refit = c.window != null && !c.window!.contains(stroke);
        await book.wash(stroke, window: c.window, handoff: c.handoff);
      } else {
        await book.pen(c.penSamples, color: c.color, width: c.width);
      }
    } catch (error, stack) {
      if (mounted && _pending.remove(c)) {
        c.live?.dispose();
        // A failed lift invalidates the one speculative successor. Its
        // samples remain intact for a fresh preview and the ordered commit.
        final next = _pending.where((p) => !p.done).firstOrNull ?? _drawing;
        if (next != null && next.previewParent == c.id) {
          next.handoff?.finish(null);
          next.handoff = null;
          next.live?.dispose();
          next.live = null;
          next.previewParent = null;
          next.lastUpdate = -1;
        }
        _ink.value++;
        unawaited(_startLive());
        widget.onEvent?.call('error', c.id);
        _report(error, stack);
      }
      return;
    }
    if (!mounted || !_pending.contains(c)) return;
    c.done = true;
    if (book.adaptive) {
      c.handoff = null;
      c.live?.releasePigment();
      unawaited(_startLive());
    }
    widget.onEvent?.call('commit', c.id);
    _request();
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent ||
        _drawing != null ||
        _touches.isNotEmpty ||
        _drag != null)
      return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      if (mounted)
        _camera(
          e.localPosition,
          e.localPosition,
          math.exp(-e.scrollDelta.dy / 500),
        );
    });
  }

  void _drawEdges(Canvas canvas, Size size, bool linework) {
    final map = _edges;
    final image = linework ? map?.paths : map?.wash;
    if (map == null || image == null || _detailContainsView) return;
    final old = _toView(_detail.topLeft) & (_detail.size * zoom);
    // Only sample exposed strips. A full-screen difference clip can force
    // a software mask for every pan and duplicate transparent color at joins.
    final p = _toView(map.area.topLeft);
    final coverage = (p & (map.area.size * zoom)).intersect(Offset.zero & size);
    if (coverage.isEmpty) return;
    final scale = map.density / zoom;
    final ink = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.low;
    void blit(Rect dest) {
      if (dest.isEmpty) return;
      final src = ((dest.topLeft - p) * scale) & (dest.size * scale);
      canvas.drawImageRect(image, src, dest, ink);
    }

    if (!coverage.overlaps(old)) {
      blit(coverage);
    } else {
      final r = coverage.intersect(old);
      blit(Rect.fromLTRB(coverage.left, coverage.top, coverage.right, r.top));
      blit(
        Rect.fromLTRB(coverage.left, r.bottom, coverage.right, coverage.bottom),
      );
      blit(Rect.fromLTRB(coverage.left, r.top, r.left, r.bottom));
      blit(Rect.fromLTRB(r.right, r.top, coverage.right, r.bottom));
    }
    widget.onEvent?.call('edgePaint', linework ? 1 : 0);
  }

  void _drawPlane(Canvas canvas, Size size, ui.Picture? pic) {
    if (pic == null) return;
    final p = _toView(_origin);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(p.dx, p.dy)
      ..scale(zoom / _density)
      ..drawPicture(pic)
      ..restore();
  }

  /// Reuse the retained picture of the viewport, never read back the canvas.
  Widget layerThumbnail(WorldPlane plane) => ColoredBox(
    color: const Color(0xffffffff),
    child: CustomPaint(
      painter: _Painter(_scene, (canvas, size) {
        if (!mounted || _size.isEmpty) return;
        final k = math.min(
          size.width / _size.width,
          size.height / _size.height,
        );
        canvas
          ..save()
          ..translate(
            (size.width - _size.width * k) / 2,
            (size.height - _size.height * k) / 2,
          )
          ..scale(k);
        _drawPlane(
          canvas,
          _size,
          plane == WorldPlane.paths ? _lines : _pigment,
        );
        canvas.restore();
      }, widget.book),
    ),
  );

  Widget _planes(WorldLayers layers) {
    Widget plane(
      double alpha,
      void Function(Canvas, Size) stored,
      void Function(Canvas, Size) live,
    ) => Opacity(
      opacity: alpha,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(painter: _Painter(_scene, stored, widget.book)),
          ),
          RepaintBoundary(
            child: CustomPaint(painter: _Painter(_ink, live, widget.book)),
          ),
        ],
      ),
    );
    return ColoredBox(
      color: const Color(0xffffffff),
      child: Stack(
        fit: StackFit.expand,
        children: [
          plane(layers.pigment.alpha, _paintBook, _paintWash),
          plane(layers.paths.alpha, _paintLines, _paintInk),
        ],
      ),
    );
  }

  void _paintBook(Canvas canvas, Size size) {
    _drawEdges(canvas, size, false);
    _drawPlane(canvas, size, _pigment);
    _reportVisible();
  }

  void _reportVisible() {
    for (final id in _visible) {
      widget.onEvent?.call('viewPaint', id);
    }
    _visible.clear();
  }

  void _paintLines(Canvas canvas, Size size) {
    _drawEdges(canvas, size, true);
    _drawPlane(canvas, size, _lines);
    _reportVisible();
  }

  void _paintInk(Canvas canvas, Size size) =>
      _contacts(canvas, size, wet: false);
  void _paintWash(Canvas canvas, Size size) =>
      _contacts(canvas, size, wet: true);

  void _contacts(Canvas canvas, Size size, {required bool wet}) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    for (final c in _pending) {
      if (c.wash == wet) _guide(canvas, c);
    }
    final active = _drawing;
    if (active != null && active.wash == wet) _guide(canvas, active);
    canvas.restore();
  }

  void _guide(Canvas canvas, _Contact c) {
    final live = c.live;
    if (live != null) {
      final step = c.window?.pitch ?? 1.0;
      final at = _toView(live.grid.origin * step);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(zoom * step);
      final painted = live.paintWorld(canvas);
      canvas.restore();
      if (painted) {
        if (c.lastUpdate != live.updates) {
          c.lastUpdate = live.updates;
          widget.onEvent?.call('washPaint', c.id);
          if (live.caughtUp(c.samples.length)) {
            widget.onEvent?.call('washReady', c.id);
          }
        }
        return;
      }
    }
    final p = _toView(c.samples.first.point);
    canvas
      ..save()
      ..translate(p.dx, p.dy)
      ..scale(zoom);
    // Only the narrow processing trace is visible during worker startup.
    // It cannot resemble a broad, opaque substitute for the wash.
    if (!c.wash) {
      drawRoundPen(
        canvas,
        c.samples.first.point,
        1,
        c.penSamples,
        c.width,
        c.color,
      );
    } else {
      c.guidePaint.strokeWidth = 1.5 / zoom;
      if (!c.hasLength) {
        canvas.drawCircle(
          Offset.zero,
          1.5 / zoom,
          c.guidePaint..style = PaintingStyle.fill,
        );
      } else {
        canvas.drawPath(c.guide, c.guidePaint..style = PaintingStyle.stroke);
      }
    }
    canvas.restore();
    if (!c.shown) {
      c.shown = true;
      widget.onEvent?.call('guidePaint', c.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_size != constraints.biggest || _dpr != dpr) {
          _size = constraints.biggest;
          _dpr = dpr;
          _request();
        }
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _end,
          onPointerCancel: _end,
          onPointerSignal: _wheel,
          onPointerPanZoomStart: (e) {
            if (_drawing != null || _touches.isNotEmpty || _drag != null)
              return;
            _trackpad = e.pointer;
            _trackScale = 1;
            _trackFocus = e.localPosition;
          },
          onPointerPanZoomUpdate: (e) {
            if (_trackpad != e.pointer || e.scale <= 0) return;
            // localPan itself includes the widget translation. Transform the
            // absolute focus only once, even inside a positioned surface.
            final next = PointerEvent.transformPosition(
              e.transform,
              e.position + e.pan,
            );
            _camera(_trackFocus, next, e.scale / _trackScale);
            _trackFocus = next;
            _trackScale = e.scale;
          },
          onPointerPanZoomEnd: (e) {
            if (_trackpad == e.pointer) {
              _trackpad = null;
              if (_refine?.isActive ?? false) _request();
            }
          },
          child: widget.layerPreview == null
              ? _planes(widget.book.layers)
              : ValueListenableBuilder<WorldLayers?>(
                  valueListenable: widget.layerPreview!,
                  builder: (_, draft, _) =>
                      _planes(draft ?? widget.book.layers),
                ),
        );
      },
    );
  }
}

class _Painter extends CustomPainter {
  _Painter(Listenable repaint, this.render, this.book)
    : super(repaint: repaint);
  final void Function(Canvas, Size) render;
  final WorldBook book;
  @override
  void paint(Canvas canvas, Size size) => render(canvas, size);
  @override
  bool shouldRepaint(_Painter old) => !identical(book, old.book);
}

class _Contact {
  // The live worker and its final command must keep the same tool.
  final LibraryBrush brush;
  _Contact(this.id, PointerDownEvent e, WorldPad pad, double diameter)
    : pointer = e.pointer,
      start = e.timeStamp.inMicroseconds,
      width = diameter,
      color = pad.color,
      wash = pad.wash,
      brush = pad.pigmentTip,
      rectangle = pad.rectangle,
      guidePaint = (Paint()
        ..strokeWidth = diameter
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = AppAccents.processingTrail);
  final int id, pointer, start, color;
  final double width;
  final bool wash, rectangle;
  final Paint guidePaint;
  final guide = Path()..moveTo(0, 0);
  final samples = <RevealPoint>[];
  bool shown = false, done = false, hasLength = false;
  bool starting = false, refit = false;
  ViewportInk? live;
  AdaptiveWindow? window;
  WetHandoff? handoff;
  final projected = <RevealPoint>[];
  int? previewParent;
  int lastUpdate = -1;

  // Rectangles are ordinary closed line geometry and share exactly the
  // same rendering, world coordinate precision, history and export path.
  List<RevealPoint> get penSamples {
    if (!rectangle) return samples;
    final rect = Rect.fromPoints(samples.first.point, samples.last.point);
    return [
      for (final p in [
        rect.topLeft,
        rect.topRight,
        rect.bottomRight,
        rect.bottomLeft,
        rect.topLeft,
      ])
        (
          point: p,
          pressure: 1.0,
          tilt: 0.0,
          direction: 0.0,
          micros: 0,
          speed: 0.0,
        ),
    ];
  }

  void add(PointerEvent e, Offset point) {
    // Only the two drag endpoints define a rectangle.
    if (rectangle && samples.length == 2) samples.removeLast();
    final prior = samples.lastOrNull;
    final elapsed = math.max(
      prior?.micros ?? 0,
      e.timeStamp.inMicroseconds - start,
    );
    final pen =
        e.kind == PointerDeviceKind.stylus ||
        e.kind == PointerDeviceKind.invertedStylus;
    final lift = e is PointerUpEvent && prior != null;
    final axes = penAngles(e);
    // A pen can report normalized pressure without calibration bounds.
    final raw = e.pressureMax > e.pressureMin
        ? (e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin)
        : e.pressure;
    final pressure = pen && raw.isFinite ? raw.clamp(.02, 1.0) : 1.0;
    samples.add((
      point: point,
      pressure: lift ? prior.pressure : pressure,
      tilt: lift ? prior.tilt : axes.tilt,
      direction: lift ? prior.direction : axes.direction,
      micros: elapsed,
      speed: prior == null
          ? 0.0
          : elapsed > prior.micros
          ? (point - prior.point).distance * 1e6 / (elapsed - prior.micros)
          : prior.speed,
    ));
    if (window != null) projected.add(window!.sample(samples.last));
    if (wash && prior != null) {
      final d = point - samples.first.point;
      if (rectangle) {
        hasLength = d != Offset.zero;
        guide
          ..reset()
          ..addRect(Rect.fromPoints(Offset.zero, d));
        return;
      }
      if (d != Offset.zero) hasLength = true;
      guide.lineTo(d.dx, d.dy);
    }
  }
}
