import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'fine_slider.dart';
import 'tip_icon.dart';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'hsv_surface.dart';

String _colorCode(HSVColor hsv, String mode) {
  final rgb = hsv.toColor().toARGB32();
  return switch (mode) {
    'Values' => 'rgb(${(rgb >> 16) & 255}, ${(rgb >> 8) & 255}, ${rgb & 255})',
    'Harmony' =>
      '#${(rgb & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    _ =>
      'hsv(${hsv.hue.round()}, ${(100 * hsv.saturation).round()}%, ${(100 * hsv.value).round()}%)',
  };
}

Future<void> _copyCode(BuildContext context, String code) async {
  var message = 'Copied $code';
  try {
    await Clipboard.setData(ClipboardData(text: code));
  } on PlatformException {
    message = 'Could not copy color';
  }
  if (!context.mounted) return;
  // The picker is itself a dialog, above the editor's snack bars.
  late final OverlayEntry notice;
  notice = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: const Alignment(0, -.85),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 1, end: 0),
            duration: const Duration(milliseconds: 1250),
            curve: const Interval(.8, 1),
            onEnd: () {
              notice.remove();
              notice.dispose();
            },
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: Material(
              color: const Color(0xff303035),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Overlay.of(context).insert(notice);
}

class CopyHexButton extends StatelessWidget {
  const CopyHexButton({super.key, required this.digits});
  final String? digits;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Copy hex color',
    icon: const TipIcon(Icons.copy_outlined, size: 20),
    onPressed: digits == null
        ? null
        : () => _copyCode(context, '#${digits!.toUpperCase()}'),
  );
}

class ColorModeButtons extends StatelessWidget {
  const ColorModeButtons({
    super.key,
    required this.mode,
    required this.color,
    required this.onChanged,
  });

  final String mode;
  final HSVColor? color;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
    expandedInsets: EdgeInsets.zero,
    showSelectedIcon: false,
    style: SegmentedButton.styleFrom(
      selectedBackgroundColor: Theme.of(context).colorScheme.primary,
      selectedForegroundColor: Theme.of(context).colorScheme.onPrimary,
    ),
    segments: [
      for (final name in ArtistColors.modes)
        ButtonSegment(
          value: name,
          tooltip: name,
          icon: TipIcon(switch (name) {
            'Wheel' => Icons.donut_large,
            'Classic' => Icons.gradient,
            'Values' => Icons.tune,
            'Harmony' => Icons.filter_vintage_outlined,
            _ => Icons.palette_outlined,
          }, size: 22),
        ),
    ],
    selected: {mode},
    // Flutter reports a second tap on the active segment as an empty set.
    // Keep the controlled selection in place while copying the current color.
    emptySelectionAllowed: true,
    onSelectionChanged: (selection) {
      if (selection.isNotEmpty) {
        onChanged(selection.single);
      } else if (color case final current?) {
        _copyCode(context, _colorCode(current, mode));
      }
    },
  );
}

class ArtistColors {
  int? previousPickerColor;
  final recent = <int>[];
  final palette = <int>[];
  int slots = 4, drawingCount = 3;
  bool useRecent = false, originalImageColors = false;
  String mode = 'Wheel';
  static const modes = ['Wheel', 'Classic', 'Values', 'Harmony'];

  int get visibleSlots => useRecent ? slots : drawingCount;
  List<int> quickColors(List<int> drawn) =>
      (useRecent ? recent : drawn).take(visibleSlots).toList();
  void setDrawingCount(int n) {
    drawingCount = n.clamp(1, 8);
    _save();
  }

  void configureSlots(int n) {
    slots = n.clamp(2, 16);
    _save();
  }

  void setOriginalImageColors(bool value) {
    originalImageColors = value;
    _save();
  }

  void switchSource() {
    useRecent = !useRecent;
    _save();
  }

  void changeMode(String value) {
    if (modes.contains(value)) {
      mode = value;
      _save();
    }
  }

  void clearRecent() {
    recent.clear();
    _save();
  }

  Future<void> flush() => _pending;
  Future<void> _pending = Future.value();
  File? _file;

  Future<void> load([Directory? directory]) async {
    final root =
        directory ??
        Directory(
          '${(await getApplicationSupportDirectory()).path}/flutter-ink-lab',
        );
    _file = File('${root.path}/colors.json');
    final json = await _file!.exists()
        ? jsonDecode(await _file!.readAsString()) as Map
        : <String, dynamic>{};
    final migrated = await _restoreNativeColors(json);
    slots = (json['slots'] is int ? json['slots'] as int : 4).clamp(2, 16);
    drawingCount =
        (json['drawingCount'] is int ? json['drawingCount'] as int : 3).clamp(
          1,
          8,
        );
    useRecent = json['recentSource'] == true;
    originalImageColors = json['originalImageColors'] == true;
    mode = modes.contains(json['mode']) ? json['mode'] as String : 'Wheel';
    for (final (key, target, limit) in [
      ('palette', palette, 64),
      ('recent', recent, 32),
    ]) {
      target.clear();
      target.addAll(
        (json[key] as List? ?? [])
            .whereType<int>()
            .where((c) => c >= 0 && c <= 0xffffffff)
            .toSet()
            .take(limit),
      );
    }
    if (migrated) {
      _save();
      await flush();
    }
  }

  Future<bool> _restoreNativeColors(Map json) async {
    if (['palette', 'recent', 'slots', 'recentSource'].every(json.containsKey))
      return false;
    const channel = MethodChannel('dev.tipstroke/media');
    final Map<String, dynamic>? native;
    try {
      native = await channel.invokeMapMethod<String, dynamic>(
        'legacyArtistColors',
      );
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
    if (native == null || !native.values.any((v) => v != null)) return false;
    List<int> channels(String value) {
      final colors = <int>[];
      for (final swatch in value.split(';')) {
        final parts = swatch.split(',').map(double.tryParse).toList();
        if (parts.length != 4 ||
            parts.any((n) => n == null || !n.isFinite || n < 0 || n > 1))
          continue;
        final rgba = parts.map((n) => (n! * 255).round()).toList();
        colors.add(rgba[3] << 24 | rgba[0] << 16 | rgba[1] << 8 | rgba[2]);
      }
      return colors;
    }

    if (native['palette'] case final String palette)
      json.putIfAbsent('palette', () => channels(palette));
    if (native['recentChannels'] case final String recent)
      json.putIfAbsent('recent', () => channels(recent));
    if (native['recentHex'] case final String recent) {
      json.putIfAbsent(
        'recent',
        () => recent
            .split(',')
            .map((color) => int.tryParse(color, radix: 16))
            .whereType<int>()
            .toList(),
      );
    }
    if (native['slots'] case final int slots)
      json.putIfAbsent('slots', () => slots);
    if (native['recentSource'] case final bool source)
      json.putIfAbsent('recentSource', () => source);
    return true;
  }

  void record(int color) {
    if (recent.firstOrNull == color) return;
    recent.remove(color);
    recent.insert(0, color);
    if (recent.length > 32) recent.removeLast();
    _save();
  }

  void toggle(int color) {
    if (!palette.remove(color) && palette.length < 64) palette.add(color);
    _save();
  }

  void _save() {
    final file = _file;
    if (file == null) return;
    final bytes = jsonEncode({
      'palette': palette,
      'recent': recent,
      'slots': slots,
      'drawingCount': drawingCount,
      'recentSource': useRecent,
      'originalImageColors': originalImageColors,
      'mode': mode,
    });
    _pending = _pending
        .then((_) async {
          await file.parent.create(recursive: true);
          final temp = File('${file.path}.tmp');
          await temp.writeAsString(bytes, flush: true);
          await temp.rename(file.path);
        })
        .catchError((Object error) {
          debugPrint('Color palette save failed: $error');
        });
  }
}

Future<int?> chooseArtistColor(
  BuildContext context,
  int start,
  ArtistColors colors, {
  BuildContext? anchor,
  List<int> drawn = const [],
  List<int> Function(int)? sampleDrawing,
  void Function(int, String)? addLinkedLayer,
  String? linkedLayerName,
  bool bookColors = false,
  Widget? existingColors,
  ValueChanged<int>? onPreview,
  ValueChanged<bool>? onAdjusting,
}) async {
  int? draft;
  final picked = await showEditorPanel<int>(
    context,
    anchor: anchor,
    size: const Size(576, 508),
    fitWidth: true,
    ownChrome: onPreview != null,
    builder: (_) => Theme(
      data: tipStrokeTheme(),
      child: _ColorPanel(
        start: start,
        colors: colors,
        drawn: drawn,
        sampleDrawing: sampleDrawing,
        addLinkedLayer: addLinkedLayer,
        linkedLayerName: linkedLayerName,
        bookColors: bookColors,
        existingColors: existingColors,
        live: onPreview != null,
        onAdjusting: onAdjusting,
        onDraft: (value) {
          draft = value;
          if (value != null) onPreview?.call(value);
        },
      ),
    ),
  );
  final result = picked ?? draft;
  if (result == null || result < 0) return null;
  if (result != start) colors.previousPickerColor = start;
  return result;
}

class _ColorPanel extends StatefulWidget {
  const _ColorPanel({
    required this.start,
    required this.colors,
    required this.drawn,
    required this.sampleDrawing,
    required this.addLinkedLayer,
    required this.linkedLayerName,
    required this.bookColors,
    this.existingColors,
    required this.onDraft,
    required this.live,
    this.onAdjusting,
  });
  final int start;
  final ArtistColors colors;
  final List<int> drawn;
  final List<int> Function(int)? sampleDrawing;
  final void Function(int, String)? addLinkedLayer;
  final String? linkedLayerName;
  final bool bookColors;
  final Widget? existingColors;
  final ValueChanged<int?> onDraft;
  final bool live;
  final ValueChanged<bool>? onAdjusting;
  @override
  State<_ColorPanel> createState() => _ColorPanelState();
}

class _ColorPanelState extends State<_ColorPanel> {
  late HSVColor hsv, harmonyAnchor;
  late List<int> drawn;
  late final TextEditingController hex;
  String harmony = 'Complementary';
  bool expanded = false;
  String? error;
  int get argb => hsv.toColor().toARGB32();
  String code(int c) =>
      (c & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase();
  @override
  void initState() {
    super.initState();
    hsv = HSVColor.fromColor(Color(widget.start));
    harmonyAnchor = hsv;
    drawn = widget.drawn;
    hex = TextEditingController(text: code(widget.start));
  }

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  void apply(HSVColor value) => setState(() {
    hsv = value;
    hex.text = code(argb);
    widget.onDraft(argb);
    error = null;
  });
  Future<void> createLinkedLayer() async {
    var name = '';
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Name linked color'),
        content: TextField(
          autofocus: true,
          maxLength: 80,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Color name',
            hintText: 'Face, jacket, hair…',
          ),
          onChanged: (value) => name = value,
          onSubmitted: (value) => Navigator.pop(dialog, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, name),
            child: const Text('Create layer'),
          ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    final create = widget.addLinkedLayer!;
    Navigator.pop(context, -1);
    create(argb, chosen);
  }

  void updateDrawingCount(int n) => setState(() {
    widget.colors.setDrawingCount(n);
    drawn =
        widget.sampleDrawing?.call(widget.colors.drawingCount) ?? widget.drawn;
  });

  void parse(String raw) {
    final s = raw.trim().replaceFirst('#', '');
    if (!RegExp('^[a-fA-F0-9]{6}\$').hasMatch(s)) {
      widget.onDraft(null);
      setState(() => error = 'Enter six hex digits');
      return;
    }
    setState(() {
      hsv = HSVColor.fromColor(Color(0xff000000 | int.parse(s, radix: 16)));
      widget.onDraft(argb);
      error = null;
    });
  }

  // Clip paint only. Keeping the original layout and pointer route prevents
  // the wheel or fine slider from moving under the finger during a drag.
  Rect? activeField;
  int? activePointer;

  Widget field(Widget child) {
    if (!widget.live) return child;
    void finish(PointerEvent e) {
      if (activePointer != e.pointer) return;
      activePointer = null;
      setState(() => activeField = null);
      widget.onAdjusting?.call(false);
    }

    return Builder(
      builder: (fieldContext) => Listener(
        onPointerDown: (e) {
          if (activePointer != null) return;
          activePointer = e.pointer;
          final box = fieldContext.findRenderObject() as RenderBox;
          final offset = box.localToGlobal(
            Offset.zero,
            ancestor: context.findRenderObject(),
          );
          setState(() => activeField = offset & box.size);
          widget.onAdjusting?.call(true);
        },
        onPointerUp: finish,
        onPointerCancel: finish,
        child: child,
      ),
    );
  }

  Widget slider(
    String label,
    double value,
    double max,
    ValueChanged<double> change,
  ) => SizedBox(
    height: 38,
    child: Row(
      children: [
        SizedBox(width: 27, child: Text(label)),
        Expanded(
          child: field(
            FineSlider(
              value: value.clamp(0, max),
              max: max,
              onChanged: change,
              semanticFormatterCallback: (v) => '$label ${v.round()}',
            ),
          ),
        ),
        SizedBox(width: 30, child: Text('${value.round()}')),
      ],
    ),
  );
  Widget swatches(Iterable<int> colors) => Wrap(
    spacing: 4,
    children: [
      for (final value in colors)
        IconButton(
          tooltip: '#${code(value)}',
          onPressed: () => apply(HSVColor.fromColor(Color(value))),
          icon: TipIcon(Icons.circle, color: Color(value)),
          style: IconButton.styleFrom(
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final c = hsv.toColor();
    final previous = argb == widget.start
        ? widget.colors.previousPickerColor ?? widget.start
        : widget.start;
    final shelf = widget.colors;
    void useColor() {
      if (error == null) Navigator.pop(context, argb);
    }

    final viewport = MediaQuery.sizeOf(context);
    final sidePanel = viewport.width >= 650 || viewport.width > viewport.height;
    final short = sidePanel && viewport.height < 450;
    Widget surface(bool wheel, HSVColor color, ValueChanged<HSVColor> update) =>
        Center(
          child: SizedBox(
            width: short
                ? (viewport.height * .39).clamp(112, 160)
                : sidePanel
                ? 204
                : 186,
            child: field(
              HsvSurface(wheel: wheel, color: color, onChanged: update),
            ),
          ),
        );

    final extras = Column(
      key: const ValueKey('color-history'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (shelf.recent.isNotEmpty) ...[
          const Text('Recently drawn'),
          swatches(shelf.recent.take(10).toList()),
          TextButton(
            onPressed: () => setState(shelf.clearRecent),
            child: const Text('Clear history'),
          ),
        ],
        if (widget.existingColors case final controls?) controls,
        if (widget.addLinkedLayer != null)
          TextButton.icon(
            icon: const TipIcon(Icons.link),
            label: Text(
              widget.bookColors
                  ? 'New project color layer'
                  : 'New linked color layer',
            ),
            onPressed: error == null ? createLinkedLayer : null,
          ),

        const Text('Toolbar colors'),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: true,
              icon: TipIcon(Icons.history),
              label: Text('Recent'),
            ),
            ButtonSegment(
              value: false,
              icon: TipIcon(Icons.blur_on),
              label: Text('Average'),
            ),
          ],
          selected: {shelf.useRecent},
          onSelectionChanged: (choice) {
            if (choice.single != shelf.useRecent) setState(shelf.switchSource);
          },
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${shelf.useRecent ? "Recent" : "Average"} slots'),
            IconButton(
              tooltip: 'Fewer slots',
              icon: const TipIcon(Icons.remove),
              onPressed: shelf.useRecent
                  ? shelf.slots <= 2
                        ? null
                        : () => setState(
                            () => shelf.configureSlots(shelf.slots - 1),
                          )
                  : shelf.drawingCount <= 1
                  ? null
                  : () => updateDrawingCount(shelf.drawingCount - 1),
            ),
            Text('${shelf.visibleSlots}'),
            IconButton(
              tooltip: 'More slots',
              icon: const TipIcon(Icons.add),
              onPressed: shelf.useRecent
                  ? shelf.slots >= 16
                        ? null
                        : () => setState(
                            () => shelf.configureSlots(shelf.slots + 1),
                          )
                  : shelf.drawingCount >= 8
                  ? null
                  : () => updateDrawingCount(shelf.drawingCount + 1),
            ),
          ],
        ),
        if (shelf.useRecent)
          const Text('Your most recently used colors, newest first.')
        else ...[
          const Text(
            'Similar colors on the canvas are averaged together. Fewer groups leave empty slots.',
          ),
          if (widget.sampleDrawing != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Original image colors'),
              value: shelf.originalImageColors,
              onChanged: (v) => setState(() {
                shelf.setOriginalImageColors(v);
                drawn = widget.sampleDrawing!(shelf.drawingCount);
              }),
            ),
          if (drawn.isNotEmpty) swatches(drawn),
        ],
        Text('Saved palette · ${shelf.palette.length}/64'),
        TextButton.icon(
          icon: const TipIcon(Icons.bookmark_add),
          label: const Text('Save current color'),
          onPressed: shelf.palette.contains(argb) || shelf.palette.length >= 64
              ? null
              : () => setState(() => shelf.toggle(argb)),
        ),
        if (shelf.palette.isNotEmpty)
          Wrap(
            spacing: 4,
            children: [
              for (final color in shelf.palette)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    swatches([color]),
                    IconButton(
                      tooltip: 'Remove #${code(color)} from palette',
                      icon: const TipIcon(
                        Icons.remove_circle_outline,
                        size: 18,
                      ),
                      onPressed: () => setState(() => shelf.toggle(color)),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
    final selector = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (shelf.mode == 'Wheel' || shelf.mode == 'Classic')
          surface(shelf.mode == 'Wheel', hsv, apply),

        if (shelf.mode == 'Classic') ...[
          slider('H', hsv.hue, 360, (v) => apply(hsv.withHue(v))),
          slider(
            'S',
            100 * hsv.saturation,
            100,
            (v) => apply(hsv.withSaturation(v / 100)),
          ),
          slider(
            'V',
            100 * hsv.value,
            100,
            (v) => apply(hsv.withValue(v / 100)),
          ),
        ],
        if (shelf.mode == 'Values')
          ColorValueFields(color: hsv, onChanged: apply),
        if (shelf.mode == 'Harmony') ...[
          surface(true, harmonyAnchor, (v) {
            harmonyAnchor = v;
            apply(v);
          }),
          DropdownButton<String>(
            isExpanded: true,
            value: harmony,
            items: [
              for (final name in harmonySchemes)
                DropdownMenuItem(value: name, child: Text(name)),
            ],
            onChanged: (v) => setState(() => harmony = v!),
          ),
          swatches(
            [0.0, ...harmonyOffsets(harmony)].map(
              (s) => harmonyAnchor
                  .withHue((harmonyAnchor.hue + s) % 360)
                  .toColor()
                  .toARGB32(),
            ),
          ),
        ],
      ],
    );
    final controls = LayoutBuilder(
      builder: (_, bounds) {
        final wide = expanded && bounds.maxWidth >= 532;
        final short =
            bounds.maxHeight < 210 ||
            MediaQuery.textScalerOf(context).scale(14) > 23;
        final bar = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous color',
                  icon: TipIcon(Icons.circle, color: Color(previous)),
                  onPressed: () => apply(HSVColor.fromColor(Color(previous))),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white54),
                  ),
                  child: const SizedBox.square(dimension: 22),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: hex,
                    decoration: InputDecoration(
                      labelText: 'Hex',
                      isDense: true,
                      suffixIcon: CopyHexButton(
                        digits: error == null ? code(argb) : null,
                      ),
                      prefixText: '#',
                      errorText: error,
                    ),
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.done,
                    onChanged: parse,
                    onSubmitted: (_) => useColor(),
                  ),
                ),
                IconButton(
                  tooltip: expanded
                      ? 'Collapse color history'
                      : 'Expand color history',
                  onPressed: () => setState(() => expanded = !expanded),
                  icon: TipIcon(
                    expanded ? Icons.chevron_left : Icons.history,
                    color: expanded ? canvasAccent : null,
                    size: 20,
                  ),
                ),
                IconButton(
                  tooltip: 'Close colors',
                  onPressed: () => Navigator.pop(context),
                  icon: const TipIcon(Icons.close, size: 20),
                ),
              ],
            ),
            if (widget.linkedLayerName case final name?)
              Row(
                children: [
                  TipIcon(Icons.circle, size: 16, color: Color(widget.start)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 6),
            ColorModeButtons(
              mode: shelf.mode,
              color: error == null ? hsv : null,
              onChanged: (mode) => setState(() {
                harmonyAnchor = hsv;
                shelf.changeMode(mode);
              }),
            ),
          ],
        );
        final main = SizedBox(
          width: bounds.maxWidth.clamp(0, 304),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!short) bar,
                Flexible(
                  child: SingleChildScrollView(
                    primary: false,
                    key: ValueKey('selector-${shelf.mode}'),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (short) bar,
                        const SizedBox(height: 6),
                        selector,
                        if (expanded && !wide) ...[const Divider(), extras],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            main,
            if (wide)
              Flexible(
                child: Container(
                  height: bounds.maxHeight.clamp(0, 421),
                  decoration: const BoxDecoration(
                    border: Border(left: BorderSide(color: Colors.white12)),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: SingleChildScrollView(primary: false, child: extras),
                ),
              ),
          ],
        );
      },
    );
    final panel = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            useColor,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): useColor,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context, -1),
      },
      child: Focus(
        autofocus: true,
        child: KeyedSubtree(
          key: const ValueKey('color-palette'),
          child: controls,
        ),
      ),
    );
    if (!widget.live) return panel;
    return ChromeIsland(
      transparent: activeField != null,
      child: ClipRect(clipper: _ColorFieldClip(activeField), child: panel),
    );
  }
}

class _ColorFieldClip extends CustomClipper<Rect> {
  const _ColorFieldClip(this.field);
  final Rect? field;

  @override
  Rect getClip(Size size) => field ?? Offset.zero & size;

  @override
  bool shouldReclip(_ColorFieldClip old) => field != old.field;
}

class QuickColorShelf extends StatelessWidget {
  const QuickColorShelf({
    super.key,
    required this.colors,
    required this.drawn,
    required this.selected,
    required this.openPicker,
    required this.onSourceChanged,
    this.onDropEnded,
    this.pickerKey,
    this.vertical = false,
    this.compact = false,
    required this.onSelected,
  });
  final bool vertical, compact;
  final ArtistColors colors;
  final List<int> drawn;
  final int selected;
  final VoidCallback openPicker, onSourceChanged;
  final VoidCallback? onDropEnded;
  final Key? pickerKey;
  final ValueChanged<int> onSelected;

  Widget _swatch(
    String label,
    int value,
    double size,
    VoidCallback action,
    bool active,
  ) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      selected: active,
      label: label,
      child: InkResponse(
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Color(value),
              border: Border.all(
                color: active ? Colors.white : Colors.white54,
                width: active ? 2 : 1,
              ),
            ),
            child: SizedBox.square(dimension: size),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final quick = colors.quickColors(drawn);
    final source = colors.useRecent ? 'Recent colors' : 'Average';
    final picker = Draggable<int>(
      key: pickerKey,
      data: selected,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      maxSimultaneousDrags: 1,
      onDragEnd: (_) => onDropEnded?.call(),
      feedback: FractionalTranslation(
        translation: const Offset(-.5, -.5),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color(selected),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: const SizedBox.square(dimension: 32),
        ),
      ),
      child: Semantics(
        hint: 'Drag onto the canvas to fill',
        child: _swatch('Colors', selected, 32, openPicker, true),
      ),
    );
    if (compact) return picker;
    final sourceSwitch = Tooltip(
      message: source,
      child: Semantics(
        label: source,
        hint: colors.useRecent
            ? 'Switch to Average'
            : 'Switch to recent colors',
        button: true,
        child: InkResponse(
          onTap: onSourceChanged,
          child: SizedBox(
            width: 26,
            height: 44,
            child: UprightControl(
              child: TipIcon(
                colors.useRecent ? Icons.history : Icons.blur_on,
                size: 19,
              ),
            ),
          ),
        ),
      ),
    );
    final swatches = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < colors.visibleSlots; i += 2)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int j = i; j < i + 2 && j < colors.visibleSlots; j++)
                if (j < quick.length)
                  _swatch(
                    'Quick color ${j + 1}',
                    quick[j],
                    17,
                    () => onSelected(quick[j]),
                    quick[j] == selected,
                  )
                else
                  const SizedBox.square(
                    dimension: 21,
                    child: TipIcon(
                      Icons.circle_outlined,
                      size: 16,
                      color: Colors.white30,
                    ),
                  ),
            ],
          ),
      ],
    );
    final grid = FittedBox(fit: BoxFit.scaleDown, child: swatches);
    if (vertical) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [picker, sourceSwitch]),
          grid,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        picker,
        sourceSwitch,
        Flexible(child: grid),
      ],
    );
  }
}

const harmonySchemes = [
  'Complementary',
  'Split complementary',
  'Analogous',
  'Triadic',
  'Tetradic',
];
List<double> harmonyOffsets(String harmony) => switch (harmony) {
  'Analogous' => <double>[30, -30],
  'Split complementary' => <double>[150, 210],
  'Triadic' => <double>[120, 240],
  'Tetradic' => <double>[90, 180, 270],
  _ => <double>[180],
};

class ColorValueFields extends StatelessWidget {
  const ColorValueFields({
    super.key,
    required this.color,
    required this.onChanged,
  });
  final HSVColor color;
  final ValueChanged<HSVColor> onChanged;
  @override
  Widget build(BuildContext context) {
    final hsv = color;
    final argb = hsv.toColor().toARGB32();
    final rgb = [
      for (final (label, shift) in [('R', 16), ('G', 8), ('B', 0)])
        (
          label,
          (argb >> shift) & 255,
          255,
          (int v) => onChanged(
            HSVColor.fromColor(Color((argb & ~(255 << shift)) | (v << shift))),
          ),
        ),
    ];
    final hsvValues = [
      (
        'H',
        hsv.hue.round(),
        360,
        (int v) => onChanged(hsv.withHue(v.toDouble())),
      ),
      (
        'S',
        (100 * hsv.saturation).round(),
        100,
        (int v) => onChanged(hsv.withSaturation(v / 100)),
      ),
      (
        'V',
        (100 * hsv.value).round(),
        100,
        (int v) => onChanged(hsv.withValue(v / 100)),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (title, channels) in [('RGB', rgb), ('HSV', hsvValues)]) ...[
          Text(title),
          Row(
            children: [
              for (final (label, value, max, change) in channels)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: _ChannelValue(
                      key: ValueKey(label),
                      label: label,
                      value: value,
                      max: max,
                      onChange: change,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ChannelValue extends StatefulWidget {
  const _ChannelValue({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    required this.onChange,
  });
  final String label;
  final int value, max;
  final ValueChanged<int> onChange;
  @override
  State<_ChannelValue> createState() => _ChannelValueState();
}

class _ChannelValueState extends State<_ChannelValue> {
  late final text = TextEditingController(text: widget.value.toString());
  @override
  void didUpdateWidget(_ChannelValue old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != int.tryParse(text.text)) {
      text.text = widget.value.toString();
    }
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: text,
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: '0–${widget.max}',
    ),
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(3),
    ],
    onChanged: (raw) {
      final value = int.tryParse(raw);
      if (value == null) return;
      final bounded = value.clamp(0, widget.max);
      if (bounded != value) text.text = bounded.toString();
      widget.onChange(bounded);
    },
    onTapOutside: (_) {
      if (text.text.isEmpty) text.text = widget.value.toString();
      FocusScope.of(context).unfocus();
    },
  );
}
