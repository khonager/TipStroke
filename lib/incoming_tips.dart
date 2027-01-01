import 'dart:io';
import 'dart:isolate';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'brush_exchange.dart';
import 'brush_preferences.dart';

Future<BrushPack> _read(File staged) async {
  try {
    if (await staged.length() > maxBrushFileBytes) {
      throw const FormatException('Tip pack exceeds 32 MB.');
    }
    return await Isolate.run(() {
      final bytes = staged.readAsBytesSync();
      // Bound nesting before the JSON parser and recursive tip validator.
      var depth = 0;
      bool quoted = false, escaped = false;
      for (final c in bytes) {
        if (escaped) {
          escaped = false;
        } else if (quoted && c == 92) {
          escaped = true;
        } else if (c == 34) {
          quoted = !quoted;
        } else if (!quoted && (c == 123 || c == 91)) {
          if (++depth > 32) throw const FormatException();
        } else if (!quoted && (c == 125 || c == 93)) {
          depth--;
        }
      }
      return decodeBrushFile(bytes);
    });
  } on FileSystemException {
    rethrow;
  } catch (_) {
    throw const FormatException(
      'This attachment is not a valid TipStroke tip or pack.',
    );
  } finally {
    if (await staged.exists()) await staged.delete();
  }
}

/// The gallery owns this operation until the dialog closes and the shelf
/// snapshot is published. No editor can save a stale shelf over this import.
Future<void> confirmIncomingTips(
  BuildContext context,
  Directory root,
  File staged,
) async {
  final pack = await _read(staged);
  if (!context.mounted) return;
  final count = pack.brushes.length;
  String label(String name) => name
      .replaceAll(RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]'), ' ')
      .trim();
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: Text(count == 1 ? 'Import tip?' : 'Import $count tips?'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pack.group case final name?)
            Text(label(name), style: Theme.of(dialog).textTheme.titleMedium),
          for (final tip in pack.brushes.take(5))
            Text(label(tip.name), maxLines: 2, overflow: TextOverflow.ellipsis),
          if (count > 5) Text('and ${count - 5} more'),
          const SizedBox(height: 16),
          const Text(
            'Add to the Tip Library in a new group. Your existing tips stay unchanged.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Import'),
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted) return;
  final prefs = await BrushPreferences.load(root);
  if (!context.mounted) return;
  final group = prefs.installCollection(pack);
  await prefs.save();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Added to Tip Library · ${label(group)}')),
    );
  }
}
