import 'dart:typed_data';

/// The minimum power-of-two document footprint spanning one physical pixel.
/// A decoded raw texture is allowed to have no GPU mip levels on mobile.
int overviewStep(double physicalScale, int edge) {
  var step = 1;
  while (step < edge && physicalScale * step < 1) {
    step *= 2;
  }
  return step;
}

/// Box-filter straight ARGB drawing pixels in premultiplied space, exactly once
/// per requested texture revision. An empty sample contributes transparent black.
Uint8List tileBgra(Uint32List tile, int edge, int step) {
  final side = edge ~/ step, output = Uint8List(side * side * 4);
  if (step == 1) {
    int i = 0;
    if (Endian.host == Endian.little) {
      // Opaque ARGB words already have BGRA byte order. Copy before decoding
      // so an asynchronous upload never observes a subsequent brush stroke.
      while (i < tile.length && tile[i] >= 0xff000000) {
        i++;
      }
      if (i > 0) output.setRange(0, i * 4, Uint8List.sublistView(tile, 0, i));
    }
    final words = ByteData.sublistView(output);
    for (; i < tile.length; i++) {
      final c = tile[i], a = c >>> 24;
      if (a == 0) continue;
      if (a == 255) {
        words.setUint32(i * 4, c, Endian.little);
      } else {
        // Red and blue occupy separate 16-bit lanes. The largest product
        // including rounding bias is 65152, so the lanes cannot overflow.
        final rb = (c & 0x00ff00ff) * a + 0x007f007f;
        final g = ((c >>> 8) & 255) * a + 127;
        final redBlue =
            ((rb + 0x00010001 + ((rb >>> 8) & 0x00ff00ff)) >>> 8) & 0x00ff00ff;
        final green = (g + 1 + (g >>> 8)) & 0xff00;
        words.setUint32(
          i * 4,
          (c & 0xff000000) | redBlue | green,
          Endian.little,
        );
      }
    }
    return output;
  }
  if (step == 2) return _halfSizeBgra(tile, edge, output);
  final area = step * step, divisor = 255 * area;
  int dst = 0;
  for (int y = 0; y < edge; y += step) {
    for (int x = 0; x < edge; x += step) {
      int a = 0, r = 0, g = 0, b = 0;
      for (int dy = 0; dy < step; dy++) {
        final end = (y + dy) * edge + x + step;
        final first = end - step;
        final color = tile[first];
        // Count a uniform row once. Checking the endpoints first keeps the
        // ordinary pixel loop cheap for photographs and noisy paint.
        if (tile[first + 1] == color && tile[end - 1] == color) {
          var i = first + 2;
          while (i < end - 1 && tile[i] == color) {
            i++;
          }
          if (i == end - 1) {
            final weight = (color >>> 24) * step;
            a += weight;
            r += ((color >>> 16) & 255) * weight;
            g += ((color >>> 8) & 255) * weight;
            b += (color & 255) * weight;
            continue;
          }
        }
        for (int i = first; i < end; i++) {
          final c = tile[i], alpha = c >>> 24;
          if (alpha == 0) continue;
          a += alpha;
          r += ((c >>> 16) & 255) * alpha;
          g += ((c >>> 8) & 255) * alpha;
          b += (c & 255) * alpha;
        }
      }
      output[dst++] = (b + (divisor >> 1)) ~/ divisor;
      output[dst++] = (g + (divisor >> 1)) ~/ divisor;
      output[dst++] = (r + (divisor >> 1)) ~/ divisor;
      output[dst++] = (a + (area >> 1)) ~/ area;
    }
  }
  return output;
}

/// A linked layer has one RGB value. Only coverage varies across the tile.
Uint8List linkedTileBgra(Uint32List tile, int edge, int step, int color) {
  final side = edge ~/ step, output = Uint8List(side * side * 4);
  final red = (color >>> 16) & 255, green = (color >>> 8) & 255, blue = color & 255;
  if (step == 1) {
    final colors = Uint32List(256);
    for (var a = 1; a < 256; a++) {
      colors[a] = (a << 24) | (((red * a + 127) ~/ 255) << 16) |
          (((green * a + 127) ~/ 255) << 8) | ((blue * a + 127) ~/ 255);
    }
    final words = ByteData.sublistView(output);
    for (var i = 0; i < tile.length; i++) {
      words.setUint32(i * 4, colors[tile[i] >>> 24], Endian.little);
    }
    return output;
  }
  final area = step * step, divisor = 255 * area;
  var dst = 0;
  for (var y = 0; y < edge; y += step) {
    for (var x = 0; x < edge; x += step) {
      var coverage = 0;
      for (var dy = 0; dy < step; dy++) {
        final first = (y + dy) * edge + x;
        for (var i = first; i < first + step; i++) {
          coverage += tile[i] >>> 24;
        }
      }
      output[dst++] = (blue * coverage + (divisor >> 1)) ~/ divisor;
      output[dst++] = (green * coverage + (divisor >> 1)) ~/ divisor;
      output[dst++] = (red * coverage + (divisor >> 1)) ~/ divisor;
      output[dst++] = (coverage + (area >> 1)) ~/ area;
    }
  }
  return output;
}

Uint8List _halfSizeBgra(Uint32List pixels, int edge, Uint8List result) {
  var dst = 0;
  for (var y = 0; y < edge; y += 2) {
    final end = (y + 1) * edge;
    for (var i = y * edge; i < end; i += 2) {
      final topLeft = pixels[i], topRight = pixels[i + 1];
      final bottomLeft = pixels[i + edge], bottomRight = pixels[i + edge + 1];
      final alphaTL = topLeft >>> 24;
      if (topLeft == topRight &&
          topLeft == bottomLeft &&
          topLeft == bottomRight) {
        result[dst++] = ((topLeft & 255) * alphaTL + 127) ~/ 255;
        result[dst++] = (((topLeft >>> 8) & 255) * alphaTL + 127) ~/ 255;
        result[dst++] = (((topLeft >>> 16) & 255) * alphaTL + 127) ~/ 255;
        result[dst++] = alphaTL;
        continue;
      }
      final alphaTR = topRight >>> 24,
          alphaBL = bottomLeft >>> 24,
          alphaBR = bottomRight >>> 24;
      // Four source pixels at full alpha have a total weight of 1020.
      for (var shift = 0; shift <= 16; shift += 8) {
        final sum =
            ((topLeft >>> shift) & 255) * alphaTL +
            ((topRight >>> shift) & 255) * alphaTR +
            ((bottomLeft >>> shift) & 255) * alphaBL +
            ((bottomRight >>> shift) & 255) * alphaBR;
        result[dst++] = (sum + 510) ~/ 1020;
      }
      result[dst++] = (alphaTL + alphaTR + alphaBL + alphaBR + 2) ~/ 4;
    }
  }
  return result;
}
