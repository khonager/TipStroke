import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'quick_fit_pinch.dart';
import 'color_pick_loupe.dart';
import 'color_tools.dart';
import 'fine_slider.dart';
import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'selection_geometry.dart';
import 'sketch.dart';
import 'tip_icon.dart';

typedef _Preview = ({
  SketchDiskImage? image,
  Rect crop,
  Set<int> layers,
  PixelSelection? mask,
  ColorReplacement rule,
  bool highlight,
  int w,
  int h,
});

// The document is immutable for the duration of a replacement preview.
// Restore a frame once, then send just changing parameters during color drags.
void _previewLoop(SendPort replies) {
  final requests = ReceivePort();
  replies.send(requests.sendPort);
  late Sketch frame;
  requests.cast<_Preview>().listen((input) {
    if (input.image case final snapshot?) {
      frame = Sketch()..restoreFromDisk(snapshot);
    }
    replies.send(TransferableTypedData.fromList([_render(frame, input)]));
  });
}

// One request in flight. Errors and unexpected exits arrive on the same port
// so a disposed editor or a failed worker cannot leave a render waiting.
class _PreviewWorker {
  final _port = ReceivePort();
  late final _messages = StreamIterator<dynamic>(_port);
  Isolate? _isolate;
  SendPort? _requests;
  bool _closed = false;
  int? frame;

  Future<T> _next<T>() async {
    if (await _messages.moveNext() && _messages.current is T) {
      return _messages.current as T;
    }
    throw StateError('Replacement preview stopped');
  }

  Future<Uint8List> render(int index, _Preview input) async {
    if (_requests == null) {
      final worker = await Isolate.spawn(
        _previewLoop,
        _port.sendPort,
        onError: _port.sendPort,
        onExit: _port.sendPort,
      );
      if (_closed) {
        worker.kill(priority: Isolate.immediate);
        throw StateError('Replacement preview closed');
      }
      _isolate = worker;
      _requests = await _next<SendPort>();
    }
    _requests!.send(input);
    final bytes = await _next<TransferableTypedData>();
    frame = index;
    return bytes.materialize().asUint8List();
  }

  void close() {
    _closed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _port.close();
  }
}

Uint8List _render(Sketch doc, _Preview input) {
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

typedef ReplaceCamera = ({
  Offset origin,
  double scale,
  double rotation,
  Offset Function(Offset) logical,
  void Function(Offset, Offset, double, double) navigate,
  VoidCallback finish,
  VoidCallback interrupt,
  VoidCallback fit,
});

enum _Section { matching, area, frames }

class ReplaceColorPanel extends StatefulWidget {
  const ReplaceColorPanel({
    super.key,
    required this.doc,
    required this.colors,
    required this.drawn,
    required this.camera,
    required this.onFinish,
    this.colorAnchor,
    this.panelSpace,
  });
  final Sketch doc;
  final ArtistColors colors;
  final List<int> drawn;
  final ReplaceCamera camera;
  final ValueChanged<bool> onFinish;
  final GlobalKey? colorAnchor;
  final GlobalKey? panelSpace;
  @override
  State<ReplaceColorPanel> createState() => ReplaceColorState();
}

enum _Scope { current, selected, all }

class ReplaceColorState extends State<ReplaceColorPanel> {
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
  _PreviewWorker _worker = _PreviewWorker();
  _Section? section;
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

  // Measure the editor's free area in the stationary window before
  // rotating the controls. The preview and camera keep their full extent.
  Rect? _available;
  void _measureSpace() {
    if (widget.panelSpace == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final space = widget.panelSpace?.currentContext?.findRenderObject();
      final panel = context.findRenderObject();
      if (space is! RenderBox || panel is! RenderBox || !space.hasSize) return;
      final rect = Rect.fromPoints(
        panel.globalToLocal(space.localToGlobal(Offset.zero)),
        panel.globalToLocal(
          space.localToGlobal(space.size.bottomRight(Offset.zero)),
        ),
      ).intersect(Offset.zero & panel.size);
      if (!rect.isEmpty && rect != _available)
        setState(() => _available = rect);
    });
  }

  @override
  void didUpdateWidget(ReplaceColorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _measureSpace();
  }

  @override
  void initState() {
    super.initState();
    _measureSpace();
    _renderLatest();
  }

  @override
  void dispose() {
    timer?.cancel();
    _worker.close();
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
        : 1024;
    final region = bounds;
    final scale = math.min(1.0, edge / region.longestSide);
    final w = math.max(1, (region.width * scale).round()),
        h = math.max(1, (region.height * scale).round());
    final clock = Stopwatch()..start();
    try {
      final bytes = await _worker.render(frame, (
        image: _worker.frame == frame
            ? null
            : doc.snapshotForFramePreview(frame),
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
      // The current RawImage may still be mounted until the next build.
      if (image case final prior?) {
        WidgetsBinding.instance.addPostFrameCallback((_) => prior.dispose());
      }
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
      if (!mounted || _worker._closed) return;
      _worker.close();
      _worker = _PreviewWorker();
      failed = true;
      playing = false;
    } finally {
      rendering = false;
      if (mounted && !_worker._closed) {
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
        widget.onFinish(true);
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

  void cancel() {
    if (applying) {
      stop = true;
    } else if (section != null) {
      pause();
      setState(() => section = null);
    } else {
      widget.onFinish(false);
    }
  }

  Future<void> pickColor(bool from) async {
    final initial = from ? source : target;
    if (playing || original || highlight) {
      update(() => original = highlight = false);
    }
    setState(() => section = null);
    void preview(int value) {
      if (!mounted || value == (from ? source : target)) return;
      setState(() {
        message = null;
        if (from) {
          source = value;
        } else {
          target = value;
        }
      });
      // The field's pointer-down listener runs after its first color sample.
      scheduleMicrotask(() {
        if (mounted) _renderLatest();
      });
    }

    void adjust(bool active) {
      if (!mounted || dragging == active) return;
      dragging = active;
      if (!active) _renderLatest();
    }

    final picked = await chooseArtistColor(
      context,
      initial,
      widget.colors,
      anchor: widget.colorAnchor?.currentContext,
      drawn: widget.drawn,
      onPreview: preview,
      onAdjusting: adjust,
    );
    adjust(false);
    preview(picked ?? initial);
  }

  Widget swatch(bool from) => IconButton(
    tooltip: from ? 'Source' : 'Replace with',
    onPressed: () => pickColor(from),
    icon: DecoratedBox(
      decoration: BoxDecoration(
        color: Color(from ? source : target),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white70),
      ),
      child: const SizedBox.square(dimension: 26),
    ),
  );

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

  Widget preview(Size size) {
    final camera = widget.camera;
    void end(PointerEvent e, {bool cancel = false}) {
      if (contacts.remove(e.pointer) == null || contacts.isNotEmpty) return;
      if (pinching || cancel) {
        if (pinching) camera.finish();
        setState(() {
          pinching = false;
          sampleAt = null;
          points.clear();
        });
        if (cancel && !playing) update(() {});
      } else if (lasso && points.isNotEmpty) {
        finishLasso();
      } else if (sampleAt != null) {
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
        contacts[e.pointer] = e.localPosition;
        final p = camera.logical(e.localPosition);
        if (contacts.length > 1 || pinching) {
          final sampling = sampleAt != null;
          setState(() {
            pinching = true;
            points.clear();
            sampleAt = null;
          });
          if (sampling) update(() {});
        } else if (playing || image == null) {
          return;
        } else if (lasso) {
          setState(() => points.add(p));
        } else if (bounds.contains(p)) {
          update(() => pick(e.localPosition, p));
        }
      },
      onPointerMove: (e) {
        final old = contacts[e.pointer];
        if (old == null) return;
        final p = e.localPosition;
        contacts[e.pointer] = p;
        if (pinching) {
          if (contacts.length != 2) return;
          final other = contacts.entries
              .firstWhere((v) => v.key != e.pointer)
              .value;
          final a = old - other, b = p - other;
          if (a.distance > 1 && b.distance > 1) {
            camera.navigate(
              (old + other) / 2,
              (p + other) / 2,
              b.distance / a.distance,
              b.direction - a.direction,
            );
          }
        } else if (points.isNotEmpty) {
          setState(() => points.add(camera.logical(p)));
        } else if (sampleAt != null) {
          setState(() => pick(p, camera.logical(p)));
        }
      },
      onPointerUp: end,
      onPointerCancel: (e) => end(e, cancel: true),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          if (failed)
            const Center(child: Text('Preview unavailable'))
          else if (image == null)
            const Center(child: CircularProgressIndicator())
          else
            Positioned.fromRect(
              rect: camera.origin & (bounds.size * camera.scale),
              child: Transform.rotate(
                alignment: Alignment.topLeft,
                angle: camera.rotation,
                child: CustomPaint(
                  foregroundPainter: _Outline(mask, List.of(points), bounds),
                  child: RawImage(
                    image: image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.none,
                  ),
                ),
              ),
            ),
          if (sampleAt case final at?)
            ColorPickLoupe(area: size, at: at, color: Color(sample!)),
        ],
      ),
    );
  }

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
    shrinkWrap: true,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    children: [
      if (section == _Section.matching) ...[
        TextButton.icon(
          onPressed: widget.camera.fit,
          icon: const TipIcon(Icons.fit_screen),
          label: const Text('Fit'),
        ),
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
      ],
      if (section == _Section.frames) ...[
        timeline(),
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
      if (section == _Section.matching) ...[
        DropdownButton<_Scope>(
          isExpanded: true,
          value: scope,
          items: const [
            DropdownMenuItem(
              value: _Scope.current,
              child: Text('Current layer'),
            ),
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
      ],
      if (section == _Section.area) ...[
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
    ],
  );

  void pause() {
    if (playing) update(() {});
  }

  void toggle(_Section value) {
    pause();
    setState(() => section = section == value ? null : value);
  }

  String get scopeSummary {
    final layer = switch (scope) {
      _Scope.current => doc.layerName(doc.activeLayer),
      _Scope.selected => '${layers.length} selected layers',
      _Scope.all => 'All unlocked paint layers',
    };
    if (doc.frameCount == 1) return layer;
    final frames = full
        ? 'All frames'
        : first == last
        ? 'Frame ${first + 1}'
        : 'Frames ${first + 1}–${last + 1}';
    return '$layer · $frames';
  }

  Widget dock(double width) {
    final wide = width >= 600;
    Widget tool(
      String label,
      IconData icon,
      VoidCallback? tap, {
      bool selected = false,
    }) => IconButton(
      tooltip: label,
      onPressed: tap,
      icon: TipIcon(icon, color: selected ? canvasAccent : null),
    );

    final canApply = !applying && layers.isNotEmpty && !failed && image != null;
    return ChromeIsland(
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            tool(
              applying ? 'Stop' : 'Cancel',
              Icons.close,
              applying ? cancel : () => widget.onFinish(false),
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: IgnorePointer(
                  ignoring: applying,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      swatch(true),
                      const TipIcon(Icons.arrow_forward, size: 15),
                      swatch(false),
                      tool('Pick', Icons.colorize, () {
                        pause();
                        setState(() {
                          lasso = false;
                          section = null;
                        });
                      }, selected: !lasso),
                      tool('Lasso', Icons.gesture, () {
                        pause();
                        if (lasso) {
                          toggle(_Section.area);
                        } else {
                          setState(() {
                            lasso = true;
                            section = null;
                          });
                        }
                      }, selected: lasso),
                      if (wide) ...[
                        const Text('Tolerance'),
                        SizedBox(
                          width: 142,
                          child: FineSlider(
                            value: tolerance.toDouble(),
                            max: 255,
                            divisions: 255,
                            label: '$tolerance',
                            onChanged: (v) =>
                                update(() => tolerance = v.round()),
                          ),
                        ),
                        Text('$tolerance'),
                      ],
                      tool(
                        'Replacement settings',
                        Icons.tune,
                        () => toggle(_Section.matching),
                        selected: section == _Section.matching,
                      ),
                      if (doc.frameCount > 1)
                        tool(
                          'Frames',
                          Icons.movie_outlined,
                          () => toggle(_Section.frames),
                          selected: section == _Section.frames,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (applying)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton.filled(
                tooltip: original ? 'Preview' : 'Apply',
                onPressed: original
                    ? () => update(() => original = false)
                    : canApply
                    ? apply
                    : null,
                icon: TipIcon(original ? Icons.visibility : Icons.check),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) {
      final notice =
          message ??
          (layers.isEmpty ? 'Choose unlocked paint layers in settings.' : null);
      return Stack(
        fit: StackFit.expand,
        children: [
          AbsorbPointer(
            absorbing: applying,
            child: QuickFitSurface(
              interrupt: widget.camera.interrupt,
              fit: () {
                widget.camera.finish();
                widget.camera.fit();
              },
              child: preview(c.biggest),
            ),
          ),
          if (widget.panelSpace == null || _available != null)
            Positioned.fromRect(
              rect: widget.panelSpace == null
                  ? Offset.zero & c.biggest
                  : _available!,
              child: UprightPanel(
                child: SafeArea(
                  left: widget.panelSpace == null,
                  right: widget.panelSpace == null,
                  top: widget.panelSpace == null,
                  bottom: widget.panelSpace == null,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      8,
                      widget.panelSpace == null ? 62 : 8,
                      8,
                      8,
                    ),
                    child: LayoutBuilder(
                      builder: (_, space) {
                        final width = math.min(space.maxWidth, 660.0);
                        return Align(
                          alignment: Alignment.bottomCenter,
                          child: SizedBox(
                            width: width,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (notice == null &&
                                    section == null &&
                                    (doc.frameCount > 1 ||
                                        scope != _Scope.current))
                                  Flexible(
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: ChromeIsland(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 5,
                                          ),
                                          child: Text(
                                            scopeSummary,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (notice != null)
                                  Flexible(
                                    child: ChromeIsland(
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Text(notice),
                                      ),
                                    ),
                                  ),
                                if (section != null && !applying)
                                  Flexible(
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 360,
                                          maxHeight: 310,
                                        ),
                                        child: ChromeIsland(child: controls()),
                                      ),
                                    ),
                                  ),
                                dock(width),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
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
