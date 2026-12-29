import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'selection_geometry.dart';
import 'linked_paint.dart';

enum RasterFilter {
  gaussian('Gaussian blur'),
  motion('Motion blur'),
  perspective('Perspective blur'),
  bloom('Bloom');

  const RasterFilter(this.label);
  final String label;
}

class FilterSettings {
  const FilterSettings({
    this.kind = RasterFilter.gaussian,
    this.radius = 8,
    this.angle = 0,
    this.centerX = .5,
    this.centerY = .5,
    this.threshold = .7,
    this.intensity = 1,
  });
  final RasterFilter kind;
  final int radius;
  final double angle, centerX, centerY, threshold, intensity;
  @override
  bool operator ==(Object other) =>
      other is FilterSettings &&
      kind == other.kind &&
      radius == other.radius &&
      angle == other.angle &&
      centerX == other.centerX &&
      centerY == other.centerY &&
      threshold == other.threshold &&
      intensity == other.intensity;

  @override
  int get hashCode =>
      Object.hash(kind, radius, angle, centerX, centerY, threshold, intensity);

  int get maxRadius => kind == RasterFilter.motion ? 128 : 32;
  bool get valid =>
      radius >= 1 &&
      radius <= maxRadius &&
      angle >= -180 &&
      angle <= 180 &&
      centerX >= 0 &&
      centerX <= 1 &&
      centerY >= 0 &&
      centerY <= 1 &&
      threshold >= 0 &&
      threshold <= 1 &&
      intensity >= 0 &&
      intensity <= 3;
}

typedef SparsePixels = Map<int, Uint32List>;

class FilterInput {
  const FilterInput(
    this.width,
    this.height,
    this.tileSize,
    this.stride,
    this.tiles, [
    this.selection,
    this.linkedColor,
  ]);
  final int width, height, tileSize, stride;
  final SparsePixels tiles;
  final int? linkedColor;
  final PixelSelection? selection;
  Set<int> targetTiles(int halo, {int? limit}) {
    final size = tileSize;
    final cols = (width + size - 1) ~/ size, rows = (height + size - 1) ~/ size;
    final targets = <int>{};
    final spread = (halo + size - 1) ~/ size;
    for (final key in tiles.keys) {
      final col = key % stride, row = key ~/ stride;
      for (
        int y = math.max(0, row - spread);
        y <= math.min(rows - 1, row + spread);
        y++
      ) {
        for (
          int x = math.max(0, col - spread);
          x <= math.min(cols - 1, col + spread);
          x++
        ) {
          targets.add(y * stride + x);
          if (limit != null && targets.length > limit) return targets;
        }
      }
    }
    return targets;
  }

  int read(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return 0;
    final pixel = tiles[y ~/ tileSize * stride +
            x ~/ tileSize]?[(y % tileSize) * tileSize + x % tileSize] ??
        0;
    return linkedPaintPixel(pixel, linkedColor);
  }
}

Future<SparsePixels> filterInWorker(
  FilterInput input,
  FilterSettings settings,
) => Isolate.run(() => filterTiles(input, settings));

SparsePixels filterTiles(FilterInput input, FilterSettings settings) {
  if (!settings.valid) throw const FormatException('Invalid filter settings');
  final size = input.tileSize, halo = settings.radius + 2;
  final targets = input.targetTiles(halo);
  final output = <int, Uint32List>{};
  final side = size + halo * 2;
  for (final key in targets) {
    final ox = key % input.stride * size, oy = key ~/ input.stride * size;
    final selection = input.selection?.bounds;
    if (selection != null &&
        (selection.right <= ox ||
            selection.bottom <= oy ||
            selection.left >= ox + size ||
            selection.top >= oy + size)) {
      final prior = linkedPaintTile(input.tiles[key], input.linkedColor);
      if (prior != null) output[key] = prior;
      continue;
    }
    final source = Uint32List(side * side);
    for (int y = 0; y < side; y++)
      for (int x = 0; x < side; x++) {
        source[y * side + x] = input.read(ox + x - halo, oy + y - halo);
      }
    final filtered = filterPatch(
      source,
      side,
      side,
      settings,
      originX: ox - halo,
      originY: oy - halo,
      width: input.width,
      height: input.height,
    );
    final tile = Uint32List(size * size);
    for (int y = 0; y < math.min(size, input.height - oy); y++)
      for (int x = 0; x < math.min(size, input.width - ox); x++) {
        final pos = (y + halo) * side + x + halo;
        tile[y * size + x] = (input.selection?.contains(ox + x, oy + y) ?? true)
            ? filtered[pos]
            : source[pos];
      }
    if (tile.any((v) => v != 0)) output[key] = tile;
  }
  return output;
}

/// The native implementation uses three sliding box passes for Gaussian/bloom,
/// parallel document-aligned scanlines for motion, and radial bilinear samples
/// for perspective. Alpha stays premultiplied throughout every kernel.
Uint32List filterPatch(
  Uint32List pixels,
  int w,
  int h,
  FilterSettings settings, {
  int originX = 0,
  int originY = 0,
  required int width,
  required int height,
}) {
  if (pixels.length != w * h || !settings.valid)
    throw ArgumentError('Invalid filter input');
  final source = Float32List(w * h * 4);
  for (int i = 0; i < pixels.length; i++) {
    final p = pixels[i], a = (p >>> 24) / 255;
    source[i * 4] = a;
    for (int c = 1; c <= 3; c++)
      source[i * 4 + c] = ((p >>> (24 - 8 * c)) & 255) * a / 255;
  }
  final bloom = settings.kind == RasterFilter.bloom;
  final input = bloom ? Float32List.fromList(source) : source;
  if (bloom) {
    for (int i = 0; i < input.length; i += 4) {
      final a = source[i],
          light = a == 0
              ? 0
              : (.2126 * source[i + 1] +
                        .7152 * source[i + 2] +
                        .0722 * source[i + 3]) /
                    a;
      final amount =
          ((light - settings.threshold) /
                  math.max(1 - settings.threshold, .001))
              .clamp(0.0, 1.0);
      for (int c = 0; c < 4; c++) input[i + c] *= amount;
    }
  }
  final output = Float32List(source.length);
  final radius = settings.radius;
  if (settings.kind == RasterFilter.gaussian || bloom) {
    final temp = Float32List(source.length);
    var current = input;
    for (int pass = 0; pass < math.min(3, radius); pass++) {
      final box = radius ~/ 3 + (pass < radius % 3 ? 1 : 0);
      _line(current, temp, w, h, box, true, 0, originX);
      _line(temp, output, w, h, box, false, 0, originY);
      current = output;
    }
  } else if (settings.kind == RasterFilter.motion) {
    final theta = settings.angle * math.pi / 180;
    final dx = math.cos(theta),
        dy = math.sin(theta),
        horizontal = dx.abs() >= dy.abs();
    final major = horizontal ? dx : dy, slope = horizontal ? dy / dx : dx / dy;
    _line(
      source,
      output,
      w,
      h,
      math.max(1, (radius * major.abs()).round()),
      horizontal,
      slope,
      horizontal ? originX : originY,
    );
  } else {
    final diagonal = math.sqrt((width * width + height * height).toDouble());
    for (int y = 0; y < h; y++)
      for (int x = 0; x < w; x++) {
        final dx = (originX + x - settings.centerX * width) / diagonal,
            dy = (originY + y - settings.centerY * height) / diagonal;
        for (int k = -radius; k <= radius; k++) {
          final sx = x + k * dx,
              sy = y + k * dy,
              ix = sx.floor(),
              iy = sy.floor();
          for (int v = 0; v < 2; v++)
            for (int u = 0; u < 2; u++) {
              if (ix + u < 0 || iy + v < 0 || ix + u >= w || iy + v >= h)
                continue;
              final weight =
                  (u == 0 ? 1 - (sx - ix) : sx - ix) *
                  (v == 0 ? 1 - (sy - iy) : sy - iy) /
                  (2 * radius + 1);
              for (int c = 0; c < 4; c++)
                output[(y * w + x) * 4 + c] +=
                    source[((iy + v) * w + ix + u) * 4 + c] * weight;
            }
        }
      }
  }
  final result = Uint32List(w * h);
  for (int i = 0; i < result.length; i++) {
    final off = i * 4;
    if (bloom)
      for (int c = 0; c < 4; c++)
        output[off + c] = math.min(
          1,
          source[off + c] + output[off + c] * settings.intensity,
        );
    final alpha = output[off].clamp(0.0, 1.0);
    if (alpha < .5 / 255) continue;
    int packed = (alpha * 255).round() << 24;
    for (int c = 1; c <= 3; c++)
      packed |=
          ((output[off + c] / alpha * 255).round().clamp(0, 255)) <<
          (24 - c * 8);
    result[i] = packed;
  }
  return result;
}

void _line(
  Float32List input,
  Float32List output,
  int w,
  int h,
  int r,
  bool horizontal,
  double slope,
  int origin,
) {
  final length = horizontal ? w : h, breadth = horizontal ? h : w;
  final shifts = List.generate(
    length,
    (i) => ((origin + i) * slope + .5).floor(),
  );
  final factor = 1 / (2 * r + 1), sums = Float64List(4);
  int pos(int a, int b) => 4 * (horizontal ? b * w + a : a * w + b);
  for (
    int row = -math.max(shifts.first, shifts.last);
    row < breadth - math.min(shifts.first, shifts.last);
    row++
  ) {
    sums.fillRange(0, 4, 0);
    for (int step = -r; step < length; step++) {
      final enter = step + r, leave = step - r - 1;
      if (enter < length &&
          row + shifts[enter] >= 0 &&
          row + shifts[enter] < breadth) {
        final idx = pos(enter, row + shifts[enter]);
        for (int c = 0; c < 4; c++) sums[c] += input[idx + c];
      }
      if (leave >= 0 &&
          row + shifts[leave] >= 0 &&
          row + shifts[leave] < breadth) {
        final idx = pos(leave, row + shifts[leave]);
        for (int c = 0; c < 4; c++) sums[c] -= input[idx + c];
      }
      if (step >= 0 &&
          row + shifts[step] >= 0 &&
          row + shifts[step] < breadth) {
        final idx = pos(step, row + shifts[step]);
        for (int c = 0; c < 4; c++) output[idx + c] = sums[c] * factor;
      }
    }
  }
}

class ColorizeInputs {
  const ColorizeInputs(
    this.lineArtId,
    this.hintsId, {
    this.gap = 1,
    this.threshold = .2,
    this.transparentColor = 0xffff00ff,
  });
  final String lineArtId, hintsId;
  final int gap, transparentColor;
  final double threshold;
  Map<String, dynamic> get metadata => {
    'version': 1,
    'lineArtId': lineArtId,
    'hintsId': hintsId,
    'gap': gap,
    'threshold': threshold,
    'transparentColor': transparentColor.toSigned(32),
  };
  factory ColorizeInputs.fromMetadata(Map<String, dynamic> j) {
    final lines = j['lineArtId'],
        hints = j['hintsId'],
        g = j['gap'],
        t = j['threshold'],
        c = j['transparentColor'];
    if (j['version'] != 1 ||
        lines is! String ||
        hints is! String ||
        lines == hints ||
        lines.isEmpty ||
        hints.isEmpty ||
        g is! int ||
        g < 0 ||
        g > 4 ||
        t is! num ||
        !t.isFinite ||
        t < .02 ||
        t > 1 ||
        c is! int)
      throw const FormatException('Invalid colorize mask');
    return ColorizeInputs(
      lines,
      hints,
      gap: g,
      threshold: t.toDouble(),
      transparentColor: c.toUnsigned(32),
    );
  }
}

Future<SparsePixels> colorizeInWorker(
  FilterInput lineArt,
  FilterInput hints,
  ColorizeInputs mask,
) => Isolate.run(() => colorizeTiles(lineArt, hints, mask));

SparsePixels colorizeTiles(
  FilterInput lineArt,
  FilterInput hints,
  ColorizeInputs mask,
) {
  final step = (math.max(lineArt.width, lineArt.height) + 1023) ~/ 1024;
  final w = (lineArt.width + step - 1) ~/ step,
      h = (lineArt.height + step - 1) ~/ step;
  final ink = Uint8List(w * h), seeds = Uint32List(w * h);
  for (final key in {...lineArt.tiles.keys, ...hints.tiles.keys}) {
    final ox = (key % lineArt.stride) * lineArt.tileSize,
        oy = (key ~/ lineArt.stride) * lineArt.tileSize;
    final line = lineArt.tiles[key], colors = hints.tiles[key];
    for (int y = 0; y < math.min(lineArt.tileSize, lineArt.height - oy); y++)
      for (int x = 0; x < math.min(lineArt.tileSize, lineArt.width - ox); x++) {
        final i = y * lineArt.tileSize + x,
            idx = ((oy + y) ~/ step) * w + (ox + x) ~/ step;
        final c = linkedPaintPixel(line?[i] ?? 0, lineArt.linkedColor),
            seed = linkedPaintPixel(colors?[i] ?? 0, hints.linkedColor);
        final light =
            (.2126 * ((c >>> 16) & 255) +
                .7152 * ((c >>> 8) & 255) +
                .0722 * (c & 255)) /
            255;
        ink[idx] = math.max(ink[idx], ((c >>> 24) * (1 - light)).round());
        if ((seed >>> 24) > (seeds[idx] >>> 24)) seeds[idx] = seed;
      }
  }
  if (!seeds.any((v) => v >>> 24 != 0))
    throw const FormatException('Draw colored hints on the hints layer first.');
  var blocked = Uint8List.fromList(
    ink.map((v) => v >= mask.threshold * 255 ? 1 : 0).toList(),
  );
  if (mask.gap > 0) {
    final r = mask.gap;
    // Morphological closing joins narrow breaks before flood propagation.
    Uint8List dilateErode(Uint8List input, bool dilate) {
      final out = Uint8List(w * h);
      for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
          int value = dilate ? 0 : 1;
          search:
          for (
            int yy = math.max(0, y - r);
            yy <= math.min(h - 1, y + r);
            yy++
          ) {
            for (
              int xx = math.max(0, x - r);
              xx <= math.min(w - 1, x + r);
              xx++
            ) {
              if (input[yy * w + xx] != value) {
                value = 1 - value;
                break search;
              }
            }
          }
          out[y * w + x] = value;
        }
      return out;
    }

    blocked = dilateErode(dilateErode(blocked, true), false);
  }
  final queue = Uint32List(w * h), labels = Uint32List(w * h);
  var head = 0, tail = 0;
  for (int i = 0; i < labels.length; i++) {
    if (blocked[i] == 0 && seeds[i] >>> 24 != 0) {
      labels[i] = seeds[i] | 0xff000000;
      queue[tail++] = i;
    }
  }
  while (head < tail) {
    final i = queue[head++], x = i % w, y = i ~/ w;
    void add(int next) {
      if (blocked[next] == 0 && labels[next] == 0) {
        labels[next] = labels[i];
        queue[tail++] = next;
      }
    }

    if (x > 0) add(i - 1);
    if (x + 1 < w) add(i + 1);
    if (y > 0) add(i - w);
    if (y + 1 < h) add(i + w);
  }
  final transparent = mask.transparentColor | 0xff000000;
  final out = <int, Uint32List>{};
  for (int y = 0; y < lineArt.height; y++)
    for (int x = 0; x < lineArt.width; x++) {
      final c = labels[(y ~/ step) * w + x ~/ step];
      if (c == 0 || c == transparent) continue;
      final n = lineArt.tileSize, key = y ~/ n * lineArt.stride + x ~/ n;
      (out[key] ??= Uint32List(n * n))[(y % n) * n + (x % n)] = c;
    }
  return out;
}

extension FilterData on FilterSettings {
  Map<String, dynamic> get metadata => {
    'kind': kind.name,
    'radius': radius,
    'angle': angle,
    'centerX': centerX,
    'centerY': centerY,
    'threshold': threshold,
    'intensity': intensity,
  };
}

FilterSettings readFilter(Map<String, dynamic> j) {
  final kind = RasterFilter.values
      .where((v) => v.name == j['kind'])
      .firstOrNull;
  if (kind == null || j['radius'] is! int)
    throw const FormatException('Unknown raster effect');
  double numField(String key) {
    final value = j[key];
    if (value is! num || !value.isFinite)
      throw const FormatException('Invalid effect setting');
    return value.toDouble();
  }

  final result = FilterSettings(
    kind: kind,
    radius: j['radius'] as int,
    angle: numField('angle'),
    centerX: numField('centerX'),
    centerY: numField('centerY'),
    threshold: numField('threshold'),
    intensity: numField('intensity'),
  );
  if (!result.valid)
    throw const FormatException('Effect setting outside range');
  return result;
}
