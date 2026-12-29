import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'package:image/image.dart' as img;
import 'photo_layer.dart';
import 'linked_paint.dart';
import 'native_replay_files.dart';
import 'progress_package.dart';
import 'sketch.dart';
import 'vector_source.dart' show VectorSource;
import 'paint_coverage.dart';

const nativePackageByteLimit = 2 * 1024 * 1024 * 1024;
const nativePackageEntryLimit = 100000;

typedef ProjectPackageInput = ({SketchDiskImage drawing, String name});
typedef ProjectPackageStack = ({String name, List<int> members});

/// Create the same interchange layout as Android ProjectTransfer and iOS ProjectExchange.
Uint8List encodeNativePackage(ProjectPackageInput request) {
  return encodeNativePackages([request]);
}

Uint8List encodeNativePackages(
  List<ProjectPackageInput> projects, {
  List<ProjectPackageStack> stacks = const [],
  Map<int, Uint8List> covers = const {},
}) {
  final memory = OutputMemoryStream();
  _writePackage(memory, projects, stacks, covers);
  return memory.getBytes();
}

void writeNativePackages(
  File file,
  List<ProjectPackageInput> projects, {
  List<ProjectPackageStack> stacks = const [],
  Map<int, Uint8List> covers = const {},
}) {
  final output = OutputFileStream(file.path);
  try {
    _writePackage(output, projects, stacks, covers);
  } finally {
    output.closeSync();
  }
}

void _writePackage(
  OutputStream stream,
  List<ProjectPackageInput> projects,
  List<ProjectPackageStack> stacks,
  Map<int, Uint8List> covers,
) {
  if (projects.isEmpty)
    throw const FormatException('Select at least one drawing.');
  final output = ZipEncoder()..startEncode(stream);
  var totalBytes = 0, entries = 0;
  void add(ArchiveFile entry) {
    totalBytes += entry.size;
    if (totalBytes > nativePackageByteLimit) {
      throw const FormatException(
        'Editable project packages support up to 2 GiB.',
      );
    }
    if (++entries > nativePackageEntryLimit) {
      throw const FormatException(
        'Too many files in the editable project package.',
      );
    }
    output.add(entry, autoClose: false);
  }

  final ids = <String>[];
  for (final project in projects) {
    final id = 'drawing-${DateTime.now().microsecondsSinceEpoch}-${ids.length}';
    _addNativeDrawing(add, id, project, covers[ids.length]);
    ids.add(id);
  }
  final groups = <int, ProjectPackageStack>{};
  for (final stack in stacks) {
    for (final member in stack.members) {
      if (member < 0 || member >= ids.length || groups.containsKey(member)) {
        throw const FormatException('Invalid package stack membership.');
      }
      groups[member] = stack;
    }
  }
  add(
    ArchiveFile.bytes(
      'tipstroke.json',
      utf8.encode(
        jsonEncode({'format': 'TipStroke', 'version': 1, 'drawings': ids}),
      ),
    ),
  );
  add(
    ArchiveFile.bytes(
      'gallery.json',
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'items': [
            for (var i = 0; i < ids.length; i++)
              if (!groups.containsKey(i))
                {'kind': 'drawing', 'id': ids[i]}
              else if (groups[i]!.members.first == i)
                {
                  'kind': 'stack',
                  'id': 'stack-${ids[i]}',
                  'name': groups[i]!.name,
                  'drawingIds': [
                    for (final member in groups[i]!.members) ids[member],
                  ],
                },
          ],
        }),
      ),
    ),
  );
  output.endEncode();
}

void _addNativeDrawing(
  void Function(ArchiveFile) add,
  String id,
  ProjectPackageInput request,
  Uint8List? cover,
) {
  final image = request.drawing, root = 'drawings/$id';
  void bytes(String path, Uint8List data) => add(ArchiveFile.bytes(path, data));
  void json(String path, Object value) =>
      bytes(path, utf8.encode(jsonEncode(value)));
  void tiles(String path, Map<int, Uint32List> source, int? linkedColor,
      Map<int, PaintCoverage>? coverage) {
    final groups = <int, List<int>>{};
    const stride = Sketch.maxDimension ~/ Sketch.tileSize;
    for (final key in source.keys) {
      final x = key % stride, y = key ~/ stride;
      (groups[(y ~/ 2) * (stride ~/ 2) + (x ~/ 2)] ??= []).add(key);
    }
    for (final e in groups.entries) {
      final bitmap = img.Image(width: 256, height: 256, numChannels: 4);
      for (final key in e.value) {
        final ox = (key % stride % 2) * 128,
            oy = ((key ~/ stride) % 2) * 128,
            pixels = source[key]!;
        // Each 256 px exchange tile contains up to four 128 px paint tiles.
        // Old readers can ignore the optional PNG text and use the same RGBA.
        final mask = coverage?[key];
        final coat = mask?.packed ?? mask?.encode(pixels);
        if (coat != null && coat.isNotEmpty) {
          bitmap.addTextData({PaintCoverage.pngKey(ox, oy): base64Encode(coat)});
        }
        for (var j = 0; j < pixels.length; j++) {
          final argb = linkedPaintPixel(pixels[j], linkedColor);
          if (argb == 0) continue;
          bitmap.setPixelRgba(
            ox + j % 128,
            oy + j ~/ 128,
            (argb >>> 16) & 255,
            (argb >>> 8) & 255,
            argb & 255,
            argb >>> 24,
          );
        }
      }
      bytes(
        '$path/${e.key % (stride ~/ 2)}_${e.key ~/ (stride ~/ 2)}.png',
        img.encodePng(bitmap),
      );
    }
  }

  void writeMasks(String folder, PhotoLayer source) {
    for (final entry in source.retouch.entries) {
      bytes('$folder-retouch/${entry.key}.rgba', entry.value);
    }
    var pos = source.encodedLength;
    for (final m in source.masks) {
      bytes(
        '$folder/${m.x}_${m.y}.png',
        Uint8List.sublistView(source.original, pos, pos + m.bytes),
      );
      pos += m.bytes;
    }
  }

  final replay = image.nativeReplayDirectory;
  final progress = image.progressDirectory;
  void addReplayFile(String name, File file) {
    final input = InputFileStream(file.path);
    try {
      add(ArchiveFile.stream('$root/$name', input)..compression = CompressionType.none);
    } finally {
      input.closeSync();
    }
  }
  if (replay != null) {
    for (final entry in nativeReplayFiles(replay)) {
      addReplayFile(entry.name, entry.file);
    }
  }
  if (progress != null) {
    for (final entry in progressPackageFiles(progress)) {
      final path = '$packagedProgressFolder/${entry.name}';
      if (entry.json case final json?) {
        bytes('$root/$path', json);
      } else {
        addReplayFile(path, entry.file);
      }
    }
  }

  final timeline = image.timeline;
  final frames = timeline?['frames'] as List? ?? [];
  final selectedFrame = frames.isEmpty
      ? null
      : frames[(timeline?['selected'] ?? 0) as int]['id'] as String;
  final separateMasks = image.layers.any(
    (l) =>
        l.metadata.containsKey('photoMaskSets') ||
        l.metadata.containsKey('photoRetouches') ||
        (l.metadata['timelineBackground'] == true &&
            l.metadata.containsKey('photoPoses')),
  );
  if (separateMasks && frames.isNotEmpty) {
    json('$root/ios-photo-masks/frames.json', {
      'frames': [for (final f in frames) f['id']],
    });
  }
  final layers = <Map<String, dynamic>>[];
  final flags = <String, dynamic>{};
  for (final layer in image.layers) {
    final raw = Map<String, dynamic>.of(layer.metadata);
    final id = raw['id'] as String;
    final photo = raw.remove('photo');
    final svg = raw.remove('vectorSource');
    if (svg != null) {
      // Keep the editable geometry outside the bounded manifest. The normal
      // raster tiles remain a full-size proof for older package readers.
      if (svg is! String ||
          svg.isEmpty ||
          svg.length > VectorSource.maxLength ||
          photo != null ||
          layer.cels.isNotEmpty ||
          raw['timelineBackground'] != true) {
        throw const FormatException('Invalid SVG layer for exchange.');
      }
      final source = utf8.encode(svg);
      if (source.length > VectorSource.maxLength) {
        throw const FormatException('SVG layer is too large to package.');
      }
      raw['vectorAttachment'] = true;
      bytes('$root/layers/$id/artwork.svg', source);
    }
    raw.remove('photoPoses');
    raw.remove('photoMaskSets');
    raw.remove('photoRetouches');
    raw.remove('timelineBackground');
    raw['iosAlphaLocked'] = raw.remove('alphaLocked') ?? false;
    raw['iosLocked'] = raw.remove('locked') ?? false;
    raw['iosReference'] = raw.remove('reference') ?? false;
    if (raw['iosAlphaLocked'] == true ||
        raw['iosLocked'] == true ||
        raw['iosReference'] == true) {
      flags[id] = {
        for (final k in ['iosAlphaLocked', 'iosLocked', 'iosReference'])
          k: raw[k],
      };
    }
    if (photo == null) {
      raw['kind'] = 'raster';
      tiles('$root/layers/$id/tiles', layer.tiles, raw['linkedColor'] as int?,
          layer.paint['']);
    } else {
      final base = PhotoLayer.fromMetadata(
        photo as Map<String, dynamic>,
        layer.photoBytes!,
      );
      final sources = PhotoFrameSources(base, layer.metadata, layer.maskBytes);
      final shared = layer.metadata['timelineBackground'] == true;
      final p = selectedFrame == null || shared
          ? sources.base
          : sources.forFrame(selectedFrame);
      raw.addAll({
        'kind': 'image',
        'originalWidthPx': p.width,
        'originalHeightPx': p.height,
        'centerX': p.x,
        'centerY': p.y,
        'scale': p.scale,
        'rotationDegrees': p.angle,
        'stretchX': p.stretchX,
        'stretchY': p.stretchY,
        'filtered': p.filtered,
        if (p.crop != null) 'crop': p.crop,
        if (p.warp != null) 'warp': p.warp,
        if (p.coverageOnly) 'coverageOnly': true,
      });
      bytes(
        '$root/assets/$id.source',
        Uint8List.sublistView(p.original, 0, p.encodedLength),
      );
      writeMasks('$root/layers/$id/mask', p);
      if (separateMasks) {
        for (final f in frames) {
          final fid = f['id'] as String;
          if ((fid != selectedFrame || shared) &&
              (layer.metadata['photoPoses'] as Map? ?? {}).containsKey(fid)) {
            writeMasks('$root/ios-photo-masks/$id/$fid', sources.forFrame(fid));
          }
        }
      }
    }
    layers.add(raw);
  }
  if (flags.isNotEmpty) json('$root/ios-layer-settings.json', flags);
  final manifest = <String, dynamic>{
    'schemaVersion': 14,
    'id': id,
    'name': request.name,
    'modifiedAtMillis': DateTime.now().millisecondsSinceEpoch,
    'widthPx': image.width,
    'heightPx': image.height,
    'selectedLayerId': layers[image.active]['id'],
    'paperSurface': image.paperSurface.name,
    'backgroundColor': image.backgroundColor.toSigned(32),
    'backgroundOpacity': image.backgroundOpacity,
    'galleryRotationQuarterTurns': image.galleryRotationQuarterTurns,
    'layers': layers,
  };
  if (timeline != null && _usesTimeline(image, timeline)) {
    final frames = timeline['frames'] as List,
        selected = timeline['selected'] as int;
    manifest['animation'] = {
      'fps': timeline['fps'],
      'playbackMode': switch (timeline['mode']) {
        'pingPong' => 'PING_PONG',
        'once' => 'ONCE',
        _ => 'LOOP',
      },
      'selectedIndex': selected,
      if (timeline['repeats'] != null) 'repeats': timeline['repeats'],
      'frames': frames,
      'backgroundLayerIds': [
        for (final l in image.layers)
          if (l.metadata['timelineBackground'] == true) l.metadata['id'],
      ],
      'imageCels': [
        for (final l in image.layers.where((l) => l.photoBytes != null))
          {
            'layerId': l.metadata['id'],
            'frames': [
              for (final f in frames)
                if ((l.metadata['photoPoses'] as Map? ?? {}).containsKey(
                      f['id'],
                    ) ||
                    (l.metadata['timelineBackground'] != true &&
                            f['id'] == frames[selected]['id']
                        ? l.tiles.isNotEmpty
                        : l.cels[f['id']]?.isNotEmpty == true))
                  {
                    'frameId': f['id'],
                    ..._nativePose({
                      ...l.metadata['photo'] as Map<String, dynamic>,
                      ...(l.metadata['photoPoses'] as Map?)?[f['id']]
                              as Map<String, dynamic>? ??
                          {},
                    }),
                  },
            ],
          },
      ],
      'onionBefore': timeline['onionBefore'] ?? 1,
      'onionAfter': timeline['onionAfter'] ?? 1,
      'onionOpacity': timeline['onionOpacity'] ?? .3,
    };
    if (timeline['sounds'] case final List sounds) {
      manifest['animation']['sounds'] = sounds;
      final written = <String>{};
      for (final j in sounds) {
        final a = TimedClip.read(j).asset;
        if (!written.add(a.fileName)) continue;
        final source = InputFileStream(image.videoSources[a.fileName]!.path);
        try {
          add(
            ArchiveFile.stream('$root/assets/sounds/${a.fileName}', source)
              ..compression = CompressionType.none,
          );
        } finally {
          source.closeSync();
        }
      }
    }
    if (timeline['videoEdit'] != null) {
      final edit = VideoEdit.fromJson(
        timeline['videoEdit'] as Map<String, dynamic>,
      );
      final assets = <String, dynamic>{};
      for (final a in edit.assets.values) {
        final file = image.videoSources[a.fileName];
        if (file == null || !file.existsSync())
          throw FormatException('Missing media asset: ${a.name}');
        assets[a.id] = {
          'width': image.width,
          'height': image.height,
          'frameRate': timeline['fps'],
          'canvasScale': 1.0,
          ...?a.nativeMetadata,
          'kind': a.kind,
          'durationUs': a.durationUs,
        };
        final path = a.id == 'original'
            ? '$root/assets/media/timeline.source'
            : '$root/assets/media/clips/${a.id}.source';
        final source = InputFileStream(file.path);
        try {
          add(
            ArchiveFile.stream(path, source)
              ..compression = CompressionType.none,
          );
        } finally {
          source.closeSync();
        }
      }
      manifest['animation']['mediaPositionUs'] =
          timeline['videoPositionUs'] ?? 0;
      manifest['animation']['media'] = {
        'kind': 'sequence',
        'width': image.width,
        'height': image.height,
        'frameRate': timeline['fps'],
        'canvasScale': 1.0,
        'durationUs': edit.durationUs,
        if (edit.gapsUs.isNotEmpty) 'gapsUs': edit.gapsUs,
        if (edit.drawingEndUs > 0) 'drawingEndUs': edit.drawingEndUs,
        'assets': assets,
        'edit': [
          for (final c in edit.clips.take(math.max(1, edit.sequenceLength)))
            c.json,
        ],
        if (edit.overlayStarts.isNotEmpty)
          'timedOverlays': [
            for (final c in edit.clips.skip(edit.sequenceLength))
              {'startUs': edit.overlayStarts[c.id], 'clip': c.json},
          ],
        if (edit.sequenceLength == 0) 'overlayOnly': true,
      };
    }
    for (final l in image.layers) {
      if (l.photoBytes != null) continue;
      for (final frame in frames) {
        final fid = frame['id'] as String;
        final cel =
            l.metadata['timelineBackground'] != true &&
                fid == frames[selected]['id']
            ? l.tiles
            : l.cels[fid];
        if (cel != null)
          tiles('$root/animation/cels/${l.metadata['id']}/$fid', cel,
              l.metadata['linkedColor'] as int?, l.paint[identical(cel, l.tiles) ? '' : fid]);
      }
    }
  }
  json('$root/manifest.json', manifest);
  if (cover != null) {
    bytes('$root/thumbnail.png', cover);
    return;
  }
  final doc = Sketch()..restoreFromDisk(image);
  final scale = math.min(1.0, 256 / math.max(image.width, image.height));
  final thumb = img.Image(
    width: math.max(1, (image.width * scale).round()),
    height: math.max(1, (image.height * scale).round()),
    numChannels: 4,
  );
  final cache = <int, Uint32List?>{};
  for (var y = 0; y < thumb.height; y++) {
    // A single tile row is enough for the preview.
    if (y > 0 && ((y - 1) / scale).floor() ~/ 128 != (y / scale).floor() ~/ 128)
      cache.clear();
    for (var x = 0; x < thumb.width; x++) {
      final px = (x / scale).floor(),
          py = (y / scale).floor(),
          key = (py ~/ 128) * doc.columns + px ~/ 128;
      final tile = cache.putIfAbsent(
        key,
        () => doc.compositeTile(key, includeBackground: true),
      );
      final pixel =
          (tile?[(py % 128) * 128 + px % 128] ?? doc.backgroundAt(px, py));
      thumb.setPixelRgba(
        x,
        y,
        (pixel >>> 16) & 255,
        (pixel >>> 8) & 255,
        pixel & 255,
        pixel >>> 24,
      );
    }
  }
  final oriented = image.galleryRotationQuarterTurns == 0
      ? thumb
      : img.copyRotate(thumb, angle: image.galleryRotationQuarterTurns * 90);
  bytes('$root/thumbnail.png', img.encodePng(oriented));
}

bool _usesTimeline(SketchDiskImage image, Map<String, dynamic> timeline) {
  final frames = timeline['frames'] as List;
  if (timeline['animationEnabled'] == true ||
      frames.length != 1 ||
      timeline['sounds'] != null ||
      timeline['videoEdit'] != null)
    return true;
  final frame = frames.single;
  return frame['id'] != 'frame-1' ||
      frame['exposure'] != 1 ||
      frame['sourceTimeUs'] != null ||
      frame['durationUs'] != null ||
      timeline['fps'] != 12 ||
      timeline['mode'] != 'loop' ||
      (timeline['onionBefore'] ?? 1) != 1 ||
      (timeline['onionAfter'] ?? 1) != 1 ||
      (timeline['onionOpacity'] ?? .3) != .3 ||
      image.layers.any((l) =>
          l.metadata['timelineBackground'] == true &&
          l.metadata['vectorSource'] == null);
}

Map<String, dynamic> _nativePose(Map<String, dynamic> photo) => {
  'centerX': photo['x'],
  'centerY': photo['y'],
  'scale': photo['scale'],
  'rotationDegrees': photo['angle'],
  'stretchX': photo['stretchX'],
  'stretchY': photo['stretchY'],
  'filtered': photo['filtered'],
  if (photo['crop'] != null) 'crop': photo['crop'],
  if (photo['warp'] != null) 'warp': photo['warp'],
  if (photo['coverageOnly'] == true) 'coverageOnly': true,
};
