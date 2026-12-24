import 'app_accents.dart' show AppAccents;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'fine_slider.dart';
import 'tip_icon.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'studio_icon.dart';

import 'package:flutter/scheduler.dart' show Ticker;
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
import 'layer_preview_options.dart';
import 'layer_preview_dialog.dart';
import 'layer_drop.dart';
import 'hsv_surface.dart';
import 'color_tools.dart';

part 'layers_panel.dart';

Future<void> showDocumentSettings(
  BuildContext context,
  Sketch doc,
  VoidCallback onChanged, {
  BuildContext? anchor,
  LayerThumbnailCache? thumbnails,
  VoidCallback? onPreview,
}) => showEditorPanel<void>(
  context,
  anchor: anchor,
  size: const Size(560, 660),
  builder: (context) => _DocumentSettings(
    doc: doc,
    onChanged: onChanged,
    thumbnails: thumbnails,
    onPreview: onPreview,
  ),
);

class _DocumentSettings extends StatefulWidget {
  const _DocumentSettings({
    required this.doc,
    required this.onChanged,
    this.thumbnails,
    this.onPreview,
  });
  final Sketch doc;
  final VoidCallback onChanged;
  final LayerThumbnailCache? thumbnails;
  final VoidCallback? onPreview;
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
    required this.thumbnails,
    required this.doc,
    required this.index,
    required this.onChanged,
    this.onPreview,
    this.draft,
  });
  final LayerThumbnailCache thumbnails;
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
  bool comparingBlends = false;
  LayerBlendMode? previewMode;

  @override
  void initState() {
    super.initState();
    if (widget.draft != null) _preview();
  }

  void _preview() => _previewFrame.schedule(_drawPreview);

  void _drawPreview() {
    widget.doc.previewLayerAppearance(
      widget.index, opacity.value, previewMode ?? mode,
    );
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
          TextButton(
            onPressed: () {
              setState(() => comparingBlends = !comparingBlends);
              if (previewMode != null) {
                previewMode = null;
                _preview();
              }
            },
            child: Text('Blend · ${mode.label}'),
          ),
          if (comparingBlends)
            _BlendList(
              thumbnails: widget.thumbnails,
              canvasColor: Color(widget.doc.effectiveBackground),
              availableHeight: MediaQuery.sizeOf(context).height - 460,
              mode: mode,
              onPreview: (next) {
                previewMode = next;
                _drawPreview();
              },
              onSelected: (next) {
                previewMode = null;
                setState(() => mode = next);
                _preview();
              },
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
          SwitchListTile(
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

/// This short comparison list stops on the row under the guide at lift-off.
class _BlendScrollPhysics extends ClampingScrollPhysics {
  const _BlendScrollPhysics({super.parent});

  @override
  _BlendScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _BlendScrollPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) =>
      position.outOfRange ? super.createBallisticSimulation(position, 0) : null;
}

/// Scrolling compares modes, only a tap selects one.
class _BlendList extends StatefulWidget {
  const _BlendList({
    super.key,
    required this.mode,
    required this.thumbnails,
    required this.canvasColor,
    required this.availableHeight,
    required this.onPreview,
    required this.onSelected,
  });

  final LayerThumbnailCache thumbnails;
  final Color canvasColor;
  final double availableHeight;
  final LayerBlendMode mode;
  final ValueChanged<LayerBlendMode> onPreview, onSelected;

  @override
  State<_BlendList> createState() => _BlendListState();
}

class _BlendListState extends State<_BlendList> {
  static const _modes = LayerBlendMode.values;
  static const _row = 36.0;
  int get _rows => ((widget.availableHeight / _row - 1) / 2).floor().clamp(2, 5) * 2 + 1;
  late final _scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset:
        (widget.mode.index - _rows ~/ 2).clamp(0, _modes.length - _rows) * _row,
  )..addListener(_compare);

  final _frame = _LayerPreviewFrame();
  final _showGuide = ValueNotifier(false);
  LayerBlendMode? _preview;

  // Read the latest offset once per display frame, including reversals.
  // Never enqueue a preview for every row passed on the way there.
  void _compare() => _frame.schedule(() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final position = _scroll.position;
    final index = ((position.pixels + position.viewportDimension / 2) / _row)
        .floor().clamp(0, _modes.length - 1);
    final next = _modes[index];
    if (next == (_preview ?? widget.mode)) return;
    _preview = next;
    _showGuide.value = next != widget.mode;
    widget.onPreview(next);
  });

  void _select(LayerBlendMode mode) {
    _frame.cancel();
    _preview = null;
    _showGuide.value = false;
    widget.onSelected(mode);
  }

  @override
  void dispose() {
    _frame.cancel();
    _showGuide.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('blend-list'),
    width: 336,
    height: _rows * _row,
    child: Material(
      color: const Color(0xff292a30),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ListView.builder(
            controller: _scroll,
            dragStartBehavior: DragStartBehavior.down,
            padding: EdgeInsets.zero,
            physics: const _BlendScrollPhysics(),
            itemExtent: _row,
            itemCount: _modes.length,
            itemBuilder: (_, index) => _item(_modes[index]),
          ),
          // A stationary guide avoids chasing a moving row with a second
          // animated highlight. The checkmark stays on the applied mode.
          IgnorePointer(
            child: ValueListenableBuilder<bool>(
              valueListenable: _showGuide,
              builder: (_, visible, child) =>
                  visible ? child! : const SizedBox.shrink(),
              child: Container(
                key: const ValueKey('blend-guide'),
                height: _row,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 10),
                decoration: const BoxDecoration(
                  color: Color(0x0dffffff),
                  border: Border.symmetric(
                    horizontal: BorderSide(color: Color(0x24ffffff)),
                  ),
                ),
                child: const TipIcon(
                  Icons.visibility_outlined, size: 16,
                  color: AppAccents.onAccentSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _item(LayerBlendMode value) {
    final selected = value == widget.mode;
    return Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          animationDuration: Duration.zero,
          backgroundColor: selected ? AppAccents.layerSelection : null,
          foregroundColor: selected ? AppAccents.onAccentSurface : Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: () => _select(value),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: RepaintBoundary(
                child: ValueListenableBuilder<LayerPreviewOptions>(
                  valueListenable: widget.thumbnails.options,
                  builder: (_, options, _) => LayerPreviewBackdrop(
                    background: options.background,
                    canvasColor: widget.canvasColor,
                    child: CustomPaint(
                      key: ValueKey('blend-preview-${value.name}'),
                      size: const Size(44, 28),
                      painter: _BlendSample(value, options.artworkOnly),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
            if (selected)
              const TipIcon(Icons.check, size: 17, color: AppAccents.onAccentSurface),
          ],
        ),
      ),
    );
  }
}

/// A consistent sunset and a contrasting disc show how each blend treats
/// shadows, highlights and colours, even on an empty or single-colour layer.
/// All four draws are local to the swatch and never sample document tiles.
class _BlendSample extends CustomPainter {
  const _BlendSample(this.mode, this.artworkOnly);
  final LayerBlendMode mode;
  final bool artworkOnly;

  static const _sky = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xff6647ac), Color(0xffff8090), Color(0xffffdc8c)],
    stops: [0, .48, .72],
  );
  static const _disc = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xfffff8ba), Color(0xff63e0e0), Color(0xff3764c7)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 44, size.height / 30);
    if (artworkOnly) {
      canvas.translate(-3.4, -2.3);
      canvas.scale(1.155);
    }
    const rect = Rect.fromLTWH(3, 2, 26, 26);
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    canvas.drawRect(rect, Paint()..shader = _sky.createShader(rect));
    canvas.drawPath(
      Path()
        ..moveTo(0, 18)
        ..lineTo(11, 9)
        ..lineTo(24, 21)
        ..lineTo(37, 14)
        ..lineTo(44, 16)
        ..lineTo(44, 30)
        ..lineTo(0, 30)
        ..close(),
      Paint()..color = const Color(0xff964173),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 24)
        ..lineTo(14, 21)
        ..lineTo(23, 24)
        ..lineTo(44, 12)
        ..lineTo(44, 30)
        ..lineTo(0, 30)
        ..close(),
      Paint()..color = const Color(0xff242049),
    );
    canvas.restore();
    const sun = Rect.fromLTWH(15, 2, 26, 26);
    canvas.drawOval(
      sun,
      Paint()
        ..shader = _disc.createShader(sun)
        ..blendMode = switch (mode) {
          LayerBlendMode.normal => BlendMode.srcOver,
          LayerBlendMode.add => BlendMode.plus,
          _ => BlendMode.values.byName(mode.name),
        },
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BlendSample old) =>
      old.mode != mode || old.artworkOnly != artworkOnly;
}

Future<bool> _editPaper(
  BuildContext context,
  Sketch doc,
  VoidCallback? preview,
) async {
  final result = await showDialog<(int, double)>(
    context: context,
    builder: (_) => _PaperSettings(doc: doc, onPreview: preview),
  );
  return result != null && doc.setBackground(result.$1, result.$2);
}

class _PaperSettings extends StatefulWidget {
  const _PaperSettings({required this.doc, this.onPreview});
  final Sketch doc;
  final VoidCallback? onPreview;
  @override
  State<_PaperSettings> createState() => _PaperSettingsState();
}

class _PaperSettingsState extends State<_PaperSettings> {
  late HSVColor hsv = HSVColor.fromColor(Color(widget.doc.backgroundColor));
  String mode = 'Wheel', harmony = 'Complementary';
  late HSVColor anchor = hsv;
  late final hex = TextEditingController(
    text: widget.doc.backgroundColor
        .toRadixString(16)
        .padLeft(8, '0')
        .toUpperCase(),
  );
  late double opacity = widget.doc.backgroundOpacity;
  int? get argb {
    final trimmed = hex.text.trim().replaceFirst('#', '');
    if (!RegExp(r'^(?:[a-fA-F0-9]{6}|[a-fA-F0-9]{8})$').hasMatch(trimmed))
      return null;
    return int.tryParse(
      trimmed.length == 6 ? 'ff$trimmed' : trimmed,
      radix: 16,
    );
  }

  @override
  void dispose() {
    if (widget.doc.clearPaperPreview()) widget.onPreview?.call();
    hex.dispose();
    super.dispose();
  }

  void _preview() {
    final color = argb;
    if (color == null) return;
    widget.doc.previewPaper(color, opacity);
    widget.onPreview?.call();
  }

  void _pick(HSVColor next) {
    setState(() {
      hsv = next;
      hex.text = next
          .toColor()
          .toARGB32()
          .toRadixString(16)
          .padLeft(8, '0')
          .toUpperCase();
    });
    _preview();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Canvas background'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: hex,
            decoration: InputDecoration(
              labelText: 'Hex color',
              suffixIcon: CopyHexButton(
                digits: argb == null
                    ? null
                    : hex.text.trim().replaceFirst('#', ''),
              ),
              helperText: 'RRGGBB or AARRGGBB',
              prefixIcon: TipIcon(Icons.circle, color: Color(argb ?? 0)),
            ),
            onChanged: (_) {
              setState(() {
                if (argb case final value?)
                  anchor = hsv = HSVColor.fromColor(Color(value));
              });
              _preview();
            },
          ),
          const SizedBox(height: 8),
          ColorModeButtons(
            mode: mode,
            color: argb == null ? null : hsv,
            onChanged: (name) => setState(() {
              mode = name;
              anchor = hsv;
            }),
          ),
          const SizedBox(height: 8),
          if (mode == 'Values')
            ColorValueFields(color: hsv, onChanged: _pick)
          else
            SizedBox.square(
              dimension: (MediaQuery.sizeOf(context).width - 128).clamp(
                96,
                216,
              ),
              child: HsvSurface(
                wheel: true,
                harmony: mode == 'Harmony' ? harmonyOffsets(harmony) : null,
                color: mode == 'Harmony' ? anchor : hsv,
                onChanged: (v) {
                  anchor = v;
                  _pick(v);
                },
              ),
            ),
          if (mode == 'Harmony') ...[
            BrightnessControl(
              color: anchor,
              onChanged: (v) {
                anchor = v;
                _pick(hsv.withValue(v.value));
              },
            ),
            DropdownButton<String>(
              value: harmony,
              isExpanded: true,
              items: [
                for (final name in harmonySchemes)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: (v) => setState(() => harmony = v!),
            ),
            Wrap(
              children: [
                for (final shift in [0.0, ...harmonyOffsets(harmony)])
                  Builder(
                    builder: (_) {
                      final color = anchor.withHue((anchor.hue + shift) % 360);
                      return IconButton(
                        tooltip:
                            '#${color.toColor().toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                        icon: TipIcon(Icons.circle, color: color.toColor()),
                        onPressed: () => _pick(color),
                      );
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text('Background opacity ${(opacity * 100).round()}%'),
          FineSlider(
            value: opacity,
            onChanged: (v) {
              setState(() => opacity = v);
              _preview();
            },
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: argb == null
            ? null
            : () => Navigator.pop(context, (argb!, opacity)),
        child: const Text('Apply'),
      ),
    ],
  );
}
