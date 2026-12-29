import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'color_tools.dart';
import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'font_library.dart';
import 'font_studio.dart';
import 'lettering.dart';
import 'sketch.dart';
import 'text_render.dart';
import 'tip_icon.dart';

typedef TextView = ({Offset origin, Offset unit, Rect area});

enum _Contact { move, rotate, resize, canvas }

class TextTool extends StatefulWidget {
  const TextTool({
    super.key,
    required this.doc,
    required this.colors,
    required this.support,
    required this.view,
    required this.editor,
    required this.start,
    required this.initialSize,
    this.replace,
    this.navigate,
    this.endNavigation,
    this.sampleDrawing,
    this.pick = pickTypefaces,
  });
  final void Function(Offset from, Offset to, double factor, double angle)?
  navigate;
  final VoidCallback? endNavigation;
  final Sketch doc;
  final Directory support;
  final TextView? Function(RenderBox) view;
  final LetterEditor editor;
  final Offset start;
  final double initialSize;
  final ArtistColors colors;
  final int? replace;
  final List<int> Function(int)? sampleDrawing;
  final Future<List<PlatformFile>> Function() pick;
  @override
  State<TextTool> createState() => _TextToolState();
}

class _TextToolState extends State<TextTool> with WidgetsBindingObserver {
  final host = GlobalKey();
  final field = FocusNode();
  late final library = FontLibrary(widget.support);
  late final original = widget.replace == null
      ? null
      : widget.doc.lettering(widget.replace!);
  late final input = TextEditingController(text: original?.text ?? 'Your text');
  late Offset center = original?.center ?? widget.start;
  late double size = original?.size ?? widget.initialSize,
      tracking = original?.tracking ?? 0,
      leading = original?.leading ?? 1.15;
  late bool bold = original?.bold ?? false, italic = original?.italic ?? false;
  late int color = original?.color ?? widget.doc.color,
      align = original?.align ?? 1;
  ArtistFont font = ArtistFont.builtIns.first;
  String search = '', tab = 'Font', filter = 'All';
  bool busy = false, importing = false, preview = true, missing = false;
  String? error;
  ArtistFont? pending;
  List<PlatformFile> files = [];
  TextView? view;
  LetterProof? proof;
  final contacts = <int, Offset>{};
  late _Contact action;
  late Offset startCenter;
  late double handleAngle;
  late double rotation = original?.rotation ?? 0;
  bool moved = false;
  double trackScale = 1, trackAngle = 0;

  void navigate(Offset from, Offset to, double factor, double angle) {
    widget.navigate?.call(from, to, factor, angle);
    final box = host.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final next = widget.view(box);
      if (next != null) setState(() => view = next);
    }
  }

  late Offset handleStart;
  late double handleSize;
  final controls = ScrollController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    input.selection = TextSelection(
      baseOffset: 0,
      extentOffset: input.text.length,
    );
    run(() async {
      await library.load();
      if (original != null) {
        final saved = library.fonts
            .where((f) => f.family == original!.family)
            .firstOrNull;
        if (saved == null) {
          missing = true;
          error = 'Font unavailable. Import it or select a replacement.';
        } else {
          font = saved;
        }
      }
    });
  }

  void measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = host.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final next = widget.view(box);
      if (next != null && next != view) setState(() => view = next);
    });
  }

  @override
  void didChangeMetrics() => measure();
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    proof?.dispose();
    input.dispose();
    controls.dispose();
    field.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (!mounted || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not finish. Check the file and available storage.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  ArtistFont get visible =>
      importing && preview && pending != null ? pending! : font;
  Lettering get draft => Lettering(
    text: input.text,
    family: visible.family,
    center: center,
    size: size,
    color: color,
    bold: bold,
    italic: italic,
    tracking: tracking,
    leading: leading,
    align: align,
    rotation: rotation,
  );
  void done() => run(() async {
    final value = draft;
    final rendered = LetterProof(value);
    try {
      final pixels = await rendered.rasterize(widget.doc);
      if (!mounted) return;
      if (pixels.isEmpty) {
        error = 'Move the text onto the canvas or increase its size.';
        return;
      }
      if (!widget.doc.commitText(value, pixels, replace: widget.replace)) {
        error = 'Cannot save this layer. Check the layer limit or lock.';
        return;
      }
      Navigator.pop(context, true);
    } finally {
      rendered.dispose();
    }
  });
  void choose(ArtistFont f) {
    setState(() {
      font = f;
      missing = false;
      importing = false;
      pending = null;
      error = null;
    });
  }

  void startImport() {
    field.unfocus();
    setState(() {
      importing = true;
      error = null;
      preview = true;
    });
  }

  void browse() => run(() async {
    final selected = await widget.pick();
    if (selected.isEmpty) return;
    files = selected;
    await loadFile(files.first);
  });
  Future<void> loadFile(PlatformFile file) async {
    pending = null;
    pending = await library.preview(file.name, await readTypeface(file));
    preview = true;
  }

  Future<void> studio() async {
    FocusScope.of(context).unfocus();
    final result = await showDialog<ArtistFont>(
      context: context,
      builder: (_) => FontStudio(library: library, editor: widget.editor),
    );
    if (!mounted || result == null) return;
    choose(result);
    setState(() {
      filter = 'Imported';
      search = '';
    });
    if (controls.hasClients) controls.jumpTo(0);
  }

  Widget buttons(
    List<String> labels,
    String selected,
    ValueChanged<String> change,
  ) => Row(
    children: [
      for (final l in labels)
        Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: l == selected
                  ? canvasAccent
                  : Colors.white.withValues(alpha: .05),
              foregroundColor: l == selected ? canvasDesk : Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => change(l),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(l)),
          ),
        ),
    ],
  );
  Widget fontList(bool compact) {
    final faces = library.fonts
        .where(
          (f) =>
              (filter == 'All' ||
                  (filter == 'Favorites'
                      ? library.favorites.contains(f.family)
                      : f.imported)) &&
              f.name.toLowerCase().contains(search.toLowerCase()),
        )
        .toList();
    return Column(
      children: [
        TextField(
          key: ValueKey('query-$filter'),
          decoration: const InputDecoration(
            prefixIcon: TipIcon(Icons.search),
            hintText: 'Search fonts',
            isDense: true,
          ),
          onChanged: (s) => setState(() => search = s),
        ),
        const SizedBox(height: 8),
        buttons(
          ['All', 'Favorites', 'Imported'],
          filter,
          (s) => setState(() {
            filter = s;
            search = '';
          }),
        ),
        const SizedBox(height: 8),
        if (compact)
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: startImport,
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Import font'),
                  ),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: studio,
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Font Studio'),
                  ),
                ),
              ),
            ],
          ),
        if (faces.isEmpty)
          const Padding(
            padding: EdgeInsets.all(14),
            child: Text('No matching fonts'),
          ),
        if (faces.isNotEmpty)
          SizedBox(
            height: math.min(faces.length * 74.0, compact ? 148.0 : 300.0),
            child: ListView.builder(
              key: ValueKey('fonts-$filter'),
              primary: false,
              itemCount: faces.length,
              itemBuilder: (_, i) {
                final f = faces[i],
                    selected = f.family == font.family && !missing;
                return Container(
                  height: 74,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: selected ? canvasAccent : Colors.white10,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    color: selected ? canvasAccent.withValues(alpha: .1) : null,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => choose(f),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.name,
                                  textScaler: TextScaler.noScaling,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  input.text.trim().isEmpty
                                      ? 'Aa'
                                      : input.text.split('\n').first,
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    fontFamily: f.family,
                                    fontSize: 26,
                                    height: 1.2,
                                    color: const Color(0xfffff1cb),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (selected)
                        const TipIcon(
                          Icons.check,
                          color: canvasAccent,
                          size: 18,
                        ),
                      IconButton(
                        tooltip: 'Favorite ${f.name}',
                        onPressed: () async {
                          try {
                            await library.favorite(f.family);
                            if (mounted) setState(() {});
                          } catch (_) {
                            if (mounted)
                              setState(
                                () => error = 'Could not save favorites.',
                              );
                          }
                        },
                        icon: TipIcon(
                          library.favorites.contains(f.family)
                              ? Icons.star
                              : Icons.star_border,
                          color: const Color(0xffffe6af),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        if (!compact)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            leading: const TipIcon(Icons.file_download_outlined),
            title: const Text('Import font'),
            subtitle: const Text('TTF or OTF from Files'),
            trailing: const TipIcon(Icons.chevron_right),
            onTap: startImport,
          ),
        if (!compact)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            leading: const TipIcon(Icons.draw_outlined),
            title: const Text('Font Studio'),
            subtitle: const Text('Draw your own characters'),
            trailing: const TipIcon(Icons.chevron_right),
            onTap: studio,
          ),
      ],
    );
  }

  Widget slider(
    String label,
    double value,
    double low,
    double high,
    ValueChanged<double> set,
    String readout,
  ) {
    final control = Slider(
      value: value.clamp(low, high),
      min: low,
      max: high,
      onChanged: (v) => setState(() => set(v)),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelWidth =
            MediaQuery.textScalerOf(context).scale(14) *
            (label.length + readout.length);
        if (constraints.maxWidth < 130 + labelWidth) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: Text(label)),
                  Text(readout),
                ],
              ),
              control,
            ],
          );
        }
        return Row(
          children: [
            Text(label),
            Expanded(child: control),
            Text(readout),
          ],
        );
      },
    );
  }

  Widget common() => Column(
    children: [
      slider(
        'Size',
        size,
        1,
        math.min(4096, math.max(100, widget.doc.width * .5)).toDouble(),
        (v) => size = v,
        '${size.round()} px',
      ),
      Row(
        children: [
          for (int i = 0; i < 3; i++)
            Expanded(
              child: IconButton(
                tooltip: ['Left', 'Center', 'Right'][i],
                onPressed: () => setState(() => align = i),
                icon: TipIcon(
                  [
                    Icons.format_align_left,
                    Icons.format_align_center,
                    Icons.format_align_right,
                  ][i],
                  color: align == i ? canvasAccent : Colors.white,
                ),
              ),
            ),
          const SizedBox(width: 10),
          IconButton(
            tooltip: 'Text color',
            icon: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white60),
                shape: BoxShape.circle,
                color: Color(color),
              ),
              child: const SizedBox.square(dimension: 28),
            ),
            onPressed: () async {
              final c = await chooseArtistColor(
                context,
                color,
                widget.colors,
                drawn:
                    widget.sampleDrawing?.call(widget.colors.drawingCount) ??
                    const [],
                sampleDrawing: widget.sampleDrawing,
              );
              if (c != null && mounted) setState(() => color = c);
            },
          ),
        ],
      ),
    ],
  );
  Widget inspector(bool compact) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Text',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            tooltip: 'Cancel text',
            onPressed: busy ? null : () => Navigator.pop(context),
            icon: const TipIcon(Icons.close),
          ),
          TextButton(
            onPressed: busy || missing || input.text.trim().isEmpty
                ? null
                : done,
            child: const Text('Done'),
          ),
        ],
      ),
      Flexible(
        child: SingleChildScrollView(
          controller: controls,
          child: Column(
            children: [
              TextField(
                controller: input,
                focusNode: field,
                maxLines: 3,
                minLines: 1,
                maxLength: 4096,
                decoration: const InputDecoration(
                  hintText: 'Your text',
                  prefixIcon: TipIcon(Icons.edit_outlined),
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              buttons(
                ['Font', 'Style', 'Layout'],
                tab,
                (t) => setState(() => tab = t),
              ),
              const SizedBox(height: 8),
              if (tab == 'Font') fontList(compact),
              if (tab == 'Style') ...[
                SwitchListTile(
                  title: const Text('Bold'),
                  value: bold,
                  onChanged: (v) => setState(() => bold = v),
                ),
                SwitchListTile(
                  title: const Text('Italic'),
                  value: italic,
                  onChanged: (v) => setState(() => italic = v),
                ),
              ],
              if (tab == 'Layout') ...[
                slider(
                  'Rotation',
                  rotation,
                  -math.pi,
                  math.pi,
                  (v) => rotation = v,
                  '${(rotation * 180 / math.pi).round()}°',
                ),
                if (rotation != 0)
                  TextButton(
                    onPressed: () => setState(() => rotation = 0),
                    child: const Text('Reset rotation'),
                  ),
                slider(
                  'Tracking',
                  tracking,
                  -.1,
                  .5,
                  (v) => tracking = v,
                  '${(tracking * 100).round()}%',
                ),
                slider(
                  'Line height',
                  leading,
                  .7,
                  2.5,
                  (v) => leading = v,
                  '${(leading * 100).round()}%',
                ),
                TextButton(
                  onPressed: () => setState(
                    () => center = Offset(
                      widget.doc.width / 2,
                      widget.doc.height / 2,
                    ),
                  ),
                  child: const Text('Center on canvas'),
                ),
              ],
              const Divider(),
              common(),
            ],
          ),
        ),
      ),
    ],
  );
  Widget importPanel(bool wide) {
    final list = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final file in files)
          ListTile(
            dense: true,
            leading: const TipIcon(Icons.font_download_outlined),
            title: Text(
              file.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            selected: pending?.filename == file.name,
            trailing: pending?.filename == file.name
                ? const TipIcon(Icons.check)
                : null,
            onTap: () => run(() => loadFile(file)),
          ),
        OutlinedButton.icon(
          onPressed: browse,
          icon: const TipIcon(Icons.folder_open),
          label: const Text('Browse Files…'),
        ),
      ],
    );
    final selection = pending;
    final sample = selection == null
        ? const Padding(
            padding: EdgeInsets.all(14),
            child: Text(
              'Choose TTF or OTF files to try them on your artwork before importing.',
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                selection.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
              Text(
                input.text,
                style: TextStyle(
                  fontFamily: selection.family,
                  fontSize: 36,
                  color: const Color(0xffffefc6),
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'Aa Bb Cc Dd Ee Ff Gg  0123456789',
                style: TextStyle(fontFamily: selection.family, fontSize: 20),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Preview on canvas'),
                value: preview,
                onChanged: (v) => setState(() => preview = v),
              ),
              FilledButton(
                onPressed: () => run(() async {
                  await library.save(selection);
                  if (!mounted) return;
                  choose(selection);
                  setState(() {
                    filter = 'Imported';
                    search = '';
                    files = [];
                  });
                }),
                child: const Text('Import & use'),
              ),
            ],
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Import font',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: 'Cancel import',
              onPressed: busy
                  ? null
                  : () => setState(() {
                      pending = null;
                      importing = false;
                      files = [];
                      error = null;
                    }),
              icon: const TipIcon(Icons.close),
            ),
          ],
        ),
        Flexible(
          child: SingleChildScrollView(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: list),
                      const SizedBox(width: 24),
                      Expanded(child: sample),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [list, sample],
                  ),
          ),
        ),
      ],
    );
  }

  Offset clampCenter(Offset p) => Offset(
    p.dx.clamp(0, widget.doc.width.toDouble()),
    p.dy.clamp(0, widget.doc.height.toDouble()),
  );
  @override
  Widget build(BuildContext context) {
    EditorDisplay.turnsOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final current = view;
    final old = proof;
    final next = proof = LetterProof(draft);
    if (old != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        old.dispose();
      });
    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (_, constraints) {
          measure();
          if (current == null)
            return Stack(
              key: host,
              fit: StackFit.expand,
              children: const [SizedBox.expand()],
            );
          final area = current.area.intersect(
            Rect.fromLTWH(
              0,
              0,
              constraints.maxWidth,
              math.max(0, constraints.maxHeight - keyboard),
            ),
          );
          final scale = current.unit.distance, angle = current.unit.direction;
          if (area.isEmpty || scale <= 0) return SizedBox.expand(key: host);
          final wide = area.width > 690;
          final side =
              wide && !importing || area.height < 330 && area.width > 470;
          final width = side
              ? math.min(398.0, area.width * .48)
              : math.min(importing ? 920.0 : 520.0, area.width);
          final height = side || keyboard > 0 && area.height < 270
              ? math.min(area.height, 830.0)
              : math.min(importing ? 390.0 : 510.0, area.height * .59);
          Offset toDoc(Offset point) {
            final d = (point - current.origin) / scale;
            return Offset.fromDirection(d.direction - angle, d.distance);
          }

          final screen =
              current.origin +
              Offset.fromDirection(
                angle + center.direction,
                center.distance * scale,
              );
          final turnHandle =
              screen +
              Offset.fromDirection(
                angle + rotation - math.pi / 2,
                next.bounds.height * scale / 2 + 34,
              );
          final corner =
              screen +
              Offset.fromDirection(
                angle + rotation + (next.bounds.bottomRight - center).direction,
                (next.bounds.bottomRight - center).distance * scale,
              );
          return Stack(
            key: host,
            fit: StackFit.expand,
            children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  contacts[event.pointer] = event.position;
                  if (contacts.length > 1) {
                    action = _Contact.canvas;
                    moved = true;
                    return;
                  }
                  final point = event.localPosition;
                  moved = false;
                  handleStart = point;
                  handleSize = size;
                  handleAngle = rotation;
                  startCenter = center;
                  final local = toDoc(point) - center;
                  final inside = next.bounds
                      .inflate(6 / scale)
                      .contains(
                        center +
                            Offset.fromDirection(
                              local.direction - rotation,
                              local.distance,
                            ),
                      );
                  action = (turnHandle - point).distance < 22
                      ? _Contact.rotate
                      : (corner - point).distance < 21
                      ? _Contact.resize
                      : inside
                      ? _Contact.move
                      : _Contact.canvas;
                },
                onPointerMove: (event) {
                  final old = contacts[event.pointer];
                  if (old == null) return;
                  final point = event.localPosition;
                  if (!moved && (point - handleStart).distance < 4) return;
                  moved = true;
                  contacts[event.pointer] = event.position;
                  if (contacts.length == 2) {
                    final other = contacts.entries
                        .firstWhere((e) => e.key != event.pointer)
                        .value;
                    final a = old - other, b = event.position - other;
                    if (a.distance > 1 && b.distance > 1) {
                      navigate(
                        (old + other) / 2,
                        (event.position + other) / 2,
                        b.distance / a.distance,
                        b.direction - a.direction,
                      );
                    }
                    return;
                  }
                  if (contacts.length != 1) return;
                  switch (action) {
                    case _Contact.canvas:
                      navigate(old, event.position, 1, 0);
                    case _Contact.move:
                      setState(
                        () => center = clampCenter(
                          startCenter + toDoc(point) - toDoc(handleStart),
                        ),
                      );
                    case _Contact.rotate:
                      final delta =
                          (point - screen).direction -
                          (handleStart - screen).direction;
                      setState(
                        () => rotation = math.atan2(
                          math.sin(handleAngle + delta),
                          math.cos(handleAngle + delta),
                        ),
                      );
                    case _Contact.resize:
                      setState(
                        () => size =
                            (handleSize *
                                    (point - screen).distance /
                                    math.max(
                                      1,
                                      (handleStart - screen).distance,
                                    ))
                                .clamp(1, 4096),
                      );
                  }
                },
                onPointerUp: (event) {
                  if (contacts.remove(event.pointer) == null ||
                      contacts.isNotEmpty)
                    return;
                  if (moved) {
                    if (action == _Contact.canvas) widget.endNavigation?.call();
                  } else if (action == _Contact.move && !importing) {
                    field.requestFocus();
                  } else if (action == _Contact.canvas) {
                    field.unfocus();
                    setState(
                      () => center = clampCenter(toDoc(event.localPosition)),
                    );
                  }
                },
                onPointerCancel: (event) => contacts.remove(event.pointer),
                onPointerPanZoomStart: (_) {
                  trackScale = 1;
                  trackAngle = 0;
                },
                onPointerPanZoomUpdate: (event) {
                  final focus = event.position + event.pan;
                  navigate(
                    focus - event.panDelta,
                    focus,
                    event.scale / trackScale,
                    event.rotation - trackAngle,
                  );
                  trackScale = event.scale;
                  trackAngle = event.rotation;
                },
                onPointerPanZoomEnd: (_) => widget.endNavigation?.call(),
                child: CustomPaint(
                  key: const ValueKey('text-proof'),
                  painter: _ProofPainter(current, next, widget.doc),
                ),
              ),
              Positioned(
                left: turnHandle.dx - 14,
                top: turnHandle.dy - 14,
                child: IgnorePointer(
                  child: Semantics(
                    label: 'Rotate text',
                    child: const DecoratedBox(
                      key: ValueKey('text-rotation-handle'),
                      decoration: BoxDecoration(
                        color: canvasAccent,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox.square(
                        dimension: 28,
                        child: TipIcon(
                          Icons.rotate_right,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: side ? area.top : null,
                bottom: side ? null : constraints.maxHeight - area.bottom,
                right:
                    constraints.maxWidth -
                    area.right +
                    (side ? 0 : (area.width - width) / 2),
                width: width,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: height),
                  child: ChromeIsland(
                    key: ValueKey(importing ? 'font-import' : 'text-panel'),
                    child: Material(
                      color: const Color(0xb3222328),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(13, 4, 13, 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (busy) const LinearProgressIndicator(),
                            if (error != null)
                              Text(
                                error!,
                                style: const TextStyle(color: canvasAccent),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            Flexible(
                              child: IgnorePointer(
                                ignoring: busy,
                                child: importing
                                    ? importPanel(width > 600)
                                    : inspector(height < 550),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProofPainter extends CustomPainter {
  _ProofPainter(this.view, this.proof, this.doc);
  final TextView view;
  final LetterProof proof;
  final Sketch doc;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = view.unit.distance;
    canvas.save();
    canvas.translate(view.origin.dx, view.origin.dy);
    canvas.rotate(view.unit.direction);
    canvas.scale(scale);
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble()),
    );
    proof.paint(canvas);
    canvas.restore();
    proof.orient(canvas);
    final rect = proof.bounds;
    canvas.drawLine(
      rect.topCenter,
      rect.topCenter - Offset(0, 34 / scale),
      Paint()
        ..color = canvasAccent
        ..strokeWidth = 1.5 / scale,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 / scale
        ..color = canvasAccent,
    );
    for (final pt in [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      final radius = (pt == rect.bottomRight ? 8 : 4) / scale;
      canvas.drawCircle(
        pt,
        radius + 1.5 / scale,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(pt, radius, Paint()..color = canvasAccent);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ProofPainter old) => true;
}
