import 'dart:convert';
import 'dart:typed_data';

import 'brush_catalog.dart';

const maxBrushPackMembers = 200;
const maxBrushFileBytes = 32 * 1024 * 1024;

typedef BrushPack = ({String? group, List<LibraryBrush> brushes});

BrushPack decodeBrushFile(Uint8List bytes) {
  if (bytes.length > maxBrushFileBytes)
    throw const FormatException('Tip pack exceeds 32 MB.');
  final root = jsonDecode(utf8.decode(bytes));
  String? group;
  final List entries;
  if (root is List) {
    entries = root;
  } else if (root is Map<String, dynamic> &&
      root['format'] == 'tipstroke-brush-pack' &&
      root['version'] == 1) {
    group = root['name'] as String?;
    if (group == null ||
        group.trim().isEmpty ||
        group.length > 80 ||
        root['brushes'] is! List)
      throw const FormatException('Invalid tip pack.');
    entries = root['brushes'] as List;
  } else if (root is Map<String, dynamic> &&
      root['format'] == 'tipstroke-brush') {
    entries = [root];
  } else {
    throw const FormatException('Expected a TipStroke tip or tip pack.');
  }
  if (entries.isEmpty || entries.length > maxBrushPackMembers)
    throw const FormatException(
      'Import 1–200 tips per pack. Split larger collections into separate files.',
    );
  final seen = <String>{};
  final result = <LibraryBrush>[];
  for (final item in entries) {
    if (item is! Map<String, dynamic> ||
        utf8.encode(jsonEncode(item)).length > 512 * 1024)
      throw const FormatException('Invalid or oversized brush.');
    final brush = LibraryBrush.fromPackage(item);
    if (!seen.add(brush.id))
      throw const FormatException('Duplicate tip ID in pack.');
    result.add(brush);
  }
  return (group: group, brushes: result);
}

Uint8List encodeBrushFile(List<LibraryBrush> brushes, {String? group}) {
  if (brushes.isEmpty ||
      brushes.length > maxBrushPackMembers ||
      brushes.length != brushes.map((b) => b.id).toSet().length)
    throw const FormatException('Invalid tip collection.');
  if (group != null && (group.trim().isEmpty || group.length > 80))
    throw const FormatException('Invalid collection name.');
  final entries = brushes.map((b) => b.package()).toList();
  final encoded = utf8.encode(
    jsonEncode(
      group == null
          ? (entries.length == 1 ? entries.single : entries)
          : {
              'format': 'tipstroke-brush-pack',
              'version': 1,
              'name': group,
              'brushes': entries,
            },
    ),
  );
  if (encoded.length > maxBrushFileBytes)
    throw const FormatException('Tip pack exceeds 32 MB.');
  return encoded;
}
