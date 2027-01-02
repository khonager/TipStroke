import 'app_accents.dart' show AppAccents;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'blend_preview.dart';
import 'blend_wheel.dart';

import 'fine_slider.dart';
import 'tip_icon.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'studio_icon.dart';

import 'package:flutter/scheduler.dart' show SchedulerPhase, Ticker;
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;

import 'sketch.dart';
import 'photo_controls.dart';
import 'photo_scale_slider.dart';
import 'filter_dialogs.dart';
import 'canvas_resize_panel.dart';
import 'canvas_resize.dart';
import 'photo_import.dart';
import 'resolution_dialog.dart';
import 'layer_thumbnail.dart';
import 'layer_preview_dialog.dart';
import 'layer_drop.dart';
import 'paper_preview.dart';
import 'drawing_palette.dart';
import 'color_tools.dart';

part 'layers_panel.dart';
part 'layer_rows.dart';

Future<void> showDocumentSettings(
  BuildContext context,
  Sketch doc,
  VoidCallback onChanged, {
  BuildContext? anchor,
  ArtistColors? colors,
  LayerThumbnailCache? thumbnails,
  VoidCallback? onPreview,
  BlendVisibility? onBlending,
  bool fixedDimensions = false,
}) => showEditorPanel<void>(
  context,
  anchor: anchor,
  size: const Size(560, 660),
  ownChrome: true,
  builder: (context) => _PaperHost(
    anchor: anchor,
    colors: colors,
    child: ChromeIsland(
      child: _DocumentSettings(
        doc: doc,
        onChanged: onChanged,
        thumbnails: thumbnails,
        onPreview: onPreview,
        onBlending: onBlending,
        fixedDimensions: fixedDimensions,
      ),
    ),
  ),
);

class _DocumentSettings extends StatefulWidget {
  const _DocumentSettings({
    required this.doc,
    required this.onChanged,
    this.thumbnails,
    this.onPreview,
    this.onBlending,
    required this.fixedDimensions,
  });
  final Sketch doc;
  final VoidCallback onChanged;
  final LayerThumbnailCache? thumbnails;
  final VoidCallback? onPreview;
  final BlendVisibility? onBlending;
  final bool fixedDimensions;
  @override
  State<_DocumentSettings> createState() => _DocumentSettingsState();
}

class _DocumentSettingsState extends State<_DocumentSettings> {
  Sketch get doc => widget.doc;
  void update(bool changed) {
    if (changed) {
      widget.onChanged();
      setState(() {});
    }
  }

  Future<void> reduce() async {
    final minimum = doc.minimumResolutionPercent;
    final percent = await chooseResolution(
      context,
      width: doc.pageWidth,
      height: doc.pageHeight,
      minimum: minimum.toDouble(),
      maximum: doc.maximumResolutionPercent.toDouble(),
      initial: math.max(50, minimum).toDouble(),
      dimensions: (value) => (
        (doc.pageWidth * value / 100).ceil(),
        (doc.pageHeight * value / 100).ceil(),
      ),
      importing: false,
    );
    if (!mounted || percent == null) return;
    setState(() => reducing = true);
    try {
      final changed = await doc.reduceToPercent(percent.round());
      if (mounted) update(changed);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not reduce resolution. $e')),
        );
    } finally {
      if (mounted) setState(() => reducing = false);
    }
  }

  bool reducing = false;
  bool importingPhoto = false;

  Future<void> resize(int width, int height) async {
    if (width < doc.pageWidth || height < doc.pageHeight) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Crop the canvas?'),
          content: Text(
            'Pixels outside the top-left $width × $height area will be cropped on every layer. You can undo this change.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Crop'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }
    final changed = await doc.resizePage(
      CanvasEdges(0, 0, width - doc.pageWidth, height - doc.pageHeight),
    );
    if (mounted) update(changed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final notifyChanged = widget.onChanged;
    final canvasOptions = <Widget>[
      Row(
        children: [
          Expanded(child: Text('Canvas and layers', style: theme.titleLarge)),
          IconButton(
            tooltip: 'Close canvas settings',
            onPressed: () => Navigator.pop(context),
            icon: const TipIcon(Icons.close),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text('${doc.pageWidth} × ${doc.pageHeight} px', style: theme.titleMedium),
      if (widget.fixedDimensions)
        const Text('All screens in this prototype use the same canvas size.')
      else ...[
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              final changed = await showCanvasResize(context, doc);
              if (mounted) update(changed);
            },
            icon: const TipIcon(Icons.crop),
            label: const Text('Resize canvas'),
          ),
        ),
        if (reducing) const LinearProgressIndicator(),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed:
                !reducing && doc.canReduceToPercent(doc.maximumResolutionPercent)
                ? reduce
                : null,
            icon: const TipIcon(Icons.photo_size_select_small),
            label: const Text('Reduce resolution'),
          ),
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final (w, h) in [
              (768, 1024),
              (1024, 1024),
              (2048, 2048),
              (4096, 4096),
              (8192, 8192),
            ])
              ChoiceChip(
                label: Text(w == h ? '$w square' : '$w × $h'),
                selected: doc.pageWidth == w && doc.pageHeight == h,
                onSelected: (selected) {
                  if (selected) resize(w, h);
                },
              ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      Text(
        '${doc.undoCount} undo · ${doc.redoCount} redo · ${doc.allocatedTileCount} allocated layer tiles',
      ),
      TextButton.icon(
        onPressed: () async {
          final changed = await _editPaper(context, doc, widget.onPreview);
          if (mounted) update(changed);
        },
        icon: TipIcon(Icons.circle, color: Color(doc.effectiveBackground)),
        label: const Text('Canvas background'),
      ),
      const Divider(),
    ];
    return PopScope(
      canPop: !reducing && !importingPhoto,
      child: AbsorbPointer(
        absorbing: reducing || importingPhoto,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.list(children: canvasOptions),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              sliver: _LayerControls(
                doc: doc,
                thumbnails: widget.thumbnails,
                onPreview: widget.onPreview,
                onBlending: widget.onBlending,
                onChanged: () {
                  notifyChanged();
                  if (mounted) setState(() {});
                },
                onImporting: (value) {
                  if (mounted) setState(() => importingPhoto = value);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LayerPreviewFrame {
  int? _callback;

  void schedule(VoidCallback draw) {
    _callback ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
      _callback = null;
      draw();
    });
  }

  void cancel() {
    if (_callback case final callback?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(callback);
      _callback = null;
    }
  }
}

typedef _SettingsDraft = ({
  String name,
  double opacity,
  bool locked,
  bool editLock,
  bool reference,
  LayerBlendMode mode,
  int clip,
});

class _LayerSettings extends StatefulWidget {
  const _LayerSettings({
    required this.chooseBlend,
    required this.blendDraft,
    required this.doc,
    required this.index,
    required this.onChanged,
    this.onPreview,
    this.draft,
  });
  final Future<LayerBlendMode?> Function(
    BlendButtonState,
    LayerBlendMode,
    double,
  )
  chooseBlend;
  final ValueNotifier<LayerBlendMode?> blendDraft;
  final _SettingsDraft? draft;
  final Sketch doc;
  final int index;
  final VoidCallback onChanged;
  final VoidCallback? onPreview;
  @override
  State<_LayerSettings> createState() => _LayerSettingsState();
}

class _LayerSettingsState extends State<_LayerSettings> {
  late final name = TextEditingController(
    text: widget.draft?.name ?? widget.doc.layerName(widget.index),
  );
  late final opacity = ValueNotifier(
    widget.draft?.opacity ?? widget.doc.layerOpacity(widget.index),
  );
  final _previewFrame = _LayerPreviewFrame();
  late bool locked =
      widget.draft?.locked ?? widget.doc.isAlphaLocked(widget.index);
  late bool editLock =
      widget.draft?.editLock ?? widget.doc.isUserLocked(widget.index);
  late bool reference =
      widget.draft?.reference ?? widget.doc.isReferenceLayer(widget.index);
  late int clip =
      widget.draft?.clip ?? widget.doc.layerClip(widget.index) ?? -1;
  late LayerBlendMode mode =
      widget.draft?.mode ?? widget.doc.layerBlendMode(widget.index);

  @override
  void initState() {
    super.initState();
    if (widget.draft != null) _preview();
  }

  void _preview() => _previewFrame.schedule(_drawPreview);

  void _drawPreview() {
    widget.doc.previewLayerAppearance(widget.index, opacity.value, mode);
    widget.onPreview?.call();
  }

  void _clearPreview() {
    _previewFrame.cancel();
    if (widget.doc.clearLayerAppearancePreview()) widget.onPreview?.call();
  }

  @override
  void dispose() {
    _clearPreview();
    widget.doc.releaseOpacityPreviewCache();
    opacity.dispose();
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Layer settings'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Layer name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<double>(
            valueListenable: opacity,
            builder: (_, value, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Opacity ${(value * 100).round()}%'),
                FineSlider(
                  value: value,
                  onChanged: (v) {
                    opacity.value = v;
                    _preview();
                  },
                  semanticFormatterCallback: (v) => '${(v * 100).round()}%',
                ),
              ],
            ),
          ),
          BlendButton(
            open: (button) async {
              _previewFrame.cancel();
              final next = await widget.chooseBlend(
                button,
                mode,
                opacity.value,
              );
              if (!mounted) return;
              if (next != null) setState(() => mode = next);
              _drawPreview();
            },
            child: ValueListenableBuilder<LayerBlendMode?>(
              valueListenable: widget.blendDraft,
              builder: (_, draft, _) =>
                  Text('Blend · ${(draft ?? mode).label}'),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Clip to layer'),
            subtitle: Text(clip < 0 ? 'None' : widget.doc.layerName(clip)),
            trailing: const TipIcon(Icons.link),
            onTap: () {
              _clearPreview();
              Navigator.pop<_SettingsDraft>(context, (
                name: name.text,
                opacity: opacity.value,
                locked: locked,
                editLock: editLock,
                reference: reference,
                mode: mode,
                clip: clip,
              ));
            },
          ),
          SwitchListTile(
            title: const Text('Lock layer'),
            contentPadding: EdgeInsets.zero,
            value: editLock,
            onChanged: (v) => setState(() => editLock = v),
          ),
          SwitchListTile(
            title: const Text('Use as reference strokes'),
            contentPadding: EdgeInsets.zero,
            value: reference,
            onChanged: (v) => setState(() => reference = v),
          ),
          if (widget.doc.vectorSource(widget.index) == null) SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock alpha'),
            value: locked,
            onChanged: (v) => setState(() => locked = v),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () {
          _clearPreview();
          Navigator.pop(context);
        },
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: name.text.trim().isEmpty
            ? null
            : () {
                final doc = widget.doc, index = widget.index;
                _clearPreview();
                var changed = doc.renameLayer(index, name.text);
                changed =
                    doc.setLayerAppearance(index, opacity.value, mode) ||
                    changed;
                changed = doc.setLayerLocked(index, editLock) || changed;
                changed = doc.setReferenceLayer(index, reference) || changed;
                changed = doc.setAlphaLocked(index, locked) || changed;
                changed =
                    doc.setLayerClip(index, clip < 0 ? null : clip) || changed;
                if (changed) widget.onChanged();
                Navigator.pop(context);
              },
        child: const Text('Apply'),
      ),
    ],
  );
}

// Keep the launching panel mounted so its scroll position survives dismissal.
class _PaperHost extends StatefulWidget {
  const _PaperHost({
    required this.anchor,
    required this.colors,
    required this.child,
  });
  final BuildContext? anchor;
  final ArtistColors? colors;
  final Widget child;
  @override
  State<_PaperHost> createState() => _PaperHostState();
}

class _PaperHostState extends State<_PaperHost> {
  bool editing = false;
  void showPicker(bool value) => setState(() => editing = value);
  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: editing ? 0 : 1, child: widget.child);
}

Future<bool> _editPaper(
  BuildContext context,
  Sketch doc,
  VoidCallback? preview,
) async {
  final host = context.findAncestorStateOfType<_PaperHostState>()!;
  host.showPicker(true);
  try {
    final result = await showEditorPanel<(int, double, PaperSurface)>(
      context,
      anchor: host.widget.anchor,
      size: const Size(490, 576),
      fitWidth: true,
      ownChrome: true,
      builder: (context) => SizedBox(
        width: MediaQuery.sizeOf(context).height < 450 ? 490 : 384,
        child: _PaperSettings(
          doc: doc,
          colors: host.widget.colors,
          onPreview: preview,
        ),
      ),
    );
    if (result == null) return false;
    final (color, opacity, surface) = result;
    // Keep an older drawing's separate ARGB and opacity values on a no-op.
    if (color == (doc.backgroundColor | 0xff000000) &&
        opacity == (doc.backgroundColor >>> 24) / 255 * doc.backgroundOpacity &&
        surface == doc.paperSurface)
      return false;
    return doc.setBackground(color, opacity, surface: surface);
  } finally {
    if (doc.clearPaperPreview()) preview?.call();
    if (host.mounted) host.showPicker(false);
  }
}

class _PaperSettings extends StatefulWidget {
  const _PaperSettings({required this.doc, this.colors, this.onPreview});
  final Sketch doc;
  final ArtistColors? colors;
  final VoidCallback? onPreview;
  @override
  State<_PaperSettings> createState() => _PaperSettingsState();
}

class _PaperSettingsState extends State<_PaperSettings> {
  late final start = widget.doc.backgroundColor | 0xff000000;
  late final initialOpacity =
      (widget.doc.backgroundColor >>> 24) / 255 * widget.doc.backgroundOpacity;
  late int color = start;
  late double opacity = initialOpacity;
  late PaperSurface surface = widget.doc.paperSurface;
  bool materials = false, adjusting = false;
  late double lastVisible = initialOpacity > 0 ? initialOpacity : 1;

  void select(PaperSurface? next) {
    if (opacity > 0) lastVisible = opacity;
    if (next == null) {
      opacity = 0;
    } else {
      surface = next;
      if (opacity == 0) opacity = lastVisible;
    }
    preview();
  }

  Widget sample(PaperSurface? choice) {
    final selected = opacity == 0 ? choice == null : surface == choice;
    final label = choice?.label ?? 'Transparent';
    final tint = choice == null
        ? Colors.transparent
        : Color(color).withValues(alpha: opacity == 0 ? lastVisible : opacity);
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          onLongPressStart: (_) {
            select(choice);
            setState(() => adjusting = true);
          },
          onLongPressEnd: (_) => setState(() => adjusting = false),
          onLongPressCancel: () {
            if (adjusting) setState(() => adjusting = false);
          },
          child: InkWell(
            onTap: () => select(choice),
            borderRadius: BorderRadius.circular(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: MediaQuery.sizeOf(context).height < 450 ? 52 : 76,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      width: selected ? 3 : 1,
                      color: selected ? canvasAccent : Colors.white24,
                    ),
                  ),
                  child: PaperPreview(
                    tint,
                    surface: choice ?? PaperSurface.solid,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(5, 3, 2, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label),
                      if (choice == null &&
                          MediaQuery.sizeOf(context).height >= 450)
                        Text(
                          'Exports with alpha',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget surfaces() => SingleChildScrollView(
    primary: false,
    child: Column(
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            sample(null),
            const SizedBox(width: 10),
            sample(PaperSurface.solid),
          ],
        ),
        Row(
          children: [
            sample(PaperSurface.smooth),
            const SizedBox(width: 10),
            sample(PaperSurface.rough),
          ],
        ),
        Row(
          children: [
            sample(PaperSurface.linen),
            const SizedBox(width: 10),
            const Spacer(),
          ],
        ),
        const Divider(height: 8),
        if (opacity > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => materials = false),
              icon: Text('Tint', style: Theme.of(context).textTheme.bodyMedium),
              label: SizedBox.square(
                dimension: 26,
                child: PaperPreview(Color(color), circle: true),
              ),
            ),
          ),
      ],
    ),
  );

  bool valid = true;
  late final drawn = drawingPalette(widget.doc, maxAverageColors);
  // Palette and history actions are local to the draft, never to the ink shelf.
  late final shelf = () {
    final source = widget.colors;
    final copy = ArtistColors();
    if (source != null) {
      copy.recent.addAll(source.recent);
      copy.palettes
        ..clear()
        ..addAll(source.palettes.map((p) => ColorCollection(p.name, p.colors)));
      copy.activePalette = source.activePalette;
      copy.slots = source.slots;
      copy.drawingCount = source.drawingCount;
    }
    return copy;
  }();

  void preview() {
    setState(() {});
    widget.doc.previewPaper(color, opacity, surface: surface);
    widget.onPreview?.call();
  }

  void alpha(double value) {
    opacity = value;
    preview();
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 450;
    final apply = FilledButton(
      onPressed: valid
          ? () => Navigator.pop(context, (color, opacity, surface))
          : null,
      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Apply')),
    );
    final picker = ArtistColorPanel(
      start: start,
      colors: shelf,
      drawn: drawn,
      sampleDrawing: null,
      addLinkedLayer: null,
      linkedLayerName: null,
      bookColors: false,
      live: true,
      onAdjusting: (value) => setState(() => adjusting = value),
      paperOpacity: opacity,
      previousOpacity: initialOpacity,
      onPaperAlpha: alpha,
      onDraft: (value) {
        valid = value != null;
        if (value != null) color = value;
        preview();
      },
      paperControls: Row(
        children: [
          if (MediaQuery.textScalerOf(context).scale(14) <= 21)
            const Text('Opacity'),
          if (MediaQuery.textScalerOf(context).scale(14) > 21)
            const Tooltip(message: 'Opacity', child: TipIcon(Icons.opacity)),
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: SizedBox(
                      height: 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const PaperPreview(Colors.transparent),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Color(color).withValues(alpha: 0),
                                  Color(color),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(trackHeight: 0),
                  child: Slider(
                    key: const ValueKey('paper-opacity'),
                    value: opacity,
                    onChanged: alpha,
                    onChangeStart: (_) => setState(() => adjusting = true),
                    onChangeEnd: (_) => setState(() => adjusting = false),
                    semanticFormatterCallback: (v) =>
                        'Background opacity ${(v * 100).round()}%',
                  ),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 82),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('${(opacity * 100).round()}%'),
            ),
          ),
        ],
      ),
    );
    return AnimatedOpacity(
      opacity: adjusting ? .4 : 1,
      duration: const Duration(milliseconds: 110),
      child: ChromeIsland(
        child: Material(
          color: const Color(0xbe222328),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Canvas background',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ),
                    if (compact) apply,
                    IconButton(
                      tooltip: 'Close canvas background',
                      onPressed: () => Navigator.pop(context),
                      icon: const TipIcon(Icons.close),
                    ),
                  ],
                ),
                SegmentedButton<bool>(
                  expandedInsets: EdgeInsets.zero,
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: canvasAccent.withValues(
                      alpha: .52,
                    ),
                    selectedForegroundColor: Colors.white,
                  ),
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: FittedBox(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 16,
                              height: 16,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: SweepGradient(
                                  colors: [
                                    Colors.red,
                                    Colors.yellow,
                                    Colors.green,
                                    Colors.cyan,
                                    Colors.blue,
                                    Colors.purple,
                                    Colors.red,
                                  ],
                                ),
                              ),
                              child: Center(
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xff28292d),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            const Text('Color'),
                          ],
                        ),
                      ),
                    ),
                    ButtonSegment(
                      value: true,
                      label: FittedBox(child: Text('Surfaces')),
                    ),
                  ],
                  selected: {materials},
                  onSelectionChanged: (v) {
                    FocusScope.of(context).unfocus();
                    setState(() => materials = v.single);
                  },
                ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final isGrid in [false, true])
                        IgnorePointer(
                          ignoring: isGrid != materials,
                          child: ExcludeFocus(
                            excluding: isGrid != materials,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 140),
                              opacity: isGrid == materials ? 1 : 0,
                              child: isGrid ? surfaces() : picker,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (!compact)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Cancel'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: apply),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
