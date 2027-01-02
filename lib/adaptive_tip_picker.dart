import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_preferences.dart';
import 'brush_specimen.dart';
import 'editor_chrome.dart';
import 'tip_icon.dart';
import 'tip_search.dart';
import 'world/world_book.dart';

/// A read-only snapshot. Pixel owns the library and its settings. Each
/// committed contact keeps its own content-addressed recipe in the book.
class AdaptiveTips {
  AdaptiveTips._(this.rows, this.preferences);
  final BrushPreferences preferences;
  late final search = TipSearch(preferences, rows.map((row) => row.$1));
  final List<(LibraryBrush, String?)> rows;

  // Keep Pixel's ordering and hidden-tip preferences. Only offer groups
  // with usable recipes here. Search still explains unsupported tips.
  late final Map<String, List<LibraryBrush>> groups = _groups();
  Map<String, List<LibraryBrush>> _groups() {
    final eligible = {
      for (final (b, reason) in rows)
        if (reason == null) b.id: b,
    };
    final grouped = preferences.groupRows();
    return {
      for (final row in grouped.entries)
        if (row.value.any(eligible.containsKey))
          row.key: [
            for (final id in row.value)
              if (eligible[id] case final tip?) tip,
          ],
    };
  }

  String? category(String id) => groups.entries
      .where((row) => row.value.any((t) => t.id == id))
      .firstOrNull
      ?.key;
  static Future<AdaptiveTips> load(Directory directory) async {
    final prefs = await BrushPreferences.load(directory);
    return AdaptiveTips._([
      for (final tip in prefs.brushesIn(null)) (tip, adaptiveStampIssue(tip)),
    ], prefs);
  }

  LibraryBrush? byId(Object? id) {
    for (final (tip, reason) in rows) {
      if (tip.id == id && reason == null) return tip;
    }
    return null;
  }
}

class AdaptiveTipPicker extends StatefulWidget {
  const AdaptiveTipPicker({
    super.key,
    required this.directory,
    required this.selected,
  });
  final Directory directory;
  final String? selected;

  @override
  State<AdaptiveTipPicker> createState() => _AdaptiveTipPickerState();
}

class _AdaptiveTipPickerState extends State<AdaptiveTipPicker> {
  late final _library = AdaptiveTips.load(widget.directory);
  String _query = '';

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 590),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('adaptive-search'),
                    decoration: const InputDecoration(
                      hintText: 'Search Tip Library',
                      prefixIcon: TipIcon(Icons.search),
                    ),
                    onChanged: (s) =>
                        setState(() => _query = s.trim().toLowerCase()),
                  ),
                ),
                CloseButton(onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<AdaptiveTips>(
              future: _library,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Could not load the Tip Library.'),
                  );
                }
                final library = snapshot.data;
                if (library == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final matching = library.search.matches(_query).toSet();
                final rows = [
                  for (final available in [true, false])
                    for (final row in library.rows)
                      if ((row.$2 == null) == available &&
                          matching.contains(row.$1.id))
                        row,
                ];
                if (rows.isEmpty)
                  return const Center(child: Text('No matching tips'));
                return ListView.builder(
                  key: ValueKey(_query),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final (tip, reason) = rows[i];
                    return ListTile(
                      key: ValueKey('adaptive-tip-${tip.id}'),
                      selected: widget.selected == tip.id,
                      selectedColor: canvasAccent,
                      leading: SizedBox(
                        width: 82,
                        child: BrushSpecimen(
                          brush: tip,
                          revision: 0,
                          height: 42,
                        ),
                      ),
                      title: Text(tip.name),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(library.search.labels[tip.id]!),
                          Text(
                            reason == null
                                ? 'Adaptive · working resolution'
                                : 'Pixel only · $reason',
                          ),
                        ],
                      ),
                      enabled: reason == null,
                      onTap: reason == null
                          ? () => Navigator.pop(context, (tip, library))
                          : null,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
