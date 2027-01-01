import 'dart:io';
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/services.dart';
import 'canvas_presets.dart';
import 'paper_size_browser.dart';
import 'sketch.dart';

import 'page_book.dart';

typedef NewDrawing = ({String name, int width, int height, PageLayout? layout});

Future<NewDrawing?> showNewDrawingDialog(
  BuildContext context,
  Directory root, {
  Future<void> Function()? fromImage,
  Future<void> Function(NewDrawing)? fromVector,
  Future<void> Function(NewDrawing)? standalonePrototype,
  Future<void> Function(String, {required bool adaptive})? fromHybrid,
  String hybridTitle = 'Hybrid canvas',
  String adaptiveTitle = 'Adaptive Hybrid',
  bool prototypeOnly = false,
}) async {
  final display = View.of(context).physicalSize;
  final presets = CanvasPresets(File('${root.path}/canvas-presets.json'));
  final budget = await CanvasPresets.layerMemoryAllowance() ?? 32 * 1024 * 1024;
  final builtIns = CanvasPresets.standard(display, budget);
  await presets.load();
  if (!context.mounted) return null;
  bool imageRequested = false, vectorRequested = false, prototypeRequested = false;
  ({String name, bool adaptive})? hybridRequested;
  final choice = await showDialog<NewDrawing>(
    context: context,
    builder: (dialog) => _NewDrawingDialog(
      presets,
      builtIns,
      budget,
      prototypeOnly: prototypeOnly,
      hybridTitle: hybridTitle,
      adaptiveTitle: adaptiveTitle,
      onHybrid: fromHybrid == null
          ? null
          : (choice) => hybridRequested = choice,
      onPrototype: standalonePrototype == null ? null : () => prototypeRequested = true,
      onVector: fromVector == null ? null : () => vectorRequested = true,
      fromImage: fromImage == null
          ? null
          : () {
              imageRequested = true;
              Navigator.pop(dialog);
            },
    ),
  );
  if (imageRequested && context.mounted) await fromImage!();
  if (hybridRequested != null && context.mounted) {
    await fromHybrid!(
      hybridRequested!.name,
      adaptive: hybridRequested!.adaptive,
    );
    return null;
  }
  if (prototypeRequested && choice != null && context.mounted) {
    await standalonePrototype!(choice);
    return null;
  }
  if (vectorRequested && choice != null && context.mounted) {
    await fromVector!(choice);
    return null;
  }
  return choice;
}

class _NewDrawingDialog extends StatefulWidget {
  const _NewDrawingDialog(
    this.preferences,
    this.builtIns,
    this.budget, {
    this.fromImage,
    this.onVector,
    this.onPrototype,
    this.onHybrid,
    required this.hybridTitle,
    required this.adaptiveTitle,
    required this.prototypeOnly,
  });
  final int budget;
  final VoidCallback? fromImage, onVector, onPrototype;
  final bool prototypeOnly;
  final ValueChanged<({String name, bool adaptive})>? onHybrid;
  final String hybridTitle, adaptiveTitle;
  final CanvasPresets preferences;
  final List<DrawingPreset> builtIns;
  @override
  State<_NewDrawingDialog> createState() => _NewDrawingState();
}

class _NewDrawingState extends State<_NewDrawingDialog> {
  final name = TextEditingController(text: 'Untitled')
    ..selection = const TextSelection(baseOffset: 0, extentOffset: 8);
  final width = TextEditingController(),
      height = TextEditingController(),
      presetName = TextEditingController();
  PageLayout? pageLayout;
  bool vector = false;
  String? hybridKind;
  bool get hybrid => hybridKind != null;
  bool get adaptive => hybridKind == 'adaptive';
  String get hybridTitle =>
      adaptive ? widget.adaptiveTitle : widget.hybridTitle;
  // The separate compatibility dialog retains standalone boards and books.
  bool get standalone => widget.onPrototype != null;
  late bool prototype = widget.prototypeOnly || standalone;
  static const ratios = {
    'Square · 1:1': (width: 512, height: 512),
    'Landscape · 16:9': (width: 512, height: 288),
    'Portrait · 9:16': (width: 288, height: 512),
    'Landscape · 4:3': (width: 512, height: 384),
    'Portrait · 3:4': (width: 384, height: 512),
  };
  String ratio = ratios.keys.first;
  late String? selected;
  String? error;
  bool saving = false;
  CanvasPresets get prefs => widget.preferences;
  List<DrawingPreset> get options => [...widget.builtIns, ...prefs.custom];

  @override
  void initState() {
    super.initState();
    choose(
      options.firstWhere(
        (p) => p.name == prefs.defaultName,
        orElse: () => widget.builtIns[1],
      ),
    );
  }

  void choose(DrawingPreset p) {
    selected = p.name;
    width.text = p.width.toString();
    height.text = p.height.toString();
    presetName.clear();
  }

  CanvasSize? get size {
    final w = int.tryParse(width.text), h = int.tryParse(height.text);
    if (w == null || h == null || w < 1 || h < 1 || w > 8192 || h > 8192)
      return null;
    return (width: w, height: h);
  }

  String layerEstimate(CanvasSize size) {
    const edge = Sketch.tileSize;
    final columns = (size.width + edge - 1) ~/ edge;
    final rows = (size.height + edge - 1) ~/ edge;
    final bytes = columns * rows * Sketch.tilePixels * 4;
    final count = (widget.budget * 6 ~/ bytes - 2).clamp(1, Sketch.maxLayers);
    return 'Estimated $count fully painted ${count == 1 ? 'layer' : 'layers'} · empty tiles use less memory';
  }

  Future<void> persist(VoidCallback change, {VoidCallback? onSaved}) async {
    final oldCustom = [...prefs.custom], oldPins = [...prefs.favorites];
    final oldDefault = prefs.defaultName, oldSelected = selected;
    setState(() {
      saving = true;
      error = null;
      change();
    });
    try {
      await prefs.save();
      if (mounted) onSaved?.call();
    } on FileSystemException catch (e) {
      prefs.custom
        ..clear()
        ..addAll(oldCustom);
      prefs.favorites
        ..clear()
        ..addAll(oldPins);
      prefs.defaultName = oldDefault;
      selected = oldSelected;
      error = e.message;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    for (final c in [name, width, height, presetName]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dims = vector ? ratios[ratio] : size, item = selected;
    final label = presetName.text.trim().isNotEmpty
        ? presetName.text.trim()
        : '${dims?.width} × ${dims?.height}';
    final screen = MediaQuery.sizeOf(context);
    final shortLandscape = screen.width >= 560 && screen.height < 500;
    final nameField = TextField(
      controller: name,
      maxLength: 120,
      decoration: InputDecoration(
        labelText: prototype ? 'Prototype name' : 'Drawing name',
        counterText: '',
      ),
      onChanged: (_) => setState(() {}),
    );
    final browser = PaperSizeBrowser(
      presets: options,
      selectedName: item,
      customSize: dims,
      onSelected: saving ? null : (p) => setState(() => choose(p)),
    );
    final fields = LayoutBuilder(
      builder: (context, constraints) {
        final capacity = ((constraints.maxWidth + 8) / 112).floor().clamp(0, 8);
        final byName = {for (final preset in options) preset.name: preset};
        final pinned = [
          for (final name in prefs.favorites)
            if (byName[name] case final preset?) preset,
        ];
        final visible = pinned.take(capacity).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (visible.isNotEmpty)
              Row(
                spacing: 8,
                children: [
                  for (final preset in visible)
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                        ),
                        onPressed: saving
                            ? null
                            : () => setState(() => choose(preset)),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              preset.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${preset.width} × ${preset.height}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final field in [('Width', width), ('Height', height)])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: TextField(
                        controller: field.$2,
                        enabled: !saving,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration(
                          labelText: field.$1,
                          suffixText: 'px',
                        ),
                        onChanged: (_) => setState(() {
                          selected = null;
                        }),
                      ),
                    ),
                  ),
              ],
            ),
            if (dims == null)
              const Text('Choose 1–8192 pixels per side.')
            else
              Text(
                layerEstimate(dims),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (item == null && dims != null) ...[
              TextField(
                controller: presetName,
                enabled: !saving,
                maxLength: 64,
                decoration: const InputDecoration(
                  labelText: 'Preset name (optional)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextButton(
                onPressed: saving || options.any((p) => p.name == label)
                    ? null
                    : () => persist(() {
                        prefs.custom.add((
                          name: label,
                          width: dims.width,
                          height: dims.height,
                        ));
                        selected = label;
                      }),
                child: const Text('Save as preset'),
              ),
            ],
            if (item != null)
              Wrap(
                alignment: WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: saving || prefs.defaultName == item
                        ? null
                        : () => persist(() {
                            prefs.defaultName = item;
                          }),
                    child: Text(
                      prefs.defaultName == item
                          ? 'Default size'
                          : 'Set as default',
                    ),
                  ),
                  IconButton(
                    tooltip: prefs.favorites.contains(item)
                        ? 'Unpin preset'
                        : pinned.length >= capacity
                        ? 'Shortcut row full'
                        : 'Pin preset',
                    icon: TipIcon(
                      prefs.favorites.contains(item)
                          ? Icons.star
                          : Icons.star_border,
                    ),
                    onPressed:
                        saving ||
                            (!prefs.favorites.contains(item) &&
                                pinned.length >= capacity)
                        ? null
                        : () => persist(() {
                            if (!prefs.favorites.remove(item))
                              prefs.favorites.add(item);
                          }),
                  ),
                  if (prefs.custom.any((p) => p.name == item))
                    IconButton(
                      tooltip: 'Delete preset',
                      icon: const TipIcon(Icons.delete_outline),
                      onPressed: saving
                          ? null
                          : () => persist(() {
                              prefs.custom.removeWhere((p) => p.name == item);
                              prefs.favorites.remove(item);
                              if (prefs.defaultName == item)
                                prefs.defaultName = 'Max one-layer square';
                            }, onSaved: () => choose(widget.builtIns.first)),
                    ),
                ],
              ),
            if (pinned.isNotEmpty)
              Text(
                '${visible.length} / $capacity shortcuts${pinned.length > capacity ? ' · More appear when there is room' : ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (error != null) Text(error!),
          ],
        );
      },
    );
    final projectKind = DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue:
          hybridKind ??
          (prototype
              ? 'prototype'
              : vector
              ? 'vector'
              : pageLayout?.name ?? 'single'),
      decoration: InputDecoration(
        labelText: standalone ? 'Standalone format' : 'Canvas type',
        helperText: standalone
            ? 'For a spatial storyboard or a dedicated page book.'
            : 'Choose a view and direction inside the editor.',
        helperMaxLines: 2,
      ),
      items: [
        if (!standalone) const DropdownMenuItem(value: 'single', child: Text('Pixel canvas')),
        if (widget.onHybrid != null) ...[
          const DropdownMenuItem(value: 'hybrid', child: Text('Hybrid · open canvas')),
          const DropdownMenuItem(
            value: 'adaptive',
            child: Text('Adaptive Hybrid'),
          ),
        ],
        if (standalone || widget.prototypeOnly)
          const DropdownMenuItem(value: 'prototype', child: Text('Prototype · linked pages')),
        if (widget.onVector != null)
          const DropdownMenuItem(value: 'vector', child: Text('Vector · SVG')),
        if (standalone) for (final layout in PageLayout.values)
          DropdownMenuItem(value: layout.name, child: Text('Pages · ${layout.label}')),
      ],
      onChanged: saving
          ? null
          : (value) => setState(() {
              final defaultName =
                  name.text == (hybrid ? hybridTitle : 'Untitled');
              hybridKind = value == 'hybrid' || value == 'adaptive'
                  ? value
                  : null;
              if (defaultName) name.text = hybrid ? hybridTitle : 'Untitled';
              vector = value == 'vector';
              prototype = value == 'prototype';
              pageLayout = hybrid || prototype || vector || value == 'single'
                  ? null
                  : PageLayout.values.byName(value!);
            }),
    );
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(widget.prototypeOnly ? 'New prototype' : standalone ? 'Standalone project' : 'New drawing')),
          if (widget.fromImage != null)
            IconButton(
              tooltip: 'From image',
              icon: const TipIcon(Icons.add_photo_alternate_outlined),
              onPressed: saving ? null : widget.fromImage,
            ),
        ],
      ),
      insetPadding: EdgeInsets.symmetric(
        horizontal: 20,
        vertical: shortLandscape ? 6 : 16,
      ),
      constraints: const BoxConstraints(maxWidth: 634),
      titlePadding: shortLandscape
          ? const EdgeInsets.fromLTRB(20, 8, 20, 0)
          : null,
      contentPadding: EdgeInsets.fromLTRB(20, shortLandscape ? 4 : 12, 20, 8),
      actionsPadding: shortLandscape
          ? const EdgeInsets.fromLTRB(16, 0, 12, 6)
          : null,
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: hybrid
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    nameField, projectKind,
                    const SizedBox(height: 16),
                    Text(
                      adaptive
                          ? 'The pressure-sensitive pen and shapes scale freely. Watercolor mixes at working resolution and can look softer when enlarged.'
                          : 'Draw beyond the screen with scalable lines and watercolor. No fixed canvas size.',
                    ),
                    const SizedBox(height: 8),
                    Text('Experimental · Saved separately in Hybrid on this device.',
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                )
              : vector
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  nameField, projectKind,
                  DropdownButtonFormField<String>(
                    initialValue: ratio,
                    decoration: const InputDecoration(labelText: 'Aspect ratio'),
                    items: [for (final key in ratios.keys)
                      DropdownMenuItem(value: key, child: Text(key))],
                    onChanged: (key) => setState(() => ratio = key!),
                  ),
                  const SizedBox(height: 12),
                  const Text('Start with an editable SVG layer above a paint layer.'),
                ])
              : shortLandscape
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: browser),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 5,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [nameField, if (!widget.prototypeOnly) projectKind, fields],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    nameField,
                    if (!widget.prototypeOnly) projectKind,
                    const SizedBox(height: 16),
                    browser,
                    fields,
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: saving || (!hybrid && dims == null)
              ? null
              : () {
                  if (hybrid) {
                    final title = name.text.trim();
                    widget.onHybrid!((
                      name: title.isEmpty ? hybridTitle : title,
                      adaptive: adaptive,
                    ));
                    Navigator.pop(context);
                    return;
                  }
                  if (dims == null) return;
                  if (vector) widget.onVector!();
                  if (prototype) widget.onPrototype?.call();
                  Navigator.pop(context, (
                    name: name.text.trim().isEmpty
                        ? (prototype
                              ? 'Untitled prototype'
                              : 'Untitled drawing')
                        : name.text.trim(),
                    width: dims.width,
                    height: dims.height,
                    layout: pageLayout,
                  ));
                },
          icon: const TipIcon(Icons.check_rounded),
          label: const Text('Create'),
        ),
      ],
    );
  }
}
