import 'app_accents.dart' show AppAccents;

import 'dart:async' show Timer;
import 'dart:ui' show ImageFilter;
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
  late final blendScroll = FixedExtentScrollController(
    initialItem: mode.index,
  );
  bool comparingBlends = false;
  final _blendPreview = _BlendPreviewDelay();

  @override
  void initState() {
    super.initState();
    if (widget.draft != null) _preview();
  }

  void _preview() => _previewFrame.schedule(() {
    widget.doc.previewLayerAppearance(widget.index, opacity.value, mode);
    widget.onPreview?.call();
  });

  void _clearPreview() {
    _blendPreview.cancel();
    _previewFrame.cancel();
    if (widget.doc.clearLayerAppearancePreview()) widget.onPreview?.call();
  }

  @override
  void dispose() {
    _clearPreview();
    widget.doc.releaseOpacityPreviewCache();
    opacity.dispose();
    blendScroll.dispose();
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
            onPressed: () => setState(() => comparingBlends = !comparingBlends),
            child: Text('Blend · ${mode.label}'),
          ),
          if (comparingBlends)
            _BlendWheel(
              key: const PageStorageKey('settings-blend'),
              thumbnails: widget.thumbnails,
              canvasColor: Color(widget.doc.effectiveBackground),
              controller: blendScroll,
              availableHeight: MediaQuery.sizeOf(context).height - 460,
              mode: mode,
              onChanged: (next) {
                if (next == mode) return;
                setState(() => mode = next);
                _blendPreview.schedule(_preview);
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

/// Keep the highlight under the finger. Only composite full canvas tiles
/// when a mode stays highlighted long enough to inspect during a drag.
class _BlendPreviewDelay {
  Timer? _timer;

  void schedule(VoidCallback draw) {
    cancel();
    _timer = Timer(const Duration(milliseconds: 80), draw);
  }

  void cancel() => _timer?.cancel();
}

/// A finite vertical list shared by the inline picker and Layer settings.
class _BlendWheel extends StatelessWidget {
  const _BlendWheel({
    super.key,
    required this.controller,
    required this.mode,
    required this.thumbnails,
    required this.canvasColor,
    required this.availableHeight,
    required this.onChanged,
    this.onSettled,
  });

  final FixedExtentScrollController controller;
  final LayerThumbnailCache thumbnails;
  final Color canvasColor;
  final double availableHeight;
  final LayerBlendMode mode;
  final ValueChanged<LayerBlendMode> onChanged;
  final VoidCallback? onSettled;

  @override
  Widget build(BuildContext context) {
    const modes = LayerBlendMode.values;
    const row = 36.0;
    final half = ((availableHeight / row - 1) / 2).floor().clamp(2, 5);
    final height = (2 * half + 1) * row;
    final margin = half * row;
    return SizedBox(
      key: const ValueKey('blend-list'),
      height: height,
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (_) {
          final settle = onSettled;
          if (settle != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) => settle());
          }
          return false;
        },
        child: ClipRect(
          // Let the highlight move to the first and last row without
          // leaving blank space above Normal or below Luminosity.
          child: AnimatedBuilder(
            animation: controller,
            builder: (_, child) {
              final offset = controller.hasClients
                  ? controller.offset
                  : mode.index * row;
              final last = (modes.length - 1) * row;
              final alignment = (1 - offset / margin).clamp(0.0, 1.0) -
                  (1 - (last - offset) / margin).clamp(0.0, 1.0);
              return OverflowBox(
                alignment: Alignment(0, alignment),
                minHeight: height + 2 * margin,
                maxHeight: height + 2 * margin,
                child: child,
              );
            },
            child: ListWheelScrollView.useDelegate(
              controller: controller,
              itemExtent: row,
              physics: const FixedExtentScrollPhysics(
                parent: ClampingScrollPhysics(),
              ),
              diameterRatio: 1000,
              onSelectedItemChanged: (index) => onChanged(modes[index]),
              childDelegate: ListWheelChildBuilderDelegate(
                childCount: modes.length,
                builder: (context, index) {
                  final value = modes[index];
                  final selected = value == mode;
                  final button = Semantics(
                    selected: selected,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        backgroundColor: selected ? AppAccents.layerSelection : null,
                        foregroundColor: selected ? AppAccents.onAccentSurface : Colors.white,
                        minimumSize: const Size.fromHeight(34),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () async {
                        await controller.animateToItem(
                          index,
                          duration: const Duration(milliseconds: 150),
                          curve: Curves.easeOut,
                        );
                        onSettled?.call();
                      },
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: RepaintBoundary(
                              child: ValueListenableBuilder<LayerPreviewOptions>(
                                valueListenable: thumbnails.options,
                                builder: (_, options, _) => LayerPreviewBackdrop(
                                  background: options.background,
                                  canvasColor: canvasColor,
                                  child: CustomPaint(
                                    key: ValueKey('blend-preview-${value.name}'),
                                    size: const Size(44, 30),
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
                            const TipIcon(
                              Icons.check,
                              size: 17,
                              color: AppAccents.onAccentSurface,
                            ),
                        ],
                      ),
                    ),
                  );
                  return AnimatedBuilder(
                    animation: controller,
                    child: button,
                    builder: (_, child) {
                      final position = controller.hasClients
                          ? controller.offset / row
                          : mode.index.toDouble();
                      final distance = (index - position).abs();
                      // One crisp row on each side of the selection. Near
                      // a stop, stretch the falloff over the longer side.
                      final radius = index < position
                          ? (position - (modes.length - 1 - 2 * half)).clamp(half, 2 * half)
                          : (2 * half - position).clamp(half, 2 * half);
                      final edge = ((distance - 1) / (radius - .5)).clamp(0.0, 1.0);
                      if (edge == 0) return child!;
                      if (edge == 1) return const SizedBox.shrink();
                      final depth = edge * edge;
                      return Opacity(
                        opacity: 1 - depth,
                        child: Transform.scale(
                          scaleX: 1 - .27 * depth,
                          scaleY: 1 - .38 * depth,
                          transformHitTests: false,
                          child: edge < .45
                              ? child
                              : ImageFiltered(
                                  imageFilter: ImageFilter.blur(
                                    sigmaX: depth * 1.45,
                                    sigmaY: depth * 1.45,
                                  ),
                                  child: child,
                                ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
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
