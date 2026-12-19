import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'color_pick_loupe.dart';
import 'color_tools.dart';
import 'fine_slider.dart';
import 'hsv_surface.dart';
import 'selection_geometry.dart';
import 'sketch.dart';
import 'tip_icon.dart';

typedef _Preview = ({
  SketchDiskImage image,
  Rect crop,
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
    final y = (input.crop.top + (j + .5) * input.crop.height / input.h).floor();
    for (int i = 0; i < input.w; i++) {
      final x = (input.crop.left + (i + .5) * input.crop.width / input.w)
          .floor();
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
  HSVColor? wheel;
  bool dragging = false, pending = false;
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
    // A wheel drag can outpace the compositor. Publish each completed sample
    // and render only the newest queued color. Structural edits still invalidate
    // older frames via generation.
    if (rendering) {
      pending = true;
      return;
    }
    pending = false;
    rendering = true;
    final request = generation;
    final edge = dragging
        ? 224
        : playing
        ? 280
        : 640;
    final region = crop;
    final scale = math.min(1.0, edge / region.longestSide);
    final w = math.max(1, (region.width * scale).round()),
        h = math.max(1, (region.height * scale).round());
    final clock = Stopwatch()..start();
    try {
      final bytes = await compute(_render, (
        image: doc.snapshotForFramePreview(frame),
        crop: region,
        layers: original || sampleAt != null ? <int>{} : layers,
        mask: mask,
        rule: rule,
        highlight: highlight && !original && sampleAt == null,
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
      displayed = region;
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
        setState(() {});
        if (pending) _renderLatest();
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

  Future<void> pickColor(bool from) async {
    if (playing) update(() {});
    final picked = await chooseArtistColor(
      context,
      from ? source : target,
      widget.colors,
      drawn: widget.drawn,
    );
    if (!mounted || picked == null) return;
    update(() {
      original = false;
      if (from) {
        source = picked;
      } else {
        target = picked;
        wheel = HSVColor.fromColor(Color(target));
      }
    });
  }

  void changeTarget(HSVColor next) {
    dragging = true;
    if (playing) update(() {});
    final rgb = next.toColor().toARGB32();
    final changed = target != rgb;
    // Keep hue even when saturation or brightness is zero.
    setState(() {
      wheel = next;
      target = rgb;
      message = null;
    });
    if (changed) _renderLatest();
  }

  void finishDrag() {
    if (!dragging) return;
    dragging = false;
    _renderLatest();
  }

  Widget liveWheel(BoxConstraints bounds) {
    final diameter = math.max(
      0.0,
      math.min(216.0, math.min(bounds.maxWidth - 80, bounds.maxHeight - 12)),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Listener(
          onPointerUp: (_) => finishDrag(),
          onPointerCancel: (_) => finishDrag(),
          child: SizedBox.square(
            dimension: diameter,
            child: HsvSurface(
              wheel: true,
              color: wheel!,
              onChanged: changeTarget,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Open full color picker',
              onPressed: () => pickColor(false),
              icon: CircleAvatar(
                radius: 17,
                backgroundColor: Color(target),
                child: TipIcon(
                  Icons.palette_outlined,
                  color:
                      ThemeData.estimateBrightnessForColor(Color(target)) ==
                          Brightness.dark
                      ? Colors.white
                      : Colors.black,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Back to replacement settings',
              onPressed: () {
                setState(() => wheel = null);
                if (dragging) finishDrag();
              },
              icon: const TipIcon(Icons.tune),
            ),
          ],
        ),
      ],
    );
  }

  void openWheel() {
    if (original || highlight || playing) {
      update(() => original = highlight = false);
    }
    setState(() => wheel = HSVColor.fromColor(Color(target)));
  }

  Widget swatch(bool from) {
    final value = from ? source : target;
    final label = from ? 'Source' : 'Replace with';
    return Expanded(
      child: OutlinedButton(
        onPressed: from ? () => pickColor(true) : openWheel,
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

  bool lasso = false;
  final contacts = <int, Offset>{};
  bool pinching = false;
  Offset? sampleAt;
  int? sample;
  Sketch? sampleFrame;
  int? sampleIndex;
  late final bounds = Rect.fromLTWH(
    0,
    0,
    doc.width.toDouble(),
    doc.height.toDouble(),
  );
  late Rect crop = bounds, displayed = bounds;

  // Read the original cel, never the recolored or downsampled preview.
  void pick(Offset at, Offset logical) {
    final x = logical.dx.floor().clamp(0, doc.width - 1);
    final y = logical.dy.floor().clamp(0, doc.height - 1);
    if (sampleIndex != frame) {
      sampleFrame = frame == doc.selectedFrame
          ? doc
          : (Sketch()..restoreFromDisk(doc.snapshotForFramePreview(frame)));
      sampleIndex = frame;
    }
    sampleAt = at;
    sample =
        sampleFrame!.compositePixel(
          x,
          y,
          originalImageColors: widget.colors.originalImageColors,
        ) |
        0xff000000;
  }

  Widget preview() => Center(
    child: AspectRatio(
      aspectRatio: doc.width / doc.height,
      child: LayoutBuilder(
        builder: (_, c) {
          final size = c.biggest;
          final scale = size.width / crop.width;
          Offset logical(Offset p) => crop.topLeft + p / scale;
          void end(PointerEvent e, {bool cancel = false}) {
            if (contacts.remove(e.pointer) == null || contacts.isNotEmpty)
              return;
            if (pinching || cancel) {
              update(() {
                pinching = false;
                sampleAt = null;
                points.clear();
              });
            } else if (lasso) {
              finishLasso();
            } else {
              update(() {
                source = sample!;
                sampleAt = null;
                original = false;
              });
            }
          }

          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (playing || image == null) return;
              contacts[e.pointer] = e.localPosition;
              if (contacts.length > 1 || pinching) {
                setState(() {
                  pinching = true;
                  points.clear();
                  sampleAt = null;
                });
              } else if (lasso) {
                setState(() => points.add(logical(e.localPosition)));
              } else {
                update(() => pick(e.localPosition, logical(e.localPosition)));
              }
            },
            onPointerMove: (e) {
              if (!contacts.containsKey(e.pointer)) return;
              final old = contacts.values.take(2).toList();
              contacts[e.pointer] = e.localPosition;
              if (pinching) {
                if (contacts.length != 2) return;
                final a = contacts.values.first, b = contacts.values.last;
                final focus = logical((old.first + old.last) / 2);
                final factor =
                    (a - b).distance /
                    math.max(1, (old.first - old.last).distance);
                final zoom = (bounds.width / crop.width * factor).clamp(
                  1.0,
                  math.max(16.0, bounds.longestSide / 8),
                );
                final next = bounds.size / zoom.toDouble();
                final start = focus - (a + b) / 2 * (next.width / size.width);
                setState(
                  () => crop =
                      Offset(
                        start.dx.clamp(0.0, bounds.width - next.width),
                        start.dy.clamp(0.0, bounds.height - next.height),
                      ) &
                      next,
                );
              } else if (lasso) {
                setState(() => points.add(logical(e.localPosition)));
              } else {
                setState(() => pick(e.localPosition, logical(e.localPosition)));
              }
            },
            onPointerUp: end,
            onPointerCancel: (e) => end(e, cancel: true),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (failed)
                  const Center(child: Text('Preview unavailable'))
                else if (image == null)
                  const Center(child: CircularProgressIndicator())
                else
                  Positioned.fromRect(
                    rect:
                        ((displayed.topLeft - crop.topLeft) * scale) &
                        (displayed.size * scale),
                    child: RawImage(
                      image: image,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.none,
                    ),
                  ),
                ClipRect(
                  child: CustomPaint(
                    painter: _Outline(mask, List.of(points), crop),
                  ),
                ),
                if (sampleAt case final at?)
                  ColorPickLoupe(area: size, at: at, color: Color(sample!)),
              ],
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
        child: FineSlider(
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
      Row(
        children: [
          Expanded(
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Pick')),
                ButtonSegment(value: true, label: Text('Lasso')),
              ],
              selected: {lasso},
              onSelectionChanged: (v) => update(() => lasso = v.single),
            ),
          ),
          TextButton(
            onPressed: crop == bounds
                ? null
                : () => update(() => crop = bounds),
            child: const Text('Fit'),
          ),
        ],
      ),
      Text(
        lasso
            ? 'Drag to outline an area. Pinch to zoom.'
            : 'Tap or drag to sample. Pinch to zoom.',
      ),
      const SizedBox(height: 12),
      Text(
        tolerance == 0 ? 'Tolerance 0 · Exact match' : 'Tolerance $tolerance',
      ),
      FineSlider(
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
        FineSlider.range(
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
                    final wide =
                        c.maxWidth > c.maxHeight &&
                        (c.maxWidth > 520 || wheel != null);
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
                        if (wheel == null)
                          Expanded(child: controls())
                        else
                          SizedBox(
                            width: wide
                                ? math.min(304, c.maxWidth * .55)
                                : null,
                            height: wide
                                ? null
                                : math.min(228, c.maxHeight * .46),
                            child: LayoutBuilder(
                              builder: (_, bounds) => liveWheel(bounds),
                            ),
                          ),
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
  _Outline(this.mask, this.points, this.crop);
  final PixelSelection? mask;
  final List<Offset> points;
  final Rect crop;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / crop.width;
    canvas.scale(scale);
    canvas.translate(-crop.left, -crop.top);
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
      crop != old.crop ||
      mask != old.mask ||
      points.isNotEmpty ||
      old.points.isNotEmpty;
}
