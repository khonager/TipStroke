import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'fine_slider.dart';
import 'tip_icon.dart';

import 'package:flutter/gestures.dart';

import 'brush_source.dart';
import 'quick_crop.dart';

class BrushSourceControls extends StatefulWidget {
  const BrushSourceControls({
    super.key,
    required this.grain,
    required this.source,
    required this.onChanged,
    this.reference,
  });

  final String? reference;
  final bool grain;
  final BrushSource? source;
  final ValueChanged<BrushSource> onChanged;

  @override
  State<BrushSourceControls> createState() => _BrushSourceControlsState();
}

class _BrushSourceControlsState extends State<BrushSourceControls> {
  bool busy = false;
  String? error;

  ui.Image? preview;

  @override
  void initState() {
    super.initState();
    loadPreview();
  }

  @override
  void didUpdateWidget(BrushSourceControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) loadPreview();
  }

  void loadPreview() {
    final source = widget.source;
    preview?.dispose();
    preview = null;
    if (source == null) return;
    _decodeMask(source, (image) {
      if (!mounted || widget.source != source) {
        image.dispose();
        return;
      }
      setState(() {
        preview?.dispose();
        preview = image;
      });
    });
  }

  @override
  void dispose() {
    preview?.dispose();
    super.dispose();
  }

  Future<BrushSource?> screenshotMask() async {
    final bytes = await pickSourceBytes();
    if (bytes == null || !mounted) return null;
    final photo = await ImportPhoto.open(bytes);
    final bounds = photo.bounds;
    if (bounds.width > 8192 ||
        bounds.height > 8192 ||
        bounds.width * bounds.height > 16000000) {
      throw const FormatException(
        'Choose a screenshot up to 16 megapixels, at most 8192 px per side.',
      );
    }
    if (!mounted) return null;
    final area = await photo.select(context, 'Preview');
    if (area == null || !mounted) return null;
    final mask = await decodeBrushSource(
      await photo.cropped(area),
      whiteOnBlack: true,
    );
    final ready = Completer<ui.Image>();
    _decodeMask(mask, ready.complete);
    final image = await ready.future;
    if (!mounted) {
      image.dispose();
      return null;
    }
    var invert = false;
    final name = widget.grain ? 'grain' : 'shape';
    final route = DialogRoute<BrushSource>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, change) => AlertDialog(
          scrollable: true,
          title: Text('Check $name'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.reference!),
              const Text(
                'White paints. Black leaves gaps. Screenshots can lose detail compared with the original source.',
              ),
              ColorFiltered(
                colorFilter: invert
                    ? const ColorFilter.matrix([
                        -1,
                        0,
                        0,
                        0,
                        255,
                        0,
                        -1,
                        0,
                        0,
                        255,
                        0,
                        0,
                        -1,
                        0,
                        255,
                        0,
                        0,
                        0,
                        1,
                        0,
                      ])
                    : const ColorFilter.mode(
                        Colors.transparent,
                        BlendMode.srcOver,
                      ),
                child: RawImage(
                  image: image,
                  width: 180,
                  height: 180,
                  fit: BoxFit.contain,
                ),
              ),
              CheckboxListTile(
                title: const Text('Invert preview'),
                value: invert,
                onChanged: (v) => change(() => invert = v == true),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, invert ? invertBrushSource(mask) : mask),
              child: Text('Use $name'),
            ),
          ],
        ),
      ),
    );
    route.completed.whenComplete(image.dispose);
    return Navigator.of(context, rootNavigator: true).push(route);
  }

  Future<void> edit(bool draw, {bool screenshot = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final source = screenshot
          ? await screenshotMask()
          : draw
          ? await showDialog<BrushSource>(
              context: context,
              builder: (_) =>
                  _DrawSource(source: widget.source, grain: widget.grain),
            )
          : await pickBrushSource();
      if (mounted && source != null) widget.onChanged(source);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e is FormatException
              ? e.message
              : 'Could not read this image.';
        });
    } finally {
      if (mounted)
        setState(() {
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.grain ? 'grain' : 'shape';
    final source = widget.source;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (source != null)
              Semantics(
                label: '$name source preview',
                image: true,
                child: SizedBox.square(
                  dimension: 42,
                  child: RawImage(image: preview, fit: BoxFit.contain),
                ),
              ),

            IconButton(
              tooltip: 'Import $name image',
              icon: const TipIcon(Icons.add_photo_alternate_outlined),
              onPressed: busy ? null : () => edit(false),
            ),
            IconButton(
              tooltip: 'Draw $name source',
              icon: const TipIcon(Icons.draw_outlined),
              onPressed: busy ? null : () => edit(true),
            ),
            IconButton(
              tooltip: 'Invert $name',
              icon: const TipIcon(Icons.invert_colors),
              onPressed: busy || source == null
                  ? null
                  : () => widget.onChanged(invertBrushSource(source)),
            ),
            IconButton(
              tooltip: 'Rotate $name clockwise',
              icon: const TipIcon(Icons.rotate_right),
              onPressed: busy || source == null
                  ? null
                  : () => widget.onChanged(rotateBrushSource(source)),
            ),
          ],
        ),
        if (widget.reference case final ref?) ...[
          Text(
            'Open the $name editor in Procreate. Crop to just the image. File hint · ${ref.replaceFirst(RegExp(r"^Brush-(Artery|Preset|Pocket)-"), "").replaceFirst(RegExp(r"\.(jpg|png|jpeg)$", caseSensitive: false), "").replaceAll("-", " ")}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          TextButton.icon(
            onPressed: busy ? null : () => edit(false, screenshot: true),
            icon: const TipIcon(Icons.crop),
            label: Text('Crop $name screenshot'),
          ),
        ],
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

void _decodeMask(BrushSource source, void Function(ui.Image) callback) {
  final bytes = Uint8List(source.coverage.length * 4);
  for (int i = 0; i < source.coverage.length; i++) {
    bytes.fillRange(i * 4, i * 4 + 3, source.coverage[i]);
    bytes[i * 4 + 3] = 255;
  }
  ui.decodeImageFromPixels(
    bytes,
    source.width,
    source.height,
    ui.PixelFormat.rgba8888,
    callback,
  );
}

class _DrawSource extends StatefulWidget {
  const _DrawSource({required this.source, required this.grain});
  final BrushSource? source;
  final bool grain;
  @override
  State<_DrawSource> createState() => _DrawSourceState();
}

typedef _Stroke = ({Color color, double width, List<Offset> points});

class _DrawSourceState extends State<_DrawSource> {
  ui.Image? base;
  final strokes = <_Stroke>[];
  bool erase = false, ready = false, saving = false;
  double width = 18;
  int? pointer;
  String? error;

  @override
  void initState() {
    super.initState();
    final source = widget.source;
    if (source == null) {
      ready = true;
      return;
    }
    _decodeMask(source, (image) {
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        base = image;
        ready = true;
      });
    });
  }

  @override
  void dispose() {
    base?.dispose();
    super.dispose();
  }

  Future<void> finish() async {
    setState(() {
      saving = true;
      error = null;
    });
    final recorder = ui.PictureRecorder();
    _SourcePainter(
      base,
      strokes,
    ).paint(Canvas(recorder), const Size.square(256));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(256, 256);
      try {
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final data = Uint8List(256 * 256);
        for (int i = 0; i < data.length; i++) {
          data[i] = rgba.getUint8(i * 4);
        }
        if (mounted)
          Navigator.pop(context, (width: 256, height: 256, coverage: data));
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted)
        setState(() {
          saving = false;
          error = 'Could not save this source.';
        });
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ready && !saving;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.grain ? 'Draw grain source' : 'Draw shape source'),
      content: SizedBox(
        width: 256,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: math
                  .min(
                    256.0,
                    math.min(
                      MediaQuery.sizeOf(context).width - 96,
                      MediaQuery.sizeOf(context).height * .40,
                    ),
                  )
                  .clamp(1.0, 256.0),
              child: Builder(
                builder: (context) {
                  Offset position(Offset p) => p * (256 / context.size!.width);
                  return ClipRect(
                    child: Listener(
                      onPointerDown: (e) {
                        if (!enabled || pointer != null) return;
                        pointer = e.pointer;
                        setState(
                          () => strokes.add((
                            color: erase ? Colors.black : Colors.white,
                            width: width,
                            points: [position(e.localPosition)],
                          )),
                        );
                      },
                      onPointerMove: (e) {
                        if (pointer == e.pointer)
                          setState(
                            () => strokes.last.points.add(
                              position(e.localPosition),
                            ),
                          );
                      },
                      onPointerUp: (e) {
                        if (pointer == e.pointer) pointer = null;
                      },
                      onPointerCancel: (e) {
                        if (pointer == e.pointer) pointer = null;
                      },
                      child: RawGestureDetector(
                        gestures: {
                          EagerGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                EagerGestureRecognizer
                              >(EagerGestureRecognizer.new, (_) {}),
                        },
                        child: CustomPaint(
                          key: const ValueKey('brush-source-pad'),
                          painter: _SourcePainter(base, strokes),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Wrap(
              children: [
                IconButton(
                  tooltip: 'Draw white',
                  isSelected: !erase,
                  icon: const TipIcon(Icons.edit),
                  onPressed: enabled
                      ? () => setState(() => erase = false)
                      : null,
                ),
                IconButton(
                  tooltip: 'Erase to black',
                  isSelected: erase,
                  icon: const TipIcon(Icons.auto_fix_normal),
                  onPressed: enabled
                      ? () => setState(() => erase = true)
                      : null,
                ),
                IconButton(
                  tooltip: 'Clear source',
                  icon: const TipIcon(Icons.clear_all),
                  onPressed: enabled
                      ? () => setState(() {
                          pointer = null;
                          strokes.clear();
                          base?.dispose();
                          base = null;
                        })
                      : null,
                ),
              ],
            ),
            FineSlider(
              value: width,
              min: 2,
              max: 128,
              semanticFormatterCallback: (v) => '${v.round()} pixels',
              onChanged: enabled ? (v) => setState(() => width = v) : null,
            ),
            if (error != null) Text(error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: enabled ? finish : null,
          child: const Text('Use source'),
        ),
      ],
    );
  }
}

class _SourcePainter extends CustomPainter {
  const _SourcePainter(this.base, this.strokes);
  final ui.Image? base;
  final List<_Stroke> strokes;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 256, size.height / 256);
    const rect = Rect.fromLTWH(0, 0, 256, 256);
    canvas.drawRect(rect, Paint()..color = Colors.black);
    if (base case final image?) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.low,
      );
    }
    for (final line in strokes) {
      final points = line.points;
      final paint = Paint()
        ..color = line.color
        ..strokeWidth = line.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (points.length == 1) {
        canvas.drawCircle(points.first, line.width / 2, paint);
      } else {
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        for (final p in points.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, paint..style = PaintingStyle.stroke);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SourcePainter oldDelegate) => true;
}
