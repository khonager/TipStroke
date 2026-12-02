import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'gallery_layout.dart';
import 'gallery_store.dart';
import 'native_import.dart';

typedef LegacyDrawing = ({String id, String name, String? stackId});

class LegacyGallery {
  const LegacyGallery(this.support);

  final Directory support;
  static const _host = MethodChannel('dev.tipstroke/legacy-gallery');

  Future<({List<LegacyDrawing> drawings, Map<String, String> stacks})>
  list() async {
    final Map<String, String> names;
    final List<dynamic> items;
    if (Platform.isIOS) {
      final result = await _host.invokeMapMethod<String, dynamic>('list');
      names = Map<String, String>.from(result?['drawings'] as Map? ?? {});
      items = result?['items'] as List? ?? [];
    } else {
      names = {
        for (final drawing in await listNativeDrawings(support))
          drawing.directory.uri.pathSegments.where((p) => p.isNotEmpty).last:
              drawing.name,
      };
      final file = File('${support.path}/drawings/gallery.json');
      items = await _readLayout(file);
    }

    final drawings = <LegacyDrawing>[];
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

  Future<List<dynamic>> _readLayout(File file) async {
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

  Future<({Directory directory, bool staged})> open(String id) async {
    if (!isNativeDrawingId(id))
      throw const FormatException('Invalid drawing ID.');
    if (!Platform.isIOS) {
      return (
        directory: Directory('${support.path}/drawings/$id'),
        staged: false,
      );
    }
    final cache = await getTemporaryDirectory();
    final token = await _host.invokeMethod<String>('stage', id);
    if (token == null || !isNativeDrawingId(token)) {
      throw const FormatException('Could not prepare the original drawing.');
    }
    return (
      directory: Directory('${cache.path}/tipstroke-native-copy/$token'),
      staged: true,
    );
  }
}

void organizeLegacyCopy(
  GalleryLayout layout,
  GalleryProject project,
  LegacyDrawing source,
  Map<String, String> stackNames,
) {
  final stack = source.stackId;
  final stackName = stackNames[stack];
  if (stack != null && stackName != null) {
    final id = 'native-stack-$stack';
    layout.stacks.putIfAbsent(id, () => stackName);
    if (!layout.order.contains(id)) layout.order.add(id);
    layout.move(project.id, id);
  }
  if (!layout.order.contains(project.id)) layout.order.add(project.id);
}
