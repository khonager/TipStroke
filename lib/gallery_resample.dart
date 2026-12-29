import 'dart:async';
import 'dart:io';
import 'video_renderer.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'sketch.dart';

/// Assign every source coordinate to its fitted thumbnail bin. Both sparse
/// previews use the counts to account for transparent space between tiles.
class ThumbnailBins {
  ThumbnailBins(int source, int target)
    : indices = Uint16List(source),
      counts = Uint16List(target) {
    for (var i = 0; i < source; i++) {
      final bin = i * target ~/ source;
      indices[i] = bin;
      counts[bin]++;
    }
  }
  final Uint16List indices, counts;
}

Future<ui.Image> decodePreviewPixels(Uint8List rgba, int width, int height) {
  for (var i = 0; i < rgba.length; i += 4) {
    final alpha = rgba[i + 3];
    if (alpha == 255) continue;
    for (var channel = i; channel < i + 3; channel++) {
      rgba[channel] = (rgba[channel] * alpha + 127) ~/ 255;
    }
  }
  final decoded = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    width,
    height,
    ui.PixelFormat.rgba8888,
    decoded.complete,
  );
  return decoded.future;
}

/// Stream sparse source rows into a fixed-size thumbnail. A fitted preview must
/// credit every original pixel, including a fine line between pixel centers.
Future<Uint8List> resampleGallery(
  SketchDiskImage source,
  int w,
  int h,
  Uint8List? video,
) async => (await resamplePreview(source, w, h, video))!;

class PreviewWork {
  bool cancelled = false;
  Timer? _timer;
  Completer<bool>? _next;

  Future<bool> pause() {
    if (cancelled) return Future.value(false);
    final next = _next = Completer<bool>();
    _timer = Timer(Duration.zero, () {
      _timer = null;
      _next = null;
      next.complete(true);
    });
    return next.future;
  }

  void cancel() {
    cancelled = true;
    _timer?.cancel();
    _timer = null;
    _next?.complete(false);
    _next = null;
  }
}

Future<Uint8List?> resampleLayeredPreview(
  Sketch doc,
  Directory project,
  SketchDiskImage paint,
  int width,
  int height, {
  PreviewWork? previewWork,
  ClipPlacementFrames? placementFrames,
}) async {
  final layers = await layeredMediaPreview(
    doc,
    project,
    doc.videoEdit!,
    doc.videoPositionUs,
    width,
    height,
    placementFrames: placementFrames,
  );
  layers.image.dispose();
  return resamplePreview(
    paint,
    width,
    height,
    null,
    previewWork: previewWork,
    mediaBelow: layers.base,
    mediaAbove: layers.above,
  );
}

Future<Uint8List?> resamplePreview(
  SketchDiskImage source,
  int w,
  int h,
  Uint8List? video, {
  PreviewWork? previewWork,
  int Function(int, int)? mediaBelow,
  Map<String, int Function(int, int)> mediaAbove = const {},
}) async {
  if (previewWork?.cancelled == true) return null;
  // Completed tile buffers are immutable, so the preview can yield without
  // copying a canvas or following a stroke committed later in the editor.
  final doc = Sketch()..restoreFromDisk(source);
  int base(int x, int y) {
    final sx = (x * doc.width + w - 1) ~/ w, sy = (y * doc.height + h - 1) ~/ h;
    final paper = doc.backgroundAt(sx, sy);
    if (video == null) {
      if (mediaBelow == null && mediaAbove.isEmpty) return paper;
      var result = mediaBelow == null
          ? paper
          : Sketch.blend(paper, mediaBelow(sx, sy), 1);
      for (final sample in mediaAbove.values) {
        result = Sketch.blend(result, sample(sx, sy), 1);
      }
      return result;
    }
    final i = (y * w + x) * 4;
    return Sketch.blend(
      paper,
      (video[i + 3] << 24) |
          (video[i] << 16) |
          (video[i + 1] << 8) |
          video[i + 2],
      1,
    );
  }

  doc.previewMediaAbove = mediaAbove;
  if (mediaBelow != null) {
    doc.previewBase = (x, y) => Sketch.blend(doc.backgroundAt(x, y), mediaBelow(x, y), 1);
  } else if (video != null) {
    doc.previewBase = (x, y) => base(
      (x * w ~/ doc.width).clamp(0, w - 1),
      (y * h ~/ doc.height).clamp(0, h - 1),
    );
  }
  final horizontal = ThumbnailBins(doc.width, w);
  final xs = horizontal.indices, counts = horizontal.counts;
  final rgba = Uint8List(w * h * 4),
      sums = Int64List(w * 4),
      backdrop = Uint32List(w);
  const side = Sketch.tileSize;
  var sourceRow = -1;
  final tiles = <(int, Uint32List)>[];
  final work = Stopwatch()..start();
  Future<bool> yieldWork() async {
    if (previewWork == null) {
      await Future<void>.delayed(Duration.zero);
    } else if (!await previewWork.pause()) {
      return false;
    }
    work.reset();
    return true;
  }

  for (int y = 0; y < h; y++) {
    final start = (y * doc.height + h - 1) ~/ h,
        end = ((y + 1) * doc.height + h - 1) ~/ h;
    for (int x = 0; x < w; x++) backdrop[x] = base(x, y);
    sums.fillRange(0, sums.length, 0);
    for (int sy = start; sy < end; sy++) {
      final row = sy ~/ side;
      if (row != sourceRow) {
        sourceRow = row;
        tiles.clear();
        final touched = doc.touchedColumns(row);
        for (int col = touched.first; col < touched.end; col++) {
          final index = row * doc.columns + col;
          if (doc.revisions[index] == 0) continue;
          final pixels = doc.compositeTile(index, includeBackground: true);
          if (pixels != null) tiles.add((col * side, pixels));
          if (work.elapsedMicroseconds >= 3000 && !await yieldWork())
            return null;
        }
      }
      for (final (left, pixels) in tiles) {
        final right = math.min(left + side, doc.width),
            offset = (sy % side) * side - left;
        for (int sx = left; sx < right; sx++) {
          final x = xs[sx], pixel = pixels[sx + offset], bg = backdrop[x];
          if (pixel == bg) continue;
          final a = pixel >>> 24, ba = bg >>> 24, i = x * 4;
          sums[i] += ((pixel >>> 16) & 255) * a - ((bg >>> 16) & 255) * ba;
          sums[i + 1] += ((pixel >>> 8) & 255) * a - ((bg >>> 8) & 255) * ba;
          sums[i + 2] += (pixel & 255) * a - (bg & 255) * ba;
          sums[i + 3] += a - ba;
        }
      }
      // A single output row can cover hundreds of source rows on an 8K canvas.
      if (work.elapsedMicroseconds >= 3000 && !await yieldWork()) return null;
    }
    for (int x = 0; x < w; x++) {
      final n = counts[x] * (end - start),
          bg = backdrop[x],
          ba = (bg >>> 24) * n,
          i = x * 4,
          out = (y * w + x) * 4;
      final a = ba + sums[i + 3];
      if (a <= 0) continue;
      rgba[out] = (((bg >>> 16) & 255) * ba + sums[i] + (a >> 1)) ~/ a;
      rgba[out + 1] = (((bg >>> 8) & 255) * ba + sums[i + 1] + (a >> 1)) ~/ a;
      rgba[out + 2] = ((bg & 255) * ba + sums[i + 2] + (a >> 1)) ~/ a;
      rgba[out + 3] = (a + (n >> 1)) ~/ n;
    }
  }
  return rgba;
}
