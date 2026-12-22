import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_configurations.dart';
import 'brush_specimen.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'fine_slider.dart';
import 'tip_icon.dart';

/// Changes go directly to the equipped tip. Opening Studio starts a new edit
/// from these values, so Cancel there leaves the quick adjustments intact.
Future<bool> showQuickTipAdjustments(
  BuildContext context, {
  required BuildContext? anchor,
  required LibraryBrush brush,
  required int color,
  required VoidCallback changed,
  ValueChanged<int>? selectInk,
}) async {
  final original = brush.preferences();
  var revision = 0;
  String? preset;
  return await showEditorPanel<bool>(
        context,
        anchor: anchor,
        size: const Size(312, 396),
        builder: (context) => StatefulBuilder(
          builder: (context, refresh) {
            void apply(VoidCallback edit, [String? name]) {
              refresh(() {
                edit();
                revision++;
                preset = name;
              });
              changed();
            }

            Widget slider(
              String label,
              double value,
              ValueChanged<double> set, {
              double min = 0,
              double max = 1,
            }) => Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(label)),
                    Text('${(value * 100).round()}%'),
                  ],
                ),
                FineSlider(
                  min: min,
                  max: max,
                  value: value.clamp(min, max),
                  onChanged: (v) => apply(() => set(v)),
                ),
              ],
            );
            final recipes = configurations(brush);
            final inks = suggestedInks(brush);
            return SingleChildScrollView(
              key: const ValueKey('quick-tip-adjustments'),
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          brush.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Restore adjustments',
                        icon: const TipIcon(Icons.undo),
                        onPressed: revision == 0
                            ? null
                            : () => apply(() => brush.restore(original)),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const TipIcon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  BrushSpecimen(
                    brush: brush,
                    revision: revision,
                    color: color,
                    height: 48,
                  ),
                  if (recipes.isNotEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        spacing: 5,
                        children: [
                          for (final entry in recipes.entries)
                            ChoiceChip(
                              label: Text(entry.key),
                              selected: brush.pixelMode != null
                                  ? brush.pixelMode == entry.value['pixelMode']
                                  : entry.key == preset,
                              showCheckmark: false,
                              onSelected: (_) => apply(
                                () => brush.restore({
                                  ...brush.preferences(),
                                  ...entry.value,
                                }),
                                entry.key,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (brush.plume case final plume?) ...[
                    slider(
                      plume.fire ? 'Flame height' : 'Hair length',
                      plume.length,
                      (v) => plume.length = v,
                      min: .2,
                      max: 2,
                    ),
                    slider(
                      plume.fire ? 'Sparks' : 'Tone variation',
                      plume.variation,
                      (v) => plume.variation = v,
                    ),
                  ] else if (brush.finish case final f?) ...[
                    slider('Body opacity', f.body, (v) => f.body = v),
                    slider(
                      'Stabilization',
                      brush.stabilization,
                      (v) => brush.stabilization = v,
                    ),
                  ] else ...[
                    if (brush.pencil)
                      slider(
                        'Graphite grain',
                        brush.pencilGrain,
                        (v) => brush.pencilGrain = v,
                      )
                    else if (brush.style == TipStyle.airbrush)
                      slider(
                        'Edge hardness',
                        brush.hardness,
                        (v) => brush.hardness = v,
                      )
                    else if (brush.dynamics != null)
                      slider(
                        'Spacing',
                        brush.spacing,
                        (v) => brush.spacing = v,
                        min: .001,
                        max: 2,
                      )
                    else if (brush.pixelMode == null)
                      slider(
                        'Light-pressure size',
                        brush.minWidth,
                        (v) => brush.minWidth = v,
                        min: .01,
                      ),
                    slider(
                      'Stabilization',
                      brush.stabilization,
                      (v) => brush.stabilization = v,
                    ),
                  ],
                  if (selectInk != null && inks.isNotEmpty)
                    Wrap(
                      children: [
                        for (final entry in inks.entries)
                          IconButton(
                            tooltip: entry.value,
                            onPressed: () {
                              refresh(() => color = entry.key);
                              selectInk(color);
                            },
                            icon: CircleAvatar(
                              radius: 12,
                              backgroundColor: Color(entry.key),
                              child: color == entry.key
                                  ? const TipIcon(Icons.check, size: 16)
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  const Divider(height: 1),
                  TextButton.icon(
                    onPressed: () => Navigator.pop(context, true),
                    icon: const TipIcon(Icons.open_in_full, size: 16),
                    label: const Text('Open Tip Studio'),
                    style: TextButton.styleFrom(foregroundColor: canvasAccent),
                  ),
                ],
              ),
            );
          },
        ),
      ) ??
      false;
}
