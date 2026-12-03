import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'gallery_layout.dart';
import 'gallery_store.dart';
import 'gallery_order.dart';
import 'native_import.dart';

class LegacyGallery {
  const LegacyGallery(this.support);

  final Directory support;
  static const _host = MethodChannel('dev.tipstroke/legacy-gallery');

  Future<GallerySourceOrder> list() async {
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
      items = await readGalleryOrderFile(file);
    }

    return readGalleryOrder(names, items);
  }

  Future<bool> hasUncopiedDrawings(GalleryStore store) async {
    final copied = await store.copiedNativeIds();
    if (Platform.isIOS) {
      final order = await list();
      return order.drawings.any((drawing) => !copied.contains(drawing.id));
    }
    return !await nativeDrawingEntries(support, exclude: copied).isEmpty;
  }

  Future<GallerySourceOrder> organizationFor(String id, String name) async {
    if (Platform.isIOS) {
      // A prepared drawing can still open when the host index is unavailable.
      try {
        return await list();
      } on PlatformException {
        return const (drawings: <GallerySourceDrawing>[], stacks: <String, String>{});
      } on MissingPluginException {
        return const (drawings: <GallerySourceDrawing>[], stacks: <String, String>{});
      }
    }
    final order = await readGalleryOrderFile(
      File('${support.path}/drawings/gallery.json'),
    );
    return readGalleryOrder({id: name}, order);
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
  GallerySourceDrawing source,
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
