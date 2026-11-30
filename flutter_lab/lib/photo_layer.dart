import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Immutable original image followed by the source-coordinate PNG erasure masks.
/// Byte ranges are stored in the editable layer metadata alongside the affine pose.
class PhotoLayer {
  PhotoLayer._(
    this.original,
    this.width,
    this.height,
    this.encodedLength,
    this.masks,
    this.x,
    this.y,
    this.scale,
    this.angle,
    this.stretchX,
    this.stretchY,
    this.filtered,
  );

  final Uint8List original;
  final int width, height, encodedLength;
  final List<({int x, int y, int bytes})> masks;
  final double x, y, scale, angle, stretchX, stretchY;
  final bool filtered;
  Map<String, dynamic> get metadata => {
    'width': width,
    'height': height,
    'imageBytes': encodedLength,
    'masks': [
      for (final m in masks) [m.x, m.y, m.bytes],
    ],
    'x': x,
    'y': y,
    'scale': scale,
    'angle': angle,
    'stretchX': stretchX,
    'stretchY': stretchY,
    'filtered': filtered,
  };

  factory PhotoLayer.fromMetadata(
    Map<String, dynamic> data,
    Uint8List original,
  ) {
    double number(String key) {
      final n = data[key];
      if (n is! num || !n.isFinite)
        throw const FormatException('Invalid image transform.');
      return n.toDouble();
    }

    final w = data['width'],
        h = data['height'],
        length = data['imageBytes'],
        list = data['masks'],
        filter = data['filtered'];
    if (w is! int ||
        h is! int ||
        w <= 0 ||
        h <= 0 ||
        w * h > 64 * 1024 * 1024 ||
        length is! int ||
        length <= 0 ||
        list is! List ||
        filter is! bool)
      throw const FormatException('Invalid source image.');
    final masks = <({int x, int y, int bytes})>[];
    var total = length;
    for (final m in list) {
      if (m is! List ||
          m.length != 3 ||
          m[0] is! int ||
          m[1] is! int ||
          m[2] is! int ||
          m[0] < 0 ||
          m[1] < 0 ||
          m[0] * 256 >= w ||
          m[1] * 256 >= h ||
          m[2] <= 0)
        throw const FormatException('Invalid image mask.');
      masks.add((x: m[0] as int, y: m[1] as int, bytes: m[2] as int));
      total += m[2] as int;
    }
    final s = number('scale'), sx = number('stretchX'), sy = number('stretchY');
    if (total != original.length || s <= 0 || sx == 0 || sy == 0)
      throw const FormatException('Invalid image attachment.');
    return PhotoLayer._(
      original,
      w,
      h,
      length,
      List.unmodifiable(masks),
      number('x'),
      number('y'),
      s,
      number('angle'),
      sx,
      sy,
      filter,
    );
  }
  PhotoLayer positioned(double x, double y, double scale, double angle) =>
      PhotoLayer.fromMetadata({
        ...metadata,
        'x': x,
        'y': y,
        'scale': scale,
        'angle': angle,
      }, original);

  Future<Image> _decode(Uint8List bytes, int w, int h) async {
    final buffer = await ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width != w || descriptor.height != h)
          throw const FormatException(
            'Image dimensions do not match the project.',
          );
        final codec = await descriptor.instantiateCodec();
        try {
          if (codec.frameCount != 1)
            throw const FormatException(
              'Animated image sources must be opened in the native editor.',
            );
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  /// Materialize only tiles intersecting the placed image; the source remains immutable.
  Future<Map<int, Uint32List>> render(
    int canvasWidth,
    int canvasHeight,
    int tileSize,
  ) async {
    final source = await _decode(
      Uint8List.sublistView(original, 0, encodedLength),
      width,
      height,
    );
    final decoded = <Image>[];
    try {
      var pos = encodedLength;
      for (final m in masks) {
        decoded.add(
          await _decode(
            Uint8List.sublistView(original, pos, pos + m.bytes),
            256,
            256,
          ),
        );
        pos += m.bytes;
      }
      final result = <int, Uint32List>{};
      final rad = angle * math.pi / 180,
          sx = scale * stretchX,
          sy = scale * stretchY;
      final hw = (width * sx).abs() / 2, hh = (height * sy).abs() / 2;
      final cw = hw * math.cos(rad).abs() + hh * math.sin(rad).abs(),
          ch = hw * math.sin(rad).abs() + hh * math.cos(rad).abs();
      final left = (x - cw - 1).clamp(0, canvasWidth).floor() ~/ tileSize,
          top = (y - ch - 1).clamp(0, canvasHeight).floor() ~/ tileSize;
      final right = (x + cw + 1).clamp(0, canvasWidth).ceil(),
          bottom = (y + ch + 1).clamp(0, canvasHeight).ceil();
      final cols = (canvasWidth + tileSize - 1) ~/ tileSize;
      final imagePaint = Paint()
        ..filterQuality = filtered ? FilterQuality.low : FilterQuality.none;
      final maskPaint = Paint()
        ..filterQuality = imagePaint.filterQuality
        ..blendMode = BlendMode.dstOut;
      for (var ty = top; ty * tileSize < bottom; ty++) {
        for (var tx = left; tx * tileSize < right; tx++) {
          final rec = PictureRecorder();
          final c = Canvas(rec);
          c.clipRect(
            Rect.fromLTWH(
              0,
              0,
              math.min(tileSize, canvasWidth - tx * tileSize).toDouble(),
              math.min(tileSize, canvasHeight - ty * tileSize).toDouble(),
            ),
          );
          c.translate(x - tx * tileSize, y - ty * tileSize);
          c.rotate(rad);
          c.scale(sx, sy);
          c.translate(-width / 2, -height / 2);
          c.drawImage(source, Offset.zero, imagePaint);
          for (var i = 0; i < decoded.length; i++) {
            c.drawImage(
              decoded[i],
              Offset(masks[i].x * 256.0, masks[i].y * 256.0),
              maskPaint,
            );
          }
          final picture = rec.endRecording();
          try {
            final tile = await picture.toImage(tileSize, tileSize);
            try {
              final rgba = (await tile.toByteData(
                format: ImageByteFormat.rawStraightRgba,
              ))!;
              Uint32List? pixels;
              for (var i = 0; i < tileSize * tileSize; i++) {
                final word = rgba.getUint32(i * 4);
                if ((word & 255) == 0) continue;
                pixels ??= Uint32List(tileSize * tileSize);
                pixels[i] = (word >>> 8) | ((word & 255) << 24);
              }
              if (pixels != null) result[ty * cols + tx] = pixels;
            } finally {
              tile.dispose();
            }
          } finally {
            picture.dispose();
          }
        }
      }
      return result;
    } finally {
      for (final mask in decoded) {
        mask.dispose();
      }
      source.dispose();
    }
  }
}
