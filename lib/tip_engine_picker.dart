import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_specimen.dart';
import 'editor_chrome.dart';
import 'tip_icon.dart';

/// Studio groups related marks without changing the saved tip format.
enum TipEngine {
  ink('Ink', 'Draw a solid line or customize the nib.', [
    TipStyle.ink,
    TipStyle.line,
  ]),
  pencil('Pencil', 'Tilt from a fine point to grainy shading.', [
    TipStyle.pencil,
  ]),
  airbrush('Airbrush', 'Shade evenly with a soft edge.', [TipStyle.airbrush]),
  stamp('Shape & grain', 'Repeat a shape or paint with a texture.', [
    TipStyle.stamp,
  ]),
  pixel('Pixel', 'Snap marks to whole pixels.', [TipStyle.pixel]),
  effects('Effects', 'Draw fire, fur, bubbles or glass.', [
    TipStyle.fire,
    TipStyle.fur,
    TipStyle.soap,
    TipStyle.bubble,
    TipStyle.glass,
  ]);

  const TipEngine(this.label, this.hint, this.modes);
  final String label, hint;
  final List<TipStyle> modes;

  static TipEngine of(TipStyle style) =>
      values.firstWhere((engine) => engine.modes.contains(style));

  static String modeLabel(TipStyle style) =>
      style == TipStyle.ink ? 'Custom nib' : style.label;

  static String describe(TipStyle style) {
    final engine = of(style);
    return engine.modes.length == 1
        ? engine.label
        : '${engine.label} · ${modeLabel(style)}';
  }
}

/// Lives inside the settings scroll view. Keep the last mode of each engine
/// for this edit, including when the artist switches away and back.
class TipEnginePicker extends StatefulWidget {
  const TipEnginePicker({
    super.key,
    required this.brush,
    required this.onChanged,
  });
  final LibraryBrush brush;
  final ValueChanged<TipStyle> onChanged;

  @override
  State<TipEnginePicker> createState() => _TipEnginePickerState();
}

class _TipEnginePickerState extends State<TipEnginePicker>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  bool expanded = false;
  final lastMode = <TipEngine, TipStyle>{};
  final examples = <TipEngine, LibraryBrush>{};

  // Use the same small stroke renderer as the library. Normalize the size
  // and pressure so a 1 px pixel tip and a wide stamp get readable examples.
  LibraryBrush _example(TipEngine engine) => examples.putIfAbsent(engine, () {
    final tip = LibraryBrush.fromPackage(widget.brush.source)
      ..changeStyle(TipStyle.line)
      ..changeStyle(engine.modes.first)
      ..size = engine == TipEngine.pixel ? 2 : 28
      ..opacity = 1
      ..minWidth = .2
      ..minOpacity = 1
      ..widthExponent = 1;
    if (engine == TipEngine.stamp) {
      tip.spacing = 1.3;
      tip.shape = 'SQUARE';
    }
    return tip;
  });

  void _select(TipStyle next) {
    // A lower row may have scrolled the heading off screen. Restore its
    // position before collapsing so the new controls appear under the finger.
    Scrollable.ensureVisible(
      context,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
    final current = widget.brush.style;
    lastMode[TipEngine.of(current)] = current;
    setState(() => expanded = false);
    if (next != current) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final style = widget.brush.style;
    final engine = TipEngine.of(style);
    final theme = Theme.of(context);
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: expanded,
          button: true,
          child: InkWell(
            key: const ValueKey('tip-engine'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => expanded = !expanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tip Engine',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      engine.label,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: canvasAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  TipIcon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded)
          for (final item in TipEngine.values)
            Semantics(
              selected: item == engine,
              button: true,
              child: Material(
                color: item == engine
                    ? canvasAccent.withValues(alpha: .10)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  key: ValueKey('tip-engine-${item.name}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _select(
                    item == engine ? style : lastMode[item] ?? item.modes.first,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 6,
                    ),
                    child: Row(
                      children: [
                        ExcludeSemantics(
                          child: SizedBox(
                            width: 68,
                            child: BrushSpecimen(
                              key: ValueKey(item),
                              brush: _example(item),
                              revision: 0,
                              height: 32,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.label,
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(item.hint, style: detail),
                            ],
                          ),
                        ),
                        if (item == engine)
                          const TipIcon(
                            Icons.check,
                            color: canvasAccent,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            )
        else ...[
          if (engine.modes.length > 1)
            Wrap(
              spacing: 6,
              children: [
                for (final mode in engine.modes)
                  ChoiceChip(
                    key: ValueKey('tip-mode-${mode.name}'),
                    selected: style == mode,
                    showCheckmark: false,
                    label: Text(TipEngine.modeLabel(mode)),
                    onSelected: (_) => _select(mode),
                  ),
              ],
            ),
          Text(style.hint, style: detail),
        ],
      ],
    );
  }
}
