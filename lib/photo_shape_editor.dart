import 'app_accents.dart' show AppAccents;
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'brush_catalog.dart';
import 'sketch.dart';
import 'stroke_filter.dart';
import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'photo_layer.dart';

enum _Mode { crop, warp, erase, restore }

Future<PhotoLayer?> editPhotoShape(
  BuildContext context,
  PhotoLayer photo, {
  LibraryBrush? eraser,
  double eraserSize = 20,
  double eraserOpacity = 1,
}) => showDialog<PhotoLayer>(
  context: context,
  builder: (_) => _Editor(photo, eraser, eraserSize, eraserOpacity),
);

class _Editor extends StatefulWidget {
  const _Editor(this.photo, this.eraser, this.eraserSize, this.eraserOpacity);
  final LibraryBrush? eraser;
  final double eraserSize, eraserOpacity;
  final PhotoLayer photo;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final source = Uint8List.sublistView(
    widget.photo.original,
    0,
    widget.photo.encodedLength,
  );
  late var crop = widget.photo.crop == null
      ? null
      : List.of(widget.photo.crop!);
  late var warp = widget.photo.warp == null
      ? null
      : List.of(widget.photo.warp!);
  final strokes = <PhotoMaskStroke>[];
  _Mode mode = _Mode.crop;
  late double diameter = widget.eraser?.size ?? widget.eraserSize;
  Sketch? painting;
  int? contact;
  Offset? lastMaskPoint;
  Duration lastTime = Duration.zero;
  final smoother = StrokeFilter();
  @override
  void dispose() {
    for (final stroke in strokes) {
      stroke.coverage?.dispose();
    }
    super.dispose();
  }

  void endContact({bool cancelled = false}) {
    if (cancelled && painting != null) {
      strokes.removeLast().coverage?.dispose();
    }
    painting = null;
    contact = null;
    active = null;
  }

  int? active;
  bool busy = false;
  String? error;
  List<double> get handles => mode == _Mode.crop
      ? (crop ??= [0, 0, 1, 0, 1, 1, 0, 1])
      : (warp ??= [
          for (var y = 0; y <= 16; y++)
            for (var x = 0; x <= 16; x++) ...[x / 16, y / 16],
        ]);
  bool get masking => mode == _Mode.erase || mode == _Mode.restore;
  void pointer(PointerEvent e, Size size, bool begin) {
    if (busy || (begin ? contact != null : contact != e.pointer)) return;
    if (begin) contact = e.pointer;
    final p = e.localPosition;
    final x = (p.dx / size.width).clamp(0.0, 1.0),
        y = (p.dy / size.height).clamp(0.0, 1.0);
    setState(() {
      if (masking) {
        final src = Offset(x * widget.photo.width, y * widget.photo.height);
        final stylus =
            e.kind == PointerDeviceKind.stylus ||
            e.kind == PointerDeviceKind.invertedStylus;
        final force = stylus && e.pressureMax > e.pressureMin
            ? ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
                  .clamp(.02, 1.0)
            : 1.0;
        if (begin) {
          final mask = PhotoMaskCoverage(
            widget.photo.width,
            widget.photo.height,
          );
          strokes.add(
            PhotoMaskStroke(
              [],
              diameter,
              mode == _Mode.restore,
              coverage: mask,
            ),
          );
          painting = Sketch.forPhotoMask(
            mask,
            widget.eraser,
            diameter: diameter,
            opacity: widget.eraserOpacity,
          );
          smoother.start(src, e.timeStamp);
          painting!.start(src, force, e.tilt.abs(), e.orientation);
        } else {
          final dt = (e.timeStamp - lastTime).inMicroseconds;
          if (dt > 0)
            painting!.strokeSpeed =
                (src - lastMaskPoint!).distance * 1000000 / dt;
          final ms = 30 * (widget.eraser?.stabilization ?? 0);
          final point = ms > 0 && e is! PointerUpEvent
              ? smoother.sample(src, e.timeStamp, milliseconds: ms.toDouble())
              : src;
          painting!.extend(point, force, e.tilt.abs(), e.orientation);
        }
        lastMaskPoint = src;
        lastTime = e.timeStamp;
      } else {
        final h = handles;
        if (begin) {
          var nearest = double.infinity;
          for (var i = 0; i < h.length; i += 2) {
            final d = Offset(
              (x - h[i]) * size.width,
              (y - h[i + 1]) * size.height,
            ).distanceSquared;
            if (d < nearest) {
              nearest = d;
              active = i;
            }
          }
        }
        if (active != null) {
          h[active!] = x;
          h[active! + 1] = y;
        }
      }
    });
  }

  Iterable<({int x, int y, Uint8List png})> _masks() sync* {
    var offset = widget.photo.encodedLength;
    for (final m in widget.photo.masks) {
      yield (
        x: m.x,
        y: m.y,
        png: Uint8List.sublistView(
          widget.photo.original,
          offset,
          offset + m.bytes,
        ),
      );
      offset += m.bytes;
    }
  }

  Future<void> apply() async {
    setState(() => busy = true);
    try {
      var next = PhotoLayer.fromMetadata({
        ...widget.photo.metadata,
        'crop': crop,
        'warp': warp,
      }, widget.photo.original).withRetouch(widget.photo.retouch);
      next = await next.editedMask(strokes);
      if (mounted) Navigator.pop(context, next);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit image shape and mask'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              children: [
                for (final v in _Mode.values)
                  ChoiceChip(
                    label: Text(switch (v) {
                      _Mode.crop => 'Crop corners',
                      _Mode.warp => 'Warp grid',
                      _Mode.erase => 'Erase mask',
                      _Mode.restore => 'Restore mask',
                    }),
                    selected: mode == v,
                    onSelected: busy ? null : (_) => setState(() => mode = v),
                  ),
              ],
            ),
            AspectRatio(
              aspectRatio: widget.photo.width / widget.photo.height,
              child: LayoutBuilder(
                builder: (context, box) {
                  final size = Size(box.maxWidth, box.maxHeight);
                  return Listener(
                    onPointerDown: (e) => pointer(e, size, true),
                    onPointerMove: (e) => pointer(e, size, false),
                    onPointerUp: (e) {
                      if (contact != e.pointer) return;
                      if (painting != null) pointer(e, size, false);
                      endContact();
                    },
                    onPointerCancel: (e) {
                      if (contact == e.pointer)
                        setState(() => endContact(cancelled: true));
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(source, fit: BoxFit.fill),
                        for (final entry in _masks())
                          Positioned(
                            left:
                                entry.x * 256 * size.width / widget.photo.width,
                            top:
                                entry.y *
                                256 *
                                size.height /
                                widget.photo.height,
                            width: 256 * size.width / widget.photo.width,
                            height: 256 * size.height / widget.photo.height,
                            child: Image.memory(
                              entry.png,
                              fit: BoxFit.fill,
                              color: AppAccents.mask.withValues(alpha: .5),
                              colorBlendMode: BlendMode.srcIn,
                            ),
                          ),

                        CustomPaint(
                          painter: _Guides(
                            mode == _Mode.crop
                                ? (crop ?? const [0, 0, 1, 0, 1, 1, 0, 1])
                                : warp,
                            mode,
                            strokes,
                            widget.photo,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (masking) Text(widget.eraser?.name ?? 'Round eraser'),
            if (masking)
              FineSlider(
                value: diameter,
                min: 1,
                max: math.max(160.0, widget.eraser?.size ?? widget.eraserSize),
                label: '${diameter.round()} pixels',
                onChanged: busy ? null : (v) => setState(() => diameter = v),
              ),
            if (!masking)
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        if (mode == _Mode.crop) {
                          crop = null;
                        } else {
                          warp = null;
                        }
                      }),
                child: Text(mode == _Mode.crop ? 'Reset crop' : 'Reset warp'),
              ),
            if (error != null) Text(error!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: busy ? null : apply, child: const Text('Apply')),
    ],
  );
}

class _Guides extends CustomPainter {
  _Guides(this.handles, this.mode, this.strokes, this.photo);
  final List<double>? handles;
  final _Mode mode;
  final List<PhotoMaskStroke> strokes;
  final PhotoLayer photo;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = AppAccents.maskEdge
      ..strokeWidth = 1;
    if (mode == _Mode.crop || mode == _Mode.warp) {
      final h =
          handles ??
          [
            for (var y = 0; y <= 16; y++)
              for (var x = 0; x <= 16; x++) ...[x / 16, y / 16],
          ];
      Offset point(int i) =>
          Offset(h[i * 2] * s.width, h[i * 2 + 1] * s.height);
      for (var i = 0; i < h.length ~/ 2; i++) {
        final a = point(i);
        c.drawCircle(a, mode == _Mode.crop ? 5 : 1.5, p);
        if (mode == _Mode.crop) {
          c.drawLine(a, point((i + 1) % 4), p);
        } else {
          if (i % 17 < 16) c.drawLine(a, point(i + 1), p);
          if (i ~/ 17 < 16) c.drawLine(a, point(i + 17), p);
        }
      }
    }
    c.save();
    c.scale(s.width / photo.width, s.height / photo.height);
    for (final st in strokes) {
      if (st.coverage case final mask?) {
        final overlay = Paint()
          ..colorFilter = ColorFilter.mode(
            (st.restore ? AppAccents.maskRestore : AppAccents.maskRemove).withValues(
              alpha: .6,
            ),
            BlendMode.srcIn,
          );
        for (final key in mask.keys) {
          c.save();
          c.translate(key.x * 256.0, key.y * 256.0);
          mask.drawTile(c, key, overlay);
          c.restore();
        }
        continue;
      }
      p
        ..color = st.restore ? AppAccents.maskRestore : AppAccents.maskRemove
        ..strokeWidth = st.diameter
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < st.points.length; i++) {
        if (i == 0) {
          c.drawCircle(st.points[i], st.diameter / 2, p);
        } else {
          c.drawLine(st.points[i - 1], st.points[i], p);
        }
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Guides old) => true;
}
