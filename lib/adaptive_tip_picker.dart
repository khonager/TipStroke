import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_preferences.dart';
import 'color_tools.dart';
import 'tip_group_picker.dart';
import 'tip_library_actions.dart';
import 'world/world_book.dart';

/// Eligibility snapshot of the shared installed library. Each
/// committed contact keeps its own content-addressed recipe in the book.
class AdaptiveTips {
  AdaptiveTips._(this.rows, this.preferences);
  final BrushPreferences preferences;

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
    return AdaptiveTips.from(prefs);
  }

  factory AdaptiveTips.from(BrushPreferences prefs) {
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

/// Adapter for the world renderer. All browsing, filtering, selection gestures
/// and group management live in ExpandedTipGroups, just as in the Pixel dock.
class AdaptiveTipPicker extends StatefulWidget {
  const AdaptiveTipPicker({
    super.key,
    required this.directory,
    required this.selected,
    required this.colors,
    required this.ink,
    required this.onInk,
    required this.onLibrary,
  });
  final Directory directory;
  final String? selected;
  final ArtistColors colors;
  final int ink;
  final ValueChanged<int> onInk;
  final ValueChanged<AdaptiveTips> onLibrary;

  @override
  State<AdaptiveTipPicker> createState() => _AdaptiveTipPickerState();
}

class _AdaptiveTipPickerState extends State<AdaptiveTipPicker> {
  late final initial = AdaptiveTips.load(widget.directory);
  AdaptiveTips? updated;
  final pages = <String, int>{};
  int revision = 0;
  String? preferred;

  void refresh(BrushPreferences prefs) {
    if (!mounted) return;
    final next = AdaptiveTips.from(prefs);
    setState(() {
      updated = next;
      revision++;
    });
    widget.onLibrary(next);
  }

  Future<void> save(BrushPreferences prefs) async {
    refresh(prefs);
    try {
      await prefs.save();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save tip changes.')),
        );
    }
  }

  Widget library(AdaptiveTips snapshot, Size size) {
    final prefs = snapshot.preferences;
    final visible = {
      for (final b in prefs.brushes)
        if (!prefs.isHidden(b)) b.id: b,
    };
    final rows = prefs.groupRows();
    final active = widget.selected ?? '';
    final selected = visible[active];
    final row = rows[preferred]?.contains(active) == true
        ? preferred!
        : rows.keys.where((r) => rows[r]!.contains(active)).firstOrNull ?? '';
    void choose(String group, LibraryBrush brush) {
      if (snapshot.byId(brush.id) != null)
        Navigator.pop(context, (brush, snapshot));
    }

    return ExpandedTipGroups(
      active: active,
      revision: revision,
      navigation: 0,
      infoAbove: false,
      viewport: size,
      rowTop: 0,
      compact: Size(size.width.clamp(0, 262), 164),
      blocked: {
        for (final (brush, reason) in snapshot.rows)
          if (reason != null) brush.id: reason,
      },
      data: TipGroupData(
        library: prefs,
        erasing: false,
        rows: rows,
        activeRow: row,
        visible: visible,
        names: prefs.showTipNames,
        pages: pages,
        toggleNames: () {
          prefs.showTipNames = !prefs.showTipNames;
          save(prefs);
        },
        select: choose,
        adjust: () {
          if (selected != null) choose(row, selected);
        },
        rename: (name, next) {
          prefs.renameCategory(name, next);
          if (row == name) preferred = next;
          save(prefs);
        },
        move: (from, to, id, before) {
          prefs.moveGroupTip(from, to, id, before: before);
          if (active == id) preferred = to;
          save(prefs);
        },
        changed: () => save(prefs),
        toggle: () => Navigator.pop(context),
        manage: (organize) => TipLibraryMenu(
          organize: organize,
          library: prefs,
          tip: selected,
          row: prefs.categories.containsKey(row) ? row : '',
          erasing: false,
          color: widget.ink,
          artistColors: widget.colors,
          onInkSelected: widget.onInk,
          changed: () => refresh(prefs),
          onSaved: (brush) {
            save(prefs);
            final next = updated!;
            if (next.byId(brush.id) != null) {
              Navigator.pop(context, (brush, next));
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Saved for Pixel only · ${adaptiveStampIssue(brush)}',
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: const Color(0xff303136),
    clipBehavior: Clip.antiAlias,
    insetPadding: const EdgeInsets.all(12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 590),
      child: FutureBuilder<AdaptiveTips>(
        future: initial,
        builder: (_, result) {
          if (result.hasError)
            return const Center(child: Text('Could not load tips.'));
          final snapshot = updated ?? result.data;
          if (snapshot == null)
            return const Center(child: CircularProgressIndicator());
          return LayoutBuilder(
            builder: (_, bounds) => library(snapshot, bounds.biggest),
          );
        },
      ),
    ),
  );
}
