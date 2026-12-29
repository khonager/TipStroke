import 'app_accents.dart' show AppAccents;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'tip_icon.dart';

import 'selection_geometry.dart';
import 'sketch.dart';
import 'vector_source.dart';
import 'vector_objects.dart';

/// The editor retains its camera and tiles. Only the transform changes while
/// dragging. A bounded pair of textures replaces the original patch for display.
class SelectionTransform extends ChangeNotifier {
  SelectionTransform(
    this.doc, {
    this.floating = false,
    this.hiddenParts,
    this.pathIndices,
    PixelSelection? source,
  })
    : original = doc.region!,
      region = source ?? doc.transformRegion()!,
      paths = doc.vectorSource(doc.activeLayer),
      frame = doc.selectedFrame,
      layer = doc.layerId(doc.activeLayer) {
    _capture();
  }
  final Sketch doc;
  // Paths share the camera, handles, precision controls and transforms.
  // Non-affine pixel distortion cannot be expressed by the SVG subset.
  final VectorSource? paths;
  final Set<int>? pathIndices;
  late final _movingPaths = pathIndices == null ? paths : copyPaths(paths!, pathIndices!);
  late final _fixedPaths = pathIndices == null ? null : removePaths(paths!, pathIndices!);
  final bool floating;
  final Set<String>? hiddenParts;
  late final bool _wholePhotos = floating && doc.floatingPhotos;
  late final Rect _patch = _wholePhotos
      ? Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble())
      : source;

  void moveSelection(PixelTransform pose) {
    if (!current || !pose.valid) return;
    doc.previewFloatingPose(pose);
    offset = pose.offset;
    sx = sy = pose.scale;
    degrees = pose.degrees;
    notifyListeners();
  }

  final PixelSelection original, region;
  final String layer;
  final int frame;
  Rect get source => region.bounds;
  bool get current =>
      (!floating || doc.hasFloatingMove) &&
      identical(doc.region, original) &&
      doc.selectedFrame == frame &&
      doc.layerId(doc.activeLayer) == layer;
  var mode = SelectionTransformMode.uniform;
  var mesh = WarpMesh.identity(), offset = Offset.zero;
  double sx = 1, sy = 1, degrees = 0, radius = .25;
  bool flipX = false, flipY = false;
  late bool smooth =
      doc.pixelTip == null && doc.libraryBrush?.pixelMode == null &&
      (doc.width > 128 || doc.height > 128);
  int divisions = 4;
  bool get changed =>
      offset != Offset.zero ||
      sx != 1 ||
      sy != 1 ||
      degrees % 360 != 0 ||
      flipX ||
      flipY ||
      !identical(mesh, WarpMesh.identity());
  bool _disposed = false;
  ui.Image? _ink, _base;
  bool get previewReady => !_disposed && _ink != null && _base != null;
  final controls = ValueNotifier<int>(0);

  Future<void> _capture() async {
    final ratio = math.min(1.0, 768 / math.max(_patch.width, _patch.height));
    final w = math.max(1, (_patch.width * ratio).ceil());
    final h = math.max(1, (_patch.height * ratio).ceil());
    final ink = Uint8List(w * h * 4), base = Uint8List(w * h * 4);
    void write(Uint8List bytes, int k, int c) {
      final a = c >>> 24;
      bytes[k] = (((c >> 16) & 255) * a + 127) ~/ 255;
      bytes[k + 1] = (((c >> 8) & 255) * a + 127) ~/ 255;
      bytes[k + 2] = ((c & 255) * a + 127) ~/ 255;
      bytes[k + 3] = a;
    }

    final timer = Stopwatch()..start();
    for (var y = 0; y < h; y++) {
      if (timer.elapsedMicroseconds > 4000) {
        await Future<void>.delayed(Duration.zero);
        if (_disposed || !current) return;
        timer.reset();
      }
      final iy = (_patch.top + (y + .5) * _patch.height / h).floor();
      for (var x = 0; x < w; x++) {
        final ix = (_patch.left + (x + .5) * _patch.width / w).floor();
        final outside = !region.contains(ix, iy);
        if (outside && !_wholePhotos) continue;
        final k = (y * w + x) * 4;
        write(
          ink,
          k,
          doc.compositePixel(
            ix,
            iy,
            includeBackground: false,
            selectedLayers: true,
            photosOnlySelection: outside,
          ),
        );
        write(
          base,
          k,
          doc.compositePixel(
            ix,
            iy,
            selectedLayers: false,
            photosOnlySelection: outside,
          ),
        );
      }
    }
    Future<ui.Image> decode(Uint8List bytes) async {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: w,
        height: h,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      try {
        final codec = await descriptor.instantiateCodec();
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
        buffer.dispose();
      }
    }

    final images = await Future.wait([decode(ink), decode(base)]);
    if (_disposed) {
      for (final image in images) {
        image.dispose();
      }
      return;
    }
    _ink = images.first;
    _base = images.last;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ink?.dispose();
    _base?.dispose();
    controls.dispose();
    super.dispose();
  }

  bool apply({bool keepSelection = true}) {
    if (!current || !changed || !doc.canTransformSelection()) return false;
    try {
      doc.previewSelection(
        transform,
        source: region,
        hiddenParts: hiddenParts ?? const {},
      );
      return doc.commitSelectionPreview(keepSelection: keepSelection);
    } finally {
      doc.cancel();
    }
  }

  Offset uv(Offset p) => Offset(
    (p.dx - source.left) / source.width,
    (p.dy - source.top) / source.height,
  );
  PixelTransform get transform => PixelTransform(
    center: source.center,
    sourceBounds: source,
    mesh: identical(mesh, WarpMesh.identity()) ? null : mesh,
    offset: offset,
    scaleX: sx,
    scaleY: sy,
    degrees: degrees,
    flipX: flipX,
    flipY: flipY,
    bilinear: smooth,
  );
  bool get local => [
    SelectionTransformMode.push,
    SelectionTransformMode.bulge,
    SelectionTransformMode.pinch,
  ].contains(mode);
  int get grid => mode == SelectionTransformMode.warp ? divisions : 1;
  Offset vertex(int col, int row) => Offset(
    source.left + source.width * col / grid,
    source.top + source.height * row / grid,
  );
  List<Offset> get handles {
    final pose = transform;
    return [
      for (var j = 0; j <= grid; j++)
        for (var i = 0; i <= grid; i++) pose.forward(vertex(i, j)),
    ];
  }

  void edit(VoidCallback fn) {
    if (_disposed) return;
    final wasChanged = changed;
    fn();
    if (changed != wasChanged) controls.value++;
    notifyListeners();
  }

  void reset() => edit(() {
    sx = sy = 1;
    degrees = 0;
    offset = Offset.zero;
    mesh = WarpMesh.identity();
    flipY = flipX = false;
  });
  Future<void> exactSize(BuildContext context) async {
    final oldX = sx, oldY = sy, oldAngle = degrees;
    final keep = await showDialog<bool>(
      context: context,
      builder: (_) => _ExactTransform(
        scaleX: sx,
        scaleY: sy,
        angle: degrees,
        linked: mode == SelectionTransformMode.uniform,
        onPreview: (x, y, angle) => edit(() {
          sx = x;
          sy = y;
          degrees = angle;
        }),
      ),
    );
    if (_disposed || keep == true) return;
    edit(() {
      sx = oldX;
      sy = oldY;
      degrees = oldAngle;
    });
  }

  void fitToCanvas() {
    final bounds = transform.footprint(source);
    if (bounds.isEmpty) return;
    final canvas = Rect.fromLTWH(
      0,
      0,
      doc.width.toDouble(),
      doc.height.toDouble(),
    );
    final factor = math.min(
      math.min(canvas.width / bounds.width, canvas.height / bounds.height),
      8 / math.max(sx, sy),
    );
    offset =
        canvas.center -
        source.center +
        (source.center + offset - bounds.center) * factor;
    sx *= factor;
    sy *= factor;
  }

  final _points = <int, Offset>{};
  PixelTransform? _start;
  int? _handle;
  bool _rotate = false;
  Offset get rotationHandle {
    final edge = (handles.first + handles[grid]) / 2;
    final axis = edge - transform.forward(source.center);
    return edge +
        (axis.distance == 0 ? const Offset(0, -1) : axis / axis.distance) *
            (30 / _scale);
  }

  double _scale = 1;
  void down(int id, Offset point, double scale) {
    if (_points.length >= 2) return;
    _scale = scale;
    _points[id] = point;
    if (_points.length != 1) return;
    _start = transform;
    _rotate = !local && (point - rotationHandle).distance * scale < 14;
    _handle = null;
    if (local || _rotate) return;
    final pts = handles;
    var limit = math.min(
      22 / scale,
      source.shortestSide * math.min(sx, sy) * .38,
    );
    for (var i = 0; i < pts.length; i++) {
      final d = (pts[i] - point).distance;
      if (d < limit) {
        limit = d;
        _handle = i;
      }
    }
  }

  void move(int id, Offset point) {
    final previous = _points[id];
    if (previous == null || previous == point) return;
    _points[id] = point;
    if (_points.length == 2 || _rotate) {
      final center = source.center + offset;
      final pivot = _rotate && _points.length == 1
          ? center
          : _points.entries.firstWhere((e) => e.key != id).value;
      final a = previous - pivot, b = point - pivot;
      if (a.distance * _scale < 3 || b.distance * _scale < 3) return;
      final angle = b.direction - a.direction;
      final ratio = _points.length == 1
          ? 1.0
          : (b.distance / a.distance).clamp(
              .01 / math.min(sx, sy),
              8 / math.max(sx, sy),
            );
      edit(() {
        degrees += angle * 180 / math.pi;
        sx *= ratio;
        sy *= ratio;
        final vector = center - pivot;
        offset =
            pivot +
            Offset.fromDirection(
              vector.direction + angle,
              vector.distance * ratio,
            ) -
            source.center;
      });
      return;
    }
    final pose = transform;
    final from = uv(pose.inverseAffine(previous));
    final step = uv(pose.inverseAffine(point)) - from;
    final handle = _handle;
    if (local) {
      edit(
        () => mesh = mesh.deform(
          mode,
          from,
          step,
          radius,
          source.width * sx / (source.height * sy),
        ),
      );
    } else if (handle == null) {
      edit(() => offset += point - previous);
    } else {
      final col = handle % (grid + 1), row = handle ~/ (grid + 1);
      if (mode == SelectionTransformMode.distort ||
          mode == SelectionTransformMode.warp) {
        edit(
          () => mesh = mode == SelectionTransformMode.distort
              ? mesh.distortCorner(col, row, step)
              : mesh.moveControl(col, row, grid, step),
        );
      } else {
        final fixed = vertex(1 - col, 1 - row);
        final anchor = pose.forward(fixed);
        final dx = step.dx * (col == 0 ? -1 : 1);
        final dy = step.dy * (row == 0 ? -1 : 1);
        final uniform = dx.abs() > dy.abs() ? dx : dy;
        edit(() {
          sx =
              (sx *
                      (1 +
                          (mode == SelectionTransformMode.uniform
                              ? uniform
                              : dx)))
                  .clamp(.01, 8);
          sy =
              (sy *
                      (1 +
                          (mode == SelectionTransformMode.uniform
                              ? uniform
                              : dy)))
                  .clamp(.01, 8);
          offset += anchor - transform.forward(fixed);
        });
      }
    }
  }

  void end(int id, {bool cancel = false}) {
    if (_points.remove(id) == null) return;
    _rotate = false;
    _handle = null;
    if (cancel && _start != null) {
      final old = _start!;
      _points.clear();
      edit(() {
        offset = old.offset;
        sx = old.scaleX;
        sy = old.scaleY;
        mesh = old.mesh ?? WarpMesh.identity();
        degrees = old.degrees;
      });
    }
    if (_points.isEmpty) _start = null;
  }

  void _applyPose(Canvas canvas) {
    canvas.translate(
      source.center.dx + offset.dx,
      source.center.dy + offset.dy,
    );
    canvas.rotate(degrees * math.pi / 180);
    canvas.scale(flipX ? -sx : sx, flipY ? -sy : sy);
    canvas.translate(-source.center.dx, -source.center.dy);
  }

  void paint(Canvas canvas, double scale) {
    if (_disposed || !current) return;
    _scale = scale;
    _paintContent(canvas);
  }

  // A floating placement has already left the selection when its projection
  // is installed. Retain the last artwork (never its handles) just for tiles
  // still decoding on asynchronous backends. This allocates no page bitmap.
  ui.Picture? pathPreview() {
    if (paths == null || !changed || !previewReady) return null;
    final recorder = ui.PictureRecorder();
    _paintContent(Canvas(recorder));
    return recorder.endRecording();
  }

  void _paintContent(Canvas canvas) {
    final ink = _ink, base = _base;
    if (changed && ink != null && base != null) {
      final w = ink.width.toDouble(), h = ink.height.toDouble();
      canvas.save();
      if (!_wholePhotos) canvas.clipPath(region.path, doAntiAlias: false);
      canvas.drawImageRect(
        base,
        Rect.fromLTWH(0, 0, w, h),
        _patch,
        Paint()..blendMode = BlendMode.src,
      );
      canvas.restore();
      final pose = transform;
      final quality = smooth ? FilterQuality.low : FilterQuality.none;
      if (paths != null && (pathIndices != null || (doc.layerClip(doc.activeLayer) == null &&
          doc.layerBlendMode(doc.activeLayer) == LayerBlendMode.normal))) {
        canvas.save();
        final opacity = doc.layerOpacity(doc.activeLayer) * doc.groupOpacity(doc.activeLayer);
        if (opacity < 1) canvas.saveLayer(null, Paint()..color = Colors.white.withValues(alpha: opacity));
        if (_fixedPaths case final fixed?) {
          canvas.save();
          canvas.clipRect(source);
          fixed.paint(canvas);
          canvas.restore();
        }
        _applyPose(canvas);
        _movingPaths!.paint(canvas);
        if (opacity < 1) canvas.restore();
        canvas.restore();
      } else if (pose.mesh == null) {
        canvas.save();
        _applyPose(canvas);
        canvas.drawImageRect(
          ink,
          Rect.fromLTWH(0, 0, w, h),
          _patch,
          Paint()..filterQuality = quality,
        );
        canvas.restore();
      } else {
        final vertices = ui.Vertices(
          ui.VertexMode.triangles,
          [
            for (final p in WarpMesh.identity().points)
              pose.forward(
                source.topLeft +
                    Offset(p.dx * source.width, p.dy * source.height),
              ),
          ],
          textureCoordinates: [
            for (final p in WarpMesh.identity().points)
              Offset(p.dx * w, p.dy * h),
          ],
          indices: WarpMesh.indices,
        );
        final shader = ui.ImageShader(
          ink,
          TileMode.clamp,
          TileMode.clamp,
          Matrix4.identity().storage,
          filterQuality: quality,
        );
        canvas.drawVertices(vertices, BlendMode.src, Paint()..shader = shader);
        shader.dispose();
        vertices.dispose();
      }
    }
  }

  void paintHandles(Canvas canvas, double scale) {
    if (_disposed || !current) return;
    if (floating) {
      canvas.save();
      _applyPose(canvas);
      canvas.drawPath(
        region.path,
        Paint()
          ..color = AppAccents.selectionEdge
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / (scale * sx),
      );
      canvas.restore();
      return;
    }
    final pts = handles;
    final line = Paint()
      ..color = AppAccents.transformHandle
      ..strokeWidth = 1.5 / scale;
    final rim = Paint()..color = Colors.white;
    void dot(Offset p) {
      canvas.drawCircle(p, 6 / scale, rim);
      canvas.drawCircle(p, 4 / scale, line);
    }

    for (var row = 0; row <= grid; row++) {
      for (var col = 0; col <= grid; col++) {
        final i = row * (grid + 1) + col;
        if (col < grid) canvas.drawLine(pts[i], pts[i + 1], line);
        if (row < grid) canvas.drawLine(pts[i], pts[i + grid + 1], line);
      }
    }
    if (!local) {
      final knob = rotationHandle;
      canvas.drawLine((pts.first + pts[grid]) / 2, knob, line);
      dot(knob);
      for (final p in pts) {
        dot(p);
      }
    }
  }
}

/// Dragging invalidates this boundary only. The tile painter stays cached.
class SelectionTransformPainter extends CustomPainter {
  SelectionTransformPainter(this.tool, this.origin, this.rotation, this.scale)
    : super(repaint: tool);
  final SelectionTransform tool;
  final Offset origin;
  final double rotation, scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(rotation);
    canvas.scale(scale);
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(
        0,
        0,
        tool.doc.width.toDouble(),
        tool.doc.height.toDouble(),
      ),
    );
    tool.paint(canvas, scale);
    canvas.restore();
    tool.paintHandles(canvas, scale);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SelectionTransformPainter old) =>
      old.tool != tool ||
      old.origin != origin ||
      old.rotation != rotation ||
      old.scale != scale;
}

class TransformControls extends StatelessWidget {
  const TransformControls({
    super.key,
    required this.tool,
    required this.cancel,
    required this.apply,
  });
  final SelectionTransform tool;
  final VoidCallback cancel, apply;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tool.controls,
    builder: (context, _) {
      final actions = <(String, IconData, VoidCallback)>[
        ('Flip horizontally', Icons.flip, () => tool.flipX = !tool.flipX),
        (
          'Flip vertically',
          Icons.flip_camera_android,
          () => tool.flipY = !tool.flipY,
        ),
        ('Rotate left 45°', Icons.rotate_left, () => tool.degrees -= 45),
        ('Rotate right 45°', Icons.rotate_right, () => tool.degrees += 45),
        (
          'Fit selection to canvas',
          Icons.fit_screen_outlined,
          tool.fitToCanvas,
        ),
        ('Reset transform', Icons.restore, tool.reset),
        if (tool.paths == null) (
          tool.smooth ? 'Use nearest neighbor' : 'Use bilinear filtering',
          tool.smooth ? Icons.grid_on : Icons.blur_on,
          () => tool.smooth = !tool.smooth,
        ),
      ];
      void update(VoidCallback change) {
        tool.edit(change);
        tool.controls.value++;
      }

      String label(SelectionTransformMode mode) =>
          mode.name[0].toUpperCase() + mode.name.substring(1);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Cancel transform',
                onPressed: cancel,
                icon: const TipIcon(Icons.close),
              ),
              if (tool.paths == null) PopupMenuButton<SelectionTransformMode>(
                tooltip: 'Transform tool',
                initialValue: tool.mode,
                onSelected: (mode) => update(() => tool.mode = mode),
                itemBuilder: (_) => [
                  for (final mode in SelectionTransformMode.values)
                    CheckedPopupMenuItem(
                      value: mode,
                      checked: tool.mode == mode,
                      child: Text(label(mode)),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 84),
                        child: Text(
                          label(tool.mode),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const TipIcon(Icons.expand_more, size: 16),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Exact size and rotation',
                onPressed: () => tool.exactSize(context),
                icon: const TipIcon(Icons.straighten),
              ),
              PopupMenuButton<int>(
                tooltip: 'Transform options',
                onSelected: (i) => update(actions[i].$3),
                itemBuilder: (_) => [
                  for (final (i, action) in actions.indexed)
                    PopupMenuItem(
                      value: i,
                      child: Row(
                        children: [
                          TipIcon(action.$2, size: 20),
                          const SizedBox(width: 12),
                          Flexible(child: Text(action.$1)),
                        ],
                      ),
                    ),
                ],
              ),
              IconButton(
                tooltip: 'Apply transform',
                onPressed: tool.changed ? apply : null,
                icon: const TipIcon(Icons.check),
              ),
            ],
          ),
          if (tool.mode == SelectionTransformMode.warp)
            DropdownButton<int>(
              value: tool.divisions,
              items: [
                for (final n in [2, 4, 8])
                  DropdownMenuItem(value: n, child: Text('$n × $n')),
              ],
              onChanged: (v) => update(() => tool.divisions = v!),
            ),
          if (tool.local)
            FineSlider(
              value: tool.radius,
              min: .08,
              max: 1,
              label: 'Area ${(tool.radius * 100).round()}%',
              onChanged: (v) => update(() => tool.radius = v),
            ),
        ],
      );
    },
  );
}

class _ExactTransform extends StatefulWidget {
  const _ExactTransform({
    required this.scaleX,
    required this.scaleY,
    required this.angle,
    required this.linked,
    required this.onPreview,
  });
  final double scaleX, scaleY, angle;
  final bool linked;
  final void Function(double, double, double) onPreview;

  @override
  State<_ExactTransform> createState() => _ExactTransformState();
}

class _ExactTransformState extends State<_ExactTransform> {
  late final width = TextEditingController(
    text: (widget.scaleX * 100).toString(),
  );
  late final height = TextEditingController(
    text: (widget.scaleY * 100).toString(),
  );
  late double angle = (widget.angle + 180) % 360 - 180;
  double? percent(TextEditingController field) {
    final value = double.tryParse(field.text);
    return value != null && value >= 1 && value <= 800 ? value : null;
  }

  void preview() {
    setState(() {});
    final x = percent(width), y = percent(height);
    if (x != null && y != null) widget.onPreview(x / 100, y / 100, angle);
  }

  @override
  void dispose() {
    width.dispose();
    height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = percent(width) != null && percent(height) != null;
    return AlertDialog(
      title: const Text('Exact size and rotation'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (final (field, other, label) in [
                (width, height, 'Width %'),
                (height, width, 'Height %'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: TextField(
                      controller: field,
                      decoration: InputDecoration(labelText: label),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (text) {
                        if (widget.linked) other.text = text;
                        preview();
                      },
                    ),
                  ),
                ),
            ],
          ),
          Text(
            valid
                ? (widget.linked ? '1–800% · linked in Uniform mode' : '1–800%')
                : 'Enter a size from 1% to 800%.',
          ),
          Text('Rotation ${angle.round()}°'),
          FineSlider(
            value: angle,
            min: -180,
            max: 180,
            onChanged: (v) {
              angle = v;
              preview();
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, true) : null,
          child: const Text('Done'),
        ),
      ],
    );
  }
}
