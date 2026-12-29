import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:path_provider/path_provider.dart';

/// The name is independent of the order and translations in the legend.
abstract interface class ReplaceableIcon implements Widget {
  String get iconId;
}

typedef IconEntry = ({
  String name,
  String credit,
  String update,
  String file,
  Uint8List png,
});

class IconLibrary extends ChangeNotifier {
  IconLibrary(this.directory);
  final Directory directory;
  final _images = <String, Uint8List>{};
  Uint8List? operator [](String id) => _images[id];

  final entries = <String, List<IconEntry>>{};
  final _final = <String, String>{};
  bool isFinal(String id) => _final.containsKey(id);
  bool selected(String id, IconEntry entry) => _final[id] == entry.file;
  Uint8List? official(String id) =>
      entries[id]?.where((e) => selected(id, e)).firstOrNull?.png;
  Uint8List? artwork(String id) => _images[id] ?? official(id);

  // Only release assets define contenders and official choices. Personal
  // overrides live in a different directory and never modify this list.
  Future<void> loadUpdates({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final catalog =
        jsonDecode(await assets.loadString('assets/icons/catalog.json')) as Map;
    for (final item in catalog['entries'] as List) {
      final file = item['file'] as String;
      final data = await assets.load('assets/icons/$file');
      (entries[item['icon'] as String] ??= []).add((
        name: item['name'] as String,
        credit: item['credit'] as String,
        update: item['update'] as String,
        file: file,
        png: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      ));
    }
    _final.addAll(Map<String, String>.from(catalog['final'] as Map));
  }

  File draft(String id) => File('${directory.path}/drafts/$id/sketch');
  File _file(String id) => File('${directory.path}/$id.png');

  Future<void> load() async {
    if (!await directory.exists()) return;
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File || !entry.path.endsWith('.png')) continue;
      final name = entry.uri.pathSegments.last;
      try {
        if (await entry.length() > 512 * 1024) continue;
        _images[name.substring(0, name.length - 4)] = await entry.readAsBytes();
      } on FileSystemException {
        // Other icons can still load if a file is unreadable.
      }
    }
  }

  Future<void> apply(String id, Uint8List? png) async {
    final file = _file(id);
    if (png == null) {
      if (await file.exists()) await file.delete();
      _images.remove(id);
    } else {
      await directory.create(recursive: true);
      final staging = File('${file.path}.tmp');
      await staging.writeAsBytes(png, flush: true);
      await staging.rename(file.path);
      _images[id] = png;
    }
    notifyListeners();
  }
}

class IconScope extends InheritedNotifier<IconLibrary> {
  const IconScope({super.key, required super.notifier, required super.child});
  static IconLibrary? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IconScope>()?.notifier;
}

Future<IconLibrary?> loadIconLibrary() async {
  try {
    final support = await getApplicationSupportDirectory();
    final library = IconLibrary(Directory('${support.path}/tipstroke-icons'));
    try {
      await library.loadUpdates();
    } catch (error) {
      debugPrint('Could not load bundled icons: $error');
    }
    await library.load();
    return library;
  } catch (error) {
    debugPrint('Custom icons unavailable: $error');
    return null;
  }
}

Widget iconArtwork(
  BuildContext context,
  String id,
  Widget fallback, {
  double? size,
  Color? color,
  String? semanticLabel,
}) {
  final bytes = IconScope.of(context)?.artwork(id);
  if (bytes == null) return fallback;
  final theme = IconTheme.of(context);
  final tint = color ?? theme.color ?? Theme.of(context).colorScheme.onSurface;
  final side = size ?? theme.size ?? 24;
  return Image.memory(
    bytes,
    width: side,
    height: side,
    color: tint.withValues(alpha: tint.a * (theme.opacity ?? 1)),
    colorBlendMode: BlendMode.srcIn,
    filterQuality: FilterQuality.medium,
    semanticLabel: semanticLabel,
    excludeFromSemantics: semanticLabel == null,
    // Keep the glyph visible until a personal mask has actually decoded.
    frameBuilder: (_, child, frame, _) => frame == null ? fallback : child,
    errorBuilder: (_, _, _) => fallback,
  );
}

class TipIcon extends Icon implements ReplaceableIcon {
  const TipIcon(
    super.icon, {
    super.key,
    super.size,
    super.color,
    super.semanticLabel,
  });
  @override
  String get iconId => 'material-${icon?.codePoint}';

  @override
  Widget build(BuildContext context) => iconArtwork(
    context,
    iconId,
    super.build(context),
    size: size,
    color: color,
    semanticLabel: semanticLabel,
  );
}
