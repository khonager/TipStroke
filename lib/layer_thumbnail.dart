import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';

import 'gallery_resample.dart' show ThumbnailBins;
import 'layer_preview_options.dart';
import 'sketch.dart';

const layerThumbnailSize = 39.0;

typedef _ThumbnailKey = ({
  Object layer,
  String? cel,
  bool covered,
  int width,
  int height,
  int edge,
  bool artworkOnly,
});

/// Owned by an open drawing so rebuilding or dismissing a panel reuses its
/// output. Keep weak references to tile buffers so old previews cannot pin cels.
class LayerThumbnailCache {
  final options = ValueNotifier<LayerPreviewOptions>(defaultLayerPreviews);
  final _entries = LinkedHashMap<_ThumbnailKey, _LayerPreview>();
  bool _disposed = false;
  bool _backgroundPaused = false;

  void pauseBackground(bool paused) {
    if (_backgroundPaused == paused || _disposed) return;
    _backgroundPaused = paused;
    for (final entry in _entries.values) {
      entry._sampler?.setPaused(paused && entry.users == 0);
    }
  }

  _LayerPreview _prepare(Sketch doc, int index, double size, double ratio) {
    final edge = (size * ratio).round().clamp(1, 128);
    final identity = doc.layerThumbnailIdentity(index);
    final key = (
      layer: identity.layer,
      cel: identity.cel,
      covered: identity.covered,
      width: doc.width,
      height: doc.height,
      edge: edge,
      artworkOnly: options.value.artworkOnly,
    );
    final entry = _entries.remove(key) ?? _LayerPreview(key);
    _entries[key] = entry;
    return entry;
  }

  _LayerPreview _attach(
    Sketch doc,
    int index,
    double size,
    double ratio, {
    bool force = false,
  }) {
    final entry = _prepare(doc, index, size, ratio);
    entry.users++;
    entry.refresh(doc, index, force: force);
    entry._sampler?.setPaused(false);
    _trim();
    return entry;
  }

  void _detach(_LayerPreview entry) {
    entry.users--;
    if (_backgroundPaused && entry.users == 0) entry._sampler?.setPaused(true);
    _trim();
  }

  void warm(Sketch doc, int index, double ratio) {
    if (_disposed || _backgroundPaused) return;
    _prepare(doc, index, layerThumbnailSize, ratio).refresh(doc, index);
    _trim();
  }

  void releaseUnused() => _trim(limit: 0);

  void _trim({int limit = Sketch.maxLayers}) {
    while (_entries.length > limit) {
      final evict = _entries.keys
          .where((key) => _entries[key]!.users == 0)
          .firstOrNull;
      if (evict == null) return;
      _entries.remove(evict)!.dispose();
    }
  }

  void dispose() {
    _disposed = true;
    options.dispose();
    for (final entry in _entries.values) {
      entry.dispose();
    }
    _entries.clear();
  }
}

class _LayerPreview extends ValueNotifier<ui.Image?> {
  _LayerPreview(this.key) : super(null);
  final _ThumbnailKey key;
  int users = 0;
  double? aspectRatio;
  Map<int, WeakReference<Uint32List>> _sources = {};
  _LayerSampler? _sampler;

  int _checkedRevision = -1;

  void refresh(Sketch doc, int index, {bool force = false}) {
    // Each entry already identifies its layer, cel, coverage and dimensions.
    // Reopening a panel or dragging a slider does not change committed tiles.
    if (!force && _checkedRevision == doc.artworkRevision) return;
    final tiles = doc.layerThumbnailTiles(index);
    _checkedRevision = doc.artworkRevision;
    if (!force &&
        tiles.length == _sources.length &&
        tiles.entries.every(
          (e) => identical(e.value, _sources[e.key]?.target),
        )) {
      return;
    }
    _sampler?.cancel();
    _sources = {for (final e in tiles.entries) e.key: WeakReference(e.value)};
    if (tiles.isEmpty) {
      _sampler = null;
      final previous = value;
      aspectRatio = null;
      value = null;
      previous?.dispose();
      return;
    }
    final sampler = _LayerSampler(tiles, key);
    _sampler = sampler;
    sampler.start((result) {
      _sampler = null;
      final previous = value;
      aspectRatio = sampler.width / sampler.height;
      value = result;
      previous?.dispose();
    });
  }

  @override
  void dispose() {
    _sampler?.cancel();
    value?.dispose();
    super.dispose();
  }
}

/// Show the cel's artwork independently of its opacity and visibility.
class LayerArtworkThumbnail extends StatefulWidget {
  const LayerArtworkThumbnail({
    super.key,
    required this.doc,
    required this.index,
    required this.size,
    this.cache,
    this.revision,
  });
  final Sketch doc;
  final int index;
  final double size;
  final LayerThumbnailCache? cache;
  final Object? revision;

  @override
  State<LayerArtworkThumbnail> createState() => _LayerArtworkThumbnailState();
}

class _LayerArtworkThumbnailState extends State<LayerArtworkThumbnail> {
  LayerThumbnailCache? _localCache;
  LayerThumbnailCache? _attachedCache;
  _LayerPreview? _entry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refresh();
  }

  @override
  void didUpdateWidget(LayerArtworkThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refresh(force: oldWidget.revision != widget.revision);
  }

  void _refresh({bool force = false}) {
    final cache = widget.cache ?? (_localCache ??= LayerThumbnailCache());
    final doc = widget.doc, index = widget.index;
    final next = index >= 0 && index < doc.layerCount
        ? cache._attach(
            doc,
            index,
            widget.size,
            MediaQuery.devicePixelRatioOf(context),
            force: force,
          )
        : null;
    if (_entry case final previous?) _attachedCache!._detach(previous);
    if (_attachedCache != cache) {
      _attachedCache?.options.removeListener(_optionsChanged);
      cache.options.addListener(_optionsChanged);
      _attachedCache = cache;
    }
    _entry = next;
  }

  void _optionsChanged() => setState(() => _refresh());

  @override
  void dispose() {
    _attachedCache?.options.removeListener(_optionsChanged);
    if (_entry case final entry?) _attachedCache!._detach(entry);
    _localCache?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: Center(
      child: _entry == null
          ? _preview(null)
          : ValueListenableBuilder<ui.Image?>(
              valueListenable: _entry!,
              builder: (_, image, _) => _preview(image),
            ),
    ),
  );

  Widget _preview(ui.Image? image) {
    final doc = widget.doc;
    final turns = doc.galleryRotationQuarterTurns;
    final aspect = _entry?.aspectRatio ?? doc.width / doc.height;
    return AspectRatio(
      aspectRatio: turns.isOdd ? 1 / aspect : aspect,
      child: LayerPreviewBackdrop(
        background: _attachedCache!.options.value.background,
        canvasColor: Color(doc.effectiveBackground),
        child: image == null
            ? const SizedBox()
            : RotatedBox(
                quarterTurns: turns,
                child: RawImage(
                  image: image,
                  color: switch (doc.layerLinkedColor(widget.index)) {
                    final color? => Color(color),
                    null => null,
                  },
                  colorBlendMode: BlendMode.srcIn,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                ),
              ),
      ),
    );
  }
}

class LayerPreviewBackdrop extends StatelessWidget {
  const LayerPreviewBackdrop({
    super.key,
    required this.background,
    required this.canvasColor,
    required this.child,
  });

  final LayerPreviewBackground background;
  final Color canvasColor;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (background) {
    LayerPreviewBackground.none => child,
    LayerPreviewBackground.checkerboard => CustomPaint(
      painter: const _Checkerboard(),
      child: child,
    ),
    LayerPreviewBackground.canvas => ColoredBox(
      color: canvasColor,
      child: child,
    ),
    LayerPreviewBackground.black => ColoredBox(
      color: const Color(0xff000000),
      child: child,
    ),
    LayerPreviewBackground.white => ColoredBox(
      color: const Color(0xffffffff),
      child: child,
    ),
  };
}

class _Checkerboard extends CustomPainter {
  const _Checkerboard();
  @override
  void paint(Canvas canvas, Size size) {
    const cell = 4.0;
    final paint = Paint()
      ..color = const Color(0xffc7c7c7)
      ..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = const Color(0xffeeeeee);
    for (var y = 0; y * cell < size.height; y++) {
      for (double x = (y.isEven ? cell : 0.0); x < size.width; x += cell * 2) {
        canvas.drawRect(
          Rect.fromLTWH(
            x,
            y * cell,
            math.min(cell, size.width - x),
            math.min(cell, size.height - y * cell),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Checkerboard old) => false;
}

/// All visible layer rows share a short per-frame budget; opening a 64-layer
/// document never starts 64 competing image scans. Only allocated tiles are read.
class _LayerSampler {
  _LayerSampler(this.tiles, this.key)
    : entries = tiles.entries.iterator,
      findingBounds = key.artworkOnly {
    if (!findingBounds) _prepareBins();
  }

  final _ThumbnailKey key;
  final Map<int, Uint32List> tiles;
  Iterator<MapEntry<int, Uint32List>> entries;
  bool findingBounds;
  int minX = 0, minY = 0, maxX = -1, maxY = -1;
  late final int width, height, w, h;
  late final ThumbnailBins xbins, ybins;
  late final Int64List sums;
  late final Uint8List peaks;

  void _prepareBins() {
    width = maxX < 0 ? key.width : maxX - minX + 1;
    height = maxY < 0 ? key.height : maxY - minY + 1;
    final scale = math.min(1.0, key.edge / math.max(width, height));
    w = math.max(1, (width * scale).round());
    h = math.max(1, (height * scale).round());
    xbins = ThumbnailBins(width, w);
    ybins = ThumbnailBins(height, h);
    sums = Int64List(w * h * 4);
    peaks = Uint8List(w * h);
  }

  // Inspect the outermost ink on each row within the same frame budget as
  // sampling. Fully enclosed spans cannot enlarge the bounds.
  void _includeRow(Uint32List pixels, int left, int y, int count) {
    if (y >= minY && y <= maxY && left >= minX && left + count - 1 <= maxX) {
      return;
    }
    final offset = row * Sketch.tileSize;
    var start = 0;
    while (start < count && pixels[offset + start] >>> 24 == 0) {
      start++;
    }
    if (start == count) return;
    var end = count - 1;
    while (end > start && pixels[offset + end] >>> 24 == 0) {
      end--;
    }
    minX = maxX < 0 ? left + start : math.min(minX, left + start);
    minY = maxY < 0 ? y : math.min(minY, y);
    maxX = math.max(maxX, left + end);
    maxY = math.max(maxY, y);
  }

  late final void Function(ui.Image) onImage;
  bool cancelled = false;
  int row = Sketch.tileSize;
  Uint32List? previousTile;
  int? uniformColor;
  bool checkedUniform = false;
  static final _queue = Queue<_LayerSampler>();
  static bool _scheduled = false;

  void start(void Function(ui.Image) callback) {
    onImage = callback;
    _queue.add(this);
    _schedule();
  }

  bool _paused = false, _sampled = false;

  void setPaused(bool paused) {
    if (_paused == paused || cancelled || _sampled) return;
    _paused = paused;
    if (paused) {
      _queue.remove(this);
    } else {
      _queue.addLast(this);
      _schedule();
    }
  }

  void cancel() {
    cancelled = true;
    _queue.remove(this);
  }

  static void _schedule() {
    if (_scheduled || _queue.isEmpty) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      final clock = Stopwatch()..start();
      while (_queue.isNotEmpty && clock.elapsedMicroseconds < 3000) {
        final job = _queue.removeFirst();
        if (job._accumulateRows()) _queue.addLast(job);
      }
      _schedule();
    });
  }

  // At most eight 128-pixel rows before another pending layer gets a turn.
  bool _accumulateRows() {
    const tile = Sketch.tileSize;
    if (row >= tile) {
      if (!entries.moveNext()) {
        if (findingBounds) {
          findingBounds = false;
          _prepareBins();
          entries = tiles.entries.iterator;
          return true;
        }
        _sampled = true;
        _finish();
        return false;
      }
      row = 0;
    }
    final entry = entries.current, cols = (key.width + tile - 1) ~/ tile;
    final tileX = entry.key % cols * tile, tileY = entry.key ~/ cols * tile;
    final pixels = entry.value;
    if (findingBounds) {
      final rows = math.min(tile, key.height - tileY);
      final columns = math.min(tile, key.width - tileX);
      if (tileX >= minX &&
          tileX + columns - 1 <= maxX &&
          tileY >= minY &&
          tileY + rows - 1 <= maxY) {
        row = tile;
        return true;
      }
      final end = math.min(row + 8, rows);
      for (; row < end; row++) {
        _includeRow(pixels, tileX, tileY + row, columns);
      }
      if (row >= rows) row = tile;
      return true;
    }
    final left = tileX - minX, top = tileY - minY;
    final firstX = math.max(0, -left), lastX = math.min(tile, width - left);
    final rows = math.min(tile, height - top);
    if (row == 0) {
      row = math.max(0, -top);
      if (row >= rows || firstX >= lastX) {
        row = tile;
        return true;
      }
      if (!identical(pixels, previousTile)) {
        previousTile = pixels;
        checkedUniform = false;
        uniformColor = null;
      } else if (!checkedUniform) {
        checkedUniform = true;
        final first = pixels.first;
        if (pixels.every((p) => p == first)) uniformColor = first;
      }
      if (uniformColor case final color?) {
        _accumulateFlat(
          color,
          left + firstX,
          top + row,
          lastX - firstX,
          rows - row,
        );
        row = tile;
        return true;
      }
    }
    final end = math.min(row + 8, rows);
    for (; row < end; row++) {
      final outRow = ybins.indices[top + row] * w;
      for (var x = firstX; x < lastX; x++) {
        final pixel = pixels[row * tile + x], a = pixel >>> 24;
        if (a == 0) continue;
        final bin = outRow + xbins.indices[left + x], i = bin * 4;
        sums[i] += ((pixel >>> 16) & 255) * a;
        sums[i + 1] += ((pixel >>> 8) & 255) * a;
        sums[i + 2] += (pixel & 255) * a;
        sums[i + 3] += a;
        if (a > peaks[bin]) peaks[bin] = a;
      }
    }
    if (row >= rows) row = tile;
    return true;
  }

  // A reused solid tile may straddle thumbnail bins. Credit its exact covered
  // area in each bin, including the partial tile at a document edge.
  void _accumulateFlat(int color, int left, int top, int columns, int rows) {
    final alpha = color >>> 24;
    if (alpha == 0) return;
    final right = left + columns, bottom = top + rows;
    for (var y = top; y < bottom;) {
      final by = ybins.indices[y];
      final nextY = math.min(bottom, ((by + 1) * height + h - 1) ~/ h);
      for (var x = left; x < right;) {
        final bx = xbins.indices[x];
        final nextX = math.min(right, ((bx + 1) * width + w - 1) ~/ w);
        final weight = (nextX - x) * (nextY - y) * alpha;
        final bin = by * w + bx, i = bin * 4;
        sums[i] += ((color >>> 16) & 255) * weight;
        sums[i + 1] += ((color >>> 8) & 255) * weight;
        sums[i + 2] += (color & 255) * weight;
        sums[i + 3] += weight;
        if (alpha > peaks[bin]) peaks[bin] = alpha;
        x = nextX;
      }
      y = nextY;
    }
  }

  void _finish() {
    final rgba = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final bin = y * w + x, i = bin * 4, a = sums[i + 3];
        if (a == 0) continue;
        final average = a / (xbins.counts[x] * ybins.counts[y]);
        // A 1-pixel stroke on an 8192px canvas can cover less than 1% of a
        // thumbnail pixel. Limit the contrast lift to 15% of the actual ink.
        final display = math
            .max(
              average,
              math.min(peaks[bin] * .15, math.sqrt(average * peaks[bin])),
            )
            .round()
            .clamp(1, 255);
        for (var c = 0; c < 3; c++)
          rgba[i + c] = (sums[i + c] * display / (a * 255)).round();
        rgba[i + 3] = display;
      }
    }
    ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, (result) {
      if (cancelled) {
        result.dispose();
        return;
      }
      onImage(result);
    });
  }
}
