import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'canvas_resize.dart';
import 'sketch.dart';

Future<bool> showCanvasResize(BuildContext context, Sketch doc) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ResizePanel(doc),
    ) ??
    false;

class _ResizePanel extends StatefulWidget {
  const _ResizePanel(this.doc);
  final Sketch doc;
  @override
  State<_ResizePanel> createState() => _ResizePanelState();
}

class _ResizePanelState extends State<_ResizePanel> {
  late final int w = widget.doc.width, h = widget.doc.height;
  final fields = {
    for (final k in ['Width', 'Height', 'Left', 'Top', 'Right', 'Bottom'])
      k: TextEditingController(),
  };
  CanvasEdges edges = CanvasEdges.zero;
  CanvasEdges? start;
  int hx = 0, hy = 0;
  double scale = 1, frozenScale = 1;
  Offset origin = Offset.zero,
      frozenOrigin = Offset.zero,
      pointer = Offset.zero;
  ui.Image? preview;
  bool busy = false, valid = true;
  String? error;
  @override
  void initState() {
    super.initState();
    sync();
    loadPreview();
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    preview?.dispose();
    super.dispose();
  }

  Future<void> loadPreview() async {
    final factor = math.max(1, math.max(w, h) / 224);
    final tw = (w / factor).ceil(), th = (h / factor).ceil();
    final buffer = Uint8List(tw * th * 4);
    for (int y = 0; y < th; y++) {
      for (int x = 0; x < tw; x++) {
        final px = math.min(w - 1, (x * factor).floor()),
            py = math.min(h - 1, (y * factor).floor());
        final p = widget.doc.compositePixel(px, py), a = (p >>> 24) / 255;
        final i = (y * tw + x) * 4;
        for (var c = 0; c < 3; c++)
          buffer[i + c] = (((p >> (16 - c * 8)) & 255) * a + 255 * (1 - a))
              .round();
        buffer[i + 3] = 255;
      }
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      buffer,
      tw,
      th,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    final image = await done.future;
    if (!mounted) {
      image.dispose();
      return;
    }
    setState(() => preview = image);
  }

  void sync({String? skip}) {
    final values = {
      'Width': edges.width(w),
      'Height': edges.height(h),
      'Left': edges.left,
      'Top': edges.top,
      'Right': edges.right,
      'Bottom': edges.bottom,
    };
    for (final e in values.entries)
      if (e.key != skip) {
        fields[e.key]!.text = e.value.toString();
      }
  }

  void type(String key, String text) {
    final n = int.tryParse(text.trim());
    if (n == null) {
      setState(() => valid = false);
      return;
    }
    final next = switch (key) {
      'Width' => CanvasEdges(
        edges.left,
        edges.top,
        n - w - edges.left,
        edges.bottom,
      ),
      'Height' => CanvasEdges(
        edges.left,
        edges.top,
        edges.right,
        n - h - edges.top,
      ),
      'Left' => CanvasEdges(n, edges.top, edges.right, edges.bottom),
      'Top' => CanvasEdges(edges.left, n, edges.right, edges.bottom),
      'Right' => CanvasEdges(edges.left, edges.top, n, edges.bottom),
      _ => CanvasEdges(edges.left, edges.top, edges.right, n),
    };
    // Keep invalid text visible for correction without disturbing the last valid preview.
    setState(() {
      valid = next.valid(w, h);
      if (valid) {
        edges = next;
        sync(skip: key);
      }
    });
  }

  Widget field(String name) => TextField(
    controller: fields[name],
    enabled: !busy,
    keyboardType: const TextInputType.numberWithOptions(signed: true),
    decoration: InputDecoration(labelText: name, isDense: true),
    onChanged: (text) => type(name, text),
  );
  Future<void> apply() async {
    setState(() => busy = true);
    try {
      final applied = await widget.doc.resizeArtwork(
        edges.width(w),
        edges.height(h),
        offsetX: edges.left,
        offsetY: edges.top,
      );
      if (mounted) Navigator.pop(context, applied);
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = 'Resize failed. $e';
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Resize canvas'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 180,
            child: LayoutBuilder(
              builder: (context, c) {
                final old = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
                final proposed = Rect.fromLTRB(
                  -edges.left.toDouble(),
                  -edges.top.toDouble(),
                  (w + edges.right).toDouble(),
                  (h + edges.bottom).toDouble(),
                );
                final all = old.expandToInclude(proposed);
                if (start == null) {
                  scale = math
                      .min(
                        (c.maxWidth - 34) / all.width,
                        (c.maxHeight - 34) / all.height,
                      )
                      .clamp(.0001, 100);
                  origin =
                      Offset(c.maxWidth / 2, c.maxHeight / 2) -
                      all.center * scale;
                } else {
                  scale = frozenScale;
                  origin = frozenOrigin;
                }
                Rect screen(Rect r) => Rect.fromPoints(
                  origin + r.topLeft * scale,
                  origin + r.bottomRight * scale,
                );
                final bounds = screen(proposed);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanDown: busy
                      ? null
                      : (d) {
                          final p = d.localPosition;
                          hx = (p.dx - bounds.left).abs() <= 18
                              ? -1
                              : (p.dx - bounds.right).abs() <= 18
                              ? 1
                              : 0;
                          hy = (p.dy - bounds.top).abs() <= 18
                              ? -1
                              : (p.dy - bounds.bottom).abs() <= 18
                              ? 1
                              : 0;
                          if (hx == 0 && hy == 0) return;
                          start = edges;
                          pointer = p;
                          frozenScale = scale;
                          frozenOrigin = origin;
                        },
                  onPanUpdate: busy
                      ? null
                      : (d) {
                          if (start == null) return;
                          final delta =
                              (d.localPosition - pointer) / frozenScale;
                          setState(() {
                            edges = start!.dragged(
                              hx,
                              hy,
                              delta.dx.round(),
                              delta.dy.round(),
                              w,
                              h,
                            );
                            valid = true;
                            sync();
                          });
                        },
                  onPanCancel: () => setState(() => start = null),
                  onPanEnd: (_) => setState(() => start = null),
                  child: CustomPaint(
                    painter: _ResizePainter(screen(old), bounds, preview),
                    size: c.biggest,
                  ),
                );
              },
            ),
          ),
          const Text('Drag an edge or corner. Positive edge values add paper.'),
          Row(
            spacing: 10,
            children: [
              for (final k in ['Width', 'Height']) Expanded(child: field(k)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 10,
            children: [
              for (final k in ['Left', 'Top', 'Right', 'Bottom'])
                Expanded(child: field(k)),
            ],
          ),
          if (!valid) const Text('Width and height must each be 16–8192 px.'),
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: !valid || busy ? null : apply,
        child: Text(busy ? 'Resizing…' : 'Apply'),
      ),
    ],
  );
}

class _ResizePainter extends CustomPainter {
  _ResizePainter(this.original, this.bounds, this.image);
  final Rect original, bounds;
  final ui.Image? image;
  @override
  void paint(Canvas c, Size s) {
    c.clipRect(Offset.zero & s);
    c.drawColor(const Color(0xff40464a), BlendMode.src);
    c.drawRect(bounds, Paint()..color = Colors.white);
    c.drawRect(original, Paint()..color = Colors.white);
    if (image case final im?)
      c.drawImageRect(
        im,
        Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
        original,
        Paint(),
      );
    c.save();
    c.clipRect(bounds, clipOp: ui.ClipOp.difference);
    c.drawRect(original, Paint()..color = Colors.black54);
    c.restore();
    final handles = Paint()..color = const Color(0xff1188ee);
    c.drawRect(
      bounds,
      Paint()
        ..color = handles.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (final p in [
      bounds.topLeft,
      bounds.topRight,
      bounds.bottomLeft,
      bounds.bottomRight,
      bounds.topCenter,
      bounds.bottomCenter,
      bounds.centerLeft,
      bounds.centerRight,
    ]) {
      c.drawCircle(p, 4, handles);
    }
  }

  @override
  bool shouldRepaint(_ResizePainter old) =>
      old.original != original || old.bounds != bounds || old.image != image;
}
