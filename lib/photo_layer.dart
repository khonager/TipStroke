import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/foundation.dart' show listEquals;
import 'photo_mask_coverage.dart';
export 'photo_mask_coverage.dart';
import 'warp_mesh.dart';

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
    this.crop,
    this.warp,
    this.coverageOnly, [
    this.retouch = const {},
  ]);

  // Sparse RGBA color replacements on the original image grid. Transparent
  // entries leave the source alone. The photo's alpha and masks stay intact.
  static const patchSize = 64;
  final Map<int, Uint8List> retouch;
  int get patchColumns => (width + patchSize - 1) ~/ patchSize;
  PhotoLayer withRetouch(Map<int, Uint8List> patches) {
    if (identical(patches, retouch)) return this;
    return PhotoLayer._(original, width, height, encodedLength, masks,
      x, y, scale, angle, stretchX, stretchY, filtered, crop, warp, coverageOnly, patches);
  }

  final Uint8List original;
  static final _maskViews = Expando<Uint8List>();
  Uint8List get maskBytes =>
      _maskViews[original] ??= Uint8List.sublistView(original, encodedLength);
  final int width, height, encodedLength;
  final List<({int x, int y, int bytes})> masks;
  final double x, y, scale, angle, stretchX, stretchY;
  final bool filtered, coverageOnly;
  final List<double>? crop, warp;
  Map<String, dynamic> get metadata => {
    'width': width,
    'height': height,
    'imageBytes': encodedLength,
    'masks': [
      for (final m in masks) [m.x, m.y, m.bytes],
    ],
    ...(poseMetadata..removeWhere((_, value) => value == null)),
  };

  // Null fields clear a crop, warp or coverage-only pose inherited from the base frame.
  Map<String, dynamic> get poseMetadata => {
    'x': x,
    'y': y,
    'scale': scale,
    'angle': angle,
    'stretchX': stretchX,
    'stretchY': stretchY,
    'filtered': filtered,
    'crop': crop,
    'warp': warp,
    'coverageOnly': coverageOnly ? true : null,
  };

  factory PhotoLayer.fromMetadata(
    Map<String, dynamic> data,
    Uint8List original,
  ) {
    final w = data['width'],
        h = data['height'],
        length = data['imageBytes'],
        list = data['masks'];
    if (w is! int ||
        h is! int ||
        w <= 0 ||
        h <= 0 ||
        w * h > 64 * 1024 * 1024 ||
        length is! int ||
        length <= 0 ||
        list is! List)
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
    if (total != original.length)
      throw const FormatException('Invalid image attachment.');
    return PhotoLayer._fromPose(
      original,
      w,
      h,
      length,
      List.unmodifiable(masks),
      data,
    );
  }

  factory PhotoLayer._fromPose(
    Uint8List original,
    int w,
    int h,
    int length,
    List<({int x, int y, int bytes})> masks,
    Map<String, dynamic> data,
  ) {
    double number(String key) {
      final n = data[key];
      if (n is! num || !n.isFinite)
        throw const FormatException('Invalid image transform.');
      return n.toDouble();
    }

    final s = number('scale'), sx = number('stretchX'), sy = number('stretchY');
    final filter = data['filtered'];
    if (filter is! bool || s <= 0 || sx == 0 || sy == 0)
      throw const FormatException('Invalid image attachment.');
    List<double>? coordinates(String key, int length) {
      final dataPoints = data[key];
      if (dataPoints == null) return null;
      if (dataPoints is! List ||
          dataPoints.length != length ||
          dataPoints.any((n) => n is! num || !n.isFinite))
        throw FormatException('Invalid image $key.');
      return List<double>.unmodifiable(
        dataPoints.cast<num>().map((n) => n.toDouble()),
      );
    }

    return PhotoLayer._(
      original,
      w,
      h,
      length,
      masks,
      number('x'),
      number('y'),
      s,
      number('angle'),
      sx,
      sy,
      filter,
      coordinates('crop', 8),
      coordinates('warp', 578),
      data['coverageOnly'] == true,
    );
  }
  PhotoLayer withPoseMetadata(Map<String, dynamic> pose) => PhotoLayer._fromPose(
    original, width, height, encodedLength, masks, {...poseMetadata, ...pose},
  ).withRetouch(retouch);

  PhotoLayer positioned(double x, double y, double scale, double angle) {
    if (!x.isFinite ||
        !y.isFinite ||
        !scale.isFinite ||
        scale <= 0 ||
        !angle.isFinite) {
      throw const FormatException('Invalid image transform.');
    }
    return PhotoLayer._(
      original,
      width,
      height,
      encodedLength,
      masks,
      x,
      y,
      scale,
      angle,
      stretchX,
      stretchY,
      filtered,
      crop,
      warp,
      coverageOnly, retouch,
    );
  }

  static final _identityWarp = [
    for (final point in WarpMesh.identity().points) ...[point.dx, point.dy],
  ];

  PhotoLayer interpolateMotion(PhotoLayer next, double t) {
    if (t <= 0 || identical(this, next)) return this;
    if (t >= 1) return next;
    final nearest = t < .5 ? this : next;
    double stretch(double a, double b) =>
        lerpDouble(a.abs(), b.abs(), t)! * (t < .5 ? a.sign : b.sign);
    var mesh = warp;
    if (!identical(mesh, next.warp)) {
      final left = mesh ?? _identityWarp, right = next.warp ?? _identityWarp;
      mesh = [for (var i = 0; i < left.length; i++) lerpDouble(left[i], right[i], t)!];
    }
    return PhotoLayer._(
      nearest.original, nearest.width, nearest.height, nearest.encodedLength, nearest.masks,
      lerpDouble(x, next.x, t)!, lerpDouble(y, next.y, t)!,
      lerpDouble(scale, next.scale, t)!, lerpDouble(angle, next.angle, t)!,
      stretch(stretchX, next.stretchX), stretch(stretchY, next.stretchY),
      nearest.filtered, nearest.crop, mesh, nearest.coverageOnly, nearest.retouch,
    );
  }

  Offset imageCoordinates(Offset documentPoint) {
    final radians = angle * math.pi / 180;
    final dx = documentPoint.dx - x, dy = documentPoint.dy - y;
    final c = math.cos(radians), s = math.sin(radians);
    return Offset(
      (dx * c + dy * s) / (width * scale * stretchX) + .5,
      (dy * c - dx * s) / (height * scale * stretchY) + .5,
    );
  }

  Offset documentCoordinates(Offset uv) {
    final radians = angle * math.pi / 180;
    final dx = (uv.dx - .5) * width * scale * stretchX;
    final dy = (uv.dy - .5) * height * scale * stretchY;
    return Offset(
      x + dx * math.cos(radians) - dy * math.sin(radians),
      y + dx * math.sin(radians) + dy * math.cos(radians),
    );
  }

  PhotoLayer resetShape() {
    if (stretchX == 1 && stretchY == 1 && warp == null) return this;
    return PhotoLayer._(
      original,
      width,
      height,
      encodedLength,
      masks,
      x,
      y,
      scale,
      angle,
      1,
      1,
      filtered,
      crop,
      null,
      coverageOnly, retouch,
    );
  }

  PhotoLayer withMesh(WarpMesh mesh) => PhotoLayer._(
    original,
    width,
    height,
    encodedLength,
    masks,
    x,
    y,
    scale,
    angle,
    stretchX,
    stretchY,
    filtered,
    crop,
    [
      for (final point in mesh.points) ...[point.dx, point.dy],
    ],
    coverageOnly, retouch,
  );

  PhotoLayer stretchFrom(Offset anchor, Offset previous, Offset current) {
    final delta = imageCoordinates(current) - imageCoordinates(previous);
    double stretch(double value, double drag, double start) =>
        value.sign *
        (value.abs() * math.exp(drag * (start < .5 ? -2 : 2))).clamp(.02, 50.0);
    return withTransformOptions(
      stretchX: stretch(stretchX, delta.dx, anchor.dx),
      stretchY: stretch(stretchY, delta.dy, anchor.dy),
    );
  }

  /// Crop is applied after the mesh in image space, before affine placement.
  PhotoLayer croppedToCanvasRect(Rect bounds) {
    final points = <double>[];
    for (final point in [
      bounds.topLeft,
      bounds.topRight,
      bounds.bottomRight,
      bounds.bottomLeft,
    ]) {
      final uv = imageCoordinates(point);
      points.addAll([uv.dx, uv.dy]);
    }
    return PhotoLayer._fromPose(original, width, height, encodedLength, masks, {
      ...poseMetadata,
      'crop': points,
    }).withRetouch(retouch);
  }

  /// Normalized coordinates after warping, before positioning the image.
  PhotoLayer withCrop(Rect? rect) => PhotoLayer._(
    original, width, height, encodedLength, masks,
    x, y, scale, angle, stretchX, stretchY, filtered,
    rect == null ? null : List.unmodifiable([
      rect.left, rect.top, rect.right, rect.top,
      rect.right, rect.bottom, rect.left, rect.bottom,
    ]),
    warp, coverageOnly, retouch,
  );

  PhotoLayer withTransformOptions({
    bool flipX = false,
    bool flipY = false,
    double? stretchX,
    double? stretchY,
    bool? filtered,
  }) => PhotoLayer._(
    original,
    width,
    height,
    encodedLength,
    masks,
    x,
    y,
    scale,
    angle,
    (stretchX ?? this.stretchX) * (flipX ? -1 : 1),
    (stretchY ?? this.stretchY) * (flipY ? -1 : 1),
    filtered ?? this.filtered,
    crop,
    warp,
    coverageOnly, retouch,
  );

  bool rendersSamePose(PhotoLayer other) =>
      identical(this, other) ||
      (identical(original, other.original) && identical(masks, other.masks) && identical(retouch, other.retouch) &&
       width == other.width && height == other.height && encodedLength == other.encodedLength &&
       x == other.x && y == other.y && scale == other.scale && angle == other.angle &&
       stretchX == other.stretchX && stretchY == other.stretchY &&
       filtered == other.filtered && coverageOnly == other.coverageOnly &&
       listEquals(crop, other.crop) && listEquals(warp, other.warp));

  bool hasSameArtwork(PhotoLayer other) =>
      identical(original, other.original) &&
      identical(masks, other.masks) && identical(retouch, other.retouch) &&
      identical(warp, other.warp) &&
      width == other.width &&
      height == other.height &&
      encodedLength == other.encodedLength &&
      filtered == other.filtered;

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
          // Photo layers display the first image as the native bitmap reader does.
          // Original GIF bytes remain editable/exportable, and timeline clips play all frames.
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

  /// Records the warped and masked source in its own coordinate system.
  /// Motion previews can reuse this picture for every pose without decoding again.
  Future<Picture> recordArtwork({Image? warpSource}) async {
    if (warp == null) return _recordFlatArtwork(smooth: filtered);
    final source = warpSource ?? await prepareWarpSource();
    try {
      return _recordMesh(source);
    } finally {
      if (warpSource == null) source.dispose();
    }
  }

  /// Masks belong to the original pixels. Retain these pixels through a mesh
  /// gesture and apply the crop to the deformed result on each preview.
  Future<Image> prepareWarpSource() async {
    if (masks.isEmpty && retouch.isEmpty) {
      return _decode(
        Uint8List.sublistView(original, 0, encodedLength),
        width,
        height,
      );
    }
    final picture = await _recordFlatArtwork(smooth: false);
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  void _clipCrop(Canvas canvas) {
    final points = crop;
    if (points == null) return;
    final path = Path()..moveTo(points[0] * width, points[1] * height);
    for (var i = 2; i < points.length; i += 2) {
      path.lineTo(points[i] * width, points[i + 1] * height);
    }
    canvas.clipPath(path..close());
  }

  Future<Picture> _recordFlatArtwork({required bool smooth}) async {
    final source = await _decode(
      Uint8List.sublistView(original, 0, encodedLength),
      width,
      height,
    );
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..filterQuality = smooth
          ? FilterQuality.low
          : FilterQuality.none;
    try {
      canvas.drawImage(source, Offset.zero, paint);
      if (retouch.isNotEmpty) {
        final patchPaint = Paint()..blendMode = BlendMode.srcATop;
        for (final entry in retouch.entries) {
          final result = Completer<Image>();
          decodeImageFromPixels(entry.value, patchSize, patchSize,
              PixelFormat.rgba8888, result.complete);
          final patch = await result.future;
          canvas.drawImage(patch, Offset(
            (entry.key % patchColumns * patchSize).toDouble(),
            (entry.key ~/ patchColumns * patchSize).toDouble(),
          ), patchPaint);
          patch.dispose();
        }
      }
      paint.blendMode = BlendMode.dstOut;
      var pos = encodedLength;
      for (final mask in masks) {
        final image = await _decode(
          Uint8List.sublistView(original, pos, pos + mask.bytes),
          256,
          256,
        );
        try {
          canvas.drawImage(
            image,
            Offset(mask.x * 256.0, mask.y * 256.0),
            paint,
          );
        } finally {
          image.dispose();
        }
        pos += mask.bytes;
      }
      return recorder.endRecording();
    } finally {
      if (recorder.isRecording) recorder.endRecording().dispose();
      source.dispose();
    }
  }

  Picture _recordMesh(Image source) {
    final input = warp!;
    final mesh = Vertices(
      VertexMode.triangles,
      [
        for (var i = 0; i < input.length; i += 2)
          Offset(input[i] * width, input[i + 1] * height),
      ],
      textureCoordinates: [
        for (final uv in WarpMesh.identity().points)
          Offset(uv.dx * width, uv.dy * height),
      ],
      indices: WarpMesh.indices,
    );
    final shader = ImageShader(
      source,
      TileMode.clamp,
      TileMode.clamp,
      Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
      filterQuality: filtered ? FilterQuality.low : FilterQuality.none,
    );
    try {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawVertices(mesh, BlendMode.src, Paint()..shader = shader);
      return recorder.endRecording();
    } finally {
      shader.dispose();
      mesh.dispose();
    }
  }

  Rect get documentBounds {
    final rad = angle * math.pi / 180;
    final c = math.cos(rad), s = math.sin(rad);
    final mesh = warp ?? const [0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 1.0, 1.0];
    double left = double.infinity, top = double.infinity;
    double right = -double.infinity, bottom = -double.infinity;
    for (var i = 0; i < mesh.length; i += 2) {
      final dx = (mesh[i] - .5) * width * scale * stretchX;
      final dy = (mesh[i + 1] - .5) * height * scale * stretchY;
      final px = x + c * dx - s * dy, py = y + s * dx + c * dy;
      left = math.min(left, px);
      right = math.max(right, px);
      top = math.min(top, py);
      bottom = math.max(bottom, py);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  void drawArtwork(Canvas canvas, Picture artwork) {
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(angle * math.pi / 180);
    canvas.scale(scale * stretchX, scale * stretchY);
    canvas.translate(-width / 2, -height / 2);
    // Crop is pose state. Reuse the same picture as its edges move.
    _clipCrop(canvas);
    canvas.drawPicture(artwork);
    canvas.restore();
  }

  /// Without stroke history we can still bound the changed pixels for flat
  /// photos at native size or smaller. Every canvas pixel includes a source
  /// sample. A magnified, clipped or warped stroke may miss the source grid.
  Set<int>? retouchTileIndices(int canvasWidth, int canvasHeight, int tileSize) {
    final sx = scale * stretchX, sy = scale * stretchY;
    if (warp != null || crop != null || angle != 0 ||
        sx.abs() > 1 || sy.abs() > 1) return null;
    final result = <int>{};
    final columns = (canvasWidth + tileSize - 1) ~/ tileSize;
    final area = Rect.fromLTWH(0, 0, canvasWidth.toDouble(), canvasHeight.toDouble());
    for (final key in retouch.keys) {
      final u = key % patchColumns * patchSize - width / 2;
      final v = key ~/ patchColumns * patchSize - height / 2;
      final bounds = Rect.fromPoints(
        Offset(x + u * sx, y + v * sy),
        Offset(x + (u + patchSize) * sx, y + (v + patchSize) * sy),
      ).inflate(1).intersect(area);
      if (bounds.isEmpty) continue;
      for (var ty = bounds.top.floor() ~/ tileSize; ty * tileSize < bounds.bottom; ty++) {
        for (var tx = bounds.left.floor() ~/ tileSize; tx * tileSize < bounds.right; tx++) {
          result.add(ty * columns + tx);
        }
      }
    }
    return result;
  }

  /// Materialize only tiles intersecting this pose and the visible document area.
  Future<Map<int, Uint32List>> render(
    int canvasWidth,
    int canvasHeight,
    int tileSize, {
    Picture? artwork,
    Rect? clip,
    Set<int>? onlyTiles,
  }) async {
    final picture = artwork ?? await recordArtwork();
    try {
      final result = <int, Uint32List>{};
      final area = Rect.fromLTWH(
        0,
        0,
        canvasWidth.toDouble(),
        canvasHeight.toDouble(),
      );
      final bounds = documentBounds.inflate(1).intersect(clip == null ? area : area.intersect(clip));
      if (bounds.isEmpty) return result;
      final left = bounds.left.floor() ~/ tileSize,
          top = bounds.top.floor() ~/ tileSize;
      final right = bounds.right.ceil(), bottom = bounds.bottom.ceil();
      final cols = (canvasWidth + tileSize - 1) ~/ tileSize;
      for (var ty = top; ty * tileSize < bottom; ty++) {
        for (var tx = left; tx * tileSize < right; tx++) {
          if (onlyTiles != null && !onlyTiles.contains(ty * cols + tx)) continue;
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
          c.translate((-tx * tileSize).toDouble(), (-ty * tileSize).toDouble());
          drawArtwork(c, picture);
          final raster = rec.endRecording();
          try {
            final tile = await raster.toImage(tileSize, tileSize);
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
            raster.dispose();
          }
        }
      }
      return result;
    } finally {
      if (artwork == null) picture.dispose();
    }
  }
}

/// Frame poses usually share the same source and masks. Only differing mask PNG
/// data is stored per variant; the original photo is written once per layer.
class PhotoFrameSources {
  PhotoFrameSources(
    PhotoLayer sourcePhoto,
    Map<String, dynamic> metadata,
    Map<String, Uint8List> attachments,
  ) {
    final patches = metadata['photoRetouches'] as Map? ?? {};
    for (final entry in patches.entries) {
      final tiles = <int, Uint8List>{};
      final limit = sourcePhoto.patchColumns *
          ((sourcePhoto.height + PhotoLayer.patchSize - 1) ~/ PhotoLayer.patchSize);
      for (final tile in (entry.value as Map).entries) {
        final key = int.parse(tile.key as String);
        final data = attachments[tile.value] ?? base64Decode(tile.value as String);
        if (key < 0 || key >= limit ||
            data.length != PhotoLayer.patchSize * PhotoLayer.patchSize * 4) {
          throw const FormatException('Invalid photo retouch tile.');
        }
        tiles[key] = data;
      }
      _retouches[entry.key as String] = Map.unmodifiable(tiles);
    }
    base = sourcePhoto.withRetouch(_retouches['base'] ?? sourcePhoto.retouch);
    final sets = metadata['photoMaskSets'] as Map<String, dynamic>? ?? {};
    for (final entry in sets.entries) {
      final set = entry.value as Map<String, dynamic>;
      final data =
          attachments[entry.key] ??
          (set['inline'] is String
              ? base64Decode(set['inline'] as String)
              : null);
      if (data == null) throw const FormatException('Missing frame masks.');
      final source = Uint8List.sublistView(
        base.original,
        0,
        base.encodedLength,
      );
      final blob = data.isEmpty
          ? source
          : (BytesBuilder(copy: false)
                  ..add(source)
                  ..add(data))
                .takeBytes();
      _variants[entry.key] = PhotoLayer.fromMetadata({
        ...base.metadata,
        'masks': set['masks'],
      }, blob);
    }
    _poses = metadata['photoPoses'] as Map<String, dynamic>? ?? {};
  }

  late final PhotoLayer base;
  final _retouches = <String, Map<int, Uint8List>>{};
  final _variants = <String, PhotoLayer>{};
  late final Map<String, dynamic> _poses;

  PhotoLayer forFrame(String id) {
    final pose = _poses[id] as Map<String, dynamic>?;
    if (pose == null) return base;
    final ref = pose['maskRef'];
    final source = (ref == null ? base : _variants[ref])
        ?.withRetouch(_retouches[pose['retouchRef']] ?? const {});
    if (source == null) throw const FormatException('Unknown frame masks.');
    // Older imports can include attachment fields in a frame entry. Validate
    // those independently. Normal poses share their already-validated mask list.
    if (pose.containsKey('masks') ||
        pose.containsKey('imageBytes') ||
        pose.containsKey('width') ||
        pose.containsKey('height')) {
      return PhotoLayer.fromMetadata({
        ...source.metadata,
        ...pose,
      }, source.original).withRetouch(source.retouch);
    }
    return source.withPoseMetadata(pose);
  }
}

/// Positions are measured in original source pixels, independent of canvas transforms.
class PhotoMaskStroke {
  PhotoMaskStroke(this.points, this.diameter, this.restore, {this.coverage});
  final PhotoMaskCoverage? coverage;
  final List<Offset> points;
  final double diameter;
  final bool restore;
}

extension PhotoMaskEditing on PhotoLayer {
  Future<PhotoLayer> editedMask(List<PhotoMaskStroke> strokes) async {
    if (strokes.isEmpty) return this;
    final shape = <({int x, int y}), Uint8List>{};
    var cursor = encodedLength;
    for (final m in masks) {
      shape[(x: m.x, y: m.y)] = Uint8List.sublistView(
        original,
        cursor,
        cursor + m.bytes,
      );
      cursor += m.bytes;
    }
    final affected =
        <
          ({int x, int y}),
          List<({Offset a, Offset b, PhotoMaskStroke stroke})>
        >{};
    for (final s in strokes) {
      if (s.diameter <= 0 || !s.diameter.isFinite)
        throw const FormatException('Invalid mask size.');
      if (s.coverage case final mask?) {
        for (final key in mask.keys) {
          (affected[key] ??= []).add((
            a: Offset.zero,
            b: Offset.zero,
            stroke: s,
          ));
        }
        continue;
      }
      for (var p = 0; p < s.points.length; p++) {
        final a = s.points[p == 0 ? 0 : p - 1], b = s.points[p];
        final bounds = Rect.fromPoints(a, b)
            .inflate(s.diameter / 2 + 1)
            .intersect(
              Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
            );
        if (bounds.isEmpty) continue;
        for (
          var ty = bounds.top.floor() ~/ 256;
          ty <= (bounds.bottom.ceil() - 1) ~/ 256;
          ty++
        ) {
          for (
            var tx = bounds.left.floor() ~/ 256;
            tx <= (bounds.right.ceil() - 1) ~/ 256;
            tx++
          ) {
            (affected[(x: tx, y: ty)] ??= []).add((a: a, b: b, stroke: s));
          }
        }
      }
    }
    for (final e in affected.entries) {
      final prior = shape[e.key];
      final image = prior == null ? null : await _decode(prior, 256, 256);
      final r = PictureRecorder(),
          cOffset = Offset(e.key.x * 256.0, e.key.y * 256.0);
      final c = Canvas(r);
      if (image != null) c.drawImage(image, Offset.zero, Paint());
      for (final line in e.value) {
        if (line.stroke.coverage case final mask?) {
          mask.drawTile(
            c,
            e.key,
            Paint()
              ..blendMode = line.stroke.restore
                  ? BlendMode.dstOut
                  : BlendMode.srcOver,
          );
          continue;
        }
        final ink = Paint()
          ..color = const Color(0xff000000)
          ..strokeWidth = line.stroke.diameter
          ..strokeCap = StrokeCap.round
          ..blendMode = line.stroke.restore
              ? BlendMode.dstOut
              : BlendMode.srcOver;
        if (line.a == line.b) {
          c.drawCircle(line.a - cOffset, line.stroke.diameter / 2, ink);
        } else {
          c.drawLine(line.a - cOffset, line.b - cOffset, ink);
        }
      }
      final pic = r.endRecording();
      try {
        final tile = await pic.toImage(256, 256);
        try {
          final raw = await tile.toByteData();
          if (raw != null && Uint8List.sublistView(raw).any((b) => b != 0)) {
            final png = await tile.toByteData(format: ImageByteFormat.png);
            shape[e.key] = Uint8List.sublistView(png!);
          } else {
            shape.remove(e.key);
          }
        } finally {
          tile.dispose();
        }
      } finally {
        pic.dispose();
        image?.dispose();
      }
    }
    final bytes = BytesBuilder(copy: false)
      ..add(Uint8List.sublistView(original, 0, encodedLength));
    final sizes = <List<int>>[];
    for (final e in shape.entries) {
      sizes.add([e.key.x, e.key.y, e.value.length]);
      bytes.add(e.value);
    }
    return PhotoLayer.fromMetadata({
      ...metadata,
      'masks': sizes,
    }, bytes.takeBytes()).withRetouch(retouch);
  }
}
