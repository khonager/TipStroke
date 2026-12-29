import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'package:flutter/services.dart';

import 'brush_lab_render.dart';
import 'brush_performance.dart';
import 'tip_icon.dart';

typedef _Choice = ({BrushProbe tip, LabMode mode});

extension on _Choice {
  String get label => mode == LabMode.original
      ? tip.name
      : mode == LabMode.coverage
      ? 'Soft · CPU'
      : 'Soft · Shader';
}

class BrushLab extends StatefulWidget {
  const BrushLab({
    super.key,
    required this.soft,
    required this.tips,
    this.initial,
    this.experiment,
    this.reviewActions,
    this.backToEditing,
  });
  final VoidCallback? backToEditing;
  final BrushProbe soft;
  final List<BrushProbe> tips;
  final String? initial;
  final LabMode? experiment;
  final Widget Function(BrushProbe tip)? reviewActions;
  @override
  State<BrushLab> createState() => _BrushLabState();
}

class _BrushLabState extends State<BrushLab> {
  late final choices = <_Choice>[
    for (final mode in LabMode.values) (tip: widget.soft, mode: mode),
    for (final t in widget.tips) (tip: t, mode: LabMode.original),
  ];
  late final selected = [
    choices
            .where((c) => c.tip.id == widget.initial && c.tip != widget.soft)
            .firstOrNull ??
        choices.first,
    choices[1],
  ];
  final images = List<ui.Image?>.filled(2, null);
  // Store only input. Switching back rebuilds the preview without retaining
  // a separate texture or document for every experiment.
  late LabMode? solo = widget.experiment;
  final _gestures = <LabMode?, List<LabPoint>>{
    null: labCurve(),
    for (final mode in LabMode.values) mode: [],
  };
  final _paths = <LabMode?, String>{null: 'Curve'};
  List<LabPoint> get points => _gestures[solo]!;
  String get path => _paths[solo] ?? 'Gesture';
  set path(String value) => _paths[solo] = value;
  void _switch(LabMode? next) {
    solo = next;
    _restart();
  }

  double split = .5;
  bool dark = false;
  int size = 96;
  int? pointer;
  int generation = 0, painted = 0;
  bool working = false;
  String report = '';
  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    for (final image in images) {
      image?.dispose();
    }
    super.dispose();
  }

  void _restart() {
    generation++;
    painted = 0;
    pointer = null;
    for (int i = 0; i < 2; i++) {
      images[i]?.dispose();
      images[i] = null;
    }
    setState(() {
      report = '';
    });
    _run();
  }

  // Coalesce edits while an asynchronous shader pass is in flight. One pair
  // of pads at a time, with no retained history beyond this gesture.
  Future<void> _run() async {
    if (working || points.isEmpty) return;
    working = true;
    final version = generation;
    final pair = solo == null ? selected.toList() : [choices[solo!.index]];
    final source = points;
    final input = points.toList();
    final ink = dark ? 0xfff0d7b4 : 0xff152647;
    final snapshots = [0, 0];
    final times = [<int>[], <int>[]];
    final pads = [
      for (final c in pair) LabPad(c.tip, c.mode, size.toDouble(), ink),
    ];
    try {
      for (final pad in pads) {
        await pad.prepare();
      }
      int n = 0;
      while (mounted && version == generation) {
        if (n == input.length) {
          if (pointer == null) break;
          await Future<void>.delayed(const Duration(milliseconds: 12));
          input.addAll(source.skip(input.length));
          continue;
        }
        final end = math.min(input.length, n + 2);
        for (int i = 0; i < pair.length; i++) {
          final watch = Stopwatch()..start();
          await pads[i].paint(input.getRange(n, end));
          times[i].add(watch.elapsedMicroseconds);
        }
        n = end;
        if (!mounted || version != generation) return;
        painted = n;
        if (n == input.length || n % 12 == 0) {
          for (int i = 0; i < pair.length; i++) {
            final timer = Stopwatch()..start();
            final next = await pads[i].snapshot();
            snapshots[i] = timer.elapsedMicroseconds;
            if (!mounted || version != generation) {
              next.dispose();
              return;
            }
            images[i]?.dispose();
            images[i] = next;
          }
          setState(() {});
        }
        await Future<void>.delayed(Duration.zero);
        input.addAll(source.skip(input.length));
      }
      if (!mounted || version != generation) return;
      final bytes = <Uint8List>[];
      final notes = <String>[];
      for (int i = 0; i < pair.length; i++) {
        final watch = Stopwatch()..start();
        bytes.add((await images[i]!.toByteData())!.buffer.asUint8List());
        if (!mounted || version != generation) return;
        final t = times[i]..sort();
        final p95 = t[(t.length * .95).ceil() - 1] / 1000;
        final label = pair[i].tip == widget.soft
            ? 'Soft Spray · ' + pair[i].mode.label
            : pair[i].label;
        final snapshot = (snapshots[i] / 1000).toStringAsFixed(2);
        final peak = (t.last / 1000).toStringAsFixed(2);
        final read = watch.elapsedMicroseconds / 1000;
        final mark = bytes.last.any((b) => b != 0) ? '' : ' · no mark';
        notes.add(
          '$label$mark · paint p95 ' +
              p95.toStringAsFixed(2) +
              ' ms · peak $peak ms · snapshot $snapshot ms · readback ' +
              read.toStringAsFixed(2) +
              ' ms',
        );
      }
      if (pair.length == 1) {
        setState(() => report = notes.single);
        return;
      }
      int different = 0, peak = 0;
      for (int i = 0; i < bytes.first.length; i += 4) {
        int delta = 0;
        for (int k = i; k < i + 4; k++) {
          delta = math.max(delta, (bytes[0][k] - bytes[1][k]).abs());
        }
        if (delta > 0) different++;
        peak = math.max(peak, delta);
      }
      setState(() {
        report =
            notes.join('\n') +
            '\n$different pixels differ · max RGBA difference $peak/255';
      });
    } catch (e) {
      if (mounted && version == generation)
        setState(() {
          report = 'Comparison unavailable · $e';
        });
    } finally {
      for (final pad in pads) {
        pad.dispose();
      }
      working = false;
      if (mounted) {
        setState(() {});
        if (version != generation) unawaited(_run());
      }
    }
  }

  void _sample(
    PointerEvent e,
    double scale, {
    bool start = false,
    bool end = false,
  }) {
    if (start) {
      if (pointer != null) return;
      path = 'Gesture';
      points.clear();
      _restart();
      pointer = e.pointer;
    }
    if (pointer != e.pointer) return;
    end = end || points.length >= 255;
    final last = points.lastOrNull;
    points.add((
      p: e.localPosition / scale,
      pressure: end ? last!.pressure : e.pressure.clamp(.01, 1.0),
      tilt: end ? last!.tilt : e.tilt,
      angle: end ? last!.angle : e.orientation,
      start: start,
      end: end,
    ));
    if (end) pointer = null;
    _run();
  }

  Widget _selector(int index) => DropdownButton<_Choice>(
    value: selected[index],
    isExpanded: true,
    items: [
      for (final c in choices)
        DropdownMenuItem(
          value: c,
          child: Text(c.label, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (c) {
      if (c == null) return;
      selected[index] = c;
      if (selected.any((v) => v.tip.isPixel)) size = math.min(size, 32);
      _restart();
    },
  );

  @override
  Widget build(BuildContext context) {
    final pixel = solo == null && selected.any((v) => v.tip.isPixel);
    final paper = dark ? 'dark' : 'light';
    final header =
        'Tip Lab · $path · $paper · 384×240 · $size px · $painted samples';
    return Scaffold(
      appBar: AppBar(
        leading: widget.backToEditing==null ? null : IconButton(
          tooltip:'Back to editing',icon:const TipIcon(Icons.chevron_left),onPressed:widget.backToEditing),
        title: Text(widget.backToEditing==null ? 'Tip Lab' : 'Compare'),
        actions: [
          IconButton(
            tooltip: 'Clear',
            icon: const TipIcon(Icons.clear),
            onPressed: () {
              path = 'Gesture';
              points.clear();
              _restart();
            },
          ),
          IconButton(
            tooltip: 'Switch paper and ink',
            icon: TipIcon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () {
              dark = !dark;
              _restart();
            },
          ),
          IconButton(
            tooltip: 'Copy comparison',
            icon: const TipIcon(Icons.copy),
            onPressed: report.isEmpty
                ? null
                : () => Clipboard.setData(
                    ClipboardData(text: '$header\n$report'),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('A/B'),
                      showCheckmark: false,
                      selected: solo == null,
                      onSelected: (_) => _switch(null),
                    ),
                    for (final mode in LabMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        showCheckmark: false,
                        selected: solo == mode,
                        onSelected: (_) => _switch(mode),
                      ),
                  ],
                ),
                if (solo != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Soft Spray · ' + solo!.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(child: _selector(0)),
                      const SizedBox(width: 16),
                      Expanded(child: _selector(1)),
                    ],
                  ),
                LayoutBuilder(
                  builder: (context, box) {
                    final scale = box.maxWidth / labWidth;
                    return Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) => _sample(e, scale, start: true),
                      onPointerMove: (e) => _sample(e, scale),
                      onPointerUp: (e) => _sample(e, scale, end: true),
                      onPointerCancel: (e) => _sample(e, scale, end: true),
                      child: GestureDetector(
                        onPanStart: (_) {},
                        child: SizedBox(
                          height: labHeight * scale,
                          child: ColoredBox(
                            color: dark
                                ? const Color(0xff17191f)
                                : Colors.white,
                            child: solo != null
                                ? RawImage(
                                    image: images.first,
                                    fit: BoxFit.fill,
                                  )
                                : Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      RawImage(
                                        image: images[1],
                                        fit: BoxFit.fill,
                                      ),
                                      ClipRect(
                                        clipper: _Wipe(split),
                                        child: ColoredBox(
                                          color: dark
                                              ? const Color(0xff17191f)
                                              : Colors.white,
                                          child: RawImage(
                                            image: images[0],
                                            fit: BoxFit.fill,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: box.maxWidth * split,
                                        top: 0,
                                        bottom: 0,
                                        width: 1,
                                        child: ColoredBox(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (solo == null)
                  Row(
                    children: [
                      const Text('A'),
                      Expanded(
                        child: FineSlider(
                          value: split,
                          onChanged: (v) => setState(() => split = v),
                        ),
                      ),
                      const Text('B'),
                    ],
                  ),
                if (solo == null && selected.any((c) => c.tip == widget.soft))
                  Text(
                    'Soft Spray · factory settings',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                Text(
                  solo != null
                      ? 'Draw here to try this version alone. Each version remembers its last stroke while the lab is open.'
                      : 'Draw once, then slide between A and B.',
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final v
                        in pixel
                            ? {1, 8, 16, 32, size}
                            : {16, 32, 96, 512, 1024, 4096, 65536, size})
                      ChoiceChip(
                        label: Text('$v px'),
                        selected: size == v,
                        onSelected: (_) {
                          size = v;
                          _restart();
                        },
                      ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  children: [
                    for (final name in ['Curve', 'Sweep'])
                      FilledButton.tonal(
                        onPressed: () {
                          path = name;
                          points
                            ..clear()
                            ..addAll(labCurve(sweep: name == 'Sweep'));
                          _restart();
                        },
                        child: Text(name),
                      ),
                    TextButton(
                      onPressed: points.isEmpty ? null : _restart,
                      child: const Text('Replay'),
                    ),
                  ],
                ),
                if (working) const LinearProgressIndicator(),
                if (report.isNotEmpty) Text(report),
                if (solo == null && widget.reviewActions != null)
                  for (final tip in selected.map((c) => c.tip).toSet())
                    if (tip != widget.soft && tip.brush != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tip.name),
                        trailing: widget.reviewActions!(tip),
                      ),
                const SizedBox(height: 10),
                Text(
                  '$header\nUp to two samples per batch. Paint includes shader passes. Final readback is separate. Use Curve or Sweep for repeatable timing. Each RGBA pad is 360 KiB. Shader acceleration depends on device.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Wipe extends CustomClipper<Rect> {
  const _Wipe(this.split);
  final double split;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * split, size.height);
  @override
  bool shouldReclip(_Wipe old) => old.split != split;
}
