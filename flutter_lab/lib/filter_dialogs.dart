import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'gallery_resample.dart';
import 'layer_filters.dart';
import 'sketch.dart';

Future<bool> editFilter(BuildContext context, Sketch sketch, int layer) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FilterEditor(sketch, layer),
    ) ??
    false;
Future<bool> editColorize(
  BuildContext context,
  Sketch sketch,
  int layer,
) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ColorizeEditor(sketch, layer),
    ) ??
    false;

class _FilterEditor extends StatefulWidget {
  const _FilterEditor(this.doc, this.index);
  final Sketch doc;
  final int index;
  @override
  State<_FilterEditor> createState() => _FilterState();
}

class _FilterState extends State<_FilterEditor> {
  late final original =
      widget.doc.layerFilter(widget.index) ?? const FilterSettings();
  late RasterFilter kind = original.kind;
  late double radius = original.radius.toDouble(),
      angle = original.angle,
      centerX = original.centerX,
      centerY = original.centerY,
      threshold = original.threshold,
      intensity = original.intensity;
  bool copy = true, busy = false;
  String? error;
  FilterSettings get settings => FilterSettings(
    kind: kind,
    radius: radius.round(),
    angle: angle,
    centerX: centerX,
    centerY: centerY,
    threshold: threshold,
    intensity: intensity,
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Raster adjustment'),
      content: SingleChildScrollView(
        child: AbsorbPointer(
          absorbing: busy,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FilterPreview(
                doc: widget.doc,
                index: widget.index,
                settings: settings,
              ),
              DropdownButton<RasterFilter>(
                value: kind,
                isExpanded: true,
                items: [
                  for (final k in RasterFilter.values)
                    DropdownMenuItem(value: k, child: Text(k.label)),
                ],
                onChanged: (v) {
                  if (v != null)
                    setState(() {
                      kind = v;
                      radius = radius.clamp(
                        1,
                        v == RasterFilter.motion ? 128 : 32,
                      );
                    });
                },
              ),
              _ValueSlider(
                'Radius',
                radius,
                1,
                kind == RasterFilter.motion ? 128 : 32,
                '${radius.round()} px',
                (v) => setState(() => radius = v),
              ),
              if (kind == RasterFilter.motion)
                _ValueSlider(
                  'Angle',
                  angle,
                  -180,
                  180,
                  '${angle.round()}°',
                  (v) => setState(() => angle = v),
                ),
              if (kind == RasterFilter.perspective) ...[
                _ValueSlider(
                  'Center X',
                  centerX,
                  0,
                  1,
                  '${(centerX * 100).round()}%',
                  (v) => setState(() => centerX = v),
                ),
                _ValueSlider(
                  'Center Y',
                  centerY,
                  0,
                  1,
                  '${(centerY * 100).round()}%',
                  (v) => setState(() => centerY = v),
                ),
              ],
              if (kind == RasterFilter.bloom) ...[
                _ValueSlider(
                  'Threshold',
                  threshold,
                  0,
                  1,
                  '${(threshold * 100).round()}%',
                  (v) => setState(() => threshold = v),
                ),
                _ValueSlider(
                  'Intensity',
                  intensity,
                  0,
                  3,
                  intensity.toStringAsFixed(1),
                  (v) => setState(() => intensity = v),
                ),
              ],
              if (widget.doc.layerFilter(widget.index) == null &&
                  widget.doc.layerPhoto(widget.index) == null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Keep editable source layer'),
                  value: copy,
                  onChanged: (v) => setState(() => copy = v),
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    final ok = await widget.doc.applyFilter(
                      widget.index,
                      settings,
                      preserveSource: copy,
                    );
                    if (!mounted) return;
                    if (!ok)
                      throw const FormatException(
                        'The drawing changed. Reopen the adjustment.',
                      );
                    Navigator.pop(context, true);
                  } catch (e) {
                    if (mounted)
                      setState(() {
                        busy = false;
                        error = e is FormatException ? e.message : e.toString();
                      });
                  }
                },
          child: const Text('Apply'),
        ),
      ],
    ),
  );
}

class _ValueSlider extends StatelessWidget {
  const _ValueSlider(
    this.title,
    this.value,
    this.min,
    this.max,
    this.formatted,
    this.setValue,
  );
  final String title, formatted;
  final double value, min, max;
  final ValueChanged<double> setValue;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('$title  $formatted'),
      Slider(value: value, min: min, max: max, onChanged: setValue),
    ],
  );
}

class _FilterPreview extends StatefulWidget {
  const _FilterPreview({
    required this.doc,
    required this.index,
    required this.settings,
  });
  final Sketch doc;
  final int index;
  final FilterSettings settings;
  @override
  State<_FilterPreview> createState() => _PreviewState();
}

class _PreviewState extends State<_FilterPreview> {
  ui.Image? image;
  Timer? timer;
  int revision = 0;
  late final source = widget.doc.effectPreview(widget.index, 128);
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(_FilterPreview old) {
    super.didUpdateWidget(old);
    refresh();
  }

  void refresh() {
    final version = ++revision;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      final (w, h, pixels) = source;
      final v = widget.settings;
      final scaled = FilterSettings(
        kind: v.kind,
        radius: math.max(1, (v.radius * w / widget.doc.width).round()),
        angle: v.angle,
        centerX: v.centerX,
        centerY: v.centerY,
        threshold: v.threshold,
        intensity: v.intensity,
      );
      final rendered = filterPatch(pixels, w, h, scaled, width: w, height: h);
      _decodePreview(w, h, rendered, (result) {
        if (!mounted || version != revision) {
          result.dispose();
          return;
        }
        setState(() {
          image?.dispose();
          image = result;
        });
      });
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 112,
    child: ColoredBox(
      color: Color(widget.doc.effectiveBackground),
      child: RawImage(image: image, fit: BoxFit.contain),
    ),
  );
}

void _decodePreview(
  int w,
  int h,
  Uint32List rendered,
  void Function(ui.Image) complete,
) {
  final bytes = Uint8List(w * h * 4);
  for (int i = 0; i < rendered.length; i++) {
    final c = rendered[i], a = c >>> 24;
    bytes[i * 4] = ((c >>> 16) & 255) * a ~/ 255;
    bytes[i * 4 + 1] = ((c >>> 8) & 255) * a ~/ 255;
    bytes[i * 4 + 2] = (c & 255) * a ~/ 255;
    bytes[i * 4 + 3] = a;
  }
  ui.decodeImageFromPixels(bytes, w, h, ui.PixelFormat.rgba8888, complete);
}

class _ColorizeEditor extends StatefulWidget {
  const _ColorizeEditor(this.doc, this.index);
  final Sketch doc;
  final int index;
  @override
  State<_ColorizeEditor> createState() => _ColorizeState();
}

class _ColorizeState extends State<_ColorizeEditor> {
  late final original = widget.doc.colorizeInputs(widget.index);
  late final choices = [
    for (int i = 0; i < widget.doc.layerCount; i++)
      if (original == null || i != widget.index) i,
  ];
  late int? line = original == null
      ? choices.firstOrNull
      : _source(original!.lineArtId);
  late int? hints = original == null
      ? choices.where((i) => i != line).firstOrNull
      : _source(original!.hintsId);
  int? _source(String id) {
    final i = widget.doc.indexOfLayerId(id);
    return choices.contains(i) ? i : null;
  }

  late double gap = original?.gap.toDouble() ?? 1,
      threshold = original?.threshold ?? .2;
  late final hex = TextEditingController(
    text: ((original?.transparentColor ?? 0xffff00ff) & 0xffffff)
        .toRadixString(16)
        .padLeft(6, '0'),
  );
  ColorizePreview? preview;
  ui.Image? image;
  void change(VoidCallback update) {
    setState(() {
      update();
      preview = null;
      error = null;
      image?.dispose();
      image = null;
    });
  }

  bool busy = false;
  String? error;
  @override
  void dispose() {
    image?.dispose();
    hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final input = hex.text.trim().replaceFirst('#', '');
    final transparent = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(input)
        ? int.parse(input, radix: 16) | 0xff000000
        : null;
    Widget pick(String title, int? initial, ValueChanged<int?> change) =>
        DropdownButtonFormField<int>(
          initialValue: initial,
          decoration: InputDecoration(labelText: title),
          isExpanded: true,
          items: [
            for (final i in choices)
              DropdownMenuItem(
                value: i,
                child: Text(
                  widget.doc.layerName(i),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: change,
        );
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('Colorize from hints'),
        content: SingleChildScrollView(
          child: AbsorbPointer(
            absorbing: busy,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (image != null)
                  Semantics(
                    label: 'Artwork with generated colors',
                    image: true,
                    child: ColoredBox(
                      color: Color(widget.doc.effectiveBackground),
                      child: RawImage(
                        image: image,
                        height: 128,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                pick('Line art', line, (v) => change(() => line = v)),
                pick('Color hints', hints, (v) => change(() => hints = v)),
                _ValueSlider(
                  'Close gaps',
                  gap,
                  0,
                  4,
                  '${gap.round()}',
                  (v) => change(() => gap = v),
                ),
                _ValueSlider(
                  'Ink threshold',
                  threshold,
                  .02,
                  1,
                  '${(threshold * 100).round()}%',
                  (v) => change(() => threshold = v),
                ),
                TextField(
                  controller: hex,
                  decoration: const InputDecoration(
                    labelText: 'Transparent hint color (RGB hex)',
                  ),
                  onChanged: (_) => change(() {}),
                ),
                if (choices.length < 2)
                  const Text(
                    'Create a line art layer and a color hints layer first.',
                  ),
                if (error != null) Text(error!),
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed:
                busy ||
                    line == null ||
                    hints == null ||
                    line == hints ||
                    transparent == null
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      if (preview case final prepared?) {
                        if (!prepared.apply())
                          throw const FormatException(
                            'The drawing changed. Preview again.',
                          );
                        if (context.mounted) Navigator.pop(context, true);
                        return;
                      }
                      final result = await widget.doc.prepareColors(
                        line!,
                        hints!,
                        updateOutput: original == null ? null : widget.index,
                        gap: gap.round(),
                        threshold: threshold,
                        transparentColor: transparent,
                      );
                      if (result == null)
                        throw const FormatException(
                          'The drawing changed. Reopen Colorize.',
                        );
                      if (!mounted) return;
                      final artwork = result.artwork;
                      final scale = math.min(
                        1.0,
                        256 / math.max(artwork.width, artwork.height),
                      );
                      final w = math.max(1, (artwork.width * scale).round());
                      final h = math.max(1, (artwork.height * scale).round());
                      final pixels = await resamplePreview(artwork, w, h, null);
                      if (pixels == null || !mounted) return;
                      final frame = await decodePreviewPixels(pixels, w, h);
                      if (!mounted) {
                        frame.dispose();
                        return;
                      }
                      setState(() {
                        preview = result;
                        image = frame;
                        busy = false;
                      });
                    } catch (e) {
                      if (mounted)
                        setState(() {
                          busy = false;
                          preview = null;
                          image?.dispose();
                          image = null;
                          error = e is FormatException
                              ? e.message
                              : e.toString();
                        });
                    }
                  },
            child: Text(preview == null ? 'Preview' : 'Apply'),
          ),
        ],
      ),
    );
  }
}
