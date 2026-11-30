import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'sketch.dart';

final _id = RegExp(r'^[a-zA-Z0-9_-]+$');
final _tileName = RegExp(r'^(\d+)_(\d+)\.png$');

String? nativeDrawingIdFromRoute(String route) {
  const prefix = '/native-copy/';
  if (!route.startsWith(prefix)) return null;
  final id = route.substring(prefix.length);
  return _id.hasMatch(id) ? id : null;
}

Future<Map<String, dynamic>> _readJson(File f) async {
  if (await f.length() > 8 * 1024 * 1024) {
    throw const FormatException('Native project metadata is too large.');
  }
  final value = jsonDecode(await f.readAsString());
  if (value is! Map<String, dynamic>)
    throw const FormatException('Invalid native project metadata.');
  return value;
}

Future<List<({String name, Directory directory})>> listNativeDrawings(
  Directory support,
) async {
  final root = Directory('${support.path}/drawings');
  final result = <({String name, Directory directory})>[];
  if (!await root.exists()) return result;
  await for (final entry in root.list(followLinks: false)) {
    if (entry is! Directory ||
        !_id.hasMatch(
          entry.uri.pathSegments.where((part) => part.isNotEmpty).last,
        ))
      continue;
    final manifest = File('${entry.path}/manifest.json');
    if (!await manifest.exists()) continue;
    try {
      final m = await _readJson(manifest);
      if (m['name'] is String)
        result.add((name: m['name'] as String, directory: entry));
    } on FormatException {
      continue;
    } on FileSystemException {
      continue;
    }
  }
  return result..sort((a, b) => a.name.compareTo(b.name));
}

/// Read only the native package. Its replay log and undo state stay in the original.
Future<({String name, Sketch sketch})> importNativeDrawing(
  Directory directory,
) async {
  final manifest = await _readJson(File('${directory.path}/manifest.json'));
  final version = manifest['schemaVersion'],
      width = manifest['widthPx'],
      height = manifest['heightPx'];
  final name = manifest['name'], layers = manifest['layers'];
  if (version is! int || version < 1 || version > 14) {
    throw const FormatException('This native project version is unsupported.');
  }
  if (width is! int ||
      height is! int ||
      width < 1 ||
      height < 1 ||
      width > Sketch.maxDimension ||
      height > Sketch.maxDimension ||
      name is! String ||
      name.trim().isEmpty ||
      layers is! List ||
      layers.isEmpty ||
      layers.length > Sketch.maxLayers)
    throw const FormatException('Unsupported canvas size or layer count.');
  if (manifest['animation'] != null)
    throw const FormatException(
      'This drawing has an animation or attached media. Open it in the native editor.',
    );
  final paper = manifest['backgroundColor'] ?? -1;
  if (paper is! int ||
      paper.toUnsigned(32) != 0xffffffff ||
      (manifest['backgroundOpacity'] ?? 1) != 1) {
    throw const FormatException(
      'This drawing uses colored or transparent paper. Open it in the native editor.',
    );
  }

  final sidecar = File('${directory.path}/ios-layer-settings.json');
  final flags = await sidecar.exists()
      ? await _readJson(sidecar)
      : <String, dynamic>{};
  final sketch = Sketch(width: width, height: height);
  final ids = <String>{};
  int selected = 0;
  for (var i = 0; i < layers.length; i++) {
    final layer = layers[i];
    if (layer is! Map<String, dynamic> || layer['kind'] != 'raster')
      throw const FormatException(
        'This drawing contains an image layer. Open it in the native editor.',
      );
    final id = layer['id'],
        label = layer['name'],
        opacity = layer['opacity'] ?? 1,
        visible = layer['visible'] ?? true;
    if (id is! String ||
        !_id.hasMatch(id) ||
        !ids.add(id) ||
        label is! String ||
        label.trim().isEmpty ||
        visible is! bool ||
        opacity is! num ||
        !opacity.isFinite ||
        opacity < 0 ||
        opacity > 1)
      throw const FormatException('Invalid native layer.');
    final extra = flags[id] ?? <String, dynamic>{};
    if (extra is! Map<String, dynamic>)
      throw const FormatException('Invalid native layer settings.');
    if (layer['groupId'] != null ||
        layer['clipSourceId'] != null ||
        layer['colorizeMask'] != null ||
        (extra['iosLocked'] ?? layer['iosLocked'] ?? false) != false ||
        (extra['iosReference'] ?? layer['iosReference'] ?? false) != false) {
      throw const FormatException(
        'This drawing uses grouped, clipped, locked, reference or mask layers. Open it in the native editor.',
      );
    }
    final blend = layer['blendMode'] ?? 'NORMAL';
    if (blend is! String)
      throw const FormatException('Invalid layer blend mode.');
    if (i != 0) sketch.addLayer();
    sketch.renameLayer(i, label);
    sketch.setLayerBlendMode(i, LayerBlendMode.fromStorage(blend));
    sketch.setLayerVisible(i, visible);
    sketch.setLayerOpacity(i, opacity.toDouble());
    sketch.setAlphaLocked(
      i,
      (extra['iosAlphaLocked'] ?? layer['iosAlphaLocked'] ?? false) == true,
    );
    if (id == manifest['selectedLayerId']) selected = i;
    final tileDir = Directory('${directory.path}/layers/$id/tiles');
    // Older native writers omit the tile directory for a blank layer.
    if (!await tileDir.exists()) continue;
    await for (final f in tileDir.list(followLinks: false)) {
      final filename = f.uri.pathSegments.last;
      if (filename.startsWith('.')) continue;
      final m = _tileName.firstMatch(filename);
      if (f is! File || m == null)
        throw const FormatException('Invalid native tile file.');
      final x = int.parse(m[1]!) * 256, y = int.parse(m[2]!) * 256;
      if (x >= width || y >= height)
        throw const FormatException('A native tile lies outside the canvas.');
      await _readTile(f, x, y, sketch, i);
    }
  }
  if (manifest['selectedLayerId'] != null &&
      !ids.contains(manifest['selectedLayerId']))
    throw const FormatException('Invalid selected layer.');
  sketch.selectLayer(selected);
  sketch.resetHistory();
  return (name: name, sketch: sketch);
}

Future<void> _readTile(
  File file,
  int x,
  int y,
  Sketch sketch,
  int layer,
) async {
  if (await file.length() > 2 * 1024 * 1024)
    throw const FormatException('Oversized native tile.');
  final bytes = await file.readAsBytes();
  if (bytes.length < 24)
    throw const FormatException('Truncated native PNG tile.');
  final header = ByteData.sublistView(bytes);
  if (header.getUint32(0) != 0x89504e47 ||
      header.getUint32(4) != 0x0d0a1a0a ||
      header.getUint32(12) != 0x49484452 ||
      header.getUint32(16) != 256 ||
      header.getUint32(20) != 256) {
    throw const FormatException('Expected a 256-pixel native PNG tile.');
  }
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final rgba = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (rgba == null)
        throw const FormatException('Could not decode native tile.');
      for (
        var row = 0;
        row < 256 && y + row < sketch.height;
        row += Sketch.tileSize
      ) {
        for (
          var col = 0;
          col < 256 && x + col < sketch.width;
          col += Sketch.tileSize
        ) {
          Uint32List? tile;
          final h = math.min(Sketch.tileSize, sketch.height - y - row),
              w = math.min(Sketch.tileSize, sketch.width - x - col);
          for (var j = 0; j < h; j++) {
            for (var i = 0; i < w; i++) {
              final word = rgba.getUint32(((row + j) * 256 + col + i) * 4);
              if ((word & 255) == 0) continue;
              tile ??= Uint32List(Sketch.tilePixels);
              tile[j * Sketch.tileSize + i] =
                  (word >>> 8) | ((word & 255) << 24);
            }
          }
          if (tile != null) {
            final index =
                ((y + row) ~/ Sketch.tileSize) * sketch.columns +
                (x + col) ~/ Sketch.tileSize;
            sketch.addImportedTiles(layer, {index: tile});
          }
        }
      }
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
