import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'gallery_layout.dart';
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
      names = await nativeDrawingNames(support);
      final file = File('${support.path}/drawings/gallery.json');
      items = await readGalleryOrderFile(file);
    }

    return readGalleryOrder(names, items);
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
        directory: await nativeDrawingDirectory(support, id),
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

void organizeLegacyDrawing(
  GalleryLayout layout,
  String projectId,
  GallerySourceDrawing source,
  Map<String, String> stackNames,
) {
  final stack = source.stackId;
  final stackName = stackNames[stack];
  if (stack != null && stackName != null) {
    final id = 'native-stack-$stack';
    layout.stacks.putIfAbsent(id, () => stackName);
    if (!layout.order.contains(id)) layout.order.add(id);
    layout.move(projectId, id);
  }
  if (!layout.order.contains(projectId)) layout.order.add(projectId);
}
