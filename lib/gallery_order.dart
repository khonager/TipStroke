import 'dart:convert';
import 'dart:io';
import 'native_import.dart' show isNativeDrawingId;

typedef GallerySourceDrawing = ({String id, String name, String? stackId});
typedef GallerySourceOrder = ({
  List<GallerySourceDrawing> drawings,
  Map<String, String> stacks,
});

GallerySourceOrder readGalleryOrder(
  Map<String, String> names,
  List<dynamic> items,
) {
  final drawings = <GallerySourceDrawing>[];
  final stacks = <String, String>{};
  final seen = <String>{};
  void add(Object? id, String? stackId) {
    if (id is! String || !isNativeDrawingId(id) || !names.containsKey(id))
      return;
    if (seen.add(id))
      drawings.add((id: id, name: names[id]!, stackId: stackId));
  }

  for (final item in items.whereType<Map>()) {
    final id = item['id'];
    if (item['kind'] == 'drawing') {
      add(id, null);
    } else if (item['kind'] == 'stack' &&
        id is String &&
        isNativeDrawingId(id) &&
        !stacks.containsKey(id) &&
        item['name'] is String &&
        item['drawingIds'] is List) {
      stacks[id] = item['name'] as String;
      for (final member in item['drawingIds'] as List) {
        add(member, id);
      }
    }
  }
  final unlisted = [
    for (final id in names.keys)
      if (isNativeDrawingId(id) && !seen.contains(id))
        (id: id, name: names[id]!, stackId: null),
  ];
  return (drawings: [...unlisted, ...drawings], stacks: stacks);
}

Future<List<dynamic>> readGalleryOrderFile(File file) async {
  try {
    if (!await file.exists() || await file.length() > 8 * 1024 * 1024)
      return [];
    final data = jsonDecode(await file.readAsString());
    return data is Map && data['items'] is List ? data['items'] as List : [];
  } on FormatException {
    return [];
  } on FileSystemException {
    return [];
  }
}
