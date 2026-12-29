import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

/// All coordinates refer to Flutter's oriented first frame, as in PhotoLayer.
typedef Crop = math.Rectangle<int>;

class ImportPhoto {
  ImportPhoto._(this.bytes, this.bounds);
  final Uint8List bytes;
  final Crop bounds;

  static Future<ImportPhoto> open(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return ImportPhoto._(
          bytes,
          Crop(0, 0, descriptor.width, descriptor.height),
        );
      } finally {
        descriptor.dispose();
      }
    } on Exception {
      throw const FormatException('This file could not be opened as an image.');
    } finally {
      buffer.dispose();
    }
  }

  Future<ui.Image> decode({int? limit}) async {
    final scale = limit == null
        ? 1.0
        : math.min(1.0, limit / math.max(bounds.width, bounds.height));
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: math.max(1, (bounds.width * scale).round()),
      targetHeight: math.max(1, (bounds.height * scale).round()),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<Uint8List> cropped(Crop area) async {
    if (area == bounds) return bytes;
    final image = await decode();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(
      image,
      Offset(-area.left.toDouble(), -area.top.toDouble()),
      Paint()..filterQuality = FilterQuality.none,
    );
    final picture = recorder.endRecording();
    image.dispose();
    final ui.Image result;
    try {
      result = await picture.toImage(area.width, area.height);
    } finally {
      picture.dispose();
    }
    try {
      final data = await result.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes > 128 * 1024 * 1024)
        throw const FormatException(
          'Could not save this crop. Try a smaller area.',
        );
      return Uint8List.sublistView(data);
    } finally {
      result.dispose();
    }
  }

  Future<Crop?> select(BuildContext context, String action) async {
    final preview = await decode(limit: 1280);
    if (!context.mounted) {
      preview.dispose();
      return null;
    }
    final route = DialogRoute<Crop>(
      context: context,
      builder: (_) => _QuickCrop(preview, bounds, action),
    );
    route.completed.whenComplete(preview.dispose);
    return Navigator.of(context, rootNavigator: true).push(route);
  }
}

class _QuickCrop extends StatefulWidget {
  const _QuickCrop(this.image, this.bounds, this.action);
  final ui.Image image;
  final Crop bounds;
  final String action;
  @override
  State<_QuickCrop> createState() => _QuickCropState();
}

class _QuickCropState extends State<_QuickCrop> {
  late Crop area = widget.bounds;
  late Crop start;
  late Offset origin;
  late int horizontal, vertical;
  int edge(double p, double low, double high) {
    if (math.min((p - low).abs(), (p - high).abs()) > 22) return 0;
    return (p - low).abs() < (p - high).abs() ? -1 : 1;
  }

  (int, int) drag(int low, int high, int limit, int side, int delta) {
    if (side < 0) return ((low + delta).clamp(0, high - 1), high);
    if (side > 0) return (low, (high + delta).clamp(low + 1, limit));
    final move = delta.clamp(-low, limit - high);
    return (low + move, high + move);
  }

  @override
  Widget build(BuildContext context) {
    final full = widget.bounds;
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 800),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Quick crop',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Text('${area.width} × ${area.height} px'),
            Flexible(
              child: LayoutBuilder(
                builder: (_, box) {
                  final scale = math.min(
                    (box.maxWidth - 48) / full.width,
                    (box.maxHeight - 48) / full.height,
                  );
                  if (scale <= 0)
                    return const Center(child: Text("Rotate for more room"));
                  final size = Size(box.maxWidth, full.height * scale + 48);
                  final frame = Rect.fromCenter(
                    center: size.center(Offset.zero),
                    width: full.width * scale,
                    height: full.height * scale,
                  );
                  final rect = Rect.fromLTWH(
                    frame.left + area.left * scale,
                    frame.top + area.top * scale,
                    area.width * scale,
                    area.height * scale,
                  );
                  return SizedBox.fromSize(
                    size: size,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      dragStartBehavior: DragStartBehavior.down,
                      onPanStart: (d) {
                        start = area;
                        origin = d.localPosition;
                        horizontal = edge(origin.dx, rect.left, rect.right);
                        vertical = edge(origin.dy, rect.top, rect.bottom);
                      },
                      onPanUpdate: (d) {
                        if (!frame.inflate(22).contains(origin)) return;
                        final delta = (d.localPosition - origin) / scale;
                        final moving = horizontal == 0 && vertical == 0;
                        final (x, r) = drag(
                          start.left,
                          start.right,
                          full.width,
                          horizontal,
                          horizontal == 0 && !moving ? 0 : delta.dx.round(),
                        );
                        final (y, b) = drag(
                          start.top,
                          start.bottom,
                          full.height,
                          vertical,
                          vertical == 0 && !moving ? 0 : delta.dy.round(),
                        );
                        setState(() => area = Crop(x, y, r - x, b - y));
                      },
                      child: Stack(
                        children: [
                          Positioned.fromRect(
                            rect: frame,
                            child: RawImage(
                              image: widget.image,
                              fit: BoxFit.fill,
                            ),
                          ),
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(painter: _Bounds(frame, rect)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: area == full
                        ? null
                        : () => setState(() => area = full),
                    child: const Text('Reset'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, area),
                    child: Text(widget.action),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bounds extends CustomPainter {
  _Bounds(this.frame, this.rect);
  final Rect frame, rect;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(frame)
        ..addRect(rect),
      Paint()..color = Colors.black54,
    );
    for (final shadow in [true, false]) {
      final pen = Paint()
        ..color = shadow ? Colors.black54 : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = shadow ? 3 : 1;
      canvas.drawRect(rect, pen);
      pen..style = PaintingStyle.fill;
      for (final point in [
        rect.topLeft,
        rect.topRight,
        rect.bottomLeft,
        rect.bottomRight,
        rect.centerLeft,
        rect.centerRight,
        rect.topCenter,
        rect.bottomCenter,
      ]) {
        canvas.drawCircle(point, shadow ? 7 : 5, pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Bounds old) => old.frame != frame || old.rect != rect;
}
