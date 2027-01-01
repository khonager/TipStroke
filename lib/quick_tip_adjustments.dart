import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_configurations.dart';
import 'brush_specimen.dart';
import 'editor_chrome.dart';
import 'editor_panel.dart';
import 'studio_controls.dart';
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
  Widget Function(VoidCallback refresh)? lockControl,
}) async {
  final original = brush.preferences();
  final history = StudioHistory();
  StudioSnapshot snapshot() =>
      (brush: brush.preferences(), color: color, finger: false);
  var revision = 0;
  String? preset;
  return await showEditorPanel<bool>(
        context,
        anchor: anchor,
        size: const Size(312, 396),
        builder: (context) => StatefulBuilder(
          builder: (context, refresh) {
            void apply(VoidCallback edit, [String? name]) {
              final before = snapshot();
              refresh(() {
                edit();
                history.record(before, snapshot());
                revision++;
                preset = name;
              });
              changed();
            }

            void step(bool redo) {
              final entry = history.step(snapshot(), redo);
              refresh(() {
                brush.restore(entry.brush);
                if (color != entry.color) selectInk?.call(color = entry.color);
                preset = null;
                revision++;
              });
              changed();
            }

            final controls = studioSliders(brush);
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
                      SettingHistoryButtons(history, step),
                      IconButton(
                        tooltip: 'Restore adjustments',
                        icon: const TipIcon(Icons.restart_alt),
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
                  if (lockControl != null) lockControl(() => refresh(() => revision++)),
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
                  for (final id in quickPins(brush))
                    if (controls[id] case final c?) ...[
                      Row(
                        children: [
                          Expanded(child: Text(c.label)),
                          Text(c.format(c.value)),
                        ],
                      ),
                      StudioRange(
                        c,
                        key: ValueKey('quick-$id'),
                        change: (v) => apply(() => c.set(v)),
                        begin: () => history.begin(snapshot()),
                        end: history.end,
                      ),
                    ],
                  if (selectInk != null && inks.isNotEmpty)
                    Wrap(
                      children: [
                        for (final entry in inks.entries)
                          IconButton(
                            tooltip: entry.value,
                            onPressed: () {
                              apply(() => color = entry.key);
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
