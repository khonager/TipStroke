import 'paper_preview.dart';
import 'palette_dialog.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils;

import 'fine_slider.dart';
import 'drawing_palette.dart' show maxAverageColors;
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
    'Harmony' || 'Palettes' =>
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
    this.showPalettes = false,
    required this.color,
    required this.onChanged,
  });

  final bool showPalettes;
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
        if (showPalettes || name != "Palettes")
          ButtonSegment(
            value: name,
            tooltip: name,
            label: MediaQuery.textScalerOf(context).scale(13) <= 16
                ? FittedBox(
                    child: Text(name, style: const TextStyle(fontSize: 13)),
                  )
                : null,
            icon: MediaQuery.textScalerOf(context).scale(13) <= 16
                ? null
                : TipIcon(switch (name) {
                    'Wheel' => Icons.donut_large,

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

class ColorCollection {
  ColorCollection(this.name, [Iterable<int> values = const []])
    : colors = values.toList();
  String name;
  final List<int> colors;
  Map<String, dynamic> toJson() => {'name': name, 'colors': colors};
}

class ArtistColors {
  int? previousPickerColor;
  final recent = <int>[];
  final palettes = [ColorCollection('My palette')];
  int activePalette = 0;
  List<int> get palette => palettes[activePalette].colors;
  void selectPalette(int index) {
    activePalette = index;
    _save();
  }

  void addPalette(String name, [Iterable<int> values = const []]) {
    palettes.add(ColorCollection(name, values));
    selectPalette(palettes.length - 1);
  }

  void renamePalette(int index, String name) {
    palettes[index].name = name;
    _save();
  }

  void removePalette(int index) {
    if (palettes.length == 1) return;
    palettes.removeAt(index);
    if (activePalette > index || activePalette >= palettes.length)
      activePalette--;
    _save();
  }

  void removeSwatch(int index, int value) {
    palettes[index].colors.remove(value);
    _save();
  }

  int slots = 4, drawingCount = 3;
  bool useRecent = false, originalImageColors = false;
  String mode = 'Wheel';
  static const modes = ['Wheel', 'Values', 'Harmony', 'Palettes'];

  int get visibleSlots => useRecent ? slots : drawingCount;
  List<int> quickColors(List<int> drawn) =>
      (useRecent ? recent : drawn).take(visibleSlots).toList();
  void setDrawingCount(int n) {
    drawingCount = n.clamp(1, maxAverageColors);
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
    slots = (json['slots'] is int ? json['slots'] as int : 4).clamp(2, 16);
    drawingCount =
        (json['drawingCount'] is int ? json['drawingCount'] as int : 3).clamp(
          1,
          maxAverageColors,
        );
    useRecent = json['recentSource'] == true;
    originalImageColors = json['originalImageColors'] == true;
    mode = json['mode'] == 'Classic'
        ? 'Values'
        : modes.contains(json['mode'])
        ? json['mode'] as String
        : 'Wheel';
    palettes.clear();
    if (json['palettes'] case final List stored) {
      for (final entry in stored) {
        if (entry case {
          'name': final String name,
          'colors': final List values,
        }) {
          palettes.add(
            ColorCollection(
              name,
              values
                  .whereType<int>()
                  .where((v) => v >= 0 && v <= 0xffffffff)
                  .toSet()
                  .take(64),
            ),
          );
        }
      }
    }
    final migrate = palettes.isEmpty;
    if (migrate) palettes.add(ColorCollection('My palette'));
    activePalette =
        (json['activePalette'] is int ? json['activePalette'] as int : 0).clamp(
          0,
          palettes.length - 1,
        );
    for (final (key, target, limit) in [
      if (migrate) ('palette', palette, 64),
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
  }

  // An explicit selection can move the outgoing swatch. Recording a stroke,
  // restoring a document and changing layers must never start that animation.
  int _selectionRevision = 0;
  void recordSelection(int previous) {
    _selectionRevision++;
    record(previous);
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
      'palettes': palettes,
      'activePalette': activePalette,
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
  var clearHistory = false;
  final picked = await showEditorPanel<int>(
    context,
    anchor: anchor,
    size: Size((MediaQuery.sizeOf(context).width - 56).clamp(280, 384), 812),
    fitWidth: true,
    ownChrome: onPreview != null,
    outsideResult: () => draft,
    builder: (_) => Theme(
      data: tipStrokeTheme(),
      child: ArtistColorPanel(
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
        onClearHistory: () => clearHistory = true,
        onDraft: (value) {
          draft = value;
          if (value != null) onPreview?.call(value);
        },
      ),
    ),
  );
  if (picked == null || picked < 0) return null;
  if (clearHistory) colors.clearRecent();
  if (picked != start) colors.previousPickerColor = start;
  return picked;
}

class ArtistColorPanel extends StatefulWidget {
  const ArtistColorPanel({
    super.key,
    this.paperOpacity,
    this.previousOpacity,
    this.onPaperAlpha,
    this.paperControls,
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
    this.onClearHistory,
  });
  final double? paperOpacity, previousOpacity;
  final ValueChanged<double>? onPaperAlpha;
  final Widget? paperControls;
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
  final VoidCallback? onClearHistory;
  @override
  State<ArtistColorPanel> createState() => _ArtistColorPanelState();
}

class _ArtistColorPanelState extends State<ArtistColorPanel> {
  late HSVColor hsv, harmonyAnchor;
  late List<int> drawn;
  late final TextEditingController hex;
  bool clearHistory = false;
  String harmony = 'Complementary';
  late bool expanded = widget.paperOpacity == null;
  int? editing;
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

  @override
  void didUpdateWidget(ArtistColorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.paperOpacity != oldWidget.paperOpacity &&
        error == null &&
        hex.text.trim().replaceFirst('#', '').length == 8) {
      final alpha = (widget.paperOpacity! * 255)
          .round()
          .toRadixString(16)
          .padLeft(2, '0');
      final next = '${alpha.toUpperCase()}${code(argb)}';
      if (hex.text.trim().replaceFirst('#', '').toUpperCase() != next)
        hex.text = next;
    }
  }

  void apply(HSVColor value, {bool keepAnchor = false}) => setState(() {
    hsv = value;
    if (!keepAnchor) harmonyAnchor = value;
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
    final alpha = widget.paperOpacity != null && s.length == 8;
    if (!(alpha ? RegExp(r'^[a-fA-F0-9]{8}$') : RegExp(r'^[a-fA-F0-9]{6}$'))
        .hasMatch(s)) {
      widget.onDraft(null);
      setState(
        () => error = widget.paperOpacity == null
            ? 'Enter six hex digits'
            : 'RRGGBB or AARRGGBB',
      );
      return;
    }
    setState(() {
      hsv = harmonyAnchor = HSVColor.fromColor(
        Color(0xff000000 | int.parse(s, radix: 16)),
      );
      if (alpha)
        widget.onPaperAlpha!(int.parse(s.substring(0, 2), radix: 16) / 255);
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

  Widget swatches(
    Iterable<int> values, {
    int? removeFrom,
    bool distribute = false,
    bool harmonySwatches = false,
  }) => LayoutBuilder(
    builder: (_, box) {
      final colors = values.toList();
      if (colors.isEmpty) return const SizedBox.shrink();
      final count = (box.maxWidth / 32).floor().clamp(
        1,
        distribute ? colors.length : 10,
      );
      final width = (box.maxWidth - 2 * (count - 1)) / count;
      return Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final v in colors)
            Tooltip(
              message: removeFrom == null
                  ? '#${code(v)}'
                  : 'Remove #${code(v)} from palette',
              child: Material(
                color: Color(v),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                  side: v == argb
                      ? BorderSide(
                          width: 2,
                          color:
                              ThemeData.estimateBrightnessForColor(Color(v)) ==
                                  Brightness.dark
                              ? Colors.white
                              : Colors.black,
                        )
                      : const BorderSide(color: Colors.white12),
                ),
                child: InkWell(
                  onTap: removeFrom == null
                      ? () => apply(
                          HSVColor.fromColor(Color(v)),
                          keepAnchor: harmonySwatches,
                        )
                      : () => setState(
                          () => widget.colors.removeSwatch(removeFrom, v),
                        ),
                  child: SizedBox(
                    width: width,
                    height: 36,
                    child: removeFrom == null
                        ? null
                        : const Center(
                            child: CircleAvatar(
                              radius: 10,
                              backgroundColor: Colors.black87,
                              child: Icon(
                                Icons.close,
                                size: 15,
                                color: Colors.white,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  Future<void> importPalette({required bool fromImage}) async {
    final draft = await choosePalette(context, fromImage: fromImage);
    if (!mounted || draft == null) return;
    setState(() {
      editing = null;
      widget.colors.addPalette(draft.name, draft.colors);
    });
  }

  Future<void> namePalette([int? index]) async {
    final shelf = widget.colors;
    var name = index == null ? '' : shelf.palettes[index].name;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(index == null ? 'New palette' : 'Rename palette'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 48,
          decoration: const InputDecoration(labelText: 'Palette name'),
          onChanged: (v) => name = v,
          onFieldSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, name.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      editing = null;
      if (index == null) {
        shelf.addPalette(result);
      } else {
        shelf.renamePalette(index, result);
      }
    });
  }

  Future<void> deletePalette(int i) async {
    final shelf = widget.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${shelf.palettes[i].name}?'),
        content: const Text('This removes all saved colors in this palette.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (mounted && ok == true)
      setState(() {
        editing = null;
        shelf.removePalette(i);
      });
  }

  Widget paletteCard(int i, {bool single = false}) {
    final shelf = widget.colors, entry = shelf.palettes[i];
    final writable = widget.paperOpacity == null;
    final active = i == shelf.activePalette;
    final edit = !single && editing == i;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(9, 0, 9, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: Colors.white.withValues(alpha: .06),
        border: Border.all(
          color: active && !single ? canvasAccent : Colors.white12,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => setState(() {
                    editing = null;
                    if (single) {
                      shelf.changeMode('Palettes');
                    } else {
                      shelf.selectPalette(i);
                    }
                  }),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 46),
                    child: Row(
                      children: [
                        if (active && !single)
                          const TipIcon(
                            Icons.check,
                            color: canvasAccent,
                            size: 18,
                          ),
                        Flexible(
                          child: Text(
                            entry.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (single)
                          const TipIcon(Icons.chevron_right, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
              if (writable && active && !edit)
                IconButton(
                  tooltip: 'Save current color',
                  onPressed:
                      error != null ||
                          entry.colors.contains(argb) ||
                          entry.colors.length >= 64
                      ? null
                      : () => setState(() => shelf.toggle(argb)),
                  icon: const TipIcon(Icons.add),
                ),
              if (writable && !single)
                TextButton(
                  onPressed: () => setState(() => editing = edit ? null : i),
                  child: Text(edit ? 'Done' : 'Edit'),
                ),
            ],
          ),
          if (edit)
            Wrap(
              children: [
                TextButton(
                  onPressed: () => namePalette(i),
                  child: const Text('Rename'),
                ),
                if (shelf.palettes.length > 1)
                  TextButton(
                    onPressed: () => deletePalette(i),
                    child: const Text('Delete palette'),
                  ),
              ],
            ),
          if (entry.colors.isEmpty)
            Text(
              !writable
                  ? 'Empty palette'
                  : active
                  ? 'Tap + to save the current color'
                  : 'Tap the name to select',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            swatches(entry.colors, removeFrom: edit ? i : null),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paper = widget.paperOpacity != null;
    final c = hsv.toColor();
    final previous = argb == widget.start
        ? widget.colors.previousPickerColor ?? widget.start
        : widget.start;
    final shelf = widget.colors;
    void useColor() {
      if (paper) {
        FocusScope.of(context).unfocus();
        return;
      }
      if (error == null) Navigator.pop(context, argb);
    }

    final viewport = MediaQuery.sizeOf(context);
    final sidePanel = viewport.width >= 650 || viewport.width > viewport.height;
    final short = sidePanel && viewport.height < 450;
    Widget surface(bool wheel, HSVColor color, ValueChanged<HSVColor> update) =>
        Center(
          child: SizedBox(
            width: paper && shelf.mode == 'Harmony'
                ? 140
                : short
                ? (viewport.height * .39).clamp(112, 160)
                : sidePanel
                ? 204
                : 186,
            child: field(
              HsvSurface(
                wheel: wheel,
                color: color,
                onChanged: update,
                harmony: shelf.mode == "Harmony"
                    ? harmonyOffsets(harmony)
                    : null,
              ),
            ),
          ),
        );

    final extras = Column(
      key: const ValueKey('color-history'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Recent colors')),
            if (!paper)
              PopupMenuButton<int>(
                tooltip: 'Recent color slots',
                onSelected: (n) => setState(() => shelf.configureSlots(n)),
                itemBuilder: (_) => [
                  for (int i = 2; i <= 16; i++)
                    CheckedPopupMenuItem(
                      value: i,
                      checked: i == shelf.slots,
                      child: Text('$i'),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${shelf.slots}'),
                      const TipIcon(Icons.arrow_drop_down, size: 16),
                    ],
                  ),
                ),
              ),
            if (!paper)
              IconButton(
                tooltip: 'Clear history',
                onPressed: clearHistory || shelf.recent.isEmpty
                    ? null
                    : () {
                        setState(() => clearHistory = true);
                        widget.onClearHistory?.call();
                      },
                icon: const TipIcon(Icons.history_toggle_off, size: 20),
              ),
          ],
        ),
        if (clearHistory || shelf.recent.isEmpty)
          const Text('Draw to add colors')
        else
          swatches(shelf.recent.take(shelf.slots)),
        Row(
          children: [
            const Expanded(child: Text('Average colors')),
            IconButton(
              tooltip: 'Fewer average colors',
              icon: const TipIcon(Icons.remove, size: 18),
              onPressed: shelf.drawingCount > 1
                  ? () => updateDrawingCount(shelf.drawingCount - 1)
                  : null,
            ),
            // Reserve two digits so the minus target and its hover anchor
            // stay put during rapid taps across 9 ↔ 10.
            Stack(
              alignment: Alignment.center,
              children: [
                const Opacity(opacity: 0, child: Text('00')),
                Text(
                  '${shelf.drawingCount}',
                  semanticsLabel: '${shelf.drawingCount} average colors',
                ),
              ],
            ),
            IconButton(
              tooltip: 'More average colors',
              icon: const TipIcon(Icons.add, size: 18),
              onPressed: shelf.drawingCount < maxAverageColors
                  ? () => updateDrawingCount(shelf.drawingCount + 1)
                  : null,
            ),
          ],
        ),
        if (drawn.isEmpty)
          const Text('No painted colors yet')
        else
          swatches(drawn.take(shelf.drawingCount), distribute: true),
        paletteCard(shelf.activePalette, single: true),
        if (widget.sampleDrawing != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Original image colors'),
            value: shelf.originalImageColors,
            onChanged: (v) {
              shelf.setOriginalImageColors(v);
              updateDrawingCount(shelf.drawingCount);
            },
          ),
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
      ],
    );
    final selector = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (shelf.mode == 'Palettes') ...[
          if (!paper)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => namePalette(),
                  icon: const TipIcon(Icons.add),
                  label: const Text('New palette'),
                ),
                TextButton.icon(
                  onPressed: () => importPalette(fromImage: false),
                  icon: const TipIcon(Icons.move_to_inbox_outlined),
                  label: const Text('Import palette'),
                ),
                TextButton.icon(
                  onPressed: () => importPalette(fromImage: true),
                  icon: const TipIcon(Icons.photo_outlined),
                  label: const Text('From image'),
                ),
              ],
            ),
          for (int i = 0; i < shelf.palettes.length; i++) paletteCard(i),
        ],
        if (shelf.mode == 'Wheel') surface(true, hsv, apply),
        if (shelf.mode == 'Values')
          ColorValueFields(color: hsv, onChanged: apply, wrapField: field),
        if (shelf.mode == 'Harmony') ...[
          surface(true, harmonyAnchor, apply),
          field(
            BrightnessControl(
              color: harmonyAnchor,
              onChanged: (next) {
                harmonyAnchor = next;
                apply(hsv.withValue(next.value), keepAnchor: true);
              },
            ),
          ),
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
            harmonySwatches: true,
          ),
        ],
      ],
    );
    final controls = LayoutBuilder(
      builder: (_, bounds) {
        final showHistory = expanded && shelf.mode != "Palettes";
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
                  icon: paper
                      ? SizedBox.square(
                          dimension: 22,
                          child: PaperPreview(
                            Color(previous)
                                .withValues(alpha: widget.previousOpacity),
                            circle: true,
                          ),
                        )
                      : TipIcon(Icons.circle, color: Color(previous)),
                  onPressed: () {
                    if (paper) widget.onPaperAlpha!(widget.previousOpacity!);
                    apply(HSVColor.fromColor(Color(previous)));
                  },
                ),
                if (paper)
                  const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: TipIcon(Icons.arrow_forward, size: 16),
                  ),
                if (paper)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white54),
                    ),
                    child: SizedBox.square(
                      dimension: 22,
                      child: PaperPreview(
                        c.withValues(alpha: widget.paperOpacity),
                        circle: true,
                      ),
                    ),
                  )
                else
                  IconButton(
                    tooltip: 'Use color',
                    constraints: const BoxConstraints.tightFor(
                      width: 38,
                      height: 44,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: error == null ? useColor : null,
                    icon: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white54),
                      ),
                      child: SizedBox.square(
                        dimension: 26,
                        child: error == null
                            ? TipIcon(
                                Icons.check,
                                size: 18,
                                color: c.computeLuminance() > .4
                                    ? Colors.black
                                    : Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: hex,
                    decoration: InputDecoration(
                      labelText: paper ? 'Hex color' : 'Hex',
                      isDense: true,
                      suffixIcon: CopyHexButton(
                        digits: error == null
                            ? (paper &&
                                      hex.text
                                              .trim()
                                              .replaceFirst('#', '')
                                              .length ==
                                          8
                                  ? hex.text.trim().replaceFirst('#', '')
                                  : code(argb))
                            : null,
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
                if (shelf.mode != 'Palettes')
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
                if (!paper)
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
              showPalettes: true,
              color: error == null ? hsv : null,
              onChanged: (mode) => setState(() {
                editing = null;
                harmonyAnchor = hsv;
                shelf.changeMode(mode);
              }),
            ),
          ],
        );
        if (paper &&
            bounds.maxWidth >= 428 &&
            bounds.maxHeight < 280 &&
            shelf.mode == 'Wheel') {
          return Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    children: [
                      bar,
                      widget.paperControls!,
                      if (showHistory) extras,
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(width: bounds.maxWidth - 300, child: selector),
            ],
          );
        }
        final main = SizedBox(
          width: bounds.maxWidth,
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
                        if (widget.paperControls case final controls?) controls,
                        if (showHistory) ...[const Divider(), extras],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        return main;
      },
    );
    if (paper)
      return KeyedSubtree(
        key: const ValueKey('color-palette'),
        child: controls,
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

class QuickColorShelf extends StatefulWidget {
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

  @override
  State<QuickColorShelf> createState() => _QuickColorShelfState();
}

class _QuickColorShelfState extends State<QuickColorShelf>
    with SingleTickerProviderStateMixin {
  final _surface = GlobalKey(), _active = GlobalKey(), _slot = GlobalKey();
  late final AnimationController _motion;
  int? _moving;
  late int _revision;
  late bool _recent;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _motion =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 270),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed)
            setState(() => _moving = null);
        });
    _revision = widget.colors._selectionRevision;
    _recent = widget.colors.useRecent;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && _moving != null) _stop();
  }

  void _stop() {
    _motion.stop();
    _moving = null;
  }

  @override
  void didUpdateWidget(QuickColorShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    final colors = widget.colors;
    final manual = _revision != colors._selectionRevision;
    final changed = oldWidget.selected != widget.selected;
    if (_moving != null &&
        (widget.compact ||
            !colors.useRecent ||
            changed ||
            colors.recent.firstOrNull != _moving)) {
      _stop();
    }
    if (manual &&
        changed &&
        identical(oldWidget.colors, colors) &&
        _recent &&
        colors.useRecent &&
        !_reduceMotion &&
        !oldWidget.compact &&
        !widget.compact &&
        colors.recent.firstOrNull == oldWidget.selected) {
      _moving = oldWidget.selected;
      _motion.forward(from: 0);
    }
    _revision = colors._selectionRevision;
    _recent = colors.useRecent;
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  Widget _swatch(
    String label,
    int value,
    double size,
    VoidCallback action,
    bool active, {
    int? slot,
  }) {
    final average = slot != null && !widget.colors.useRecent;
    final recent = slot != null && !average;
    final hidden = slot == 0 && _moving != null;
    final shape = BoxDecoration(
      shape: BoxShape.circle,
      color: hidden ? Colors.transparent : Color(value),
      border: Border.all(
        color: hidden
            ? Colors.transparent
            : active
            ? Colors.white
            : Colors.white54,
        width: active ? 2 : 1,
      ),
    );
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: InkResponse(
          // The circle itself is the feedback for a recent color tap.
          splashFactory: recent ? NoSplash.splashFactory : null,
          highlightColor: recent ? Colors.transparent : null,
          hoverColor: recent ? Colors.transparent : null,
          onTap: action,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: average && !_reduceMotion
                ? AnimatedContainer(
                    duration: const Duration(milliseconds: 210),
                    curve: Curves.easeInOut,
                    width: size,
                    height: size,
                    decoration: shape,
                  )
                : DecoratedBox(
                    key: slot == null
                        ? _active
                        : slot == 0
                        ? _slot
                        : null,
                    decoration: shape,
                    child: SizedBox.square(dimension: size),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final selected = widget.selected;
    final quick = colors.quickColors(widget.drawn);
    final source = colors.useRecent ? 'Recent colors' : 'Average';
    final picker = Draggable<int>(
      key: widget.pickerKey,
      data: selected,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      maxSimultaneousDrags: 1,
      onDragEnd: (_) => widget.onDropEnded?.call(),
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
        child: _swatch('Colors', selected, 32, widget.openPicker, true),
      ),
    );
    if (widget.compact) return picker;
    final sourceSwitch = Tooltip(
      message: source,
      child: Semantics(
        label: source,
        hint: colors.useRecent
            ? 'Switch to Average'
            : 'Switch to recent colors',
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: widget.onSourceChanged,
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
                    () => widget.onSelected(quick[j]),
                    quick[j] == selected,
                    slot: j,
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
    final content = widget.vertical
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [picker, sourceSwitch],
              ),
              grid,
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              picker,
              sourceSwitch,
              Flexible(child: grid),
            ],
          );
    return RepaintBoundary(
      child: CustomPaint(
        key: _surface,
        foregroundPainter: _moving == null
            ? null
            : _DepartingColor(_motion, _moving!, _surface, _active, _slot),
        child: content,
      ),
    );
  }
}

/// Resolve the real post-layout circles, including FittedBox scale, RTL and
/// a resize mid-flight. Only this decoration needs a tick, never the paper.
class _DepartingColor extends CustomPainter {
  _DepartingColor(this.motion, this.color, this.surface, this.from, this.to)
    : super(repaint: motion);
  final Animation<double> motion;
  final int color;
  final GlobalKey surface, from, to;

  @override
  void paint(Canvas canvas, Size size) {
    final root = surface.currentContext?.findRenderObject();
    if (root == null) return;
    Rect? circle(GlobalKey key) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) return null;
      return MatrixUtils.transformRect(
        box.getTransformTo(root),
        Offset.zero & box.size,
      );
    }

    final a = circle(from), b = circle(to);
    if (a == null || b == null || a.isEmpty || b.isEmpty) return;
    final t = Curves.easeInOutCubic.transform(motion.value);
    final rect = Rect.lerp(a, b, t)!;
    final center = rect.center.translate(0, -20 * t * (1 - t));
    final radius = rect.shortestSide / 2;
    final width = (2 - t).clamp(0.0, radius);
    canvas.drawCircle(center, radius, Paint()..color = Color(color));
    canvas.drawCircle(
      center,
      radius - width / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = Color.lerp(Colors.white, Colors.white54, t)!,
    );
  }

  @override
  bool shouldRepaint(_DepartingColor old) =>
      old.color != color || old.motion != motion;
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

class _ColorRail extends StatelessWidget {
  const _ColorRail(this.colors, this.value, this.onChanged, this.name);
  final List<Color> colors;
  final double value;
  final ValueChanged<double> onChanged;
  final String name;
  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Container(
        height: 12,
        margin: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: colors,
          ),
        ),
      ),
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          thumbColor: Colors.white,
          activeTrackColor: Colors.transparent,
          inactiveTrackColor: Colors.transparent,
          trackHeight: 0,
        ),
        child: FineSlider(
          value: value,
          onChanged: onChanged,
          semanticFormatterCallback: (v) => '$name ${(v * 100).round()}%',
        ),
      ),
    ],
  );
}

class BrightnessControl extends StatelessWidget {
  const BrightnessControl({
    super.key,
    required this.color,
    required this.onChanged,
  });
  final HSVColor color;
  final ValueChanged<HSVColor> onChanged;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Tooltip(
        message: 'Brightness',
        child: TipIcon(Icons.brightness_6, size: 18),
      ),
      Expanded(
        child: _ColorRail(
          [Colors.black, color.withValue(1).toColor()],
          color.value,
          (v) => onChanged(color.withValue(v)),
          'Brightness',
        ),
      ),
      Text('${(100 * color.value).round()}%'),
    ],
  );
}

class ColorValueFields extends StatelessWidget {
  const ColorValueFields({
    super.key,
    this.wrapField,
    required this.color,
    required this.onChanged,
  });
  final Widget Function(Widget)? wrapField;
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

    Widget rail(String label, int n, int max, ValueChanged<int> change) {
      final shift = switch (label) {
        'R' => 16,
        'G' => 8,
        _ => 0,
      };
      final stops = switch (label) {
        'H' => [
          for (int i = 0; i <= 6; i++)
            HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
        ],
        'S' => [
          for (final v in [0.0, 1.0]) hsv.withSaturation(v).toColor(),
        ],
        'V' => [Colors.black, hsv.withValue(1).toColor()],
        _ => [
          for (final v in [0, 255])
            Color((argb & ~(255 << shift)) | (v << shift)),
        ],
      };
      final child = _ColorRail(
        stops,
        n / max,
        (v) => change((v * max).round()),
        label,
      );
      return wrapField?.call(child) ?? child;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (title, channels) in [('RGB', rgb), ('HSV', hsvValues)]) ...[
          Text(title, style: Theme.of(context).textTheme.labelMedium),
          for (final (label, value, max, change) in channels)
            Row(
              children: [
                SizedBox(width: 22, child: Text(label)),
                Expanded(child: rail(label, value, max, change)),
                SizedBox(
                  width: 70,
                  child: _ChannelValue(
                    key: ValueKey(label),
                    label: label,
                    value: value,
                    max: max,
                    onChange: change,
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
      floatingLabelBehavior: FloatingLabelBehavior.never,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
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
