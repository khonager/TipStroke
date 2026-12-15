import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';
import 'export_destination.dart';
import 'gallery_thumbnail.dart';
import 'sketch.dart';
import 'sketch_store.dart';
import 'tip_icon.dart';
import 'vector_art.dart';

enum _Tool {
  select('Select and edit points', Icons.near_me_outlined),
  pen('Freehand', Icons.edit_outlined),
  line('Line', Icons.show_chart),
  oval('Ellipse', Icons.circle_outlined),
  rect('Rounded rectangle', Icons.crop_square),
  pan('Pan and zoom', Icons.pan_tool_outlined);

  const _Tool(this.label, this.icon);
  final String label;
  final IconData icon;
}

Future<ByteData> renderVector(
  VectorFrame frame,
  int pixels,
  ui.ImageByteFormat format,
) async {
  final recorder = ui.PictureRecorder();
  final scale = pixels / frame.size.longestSide;
  final canvas = Canvas(recorder)..scale(scale);
  frame.paint(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    math.max(1, (frame.size.width * scale).round()),
    math.max(1, (frame.size.height * scale).round()),
  );
  picture.dispose();
  try {
    return (await image.toByteData(format: format))!;
  } finally {
    image.dispose();
  }
}

// Refresh the raster cover from geometry only during autosave, never during a drag.
Future<Sketch> vectorCover(List<String> frames, VectorFrame first) async {
  final raw = await renderVector(
    first,
    512,
    ui.ImageByteFormat.rawStraightRgba,
  );
  final scale = 512 / first.size.longestSide;
  final w = (first.size.width * scale).round(),
      h = (first.size.height * scale).round();
  final doc = Sketch(width: w, height: h)..vectorFrames = frames;
  final image = doc.snapshotForDisk();
  final tiles = image.layers.first.tiles;
  const side = Sketch.tileSize;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final rgba = raw.getUint32((y * w + x) * 4);
      if (rgba & 255 == 0) continue;
      final key = (y ~/ side) * (Sketch.maxDimension ~/ side) + x ~/ side;
      final tile = tiles[key] ??= Uint32List(Sketch.tilePixels);
      tile[y % side * side + x % side] = (rgba >>> 8) | ((rgba & 255) << 24);
    }
  }
  doc.restoreFromDisk(image);
  return doc;
}

class VectorEditor extends StatefulWidget {
  const VectorEditor({
    super.key,
    required this.store,
    required this.doc,
    required this.title,
  });
  final SketchStore store;
  final Sketch doc;
  final String title;
  @override
  State<VectorEditor> createState() => _VectorEditorState();
}

typedef _State = ({List<VectorFrame> frames, int index});

class _VectorEditorState extends State<VectorEditor>
    with WidgetsBindingObserver {
  late List<VectorFrame> frames;
  int index = 0, selected = -1, node = -1;
  VectorFrame get frame => frames[index];
  VectorMark? get mark => selected < 0 ? null : frame.marks[selected];
  final undo = <_State>[], redo = <_State>[];
  _State get current => (frames: List.of(frames), index: index);
  _Tool tool = _Tool.pen;
  Color color = const Color(0xff171c29);
  double width = 5, scale = 1;
  bool filled = false, busy = false;
  final view = TransformationController();
  final update = ValueNotifier(0);
  VectorMark? draft;
  Offset? start;
  int? pointer;
  Timer? timer, play;
  int revision = 0, saved = 0;
  Future<void>? pending;
  String? failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      frames = widget.doc.vectorFrames!
          .map((s) => VectorFrame.parse(s))
          .toList();
      if (frames.isEmpty) throw const FormatException('No frames');
    } catch (_) {
      failure =
          'Could not read the vector artwork. The original file is unchanged.';
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    play?.cancel();
    view.dispose();
    update.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && saved != revision)
      flush().catchError(report);
  }

  void report(Object e) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is FormatException
                ? e.message
                : 'Could not finish the file operation. Please retry.',
          ),
        ),
      );
  }

  Future<void> flush() async {
    timer?.cancel();
    while (pending != null) {
      await pending;
    }
    if (saved == revision) return;
    final target = revision, first = frames.first;
    final sources = frames.map((f) => f.svg()).toList();
    if (sources.any((s) => s.length > 4000000) ||
        frames.any(
          (f) =>
              f.marks.length > 2000 ||
              f.marks.fold<int>(0, (n, m) => n + m.points.length) > 100000,
        )) {
      throw const FormatException(
        'Frame too complex to save. Undo or simplify this frame.',
      );
    }
    final work = () async {
      final doc = await vectorCover(sources, first);
      await widget.store.save(doc);
      saved = target;
      try {
        await saveGalleryThumbnail(doc, widget.store.file);
      } catch (e) {
        debugPrint('Vector cover: $e');
      }
    }();
    pending = work;
    try {
      await work;
    } finally {
      pending = null;
    }
  }

  void dirty() {
    revision++;
    timer?.cancel();
    timer = Timer(
      const Duration(milliseconds: 700),
      () => flush().catchError(report),
    );
  }

  void commit(VoidCallback change) {
    undo.add(current);
    if (undo.length > 48) undo.removeAt(0);
    redo.clear();
    setState(change);
    dirty();
  }

  void history(List<_State> from, List<_State> to) {
    to.add(current);
    final state = from.removeLast();
    setState(() {
      frames = state.frames;
      index = state.index;
      selected = -1;
    });
    dirty();
  }

  void edit(void Function(List<VectorMark>) change) {
    commit(() {
      final next = VectorFrame(frame.size, frame.marks);
      change(next.marks);
      frames[index] = next;
    });
  }

  void down(PointerDownEvent e) {
    if (pointer != null || busy || play != null || tool == _Tool.pan) return;
    pointer = e.pointer;
    final p = start = e.localPosition / scale;
    final slop = 13 / scale / view.value.getMaxScaleOnAxis();
    if (tool == _Tool.select) {
      node = -1;
      double best = slop;
      if (mark != null) {
        for (int i = 0; i < mark!.points.length; i++) {
          final d = (mark!.points[i] - p).distance;
          if (d < best) {
            best = d;
            node = i;
          }
        }
      }
      if (node < 0)
        selected = frame.marks.lastIndexWhere((m) => m.hit(p, slop));
      if (mark != null) {
        draft = mark!.copy();
        color = mark!.stroke ?? mark!.fill ?? color;
        width = mark!.width.clamp(.25, 64);
        filled = mark!.stroke == null && mark!.fill != null;
      }
    } else {
      selected = -1;
      final solid = filled && tool != _Tool.line;
      draft = VectorMark(
        stroke: solid ? null : color,
        fill: solid ? color : null,
        width: width,
      )..moveTo(p.dx, p.dy);
    }
    setState(() {});
  }

  void drag(PointerEvent e) {
    if (pointer != e.pointer || draft == null) return;
    final p = e.localPosition / scale, d = draft!;
    switch (tool) {
      case _Tool.select:
        for (int i = 0; i < d.points.length; i++) {
          if (node < 0 ||
              (mark!.points[node] - mark!.points[i]).distanceSquared < 1e-10)
            d.points[i] = mark!.points[i] + (p - start!);
        }
      case _Tool.pen:
        if ((d.points.last - p).distance * scale >= 1 &&
            d.points.length < 16000)
          d.lineTo(p.dx, p.dy);
      case _Tool.line:
        if (d.points.length == 1) {
          d.lineTo(p.dx, p.dy);
        } else {
          d.points[1] = p;
        }
      case _Tool.oval:
      case _Tool.rect:
        final rect = Rect.fromPoints(start!, p);
        if (rect.isEmpty) return;
        d.commands.clear();
        d.points.clear();
        writeSvgPathDataToPath(
          tool == _Tool.oval
              ? ovalData(rect)
              : boxData(rect, rect.shortestSide * .16),
          d,
        );
      case _Tool.pan:
        return;
    }
    update.value++;
  }

  void end(PointerEvent e, {bool cancel = false}) {
    if (pointer != e.pointer) return;
    final d = draft;
    final moved = (start! - e.localPosition / scale).distance > .01;
    if (!cancel && moved) drag(e);
    pointer = null;
    draft = null;
    if (cancel ||
        d == null ||
        d.points.length < 2 ||
        tool == _Tool.select && !moved) {
      setState(() {});
      return;
    }
    edit((list) {
      if (tool == _Tool.select) {
        list[selected] = d;
      } else {
        list.add(d);
      }
    });
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      report(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> leave() async {
    play?.cancel();
    play = null;
    await flush();
    if (mounted) Navigator.pop(context);
  }

  void insertFigure() {
    edit((list) {
      selected = list.length;
      list.add(stickFigure(frame.size, color, width));
      tool = _Tool.select;
    });
  }

  void interpolate() {
    try {
      final added = [
        for (int i = 1; i <= 5; i++)
          betweenPoses(frames[index - 1], frame, i / 6),
      ];
      commit(() {
        frames.insertAll(index, added);
        index += added.length;
        selected = -1;
      });
    } on FormatException catch (e) {
      report(e);
    }
  }

  Future<void> importSvg() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return;
    final buf = BytesBuilder(copy: false);
    await for (final part in file.readAsByteStream()) {
      if (buf.length + part.length > 4000000)
        throw const FormatException('Choose an SVG up to 4 MB.');
      buf.add(part);
    }
    final added = VectorFrame.parse(
      utf8.decode(buf.takeBytes()),
      fit: frame.size,
    );
    if (added.marks.isEmpty)
      throw const FormatException('No paths in this SVG.');
    if (!mounted) return;
    edit((list) {
      selected = list.length;
      list.addAll(added.marks);
      tool = _Tool.select;
    });
  }

  Future<void> export(String kind) async {
    final name = exportBaseName(widget.title);
    if (kind == 'svg' || kind == 'motion') {
      final svg = kind == 'svg' ? frame.svg() : animatedSvg(frames);
      await deliverExport(
        context,
        ExportDestination.files,
        '$name.svg',
        utf8.encode(svg),
        'image/svg+xml',
      );
    } else {
      final bytes = await renderVector(
        frame,
        int.parse(kind),
        ui.ImageByteFormat.png,
      );
      if (mounted)
        await deliverExport(
          context,
          ExportDestination.files,
          '$name-$kind.png',
          Uint8List.sublistView(bytes),
          'image/png',
        );
    }
  }

  void playback() {
    setState(() {
      selected = -1;
      if (play != null) {
        play!.cancel();
        play = null;
        return;
      }
      play = Timer.periodic(
        const Duration(milliseconds: 83),
        (_) => setState(() => index = (index + 1) % frames.length),
      );
    });
  }

  Future<void> hexColor() async {
    var hex = (color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0');
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final valid = RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(hex);
          return AlertDialog(
            title: const Text('Ink color'),
            content: TextFormField(
              initialValue: hex,
              decoration: const InputDecoration(
                labelText: 'Hex color',
                prefixText: '#',
              ),
              autofocus: true,
              onChanged: (s) => set(() => hex = s.trim().replaceFirst('#', '')),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(ctx, int.parse(hex, radix: 16))
                    : null,
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
    if (value != null && mounted) {
      setState(() => color = Color(0xff000000 | value));
      restyle();
    }
  }

  void restyle({bool changeMode = false}) {
    if (mark == null) return;
    final changed = mark!.copy()
      ..stroke = filled ? null : color
      ..fill = filled
          ? color
          : changeMode
          ? null
          : mark!.fill
      ..width = width;
    edit((list) => list[selected] = changed);
  }

  Widget button(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool active = false,
  }) => IconButton(
    tooltip: label,
    icon: TipIcon(icon),
    onPressed: action,
    color: active ? Theme.of(context).colorScheme.primary : null,
  );
  @override
  Widget build(BuildContext context) {
    if (failure != null)
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(failure!)),
      );
    final idle = pointer == null && play == null;
    final screen = MediaQuery.sizeOf(context);
    final compact = screen.height < 500 && screen.width >= 560;
    final sheet = Expanded(
      child: InteractiveViewer(
        transformationController: view,
        panEnabled: tool == _Tool.pan,
        scaleEnabled: tool == _Tool.pan,
        maxScale: 24,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: AspectRatio(
              aspectRatio: frame.size.aspectRatio,
              child: LayoutBuilder(
                builder: (_, constraints) {
                  scale = constraints.maxWidth / frame.size.width;
                  return Listener(
                    key: const ValueKey('vector-canvas'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: down,
                    onPointerMove: drag,
                    onPointerUp: end,
                    onPointerCancel: (e) => end(e, cancel: true),
                    child: CustomPaint(painter: _VectorPainter(this)),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final controls = <Widget>[
      if (tool == _Tool.select)
        SizedBox(
          height: 48,
          child: mark == null || !idle
              ? const Center(
                  child: Text("Select a shape to move it or edit points"),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      button(
                        'Move behind',
                        Icons.flip_to_back,
                        selected == 0
                            ? null
                            : () => edit((l) {
                                l.insert(0, l.removeAt(selected));
                                selected = 0;
                              }),
                      ),
                      button(
                        'Move in front',
                        Icons.flip_to_front,
                        selected == frame.marks.length - 1
                            ? null
                            : () => edit((l) {
                                l.add(l.removeAt(selected));
                                selected = l.length - 1;
                              }),
                      ),
                      button(
                        'Duplicate shape',
                        Icons.copy,
                        () => edit((l) {
                          final clone = mark!.copy();
                          for (int i = 0; i < clone.points.length; i++) {
                            clone.points[i] += const Offset(8, 8);
                          }
                          l.add(clone);
                          selected = l.length - 1;
                        }),
                      ),
                      button(
                        'Delete shape',
                        Icons.delete_outline,
                        () => edit((l) {
                          l.removeAt(selected);
                          selected = -1;
                        }),
                      ),
                    ],
                  ),
                ),
        ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final t in _Tool.values)
              button(
                t.label,
                t.icon,
                idle
                    ? () => setState(() {
                        tool = t;
                        selected = -1;
                      })
                    : null,
                active: tool == t,
              ),
            button(
              'Solid fill',
              Icons.format_color_fill,
              idle
                  ? () {
                      setState(() => filled = !filled);
                      restyle(changeMode: true);
                    }
                  : null,
              active: filled,
            ),
          ],
        ),
      ),
      Row(
        children: [
          const SizedBox(width: 12),
          PopupMenuButton<Color>(
            tooltip: 'Ink color',
            enabled: idle,
            onSelected: (v) {
              if (v == Colors.transparent) {
                hexColor();
                return;
              }
              setState(() => color = v);
              restyle();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: Colors.transparent,
                child: Text('Hex color…'),
              ),
              for (final c in [
                0xff171c29,
                0xffffffff,
                0xffec6052,
                0xffffac36,
                0xff18996a,
                0xff146ce3,
                0xff873dd7,
                0xfff34693,
              ])
                PopupMenuItem(
                  value: Color(c),
                  child: Container(height: 32, color: Color(c)),
                ),
            ],
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.grey),
              ),
            ),
          ),
          Expanded(
            child: Slider(
              value: width,
              min: .25,
              max: 64,
              onChanged: idle ? (v) => setState(() => width = v) : null,
              onChangeEnd: (_) => restyle(),
            ),
          ),
          Text(width.toStringAsFixed(1)),
          const SizedBox(width: 14),
          if (tool == _Tool.pan)
            button(
              'Fit canvas',
              Icons.fit_screen,
              () => view.value = Matrix4.identity(),
            ),
        ],
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            button(
              play == null ? 'Play frames' : 'Pause',
              play == null ? Icons.play_arrow : Icons.pause,
              frames.length > 1 && pointer == null ? playback : null,
            ),
            button(
              'Previous frame',
              Icons.chevron_left,
              idle && index > 0
                  ? () => setState(() {
                      index--;
                      selected = -1;
                    })
                  : null,
            ),
            Text('${index + 1} / ${frames.length}'),
            button(
              'Next frame',
              Icons.chevron_right,
              idle && index + 1 < frames.length
                  ? () => setState(() {
                      index++;
                      selected = -1;
                    })
                  : null,
            ),
            button(
              'Duplicate pose',
              Icons.add_box_outlined,
              idle && frames.length < 240
                  ? () => commit(() {
                      frames.insert(index + 1, frame.copy());
                      index++;
                      selected = -1;
                    })
                  : null,
            ),
            button(
              'Remove frame',
              Icons.indeterminate_check_box_outlined,
              idle && frames.length > 1
                  ? () => commit(() {
                      frames.removeAt(index);
                      index = math.min(index, frames.length - 1);
                      selected = -1;
                    })
                  : null,
            ),
          ],
        ),
      ),
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) run(leave);
      },
      child: AbsorbPointer(
        absorbing: busy,
        child: Scaffold(
          appBar: AppBar(
            leading: button(
              'Save and close',
              Icons.arrow_back,
              () => run(leave),
            ),
            title: Text(widget.title, overflow: TextOverflow.ellipsis),
            actions: [
              button(
                'Undo',
                Icons.undo,
                idle && undo.isNotEmpty ? () => history(undo, redo) : null,
              ),
              button(
                'Redo',
                Icons.redo,
                idle && redo.isNotEmpty ? () => history(redo, undo) : null,
              ),
              PopupMenuButton<String>(
                tooltip: 'Vector files',
                enabled: idle,
                onSelected: (v) {
                  if (v == 'figure') return insertFigure();
                  if (v == 'tween') return interpolate();
                  run(v == 'import' ? importSvg : () => export(v));
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'figure',
                    child: Text('Insert stick figure'),
                  ),
                  if (index > 0 && frames.length <= 235)
                    const PopupMenuItem(
                      value: 'tween',
                      child: Text('Add 5 in-between frames'),
                    ),
                  const PopupMenuItem(
                    value: 'import',
                    child: Text('Import SVG paths'),
                  ),
                  const PopupMenuItem(value: 'svg', child: Text('Export SVG')),
                  if (frames.length > 1)
                    const PopupMenuItem(
                      value: 'motion',
                      child: Text('Animated SVG · 12 fps'),
                    ),
                  for (final n in [64, 128, 256, 512, 1024, 2048, 4096])
                    PopupMenuItem(
                      value: '$n',
                      child: Text('Transparent PNG · $n px'),
                    ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (busy) const LinearProgressIndicator(),
                if (compact)
                  Expanded(
                    child: Row(
                      children: [
                        sheet,
                        SizedBox(
                          width: 336,
                          child: SingleChildScrollView(
                            child: Column(children: controls),
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  if (tool == _Tool.select) controls.first,
                  sheet,
                  ...controls.skip(tool == _Tool.select ? 1 : 0),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VectorPainter extends CustomPainter {
  _VectorPainter(this.editor) : super(repaint: editor.update);
  final _VectorEditorState editor;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(Colors.white, BlendMode.src);
    final scale = size.width / editor.frame.size.width;
    canvas.scale(scale);
    if (editor.index > 0 && editor.play == null) {
      canvas.saveLayer(
        Offset.zero & editor.frame.size,
        Paint()..color = const Color(0x23000000),
      );
      editor.frames[editor.index - 1].paint(canvas);
      canvas.restore();
    }
    final marks = editor.frame.marks;
    for (int i = 0; i < marks.length; i++) {
      (editor.selected == i ? editor.draft ?? marks[i] : marks[i]).paint(
        canvas,
      );
    }
    if (editor.selected < 0) editor.draft?.paint(canvas);
    final chosen = editor.selected < 0 ? null : editor.draft ?? editor.mark;
    if (chosen != null) {
      final r = 4 / (scale * editor.view.value.getMaxScaleOnAxis());
      final rim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .45
        ..color = const Color(0xff2168de);
      final fill = Paint()..color = Colors.white;
      canvas.drawRect(chosen.path.getBounds(), rim);
      for (final p in chosen.points) {
        canvas.drawCircle(p, r, fill);
        canvas.drawCircle(p, r, rim);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VectorPainter old) => true;
}
