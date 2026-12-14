import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'color_tools.dart';
import 'selection_geometry.dart';
import 'sketch.dart';
import 'tip_icon.dart';

typedef _Preview = ({
  SketchDiskImage image,
  Set<int> layers,
  PixelSelection? mask,
  ColorReplacement rule,
  bool highlight,
  int w,
  int h,
});

// Sample through the normal compositor so clipping, opacity and blend modes
// match the editor. Only the displayed frame goes to the worker.
Uint8List _render(_Preview input) {
  final doc = Sketch()..restoreFromDisk(input.image);
  final bytes = Uint8List(input.w * input.h * 4);
  bool changed = false;
  int color(int layer, int pixel) {
    if (!input.layers.contains(layer)) return pixel;
    final next = input.rule.map(pixel);
    if (next != pixel) changed = true;
    return next;
  }

  var p = 0;
  for (int j = 0; j < input.h; j++) {
    final y = ((j + .5) * doc.height / input.h).floor();
    for (int i = 0; i < input.w; i++) {
      final x = ((i + .5) * doc.width / input.w).floor();
      changed = false;
      final inside = input.mask?.contains(x, y) ?? true;
      final pixel = doc.compositePixel(
        x,
        y,
        previewColor: inside ? color : null,
      );
      final a = pixel >>> 24;
      if (input.highlight && changed) {
        bytes[p] = 255;
        bytes[p + 2] = 170;
        bytes[p + 3] = 255;
      } else {
        final factor = input.highlight ? a * .25 : a;
        bytes[p] = (((pixel >> 16) & 255) * factor / 255).round();
        bytes[p + 1] = (((pixel >> 8) & 255) * factor / 255).round();
        bytes[p + 2] = ((pixel & 255) * factor / 255).round();
        bytes[p + 3] = a;
      }
      p += 4;
    }
  }
  return bytes;
}

class ReplaceColorPanel extends StatefulWidget {
  const ReplaceColorPanel({
    super.key,
    required this.doc,
    required this.colors,
    required this.drawn,
  });
  final Sketch doc;
  final ArtistColors colors;
  final List<int> drawn;
  @override
  State<ReplaceColorPanel> createState() => _ReplaceColorState();
}

enum _Scope { current, selected, all }

class _ReplaceColorState extends State<ReplaceColorPanel> {
  Sketch get doc => widget.doc;
  late int source = doc.color;
  late int target =
      widget.colors.recent.where((c) => c != source).firstOrNull ??
      (source == 0xffed6a5a ? 0xff2581bf : 0xffed6a5a);
  late int frame = doc.selectedFrame, first = 0, last = doc.frameCount - 1;
  late PixelSelection? area = doc.region;
  final masks = <int, PixelSelection>{};
  PixelSelection? get mask => masks[frame] ?? area;
  late _Scope scope = doc.selectedLayerCount > 1
      ? _Scope.selected
      : _Scope.current;
  int tolerance = 0;
  ShadeTransfer shading = ShadeTransfer.rgbOffsets;
  bool highlight = false, playing = false, applying = false;
  bool local = false, rendering = false, failed = false;
  bool stop = false, original = false;
  final points = <Offset>[];
  SelectionOperation operation = SelectionOperation.replace;
  Timer? timer;
  int generation = 0;
  ui.Image? image;
  String? message;
  ColorReplacement get rule => ColorReplacement(
    source: source,
    target: target,
    tolerance: tolerance,
    shading: shading,
  );
  bool get full => first == 0 && last == doc.frameCount - 1;
  Set<int> get layers => {
    for (int i = 0; i < doc.layerCount; i++)
      if (doc.canReplacePaint(i) &&
          (!doc.isTimelineBackground(i) || full && masks.isEmpty) &&
          (scope == _Scope.all ||
              (scope == _Scope.current
                  ? i == doc.activeLayer
                  : doc.isLayerSelected(i))))
        i,
  };

  @override
  void initState() {
    super.initState();
    _renderLatest();
  }

  @override
  void dispose() {
    timer?.cancel();
    image?.dispose();
    super.dispose();
  }

  void update(VoidCallback change, {bool play = false}) {
    timer?.cancel();
    setState(() {
      message = null;
      playing = play;
      change();
      generation++;
    });
    _renderLatest();
  }

  Future<void> _renderLatest() async {
    if (rendering) return;
    rendering = true;
    final request = generation;
    final edge = playing ? 280 : 640;
    final scale = math.min(1.0, edge / math.max(doc.width, doc.height));
    final w = math.max(1, (doc.width * scale).round()),
        h = math.max(1, (doc.height * scale).round());
    final clock = Stopwatch()..start();
    try {
      final bytes = await compute(_render, (
        image: doc.snapshotForFramePreview(frame),
        layers: original ? <int>{} : layers,
        mask: mask,
        rule: rule,
        highlight: highlight && !original,
        w: w,
        h: h,
      ));
      if (!mounted || request != generation) return;
      final ready = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        bytes,
        w,
        h,
        ui.PixelFormat.rgba8888,
        ready.complete,
      );
      final next = await ready.future;
      if (!mounted || request != generation) {
        next.dispose();
        return;
      }
      image?.dispose();
      image = next;
      failed = false;
      if (playing) {
        final duration =
            doc.frameDurationUs(frame) ??
            (1000000 * doc.frameExposure(frame) ~/ doc.fps);
        timer = Timer(
          Duration(
            microseconds: math.max(1000, duration - clock.elapsedMicroseconds),
          ),
          () => update(
            () => frame = frame == last ? first : frame + 1,
            play: true,
          ),
        );
      }
    } catch (_) {
      failed = true;
      playing = false;
    } finally {
      rendering = false;
      if (mounted) {
        if (request != generation) {
          _renderLatest();
        } else {
          setState(() {});
        }
      }
    }
  }

  Future<void> apply() async {
    timer?.cancel();
    setState(() {
      stop = false;
      applying = true;
      playing = false;
    });
    try {
      final count = await doc.replacePaint(
        rule,
        layers: layers,
        first: first,
        last: last,
        area: area,
        overrides: masks,
        cancelled: () => !mounted || stop,
      );
      if (!mounted) return;
      if (count > 0) {
        Navigator.of(context).pop(true);
        return;
      }
      message = stop
          ? 'Cancelled. Your drawing is unchanged.'
          : 'No pixels changed. Check the source, tolerance and area.';
    } on FormatException catch (error) {
      message = error.message;
    } finally {
      if (mounted) setState(() => applying = false);
    }
  }

  Widget swatch(bool from) {
    final value = from ? source : target;
    final label = from ? 'Source' : 'Replace with';
    return Expanded(
      child: OutlinedButton(
        onPressed: () async {
          if (playing) update(() {});
          final picked = await chooseArtistColor(
            context,
            value,
            widget.colors,
            drawn: widget.drawn,
          );
          if (mounted && picked != null) {
            update(() {
              original = false;
              if (from) {
                source = picked;
              } else {
                target = picked;
              }
            });
          }
        },
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: Color(value),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.grey),
              ),
              child: const SizedBox.square(dimension: 24),
            ),
            Text(label),
          ],
        ),
      ),
    );
  }

  void finishLasso() {
    final next = PixelSelection.polygon(
      List.of(points),
      Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble()),
    );
    setState(points.clear);
    if (next == null) return;
    update(() {
      final prior =
          (local ? mask : area) ??
          (operation == SelectionOperation.subtract
              ? PixelSelection.rectangle(
                  Rect.fromLTWH(
                    0,
                    0,
                    doc.width.toDouble(),
                    doc.height.toDouble(),
                  ),
                )
              : null);
      final result = prior?.combined(next, operation) ?? next;
      if (local) {
        masks[frame] = result;
      } else {
        area = result;
        masks.remove(frame);
      }
    });
  }

  Widget preview() => Center(
    child: AspectRatio(
      aspectRatio: doc.width / doc.height,
      child: LayoutBuilder(
        builder: (_, c) {
          Offset logical(Offset p) => Offset(
            p.dx * doc.width / c.maxWidth,
            p.dy * doc.height / c.maxHeight,
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTapUp: playing || rendering
                ? null
                : (details) {
                    final p = logical(details.localPosition);
                    final sampled = doc.samplePaint(
                      frame,
                      p.dx.floor(),
                      p.dy.floor(),
                      layers,
                    );
                    update(() {
                      if (sampled == null) {
                        message = 'Tap paint on a layer in scope.';
                      } else {
                        source = sampled;
                        original = false;
                      }
                    });
                  },
            onPanStart: playing
                ? null
                : (d) => setState(() {
                    points.clear();
                    points.add(logical(d.localPosition));
                  }),
            onPanUpdate: playing
                ? null
                : (d) => setState(() => points.add(logical(d.localPosition))),
            onPanCancel: () => setState(points.clear),
            onPanEnd: playing ? null : (_) => finishLasso(),
            child: ClipRect(
              child: CustomPaint(
                foregroundPainter: _Outline(
                  mask,
                  List.of(points),
                  doc.width,
                  doc.height,
                ),
                child: failed
                    ? const Center(child: Text('Preview unavailable'))
                    : image == null
                    ? const Center(child: CircularProgressIndicator())
                    : RawImage(
                        image: image,
                        fit: BoxFit.fill,
                        filterQuality: FilterQuality.none,
                      ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget timeline() => Row(
    children: [
      IconButton(
        tooltip: playing ? 'Pause preview' : 'Play preview',
        onPressed: first == last ? null : () => update(() {}, play: !playing),
        icon: TipIcon(playing ? Icons.pause : Icons.play_arrow),
      ),
      IconButton(
        tooltip: 'Previous frame',
        onPressed: frame == first ? null : () => update(() => frame--),
        icon: const TipIcon(Icons.chevron_left),
      ),
      Expanded(
        child: Slider(
          min: first.toDouble(),
          max: last.toDouble(),
          value: frame.toDouble(),
          semanticFormatterCallback: (v) => 'Frame ${v.round() + 1}',
          onChanged: first == last
              ? null
              : (v) => update(() => frame = v.round()),
        ),
      ),
      IconButton(
        tooltip: 'Next frame',
        onPressed: frame == last ? null : () => update(() => frame++),
        icon: const TipIcon(Icons.chevron_right),
      ),
      Flexible(
        child: Text(
          'Frame ${frame + 1}${masks.containsKey(frame) ? ' •' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );

  Widget controls() => ListView(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    children: [
      Row(children: [swatch(true), const SizedBox(width: 8), swatch(false)]),
      const SizedBox(height: 6),
      const Text(
        'Tap the preview to sample original paint. Drag to lasso an area.',
      ),
      const SizedBox(height: 12),
      Text(
        tolerance == 0 ? 'Tolerance 0 · Exact match' : 'Tolerance $tolerance',
      ),
      Slider(
        value: tolerance.toDouble(),
        max: 255,
        label: '$tolerance',
        divisions: 255,
        semanticFormatterCallback: (v) => 'Tolerance ${v.round()}',
        onChanged: (v) => update(() => tolerance = v.round()),
      ),
      if (tolerance > 0)
        DropdownButton<ShadeTransfer>(
          isExpanded: true,
          value: shading,
          items: const [
            DropdownMenuItem(
              value: ShadeTransfer.rgbOffsets,
              child: Text('Keep RGB differences'),
            ),
            DropdownMenuItem(
              value: ShadeTransfer.lightness,
              child: Text('Keep relative lightness'),
            ),
            DropdownMenuItem(
              value: ShadeTransfer.flat,
              child: Text('Flat color'),
            ),
          ],
          onChanged: (v) => update(() => shading = v!),
        ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: const Text('Highlight changes'),
        value: highlight && !original,
        onChanged: (v) => update(() {
          highlight = v;
          original = false;
        }),
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: const Text('Show original'),
        value: original,
        onChanged: (v) => update(() => original = v),
      ),
      if (doc.frameCount > 1) ...[
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('All frames'),
              selected: full,
              onSelected: (_) => update(() {
                first = 0;
                last = doc.frameCount - 1;
              }),
            ),
            ChoiceChip(
              label: const Text('This frame'),
              selected: first == last,
              onSelected: (_) => update(() {
                first = last = frame;
              }),
            ),
          ],
        ),
        Text('Frames ${first + 1} – ${last + 1}'),
        RangeSlider(
          max: (doc.frameCount - 1).toDouble(),
          divisions: doc.frameCount - 1,
          values: RangeValues(first.toDouble(), last.toDouble()),
          onChanged: (r) => update(() {
            first = r.start.round();
            last = r.end.round();
            frame = frame.clamp(first, last);
          }),
        ),
      ],
      DropdownButton<_Scope>(
        isExpanded: true,
        value: scope,
        items: const [
          DropdownMenuItem(value: _Scope.current, child: Text('Current layer')),
          DropdownMenuItem(
            value: _Scope.selected,
            child: Text('Selected layers'),
          ),
          DropdownMenuItem(
            value: _Scope.all,
            child: Text('All unlocked paint layers'),
          ),
        ],
        onChanged: (v) => update(() => scope = v!),
      ),
      Text(
        '${layers.length} eligible • Locked, linked, photo and generated layers are skipped. Hidden paint can change.',
      ),
      if (List.generate(
        doc.layerCount,
        doc.isTimelineBackground,
      ).contains(true))
        const Text(
          'Shared backgrounds require all frames and one common area.',
        ),
      const Divider(),
      Text(
        mask == null
            ? 'Entire canvas'
            : masks.containsKey(frame)
            ? 'Custom area on this frame'
            : 'Shared selection',
      ),
      if (doc.frameCount > 1)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Adjust only this frame'),
          value: local,
          onChanged: (v) => update(() => local = v),
        ),
      Wrap(
        spacing: 6,
        children: [
          for (final op in [
            SelectionOperation.replace,
            SelectionOperation.add,
            SelectionOperation.subtract,
          ])
            ChoiceChip(
              label: Text(op.label),
              selected: operation == op,
              onSelected: (_) => update(() => operation = op),
            ),
          if (mask != null || masks.isNotEmpty)
            TextButton(
              onPressed: () => update(() {
                if (local) {
                  masks.remove(frame);
                } else {
                  area = null;
                  masks.clear();
                }
              }),
              child: Text(local ? 'Reset frame' : 'Clear all areas'),
            ),
          if (doc.region != null)
            TextButton(
              onPressed: () => update(() {
                if (local) {
                  masks[frame] = doc.region!;
                } else {
                  area = doc.region;
                  masks.remove(frame);
                }
              }),
              child: const Text('Use canvas selection'),
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !applying,
    child: Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Replace color'),
            Text(
              [
                if (doc.frameCount > 1)
                  full
                      ? 'All frames'
                      : first == last
                      ? 'Frame ${first + 1}'
                      : 'Frames ${first + 1}–${last + 1}',
                if (layers.length == 1)
                  doc.layerName(layers.first)
                else
                  '${layers.length} layers',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          if (applying)
            TextButton(onPressed: () => stop = true, child: const Text('Stop'))
          else if (original)
            TextButton(
              onPressed: () => update(() => original = false),
              child: const Text('Preview'),
            )
          else
            TextButton(
              onPressed: layers.isEmpty || failed || image == null
                  ? null
                  : apply,
              child: const Text('Apply'),
            ),
        ],
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: applying,
          child: Column(
            children: [
              if (applying) const LinearProgressIndicator(),
              if (message != null || layers.isEmpty)
                Text(
                  message ?? 'Choose unlocked paint layers below.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, c) {
                    final wide = c.maxWidth > c.maxHeight && c.maxWidth > 520;
                    return Flex(
                      direction: wide ? Axis.horizontal : Axis.vertical,
                      children: [
                        Expanded(
                          child: ColoredBox(
                            color: Colors.black26,
                            child: Column(
                              children: [
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: preview(),
                                  ),
                                ),
                                if (doc.frameCount > 1)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: timeline(),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(child: controls()),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Outline extends CustomPainter {
  _Outline(this.mask, this.points, this.width, this.height);
  final PixelSelection? mask;
  final List<Offset> points;
  final int width, height;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / width;
    canvas.scale(scale, size.height / height);
    final path = Path();
    if (mask != null) path.addPath(mask!.path, Offset.zero);
    if (points.isNotEmpty) path.addPolygon(points, false);
    for (final color in [Colors.black, Colors.white]) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = (color == Colors.black ? 3 : 1) / scale,
      );
    }
  }

  @override
  bool shouldRepaint(_Outline old) =>
      mask != old.mask || points.isNotEmpty || old.points.isNotEmpty;
}
