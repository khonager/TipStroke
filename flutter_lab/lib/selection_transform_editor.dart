import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'selection_geometry.dart';
import 'sketch.dart';

Future<bool> editSelectionTransform(
  BuildContext context,
  Sketch doc,
  VoidCallback redraw,
) async {
  final bounds = doc.region?.bounds;
  if (bounds == null || !doc.canTransformSelection()) return false;
  try {
    final applied = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _TransformPage(doc: doc, bounds: bounds),
      ),
    );
    return applied == true && doc.commitSelectionPreview();
  } finally {
    doc.cancel();
    redraw();
  }
}

class _TransformPage extends StatefulWidget {
  const _TransformPage({required this.doc, required this.bounds});
  final Sketch doc;
  final Rect bounds;
  @override
  State<_TransformPage> createState() => _TransformPageState();
}

class _TransformPageState extends State<_TransformPage> {
  var mode = SelectionTransformMode.uniform;
  var mesh = WarpMesh.identity(), offset = Offset.zero;
  double sx = 1, sy = 1, degrees = 0, radius = .25;
  bool flipX = false, flipY = false, changed = false;
  late bool smooth =
      widget.doc.pixelTip == null &&
      (widget.doc.width > 128 || widget.doc.height > 128);
  int divisions = 4;
  ui.Image? image;
  Rect get source => widget.bounds;
  Rect? imageViewport;
  Rect get initialViewport =>
      source.inflate(math.max(16, math.max(source.width, source.height) * .5));
  late Rect viewport = initialViewport;
  var screen = Size.zero;
  double get scale =>
      math.min(screen.width / viewport.width, screen.height / viewport.height);
  Offset get origin => screen.center(Offset.zero) - viewport.center * scale;
  Offset toDoc(Offset p) => (p - origin) / scale;
  Offset uv(Offset p) => Offset(
    (p.dx - source.left) / source.width,
    (p.dy - source.top) / source.height,
  );
  PixelTransform get transform => PixelTransform(
    center: source.center,
    sourceBounds: source,
    mesh: mesh,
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
  List<Offset> get handles => [
    for (var j = 0; j <= grid; j++)
      for (var i = 0; i <= grid; i++) transform.forward(vertex(i, j)),
  ];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  bool refreshing = false, needsImage = false;
  Future<void> _refresh() async {
    if (refreshing) {
      needsImage = true;
      return;
    }
    refreshing = true;
    try {
      do {
        needsImage = false;
        final renderedViewport = viewport;
        final factor = math.min(
          1.0,
          360 / math.max(viewport.width, viewport.height),
        );
        final w = math.max(1, (viewport.width * factor).round()),
            h = math.max(1, (viewport.height * factor).round());
        final pixels = Uint8List(w * h * 4);
        for (int y = 0; y < h; y++) {
          final iy = (viewport.top + (y + .5) * viewport.height / h).floor();
          for (int x = 0; x < w; x++) {
            final ix = (viewport.left + (x + .5) * viewport.width / w).floor(),
                k = (y * w + x) * 4;
            if (ix < 0 ||
                iy < 0 ||
                ix >= widget.doc.width ||
                iy >= widget.doc.height)
              continue;
            final c = widget.doc.compositePixel(ix, iy), alpha = c >>> 24;
            pixels[k] = (((c >> 16) & 255) * alpha / 255).round();
            pixels[k + 1] = (((c >> 8) & 255) * alpha / 255).round();
            pixels[k + 2] = ((c & 255) * alpha / 255).round();
            pixels[k + 3] = alpha;
          }
        }
        final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
        final descriptor = ui.ImageDescriptor.raw(
          buffer,
          width: w,
          height: h,
          pixelFormat: ui.PixelFormat.rgba8888,
        );
        try {
          final codec = await descriptor.instantiateCodec();
          try {
            final next = (await codec.getNextFrame()).image;
            if (!mounted) {
              next.dispose();
              return;
            }
            setState(() {
              image?.dispose();
              image = next;
              imageViewport = renderedViewport;
            });
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
          buffer.dispose();
        }
      } while (mounted && needsImage);
    } finally {
      refreshing = false;
    }
  }

  bool pending = false;
  void preview() {
    if (!pending) return;
    pending = false;
    widget.doc.previewSelection(transform);
    _refresh();
  }

  void edit(VoidCallback fn) {
    setState(() {
      fn();
      changed = true;
    });
    if (pending) return;
    pending = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      if (mounted) preview();
    });
  }

  Future<void> exactSize() async {
    final oldX = sx, oldY = sy, oldAngle = degrees, wasChanged = changed;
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
    if (!mounted || keep == true) return;
    edit(() {
      sx = oldX;
      sy = oldY;
      degrees = oldAngle;
    });
    changed = wasChanged;
  }

  void fitToCanvas() {
    final bounds = transform.footprint(source);
    if (bounds.isEmpty) return;
    final canvas = Rect.fromLTWH(
      0,
      0,
      widget.doc.width.toDouble(),
      widget.doc.height.toDouble(),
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
    viewport = canvas;
  }

  Offset? start, startOffset, last;
  Offset? fixedDest;
  int col = 0, row = 0;
  bool handle = false;
  double startX = 1, startY = 1;
  WarpMesh? beginMesh;
  PixelTransform? initialTransform;
  void down(ScaleStartDetails d) {
    if (d.pointerCount != 1) return;
    start = last = toDoc(d.localFocalPoint);
    startOffset = offset;
    startX = sx;
    startY = sy;
    beginMesh = mesh;
    initialTransform = transform;
    handle = false;
    final points = handles;
    var limit = 28.0 / scale;
    for (int k = 0; k < points.length; k++) {
      final distance = (points[k] - start!).distance;
      if (distance <= limit) {
        limit = distance;
        handle = true;
        col = k % (grid + 1);
        row = k ~/ (grid + 1);
      }
    }
    fixedDest = initialTransform!.forward(vertex(grid - col, grid - row));
  }

  void move(ScaleUpdateDetails d) {
    if (start == null) return;
    if (d.pointerCount != 1) {
      edit(() {
        offset = startOffset!;
        sx = startX;
        sy = startY;
        mesh = beginMesh!;
      });
      start = null;
      return;
    }
    final point = toDoc(d.localFocalPoint), initial = initialTransform!;
    final from = uv(initial.inverseAffine(start!)),
        at = uv(initial.inverseAffine(point));
    final delta = at - from;
    if (local) {
      final previous = uv(transform.inverseAffine(last!)), step = at - previous;
      if (step.distanceSquared > 0)
        edit(() {
          mesh = mesh.deform(
            mode,
            previous,
            step,
            radius,
            source.width / source.height,
          );
        });
    } else if (mode == SelectionTransformMode.distort ||
        mode == SelectionTransformMode.warp) {
      if (handle)
        edit(() {
          mesh = mode == SelectionTransformMode.distort
              ? beginMesh!.distortCorner(col, row, delta)
              : beginMesh!.moveControl(col, row, grid, delta);
        });
    } else if (!handle) {
      edit(() {
        offset = startOffset! + point - start!;
      });
    } else {
      final opposite = uv(vertex(grid - col, grid - row));
      double ratio(double a, double b) =>
          b.abs() < .001 ? 1 : (a / b).clamp(.05, 32);
      edit(() {
        final rx = ratio(at.dx - opposite.dx, from.dx - opposite.dx),
            ry = ratio(at.dy - opposite.dy, from.dy - opposite.dy);
        final uniform = ratio(
          (at - opposite).distance,
          (from - opposite).distance,
        );
        sx = (startX * (mode == SelectionTransformMode.uniform ? uniform : rx))
            .clamp(.05, 32);
        sy = (startY * (mode == SelectionTransformMode.uniform ? uniform : ry))
            .clamp(.05, 32);
        offset = startOffset!;
        offset +=
            fixedDest! - transform.forward(vertex(grid - col, grid - row));
      });
    }
    last = point;
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Transform selection'),
      leading: CloseButton(onPressed: () => Navigator.pop(context, false)),
      actions: [
        TextButton(
          onPressed: changed
              ? () {
                  preview();
                  Navigator.pop(context, true);
                }
              : null,
          child: const Text('Apply'),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, c) {
                screen = c.biggest;
                final pts = handles.map((p) => origin + p * scale).toList();
                return GestureDetector(
                  key: const ValueKey('selection-transform-surface'),
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: down,
                  onScaleUpdate: move,
                  onScaleEnd: (_) {
                    start = null;
                    preview();
                  },
                  child: CustomPaint(
                    size: screen,
                    painter: _GridPreview(
                      image,
                      origin + (imageViewport ?? viewport).topLeft * scale,
                      (imageViewport ?? viewport).size * scale,
                      pts,
                      grid,
                      local,
                      smooth,
                    ),
                  ),
                );
              },
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<SelectionTransformMode>(
                value: mode,
                items: [
                  for (final v in SelectionTransformMode.values)
                    DropdownMenuItem(
                      value: v,
                      child: Text(
                        v.name[0].toUpperCase() + v.name.substring(1),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() {
                  mode = v!;
                }),
              ),
              if (mode == SelectionTransformMode.warp)
                DropdownButton<int>(
                  value: divisions,
                  items: [
                    for (final n in [2, 4, 8])
                      DropdownMenuItem(value: n, child: Text('$n × $n')),
                  ],
                  onChanged: (v) => setState(() {
                    divisions = v!;
                  }),
                ),
              if (local)
                SizedBox(
                  width: 164,
                  child: Slider(
                    value: radius,
                    min: .08,
                    max: 1,
                    label: 'Area ${(radius * 100).round()}%',
                    onChanged: (v) => setState(() => radius = v),
                  ),
                ),
              DropdownButton<bool>(
                value: smooth,
                items: const [
                  DropdownMenuItem(value: false, child: Text('Nearest pixel')),
                  DropdownMenuItem(value: true, child: Text('Bilinear')),
                ],
                onChanged: (v) => edit(() => smooth = v!),
              ),
              IconButton(
                tooltip: 'Exact size and rotation',
                onPressed: exactSize,
                icon: const Icon(Icons.straighten),
              ),
              for (final (icon, label, action)
                  in <(IconData, String, VoidCallback)>[
                    (
                      Icons.fit_screen_outlined,
                      'Fit selection to canvas',
                      fitToCanvas,
                    ),
                    (Icons.flip, 'Flip horizontally', () => flipX = !flipX),
                    (
                      Icons.flip_camera_android,
                      'Flip vertically',
                      () => flipY = !flipY,
                    ),
                    (Icons.rotate_left, 'Rotate left 45°', () => degrees -= 45),
                    (
                      Icons.rotate_right,
                      'Rotate right 45°',
                      () => degrees += 45,
                    ),
                    (
                      Icons.restore,
                      'Reset transform',
                      () {
                        viewport = initialViewport;
                        sx = sy = 1;
                        degrees = 0;
                        offset = Offset.zero;
                        mesh = WarpMesh.identity();
                        flipY = flipX = false;
                      },
                    ),
                  ])
                IconButton(
                  tooltip: label,
                  icon: Icon(icon),
                  onPressed: () => edit(action),
                ),
            ],
          ),
        ],
      ),
    ),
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
          Slider(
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

class _GridPreview extends CustomPainter {
  _GridPreview(
    this.image,
    this.origin,
    this.size,
    this.handles,
    this.grid,
    this.local,
    this.smooth,
  );
  final ui.Image? image;
  final Offset origin;
  final Size size;
  final List<Offset> handles;
  final int grid;
  final bool local, smooth;
  @override
  void paint(Canvas canvas, Size area) {
    canvas.drawColor(const Color(0xff363b3d), BlendMode.src);
    final frame = image;
    if (frame != null)
      canvas.drawImageRect(
        frame,
        Rect.fromLTWH(0, 0, frame.width.toDouble(), frame.height.toDouble()),
        origin & size,
        Paint()
          ..filterQuality = smooth ? FilterQuality.low : FilterQuality.none,
      );
    final line = Paint()
      ..color = const Color(0xcc37b9f4)
      ..strokeWidth = 1.5;
    for (var r = 0; r <= grid; r++)
      for (var c = 0; c <= grid; c++) {
        final i = r * (grid + 1) + c;
        if (c < grid) canvas.drawLine(handles[i], handles[i + 1], line);
        if (r < grid) canvas.drawLine(handles[i], handles[i + grid + 1], line);
      }
    if (!local)
      for (final p in handles) {
        canvas.drawCircle(p, 6, Paint()..color = Colors.white);
        canvas.drawCircle(p, 4, line);
      }
  }

  @override
  bool shouldRepaint(_GridPreview old) => true;
}
