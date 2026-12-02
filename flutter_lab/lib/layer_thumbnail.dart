import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'gallery_resample.dart' show ThumbnailBins;
import 'sketch.dart';

/// The thumbnail shows the contents of the current cel independently of layer
/// opacity and visibility so hidden layers can still be recognized.
class LayerArtworkThumbnail extends StatefulWidget {
  const LayerArtworkThumbnail({
    super.key,
    required this.doc,
    required this.index,
    required this.size,
    this.revision,
  });
  final Sketch doc;
  final int index;
  final double size;
  final Object? revision;

  @override
  State<LayerArtworkThumbnail> createState() => _LayerArtworkThumbnailState();
}

class _LayerArtworkThumbnailState extends State<LayerArtworkThumbnail> {
  ui.Image? image;
  _LayerSampler? sampler;
  Map<int, Uint32List>? source;
  (Sketch, String, int, int, int, int)? key;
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
    final doc = widget.doc;
    if (widget.index < 0 || widget.index >= doc.layerCount) return;
    final side = math.max(doc.width, doc.height);
    final edge = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 128);
    final w = (doc.width * edge / side).round().clamp(1, doc.width);
    final h = (doc.height * edge / side).round().clamp(1, doc.height);
    final nextKey = (
      doc,
      doc.layerId(widget.index),
      doc.width,
      doc.height,
      w,
      h,
    );
    final tiles = doc.layerThumbnailTiles(widget.index);
    if (!force && key == nextKey && mapEquals(source, tiles)) return;
    sampler?.cancel();
    if (key != nextKey || tiles.isEmpty) {
      image?.dispose();
      image = null;
    }
    key = nextKey;
    source = tiles;
    if (tiles.isEmpty) {
      sampler = null;
      return;
    }
    final next = _LayerSampler(tiles, doc.width, doc.height, w, h);
    sampler = next;
    next.start((result) {
      if (!mounted || sampler != next) {
        result.dispose();
        return;
      }
      final previous = image;
      setState(() {
        image = result;
        sampler = null;
      });
      previous?.dispose();
    });
  }

  @override
  void dispose() {
    sampler?.cancel();
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: Center(
      child: AspectRatio(
        aspectRatio: widget.doc.width / widget.doc.height,
        child: CustomPaint(
          painter: const _Checkerboard(),
          child: image == null
              ? null
              : RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                ),
        ),
      ),
    ),
  );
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
  _LayerSampler(
    Map<int, Uint32List> tiles,
    this.width,
    this.height,
    this.w,
    this.h,
  ) : entries = tiles.entries.iterator,
      xbins = ThumbnailBins(width, w),
      ybins = ThumbnailBins(height, h),
      sums = Int64List(w * h * 4),
      peaks = Uint8List(w * h);
  final int width, height, w, h;
  final Iterator<MapEntry<int, Uint32List>> entries;
  final ThumbnailBins xbins, ybins;
  final Int64List sums;
  final Uint8List peaks;
  late final void Function(ui.Image) onImage;
  bool cancelled = false;
  int row = Sketch.tileSize;
  static final _queue = Queue<_LayerSampler>();
  static bool _scheduled = false;

  void start(void Function(ui.Image) callback) {
    onImage = callback;
    _queue.add(this);
    _schedule();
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
        _finish();
        return false;
      }
      row = 0;
    }
    final entry = entries.current, cols = (width + tile - 1) ~/ tile;
    final left = entry.key % cols * tile, top = entry.key ~/ cols * tile;
    final rows = math.min(tile, height - top),
        colsHere = math.min(tile, width - left);
    final end = math.min(row + 8, rows);
    final pixels = entry.value;
    for (; row < end; row++) {
      final outRow = ybins.indices[top + row] * w;
      for (var x = 0; x < colsHere; x++) {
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
