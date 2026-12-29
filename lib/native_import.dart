import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:flutter/foundation.dart' show compute;

import 'sketch.dart';
import 'vector_source.dart' show VectorSource;
import 'cel_tiles.dart';
import 'paint_coverage.dart';
import 'photo_layer.dart';
import 'native_replay_files.dart';
import 'progress_package.dart';

final _id = RegExp(r'^[a-zA-Z0-9_-]+$');
final _tileName = RegExp(r'^(\d+)_(\d+)\.png$');

bool isNativeDrawingId(String id) => _id.hasMatch(id);

Future<Map<String, dynamic>> _readJson(File f) async {
  if (await f.length() > 8 * 1024 * 1024) {
    throw const FormatException('Native project metadata is too large.');
  }
  final value = jsonDecode(await f.readAsString());
  if (value is! Map<String, dynamic>)
    throw const FormatException('Invalid native project metadata.');
  return value;
}

// Only the validated layer ID selects an attachment. No paths, URIs or
// external resources supplied in metadata are opened.
Future<String> _readVectorSource(Directory directory, String id) async {
  final source = File('${directory.path}/layers/$id/artwork.svg');
  if (await FileSystemEntity.type(source.path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw const FormatException('Missing SVG layer source.');
  }
  final length = await source.length();
  if (length < 1 || length > VectorSource.maxLength) {
    throw const FormatException('Invalid SVG layer size.');
  }
  return utf8.decode(await source.readAsBytes());
}

/// Read editable artwork and retain any native replay alongside its source.
Future<({String name, Sketch sketch})> importNativeDrawing(
  Directory directory, {
  void Function(DateTime?)? onModified,
}) async {
  final manifest = await _readJson(File('${directory.path}/manifest.json'));
  final millis = manifest['modifiedAtMillis'];
  onModified?.call(millis is int && millis > 0 &&
          millis <= DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch
      ? DateTime.fromMillisecondsSinceEpoch(millis) : null);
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
  final animation = manifest['animation'];
  if (animation != null && animation is! Map<String, dynamic>)
    throw const FormatException('Invalid animation.');
  final frameMasks = Directory('${directory.path}/ios-photo-masks');
  final maskIndex = File('${frameMasks.path}/frames.json');
  final explicitMasks = <String>{};
  if (await maskIndex.exists()) {
    final frames = (await _readJson(maskIndex))['frames'];
    if (frames is! List ||
        frames.length > 10000 ||
        frames.any(
          (id) => id is! String || !_id.hasMatch(id) || !explicitMasks.add(id),
        )) {
      throw const FormatException('Invalid photo mask frames.');
    }
  } else if (await frameMasks.exists() &&
      await frameMasks
          .list(recursive: true, followLinks: false)
          .any((f) => f is File && f.path.endsWith('.png'))) {
    throw const FormatException('Missing photo mask frame index.');
  }
  final paper = manifest['backgroundColor'] ?? -1;
  final opacity = manifest['backgroundOpacity'] ?? 1;
  if (paper is! int ||
      opacity is! num ||
      !opacity.isFinite ||
      opacity < 0 ||
      opacity > 1) {
    throw const FormatException('Invalid background.');
  }

  final sidecar = File('${directory.path}/ios-layer-settings.json');
  final flags = await sidecar.exists()
      ? await _readJson(sidecar)
      : <String, dynamic>{};
  final turns = manifest['galleryRotationQuarterTurns'] ?? 0;
  if (turns is! int) throw const FormatException('Invalid gallery rotation.');
  final sketch = Sketch(width: width, height: height)
    ..galleryRotationQuarterTurns = turns % 4;
  sketch.setBackground(paper.toUnsigned(32), opacity.toDouble(),
      surface: PaperSurface.parse(manifest['paperSurface']));
  final ids = <String>{};
  final clips = <int, String>{};
  final vectorIds = <String>{};
  int selected = 0;
  for (var i = 0; i < layers.length; i++) {
    final layer = layers[i];
    if (layer is! Map<String, dynamic> ||
        !{'raster', 'image'}.contains(layer['kind']))
      throw const FormatException('Unsupported native layer type.');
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
    final locked = extra['iosLocked'] ?? layer['iosLocked'] ?? false;
    final reference = extra['iosReference'] ?? layer['iosReference'] ?? false;
    final alphaLocked =
        extra['iosAlphaLocked'] ?? layer['iosAlphaLocked'] ?? false;
    if (locked is! bool || reference is! bool || alphaLocked is! bool)
      throw const FormatException('Invalid layer flags.');
    final blend = layer['blendMode'] ?? 'NORMAL';
    if (blend is! String)
      throw const FormatException('Invalid layer blend mode.');
    String? vectorSource;
    if (layer.containsKey('vectorSource')) {
      throw const FormatException('Expected an SVG attachment.');
    }
    if (layer.containsKey('vectorAttachment')) {
      if (layer['vectorAttachment'] != true ||
          layer['kind'] != 'raster' ||
          alphaLocked ||
          layer['pageColorId'] != null ||
          layer['colorizeMask'] != null ||
          (animation != null &&
              !(animation['backgroundLayerIds'] is List &&
                  (animation['backgroundLayerIds'] as List).contains(id))) ||
          await Directory('${directory.path}/animation/cels/$id').exists()) {
        throw const FormatException('Conflicting SVG layer contents.');
      }
      vectorSource = await _readVectorSource(directory, id);
      vectorIds.add(id);
    }
    if (i != 0) sketch.addLayer();
    sketch.restoreImportedLayerIdentity(
      i,
      id,
      layer['filter'],
      layer['filterSourceId'],
      layer['linkedColor'],
      layer['lettering'],
      vectorSource,
    );
    sketch.renameLayer(i, label);
    sketch.setLayerLocked(i, locked);
    sketch.setReferenceLayer(i, reference);
    sketch.setLayerBlendMode(i, LayerBlendMode.fromStorage(blend));
    sketch.setLayerVisible(i, visible);
    sketch.setLayerOpacity(i, opacity.toDouble());
    sketch.setAlphaLocked(i, alphaLocked);
    final group = layer['groupId'], clip = layer['clipSourceId'];
    if (group != null) {
      if (group is! String) throw const FormatException('Invalid layer group.');
      sketch.setLayerGroup(i, group);
    }
    if (clip != null) {
      if (clip is! String) throw const FormatException('Invalid layer clip.');
      clips[i] = clip;
    }
    if (id == manifest['selectedLayerId']) selected = i;
    if (layer['kind'] == 'image') {
      final photo = await _readPhoto(directory, id, layer);
      await sketch.placePhoto(i, photo, importing: true);
      continue;
    }
    if (sketch.vectorSource(i) case final paths?) {
      // An external archive can have missing or stale compatibility PNGs.
      // Only the validated geometry determines the appearance of a path layer.
      final tiles = await paths.rasterize(maxTiles: sketch.undoBudgetTiles);
      sketch.addImportedTiles(i, tiles);
    } else if (animation == null ||
        (animation['backgroundLayerIds'] as List? ?? []).contains(id)) {
      await _readTiles(
        Directory('${directory.path}/layers/$id/tiles'),
        sketch,
        i,
      );
    }
  }
  for (final clip in clips.entries) {
    final source = layers.indexWhere((l) => l['id'] == clip.value);
    if (!sketch.setLayerClip(clip.key, source))
      throw const FormatException('Invalid native clipping relationship.');
  }
  if (manifest['selectedLayerId'] != null &&
      !ids.contains(manifest['selectedLayerId']))
    throw const FormatException('Invalid selected layer.');
  for (var i = 0; i < layers.length; i++) {
    final recipe = layers[i]['colorizeMask'];
    if (recipe == null) continue;
    if (recipe is! Map<String, dynamic>)
      throw const FormatException('Invalid colorize mask.');
    sketch.setColorizeLinks(i, ColorizeInputs.fromMetadata(recipe));
  }
  if (animation is Map<String, dynamic>) {
    final bg = animation['backgroundLayerIds'] as List? ?? [];
    if (bg.any((id) => !ids.contains(id)))
      throw const FormatException('Invalid shared timeline layer.');
    final poses = <String, Map<String, Map<String, dynamic>>>{};
    for (final l in (animation['imageCels'] as List? ?? [])) {
      final layerId = l['layerId'];
      if (!ids.contains(layerId) ||
          vectorIds.contains(layerId) ||
          poses.containsKey(layerId))
        throw const FormatException('Invalid image timeline.');
      poses[layerId as String] = {
        for (final f in l['frames'] as List)
          f['frameId'] as String: f as Map<String, dynamic>,
      };
    }
    final raw = animation['frames'],
        selectedFrame = animation['selectedIndex'] ?? 0;
    if (raw is! List ||
        raw.isEmpty ||
        raw.length > 10000 ||
        selectedFrame is! int ||
        selectedFrame < 0 ||
        selectedFrame >= raw.length)
      throw const FormatException('Invalid native frames.');
    final frames = <({String id, int exposure})>[];
    for (final f in raw) {
      if (f is! Map ||
          f['id'] is! String ||
          !_id.hasMatch(f['id'] as String) ||
          (f['durationUs'] != null && f['sourceTimeUs'] == null))
        throw const FormatException('Unsupported native frame timing.');
      final exposure = f['exposure'] ?? 1;
      if (exposure is! int) throw const FormatException('Invalid exposure.');
      frames.add((id: f['id'] as String, exposure: exposure));
    }
    if (!frames.map((f) => f.id).toSet().containsAll(explicitMasks)) {
      throw const FormatException('Unknown photo mask frame.');
    }
    final mode = switch (animation['playbackMode'] ?? 'LOOP') {
      'LOOP' => PlaybackMode.loop,
      'ONCE' => PlaybackMode.once,
      'PING_PONG' => PlaybackMode.pingPong,
      _ => throw const FormatException('Unsupported playback mode.'),
    };
    sketch.configureImportedTimeline(
      frames,
      fps: animation['fps'] as int? ?? 12,
      repeats: animation['repeats'],
      mode: mode,
      selected: selectedFrame,
    );
    sketch.setOnionSettings(
      animation['onionBefore'] as int? ?? 1,
      animation['onionAfter'] as int? ?? 1,
      (animation['onionOpacity'] as num? ?? .3).toDouble(),
    );
    for (var li = 0; li < layers.length; li++) {
      if (bg.contains(layers[li]['id'])) {
        sketch.setTimelineBackground(li, true);
        sketch.clearImportedPhotoCel(li);
      }
    }
    final sources = [
      for (var li = 0; li < layers.length; li++) sketch.layerPhoto(li),
    ];
    // Empty frames commonly have no directory at all. Scan each raster layer
    // once instead of issuing a filesystem lookup for every frame/layer pair.
    final paintedFolders = <String, Map<String, Directory>>{};
    for (var li = 0; li < layers.length; li++) {
      if (sources[li] != null) continue;
      final id = layers[li]['id'] as String;
      final root = Directory('${directory.path}/animation/cels/$id');
      if (!await root.exists()) continue;
      final folders = paintedFolders[id] = {};
      await for (final entry in root.list(followLinks: false)) {
        if (entry is Directory) {
          folders[entry.uri.pathSegments.lastWhere((part) => part.isNotEmpty)] = entry;
        }
      }
    }
    final celBudget = AnimationCelBudget();
    for (var fi = 0; fi < frames.length; fi++) {
      sketch.selectFrame(fi);
      final time = raw[fi]['sourceTimeUs'], duration = raw[fi]['durationUs'];
      if (time != null)
        sketch.setFrameMediaTiming(
          fi,
          sourceTimeUs: time as int,
          durationUs: duration as int?,
        );
      for (var li = 0; li < layers.length; li++) {
        final id = layers[li]['id'] as String;
        final shared = bg.contains(id);
        if (sources[li] != null) {
          final f = poses[id]?[frames[fi].id];
          if (f == null) {
            if (!shared) sketch.clearImportedPhotoCel(li);
            continue;
          }
          var source = sources[li]!;
          if ((fi != selectedFrame || shared) &&
              explicitMasks.contains(frames[fi].id)) {
            final folder = Directory('${frameMasks.path}/$id/${frames[fi].id}');
            source = await _withMaskFolder(source, folder);
          }
          await sketch.placePhoto(
            li,
            source.withPoseMetadata(_pose(f)),
            importing: true,
            importBudget: fi != selectedFrame || shared ? celBudget : null,
            backgroundCel: shared,
          );
        } else {
          final cel = paintedFolders[id]?[frames[fi].id];
          final hasCel = cel != null && await _readTiles(
            cel,
            sketch,
            li,
            backgroundCel: shared,
          );
          if (hasCel && (fi != selectedFrame || shared)) {
            await sketch.finishImportedRasterCel(li, celBudget);
          }
          // Older exchange writers kept the selected cel in the ordinary layer.
          if (!shared && !hasCel && fi == selectedFrame) {
            await _readTiles(
              Directory('${directory.path}/layers/$id/tiles'),
              sketch,
              li,
            );
          }
        }
      }
    }
    sketch.selectFrame(selectedFrame);
    if (animation['sounds'] case final List items) {
      final sounds = items.map((j) => TimedClip.read(j)).toList();
      for (final s in sounds) {
        final name = s.asset.fileName;
        final file = File('${directory.path}/assets/sounds/$name');
        if (!await file.exists()) throw const FormatException('Missing audio');
        sketch.pendingVideoSources[name] = file;
      }
      sketch.setSounds(sounds);
    }
    if (animation['media'] != null)
      await _readMedia(directory, animation, sketch);
    await sketch.prepareFrame(sketch.selectedFrame, () => true);
  }
  sketch.selectLayer(selected);
  sketch.resetHistory();
  final progress = Directory('${directory.path}/$packagedProgressFolder');
  if (await progress.exists()) sketch.progressDirectory = progress;
  if (await hasNativeReplay(directory))
    sketch.nativeReplayDirectory = directory;
  return (name: name, sketch: sketch);
}

Future<bool> _readTiles(
  Directory tileDir,
  Sketch sketch,
  int i, {
  bool backgroundCel = false,
}) async {
  if (!await tileDir.exists()) return false;
  var found = false;
  await for (final f in tileDir.list(followLinks: false)) {
    final n = f.uri.pathSegments.last;
    if (n.startsWith('.')) continue;
    final m = _tileName.firstMatch(n);
    if (f is! File || m == null)
      throw const FormatException('Invalid native tile file.');
    final x = int.parse(m[1]!) * 256, y = int.parse(m[2]!) * 256;
    if (x >= sketch.width || y >= sketch.height)
      throw const FormatException('A native tile lies outside the canvas.');
    await _readTile(f, x, y, sketch, i, backgroundCel);
    found = true;
  }
  return found;
}

Future<void> _readTile(
  File file,
  int x,
  int y,
  Sketch sketch,
  int layer,
  bool backgroundCel,
) async {
  if (await file.length() > 2 * 1024 * 1024)
    throw const FormatException('Oversized native tile.');
  await addNativePngTile(await file.readAsBytes(), x, y, sketch, layer, backgroundCel);
}

// Keep the PNG's straight RGB. A trip through a premultiplied display
// image changes the pigment of translucent graphite, especially at edges.
({Uint8List pixels, Map<String, String> text}) _decodePaintTile(Uint8List bytes) {
  final image = img.decodePng(bytes, frame: 0);
  if (image == null || image.width != 256 || image.height != 256) {
    throw const FormatException('Could not decode native tile.');
  }
  final rgba = image.convert(format: img.Format.uint8, numChannels: 4);
  return (pixels: rgba.getBytes(order: img.ChannelOrder.rgba), text: image.textData ?? {});
}

Future<void> addNativePngTile(
  Uint8List bytes, int x, int y, Sketch sketch, int layer, bool backgroundCel,
) async {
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
  final decoded = await compute(_decodePaintTile, bytes);
  final rgba = ByteData.sublistView(decoded.pixels);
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
        final ink = decoded.text[PaintCoverage.pngKey(col, row)];
        if (ink != null) PaintCoverage.read(base64Decode(ink)).attach(tile);
        final index =
            ((y + row) ~/ Sketch.tileSize) * sketch.columns +
            (x + col) ~/ Sketch.tileSize;
        sketch.addImportedTiles(layer, {
          index: tile,
        }, backgroundCel: backgroundCel);
      }
    }
  }
}

// Native painters fit the asset to the manifest's coordinate system. Keep
// that geometry for masks, crops and animated poses in the editable copy.
Future<Uint8List> _nativeImageBytes(
  Uint8List bytes,
  int width,
  int height, {
  bool mask = false,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final w = descriptor.width, h = descriptor.height;
      if (w == width && h == height) return bytes;
      if (w * h > 64 * 1024 * 1024 || (mask && (w > width || h > height))) {
        throw const FormatException('Invalid native image dimensions.');
      }
      final codec = await descriptor.instantiateCodec(
        targetWidth: mask ? w : width,
        targetHeight: mask ? h : height,
      );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          if (!mask) return await _encodeNativePng(image);
          // A partial edge mask occupies the top left of a transparent tile.
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder).drawImage(image, ui.Offset.zero, ui.Paint());
          final picture = recorder.endRecording();
          try {
            final tile = await picture.toImage(width, height);
            try {
              return await _encodeNativePng(tile);
            } finally {
              tile.dispose();
            }
          } finally {
            picture.dispose();
          }
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<Uint8List> _encodeNativePng(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw const FormatException('Cannot convert native image.');
  return Uint8List.sublistView(data);
}

Future<PhotoLayer> _readPhoto(
  Directory directory,
  String id,
  Map<String, dynamic> layer,
) async {
  final image = File('${directory.path}/assets/$id.source');
  if (!await image.exists())
    throw const FormatException('Native image source is missing.');
  final length = await image.length();
  final bytes = await image.readAsBytes();
  final source = PhotoLayer.fromMetadata({
    'width': layer['originalWidthPx'],
    'height': layer['originalHeightPx'],
    'imageBytes': length,
    'masks': <List<int>>[],
    'x': layer['centerX'],
    'y': layer['centerY'],
    'scale': layer['scale'],
    'angle': layer['rotationDegrees'] ?? 0,
    'stretchX': layer['stretchX'] ?? 1,
    'stretchY': layer['stretchY'] ?? 1,
    'filtered': layer['filtered'] ?? true,
    if (layer['crop'] != null) 'crop': layer['crop'],
    if (layer['warp'] != null) 'warp': layer['warp'],
    'coverageOnly': layer['coverageOnly'] ?? false,
  }, bytes);
  final normalized = await _nativeImageBytes(
    bytes,
    source.width,
    source.height,
  );
  return _withMaskFolder(
    identical(bytes, normalized)
        ? source
        : PhotoLayer.fromMetadata({
            ...source.metadata,
            'imageBytes': normalized.length,
          }, normalized),
    Directory('${directory.path}/layers/$id/mask'),
  );
}

Future<PhotoLayer> _withMaskFolder(
  PhotoLayer source,
  Directory maskFolder,
) async {
  final original = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(source.original, 0, source.encodedLength));
  final masks = <List<int>>[];
  if (await maskFolder.exists()) {
    await for (final file in maskFolder.list(followLinks: false)) {
      if (file.uri.pathSegments.last.startsWith('.')) continue;
      final m = _tileName.firstMatch(file.uri.pathSegments.last);
      if (m == null || file is! File || await file.length() > 2 * 1024 * 1024)
        throw const FormatException('Invalid source image mask.');
      final data = await _nativeImageBytes(
        await file.readAsBytes(),
        256,
        256,
        mask: true,
      );
      masks.add([int.parse(m[1]!), int.parse(m[2]!), data.length]);
      original.add(data);
    }
  }
  final edits = Directory('${maskFolder.path}-retouch');
  final patches = <int, Uint8List>{};
  if (await edits.exists()) {
    const side = PhotoLayer.patchSize;
    final limit = source.patchColumns * ((source.height + side - 1) ~/ side);
    await for (final file in edits.list(followLinks: false)) {
      final match = RegExp(r'^(\d+)\.rgba$').firstMatch(file.uri.pathSegments.last);
      final key = match == null ? null : int.tryParse(match[1]!);
      if (key == null || key >= limit || file is! File ||
          await file.length() != side * side * 4) {
        throw const FormatException('Invalid image retouch tile.');
      }
      patches[key] = await file.readAsBytes();
    }
  }
  source = source.withRetouch(patches.isEmpty ? const {} : Map.unmodifiable(patches));
  if (masks.isEmpty && source.masks.isEmpty) return source;
  return PhotoLayer.fromMetadata({
    ...source.metadata,
    'masks': masks,
  }, original.takeBytes()).withRetouch(source.retouch);
}

Map<String, dynamic> _pose(Map<String, dynamic> layer) {
  return {
    'x': layer['centerX'],
    'y': layer['centerY'],
    'scale': layer['scale'],
    'angle': layer['rotationDegrees'] ?? 0,
    'stretchX': layer['stretchX'] ?? 1,
    'stretchY': layer['stretchY'] ?? 1,
    'filtered': layer['filtered'] ?? true,
    'crop': layer['crop'],
    'warp': layer['warp'],
    'coverageOnly': layer['coverageOnly'] ?? false,
  };
}

Future<void> persistImportedMedia(Sketch doc, Directory project) async {
  final progress = doc.progressDirectory;
  if (progress != null && progress.path != '${project.path}/sketch.bin.progress') {
    await installPackagedProgress(progress, project);
    doc.progressDirectory = Directory('${project.path}/sketch.bin.progress');
  }
  final replay = doc.nativeReplayDirectory;
  if (replay != null) {
    doc.nativeReplayDirectory = await retainNativeReplay(replay, project);
  }
  if (doc.pendingVideoSources.isEmpty) return;
  final target = await Directory(
    '${project.path}/media',
  ).create(recursive: true);
  for (final e in doc.pendingVideoSources.entries) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+\.[a-zA-Z0-9]+$').hasMatch(e.key))
      throw const FormatException('Invalid media filename.');
    await e.value.copy('${target.path}/${e.key}');
  }
}

Future<void> _readMedia(
  Directory directory,
  Map<String, dynamic> animation,
  Sketch sketch,
) async {
  final raw = animation['media'];
  if (raw is! Map<String, dynamic>)
    throw const FormatException('Invalid video track.');
  final sequence = raw['kind'] == 'sequence';
  final sources = sequence ? raw['assets'] : {'original': raw};
  if (sources is! Map || sources.isEmpty)
    throw const FormatException('Missing media assets.');
  final assets = <Map<String, dynamic>>[];
  for (final e in sources.entries) {
    final id = e.key, source = e.value;
    if (id is! String ||
        !_id.hasMatch(id) ||
        source is! Map<String, dynamic> ||
        !{'video', 'image', 'gif'}.contains(source['kind']))
      throw const FormatException('Invalid native media asset.');
    final kind = source['kind'],
        suffix = switch (kind) {
          'gif' => 'gif',
          'image' => 'img',
          _ => 'mp4',
        };
    final filename = '$id.$suffix';
    var file = File(
      id == 'original'
          ? '${directory.path}/assets/media/timeline.source'
          : '${directory.path}/assets/media/clips/$id.source',
    );
    if (!await file.exists() && id == 'original')
      file = File('${directory.path}/assets/timeline.source');
    if (!await file.exists())
      throw const FormatException('A media asset is missing.');
    assets.add({
      'id': id,
      'name': id,
      'kind': kind,
      'durationUs': source['durationUs'],
      'fileName': filename,
      'nativeMetadata': source,
    });
    sketch.pendingVideoSources[filename] = file;
  }
  final clips = sequence
      ? raw['edit']
      : [
          {
            'id': 'clip-original',
            'assetId': 'original',
            'name': 'Original',
            'sourceInUs': 0,
            'durationUs': raw['durationUs'],
            'transitionUs': 0,
            'keyframes': [],
          },
        ];
  final overlays = raw['timedOverlays'] as List? ?? const [];
  sketch.setVideoEdit(
    VideoEdit.fromJson({
      'assets': assets,
      'clips': [
        if (raw['overlayOnly'] != true) ...clips,
        for (final overlay in overlays) overlay['clip'],
      ],
      'gapsUs': raw['gapsUs'],
      'drawingEndUs': raw['drawingEndUs'],
      'overlayStarts': {
        for (final overlay in overlays)
          overlay['clip']['id']: overlay['startUs'],
      },
    }),
  );
  sketch.seekVideo(animation['mediaPositionUs'] as int? ?? 0);
}
