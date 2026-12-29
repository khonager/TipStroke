import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_preferences.dart';
import 'brush_specimen.dart';
import 'tip_icon.dart';

Future<LibraryBrush?> pickBrushTemplate(
  BuildContext context,
  BrushPreferences shelf, {
  bool secondary = false,
}) async {
  // Start templates use shipped values. A second tip copies the visible
  // library entry, including local edits, and cannot contain another pair.
  final factory = secondary ? shelf : await shelf.factoryShelf();
  if (!context.mounted) return null;
  final choices = secondary
      ? shelf.brushes
            .where(
              (b) =>
                  b.supportsTexture &&
                  b.secondary == null &&
                  !shelf.isHidden(b),
            )
            .toList()
      : [
          ...factory.brushes,
          ...shelf.brushes.where((b) => shelf.custom.contains(b.id)),
        ];
  var filter = '';
  return showDialog<LibraryBrush>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        final results = choices
            .where((b) => b.name.toLowerCase().contains(filter))
            .toList();
        return Dialog(
          child: SizedBox(
            width: 420,
            height: 520,
            child: ListView.builder(
              itemCount: 2 + (results.isEmpty ? 1 : results.length),
              itemBuilder: (_, i) {
                if (i == 0)
                  return ListTile(
                    title: Text(
                      secondary ? 'Choose second tip' : 'Start from tip',
                    ),
                    trailing: IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const TipIcon(Icons.close),
                    ),
                  );
                if (i == 1)
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: TipIcon(Icons.search),
                        hintText: 'Search factory and custom tips',
                      ),
                      onChanged: (v) =>
                          refresh(() => filter = v.trim().toLowerCase()),
                    ),
                  );
                if (results.isEmpty)
                  return const ListTile(title: Text('No matching tips'));
                final b = results[i - 2];
                return ListTile(
                  leading: SizedBox(
                    width: 68,
                    child: BrushSpecimen(
                      key: ObjectKey(b),
                      brush: b,
                      revision: 0,
                      height: 28,
                    ),
                  ),
                  title: Text(b.name),
                  subtitle: Text(
                    secondary && b.style != TipStyle.stamp
                        ? '${b.style.label} · Convert to stamp'
                        : !shelf.custom.contains(b.id)
                        ? b.style.label
                        : 'Custom · ${b.style.label}',
                  ),
                  onTap: () => Navigator.pop(context, b),
                );
              },
            ),
          ),
        );
      },
    ),
  );
}
