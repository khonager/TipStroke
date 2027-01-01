import 'dart:async' show StreamController;
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, listEquals;
import 'package:crypto/crypto.dart' show sha256;

import 'progress_manifest.dart';
import 'sketch.dart';
import 'vector_source.dart';
import 'page_orientation.dart';
import 'native_replay_files.dart';
import 'cel_tiles.dart';
import 'paint_coverage.dart';

class _SavedReadFailure implements Exception {
  _SavedReadFailure(this.error, this.stack);
  final Object error;
  final StackTrace stack;
}

typedef _CoverageTile = ({PaintCoverage mask, Uint32List pixels});

List<Uint8List> _packCoverage(List<_CoverageTile> batch) => [
  for (final item in batch)
    item.mask.encode(item.pixels),
];

Map<String, PaintCoverage> _readCoverage(
  ({String directory, List<String> names}) request,
) {
  final result = <String, PaintCoverage>{};
  for (final name in request.names) {
    final f = File('${request.directory}/$name');
    if (f.lengthSync() > PaintCoverage.byteLimit) {
      throw const FormatException('Oversized paint coverage file');
    }
    result[name] = PaintCoverage.read(f.readAsBytesSync());
  }
  return result;
}

typedef _Blob = ({String path, Uint32List pixels});

// The callback and its data cross the isolate boundary without capturing editor state.
Future<void> _writeTiles(List<_Blob> batch) async {
  for (final tile in batch) {
    await File(tile.path).writeAsBytes(
      zlib.encode(Uint8List.sublistView(tile.pixels)),
      flush: true,
    );
  }
}

// The archive lock serializes publishers. A digest only locates a candidate:
// compare the complete encoded tile before reusing it, including after reopen.
typedef _StoredTile = ({String name, int added});
List<_StoredTile> _writeProgressTiles(List<_Blob> batch) {
  final saved = <_StoredTile>[];
  for (final tile in batch) {
    final packed = zlib.encode(Uint8List.sublistView(tile.pixels));
    final digest = sha256.convert(packed).toString().substring(0, 24);
    final fallback = File(tile.path);
    var file = File('${fallback.parent.path}/$digest-0.z');
    if (file.existsSync()) {
      if (listEquals(file.readAsBytesSync(), packed)) {
        saved.add((name: file.uri.pathSegments.last, added: 0));
        continue;
      }
      file = fallback;
    }
    File('${file.path}.tmp')
      ..writeAsBytesSync(packed, flush: true)
      ..renameSync(file.path);
    saved.add((name: file.uri.pathSegments.last, added: packed.length));
  }
  return saved;
}

// This callback runs on a worker isolate. Read one compressed file at a time
// and return the finished map through the isolate's ownership transfer.
Map<String, Uint32List> _readTiles(
  ({String directory, List<String> names}) blobs,
) {
  final result = <String, Uint32List>{};
  for (final name in blobs.names) {
    final decoded = zlib.decode(
      File('${blobs.directory}/$name').readAsBytesSync(),
    );
    if (decoded.length != Sketch.tilePixels * 4)
      throw const FormatException('Invalid tile payload');
    final bytes = decoded is Uint8List ? decoded : Uint8List.fromList(decoded);
    result[name] = Uint32List.sublistView(bytes);
  }
  return result;
}

// Validate the entire generation before recovery chooses it. Only the current
// frame needs expanded paint at editable open.
Map<String, EncodedCelTile> _readDormantTiles(
  ({String directory, List<String> names}) request,
) {
  final result = <String, EncodedCelTile>{};
  for (final name in request.names) {
    final bytes = File('${request.directory}/$name').readAsBytesSync();
    if (zlib.decode(bytes).length != Sketch.tilePixels * 4) {
      throw const FormatException('Invalid tile payload');
    }
    result[name] = EncodedCelTile(bytes);
  }
  return result;
}

Uint8List _readLegacy(Uint8List packed) =>
    Uint8List.fromList(zlib.decode(packed));

Map<String, dynamic> _decodeManifest(String text) =>
    jsonDecode(text) as Map<String, dynamic>;

class SketchStore {
  SketchStore(this.file, {this.retainVersions = false});
  final bool retainVersions;
  bool _recoveredBackup = false;
  bool get recoveredBackup => _recoveredBackup;
  final File file;
  Directory get _blobs => Directory('${file.path}.tiles');
  File get _previous => File('${file.path}.previous');
  File get _staging => File('${file.path}.tmp');
  static final _validName = RegExp(r'^[0-9a-f]{24}-[0-9]+\.(?:z|photo|coat|svg)$');
  // Notify visible gallery cards only after the manifest has been replaced.
  static final _saved = StreamController<String>.broadcast();
  static Stream<String> get saves => _saved.stream;
  static final _locks = <String, Future<void>>{};
  static const _batchSize = 32;
  final _stored = Expando<String>('committed tile file');
  // Only the current generation. Unchanged paths share their attachment even
  // on paint-only saves, without encoding or copying their XML again.
  Map<String, String> _vectorFiles = {};
  Set<String> _currentBlobs = {}, _previousBlobs = {};
  String? _base;
  bool _needsSweep = true;

  // Filesystem locks serialize processes. Dart futures also serialize instances in this isolate.
  Future<T> _exclusive<T>(
    Future<T> Function() operation, {
    bool createParent = true,
  }) {
    final key = file.absolute.path;
    final result = (_locks[key] ?? Future.value()).then((_) async {
      if (createParent) await file.parent.create(recursive: true);
      final lock = await File('$key.lock').open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        return await operation();
      } finally {
        await lock.close();
      }
    });
    final complete = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    _locks[key] = complete;
    complete.then((_) {
      if (identical(_locks[key], complete)) _locks.remove(key);
    });
    return result;
  }

  Future<Map<String, dynamic>?> _manifest(File source) async {
    final input = await source.open();
    final int tag;
    try {
      tag = await input.readByte();
    } finally {
      await input.close();
    }
    if (tag == 0x78 && retainVersions) {
      final data = await source.readAsBytes();
      return data.length > 16384
          ? compute(decodeProgressManifest, data)
          : decodeProgressManifest(data);
    }
    if (tag == 0x78) return null; // zlib header used by lab format 1 and 2
    if (tag != 0x7b) throw const FormatException('Unknown sketch format');
    final text = await source.readAsString();
    final map = text.length > 128 * 1024
        ? await compute(_decodeManifest, text)
        : _decodeManifest(text);
    // Older editors must decline a mixed project rather than let users
    // unknowingly overwrite editable paths with their cached projections.
    final mixed = map['version'] == 2 && map['layers'] is List &&
        (map['layers'] as List).any((l) => l is Map && l['vectorFile'] != null);
    if (!mixed && map['format'] == 'tipstroke.tiles' && map['version'] is int &&
        (map['version'] as int) > 1) {
      throw UnsupportedError('This drawing requires a newer TipStroke version.');
    }
    if (map['format'] != 'tipstroke.tiles' ||
        (!mixed && map['version'] != 1) ||
        map['revision'] is! String)
      throw const FormatException('Invalid sketch manifest');
    return map;
  }

  /// Read a new page's layer template from the published index. No tile,
  /// photo, brush, undo or replay files are opened.
  Future<List<String>> savedLayerNames() async {
    final index = await _manifest(file);
    final layers = index?['layers'];
    if (layers is! List || layers.isEmpty || layers.length > Sketch.maxLayers) {
      throw const FormatException('Invalid page layer template.');
    }
    return [
      for (final layer in layers)
        if (layer case {'metadata': {'name': String name}}) name
        else throw const FormatException('Invalid layer name.'),
    ];
  }

  /// The progress archive remains usable without a readable working drawing.
  /// Only read the manifest footer, even for a long animation.
  Future<int> readOrientation() async {
    for (final source in [file, _previous]) {
      try {
        final input = await source.open();
        try {
          await input.setPosition(max(0, await input.length() - 256));
          final footer = String.fromCharCodes(await input.read(256));
          final turns = PageOrientation.fromFooter(footer);
          if (turns != null) return turns;
        } finally {
          await input.close();
        }
      } on FileSystemException {
        // Original recordings can precede the first Flutter save.
      }
    }
    return 0;
  }

  Future<String?> _identity() async {
    if (!await file.exists()) return null;
    final index = await _manifest(file);
    if (index != null) return index['revision'] as String;
    final stat = await file.stat();
    return 'legacy-${stat.size}-${stat.modified.microsecondsSinceEpoch}';
  }

  static Set<String> manifestReferences(
    Map<String, dynamic>? index, {
    bool preview = false,
  }) {
    if (index == null) return {};
    final names = <String>{};
    void add(Object? value) {
      if (value is! String || !_validName.hasMatch(value)) {
        throw const FormatException('Invalid tile filename');
      }
      names.add(value);
    }

    Iterable<dynamic> entries(Object? map) {
      if (map is! Map)
        throw const FormatException('Invalid tile reference map');
      return map.values;
    }

    final layers = index['layers'];
    if (layers is! List) throw const FormatException('Invalid saved layers');
    for (final layer in layers) {
      if (layer is! Map) throw const FormatException('Invalid saved layer');
      entries(layer['tiles']).forEach(add);
      if (preview) continue;
      if (layer['cels'] case final cels?) {
        for (final cel in entries(cels)) {
          entries(cel).forEach(add);
        }
      }
      if (layer['paintCoverage'] case final frames?) {
        for (final frame in entries(frames)) {
          for (final name in entries(frame)) {
            if (name is! String || !name.endsWith('.coat')) {
              throw const FormatException('Invalid paint coverage file');
            }
            add(name);
          }
        }
      }
      if (layer['vectorFile'] case final svg?) {
        if (index['version'] != 2 || svg is! String || !svg.endsWith('.svg')) {
          throw const FormatException('Invalid SVG attachment');
        }
        add(svg);
      }
      final photo = layer['photoFile'];
      if (photo != null) add(photo);
      if (layer['photoMaskFiles'] case final masks?)
        entries(masks).forEach(add);
    }
    return names;
  }

  Future<String?> _load(
    Sketch doc,
    File source, {
    bool preview = false,
    bool openingForChanges = false,
    Map<String, dynamic>? manifest,
    int? artworkFrame,
    Map<String, WeakReference<Uint32List>>? frameTiles,
  }) async {
    doc.progressDirectory = Directory('${file.path}.progress');
    doc.videoDirectory = file.parent;
    doc.nativeReplayDirectory = Directory(
      '${file.parent.path}/$nativeReplayFolder',
    );
    var index = manifest ?? await _manifest(source);
    if (index == null) {
      doc.load(await compute(_readLegacy, await source.readAsBytes()));
      if (openingForChanges) _currentBlobs = {};
      return null;
    }
    final timeline = index['timeline'] as Map<String, dynamic>?;
    String? selected;
    if (preview) {
      final saved = (timeline?['selected'] ?? 0) as int;
      final active = artworkFrame ?? saved;
      if (timeline != null) {
        final frames = timeline['frames'] as List;
        if (active < 0 || active >= frames.length)
          throw const FormatException('Invalid preview frame');
        selected = (frames[active] as Map)['id'] as String;
      }
      final layers = index['layers'] as List;
      // Hidden clipping sources still supply the raw alpha for visible paint.
      final masks = {for (final l in layers) l['metadata']['clipSourceId']}
        ..remove(null);
      final rasterLayers = <Map<String, dynamic>>[];
      for (final layer in layers) {
        final meta = Map<String, dynamic>.of(
          layer['metadata'] as Map<String, dynamic>,
        );
        var tiles = layer['tiles'];
        if ((meta['visible'] == false || meta['opacity'] == 0) &&
            !masks.contains(meta['id'])) {
          tiles = <String, dynamic>{};
        } else if (active != saved && meta['timelineBackground'] != true) {
          tiles = layer['cels']?[selected] ?? <String, dynamic>{};
        }
        rasterLayers.add({'metadata': meta, 'tiles': tiles});
      }
      index = {...index, 'layers': rasterLayers};
    }
    final references = manifestReferences(index, preview: preview);
    final names = references.where((n) => n.endsWith('.z')).toList();
    final coatNames = references.where((n) => n.endsWith('.coat')).toList();
    final coats = coatNames.isEmpty
        ? <String, PaintCoverage>{}
        : await compute(_readCoverage, (
            directory: _blobs.path,
            names: coatNames,
          ));
    for (final e in coats.entries) {
      _stored[e.value.packed!] = e.key;
    }
    final tiles = <String, Uint32List>{};
    final dormant = <String, EncodedCelTile>{};
    if (openingForChanges && timeline != null) {
      final activeNames = manifestReferences(index, preview: true);
      final dormantNames = names
          .where((n) => !activeNames.contains(n))
          .toList();
      if (dormantNames.isNotEmpty) {
        dormant.addAll(
          await compute(_readDormantTiles, (
            directory: _blobs.path,
            names: dormantNames,
          )),
        );
        for (final tile in dormant.entries) {
          _stored[tile.value.bytes] = tile.key;
        }
      }
    }
    final missing = <String>[];
    for (final name in names) {
      if (dormant.containsKey(name)) continue;
      final retained = frameTiles?[name]?.target;
      if (retained == null) {
        missing.add(name);
      } else {
        tiles[name] = retained;
      }
    }
    if (missing.isNotEmpty) {
      final decoded = await compute(_readTiles, (
        directory: _blobs.path,
        names: missing,
      ));
      if (frameTiles != null) {
        // Encoders can hold consecutive frames for interpolation. Share their
        // immutable paint without keeping finished frames alive during export.
        decoded.updateAll((name, pixels) {
          final buffer = pixels.asUnmodifiableView();
          frameTiles[name] = WeakReference(buffer);
          return buffer;
        });
      }
      tiles.addAll(decoded);
    }
    // A long export can visit millions of distinct blobs. Remember the last
    // frame's names for sharing with the next one, including held backgrounds.
    frameTiles?.removeWhere((name, _) => !references.contains(name));
    // Duplicated photo layers can refer to the same immutable attachment.
    // Keep ownership shared after reopening, as it was before saving.
    final attachments = <String, Uint8List>{};
    Future<Uint8List> attachment(String name) async {
      final existing = attachments[name];
      if (existing != null) return existing;
      final data = await File('${_blobs.path}/$name').readAsBytes();
      _stored[data] = name;
      return attachments[name] = data;
    }

    final sources = <String, String>{};
    final layers = <SketchDiskLayer>[];
    for (final layer in index['layers'] as List) {
      Map<int, Uint32List> readMap(Map<String, dynamic> value) => {
        for (final e in value.entries) int.parse(e.key): tiles[e.value]!,
      };
      final photo = preview ? null : layer['photoFile'] as String?;
      final bytes = photo == null ? null : await attachment(photo);
      final masks = <String, Uint8List>{};
      final metadata = layer['metadata'] as Map<String, dynamic>;
      if (metadata.containsKey('vectorSource')) {
        throw const FormatException('Unexpected inline SVG');
      }
      if (layer['vectorFile'] case final String name when !preview) {
        final svg = File('${_blobs.path}/$name');
        if (await svg.length() > VectorSource.maxLength) {
          throw const FormatException('SVG attachment is too large.');
        }
        metadata['vectorSource'] = sources[name] ??= await svg.readAsString();
      }
      if (preview) {
        final source = metadata.remove('photo') as Map?;
        final poses = metadata.remove('photoPoses') as Map?;
        final pose = metadata['timelineBackground'] == true
            ? null
            : poses?[selected] as Map?;
        metadata.remove('photoMaskSets');
        metadata.remove('photoRetouches');
        if ((pose?['coverageOnly'] ?? source?['coverageOnly']) == true) {
          metadata['visible'] = false;
        }
      } else {
        for (final entry
            in (layer['photoMaskFiles'] as Map<String, dynamic>? ?? {})
                .entries) {
          final name = entry.value as String;
          masks[entry.key] = await attachment(name);
        }
      }
      final result = SketchDiskLayer(
        metadata,
        readMap(layer['tiles'] as Map<String, dynamic>),
        photoBytes: bytes,
        maskBytes: masks,
      );
      if (!preview) {
        for (final cel
            in ((layer['cels'] as Map<String, dynamic>?) ?? {}).entries) {
          final refs = cel.value as Map<String, dynamic>;
          if (dormant.isEmpty || !refs.values.any(dormant.containsKey)) {
            result.cels[cel.key] = readMap(refs);
          } else {
            result.cels[cel.key] = CelTiles(
              {
                for (final e in refs.entries)
                  if (dormant[e.value] case final tile?) int.parse(e.key): tile,
              },
              {
                for (final e in refs.entries)
                  if (tiles[e.value] case final tile?) int.parse(e.key): tile,
              },
            );
          }
        }
      }
      if ((preview ? null : layer['paintCoverage']) case final Map frames) {
        for (final frame in frames.entries) {
          final id = frame.key;
          if (id is! String || id.isNotEmpty && !result.cels.containsKey(id)) {
            throw const FormatException('Unknown paint coverage frame');
          }
          final raster = result.frameTiles(id);
          final coverage = <int, PaintCoverage>{};
          for (final entry in (frame.value as Map).entries) {
            final key = int.tryParse(entry.key.toString());
            if (key == null ||
                !raster.containsKey(key) ||
                coverage.containsKey(key)) {
              throw const FormatException('Invalid paint coverage tile');
            }
            coverage[key] = coats[entry.value]!;
          }
          result.paint[id] = coverage;
        }
      }
      layers.add(result);
    }
    doc.restoreFromDisk(
      SketchDiskImage(
        index['width'] as int,
        index['height'] as int,
        index['active'] as int,
        layers,
        timeline: artworkFrame == null ? timeline : null,
        vectorFrames: preview
            ? null
            : (index['vectorFrames'] as List?)?.cast<String>(),
        galleryRotationQuarterTurns:
            index['galleryRotationQuarterTurns'] as int? ?? 0,
        paperSurface: PaperSurface.parse(index['paperSurface']),
        backgroundColor: (index['backgroundColor'] ?? 0xffffffff) as int,
        backgroundOpacity: ((index['backgroundOpacity'] ?? 1) as num)
            .toDouble(),
      ),
    );
    for (final e in tiles.entries) {
      _stored[e.value] = e.key;
    }
    // Only an editable open establishes the generation that the next save
    // must keep as its backup. Gallery reads can contain a subset of its cels.
    if (openingForChanges) {
      _currentBlobs = references;
      _vectorFiles = {for (final e in sources.entries) e.value: e.key};
    }
    return index['revision'] as String;
  }

  Future<bool?> readTimelinePreference() async {
    final preference = File('${file.path}.timeline-visible');
    try {
      if (await preference.exists()) {
        return bool.tryParse((await preference.readAsString()).trim());
      }
    } on FileSystemException {
      // Use the document default if the optional preference is unavailable.
    }
    return null;
  }

  /// Read the pixels needed for a gallery still without inflating dormant cels
  /// or reading original image sources. The editable open validates all blobs.
  Future<void> readArtwork(Sketch doc) async {
    // A queued cover may start after a move to Trash. Creating a directory
    // just for its lock would block Undo and Restore with a false ID clash.
    try {
      await _exclusive(() async {
        if (!await file.exists() && !await _previous.exists()) return;
        try {
          await _load(doc, file, preview: true);
        } on Object {
          if (!await _previous.exists()) rethrow;
          await _load(doc, _previous, preview: true);
        }
      }, createParent: false);
    } on PathNotFoundException {
      // Only the vanished project is benign. Keep reporting missing blobs
      // and broken primary/backup data for any project still in place.
      if (await file.parent.exists()) rethrow;
    }
  }

  /// Keep the saved generation available throughout export. Ordinary animation
  /// cels are decoded one frame at a time, including cels held over source video.
  /// A gallery loop never opens editable history or the entire timeline.
  /// Read just one manifest and lock only while paging in a chosen cel.
  Future<void> gallerySamples({
    required bool Function() active,
    required Future<void> Function(Sketch, int) emit,
  }) async {
    if (!active() || await file.length() > 4 * 1024 * 1024) return;
    final before = await file.stat();
    final data = await _manifest(file);
    if (data == null || !active()) return;
    final timeline = data['timeline'] as Map?;
    if (timeline == null || timeline['videoEdit'] != null || data['vectorFrames'] != null) return;
    final layers = data['layers'] as List;
    if (layers.any((l)=>l['photoFile'] != null || l['vectorFile'] != null)) return;
    final frames = timeline['frames'] as List;
    if (frames.length < 2) return;
    final selected = timeline['selected'] ?? 0;
    final fps = max(1, timeline['fps'] as int);
    final ends = <(int,int)>[];
    int total = 0;
    // Blank animation cels must not displace a short drawing. A static
    // background is included in each render, not counted as moving artwork.
    final ink = <String>{};
    var background = 0;
    for (final layer in layers) {
      final meta = layer['metadata'];
      if (meta['visible'] == false || meta['opacity'] == 0) continue;
      if (meta['timelineBackground'] == true) {
        background += (layer['tiles'] as Map).length;
        continue;
      }
      if ((layer['tiles'] as Map).isNotEmpty) ink.add(frames[selected]['id']);
      (layer['cels'] as Map?)?.forEach((id,tiles) {
        if ((tiles as Map).isNotEmpty) ink.add(id);
      });
    }
    // Trim unpainted ends, keeping deliberate internal pauses.
    final first = frames.indexWhere((frame) => ink.contains(frame['id']));
    if (first < 0) return;
    final last = frames.lastIndexWhere((frame) => ink.contains(frame['id']));
    for (var i=first;i<=last;i++) {
      final frame = frames[i];
      final duration = frame['durationUs'] as int? ??
          (frame['exposure'] as int) * 1000000 ~/ fps;
      total += max(1,duration);
      ends.add((i,total));
    }
    if (ends.isEmpty || background > 128) return;
    final plan = <int,int>{};
    int at = 0;
    if (ends.length <= 12) {
      for (final (index,end) in ends) {
        plan[index] = end - at;
        at = end;
      }
    } else {
      for (int i=0;i<12;i++) {
        final time = i*(total-1) ~/ 11;
        while (ends[at].$2 <= time) { at++; }
        final index = ends[at].$1;
        plan[index] = (plan[index] ?? 0) + total ~/ 12;
      }
    }
    for (final entry in plan.entries) {
      if (!active()) return;
      int tiles = 0;
      for (final layer in layers) {
        final map = entry.key == selected || layer['metadata']['timelineBackground'] == true
            ? layer['tiles'] : layer['cels']?[frames[entry.key]['id']];
        tiles += (map as Map?)?.length ?? 0;
      }
      if (tiles > 128) return;
      final frame = await _exclusive<Sketch?>(() async {
        if (!active()) return null;
        final current = await file.stat();
        if (current.modified != before.modified || current.size != before.size) return null;
        final doc = Sketch();
        await _load(doc,file,manifest:data,preview:true,artworkFrame:entry.key);
        return doc;
      },createParent:false);
      if (frame == null || !active()) return;
      await emit(frame,entry.value);
    }
  }

  Future<T> withAnimationFrames<T>(
    Future<T> Function(Sketch, Future<Sketch> Function(int)? readFrame) encode,
  ) => _exclusive(() async {
    Future<R> read<R>(Future<R> operation) async {
      try {
        return await operation;
      } catch (error, stack) {
        throw _SavedReadFailure(error, stack);
      }
    }

    Future<T> from(File source) async {
      final manifest = await read(_manifest(source));
      final timeline = manifest?['timeline'];
      final paged = timeline is Map;
      final initial = Sketch();
      final frameTiles = paged ? <String, WeakReference<Uint32List>>{} : null;
      await read(
        _load(
          initial,
          source,
          manifest: manifest,
          preview: true,
          frameTiles: frameTiles,
        ),
      );
      Future<Sketch> readFrame(int index) async {
        // A media playhead can rest in an uncovered gap while its selected
        // painting still has ink. Return that cel independent of the playhead.
        if (index == initial.selectedFrame && initial.videoEdit == null)
          return initial;
        final frame = Sketch();
        await read(
          _load(
            frame,
            source,
            manifest: manifest,
            preview: true,
            artworkFrame: index,
            frameTiles: frameTiles,
          ),
        );
        return frame;
      }

      return encode(initial, paged ? readFrame : null);
    }

    try {
      try {
        return await from(file);
      } on _SavedReadFailure {
        if (!await _previous.exists()) rethrow;
        return await from(_previous);
      }
    } on _SavedReadFailure catch (failure) {
      Error.throwWithStackTrace(failure.error, failure.stack);
    }
  });

  // Verify every cel without touching recovery generations.
  Future<Set<String>> readPublishedPage(Sketch doc) async {
    await _load(doc, file, openingForChanges: true);
    return Set.unmodifiable(_currentBlobs);
  }

  Future<bool> open(Sketch doc) => _exclusive(() async {
    _recoveredBackup = false;
    String? revision;
    try {
      revision = await _load(doc, file, openingForChanges: true);
    } catch (failure) {
      // A failure reading a tile, a permission error or a newer format must
      // never cause an older manifest to overwrite a potentially valid one.
      final missing = failure is PathNotFoundException && failure.path == file.path;
      if (!missing && failure is! FormatException) rethrow;
      if (!await _previous.exists()) {
        if (missing) return false;
        rethrow;
      }
      revision = await _load(doc, _previous, openingForChanges: true);
      _recoveredBackup = true;
      await _previous.copy(_staging.path);
      await _staging.rename(file.path);
    }
    // The exclusive lock covers the entire open and any backup restoration.
    // Only legacy files need the size and timestamp identity after a copy.
    _base = revision ?? await _identity();
    _previousBlobs = recoveredBackup ? _currentBlobs : {};
    if (!recoveredBackup && await _previous.exists()) {
      try {
        _previousBlobs = manifestReferences(await _manifest(_previous));
      } on FormatException {
        // A valid primary generation is sufficient to repair the backup on the next write.
      } on UnsupportedError {
        // Do not block a valid primary on an unreadable backup version.
      }
    }
    return true;
  });

  // A replay archive owns its immutable manifests and keeps every referenced blob.
  Future<void> resumeArchive() => _exclusive(() async {
    _base = await _identity();
  });
  Future<void> readVersion(
    Sketch doc,
    File manifest, {
    Map<String, WeakReference<Uint32List>>? frameTiles,
  }) => _exclusive(() => _load(doc, manifest, frameTiles: frameTiles));
  bool _prunedArchive = false;

  Future<void> saveCaptured(
    SketchDiskImage image,
    Future<bool> Function(int added) publish,
  ) => _exclusive(() async {
    final added = await _commit(image, countBytes: true);
    if (await publish(added)) {
      // Undo can return an old buffer whose blob was removed by thinning.
      // From here on only reuse names still known to be live.
      _prunedArchive = true;
      _previousBlobs.clear();
    }
  });

  Future<void> save(Sketch doc) {
    final image = doc.snapshotForDisk();
    return _exclusive(() => _commit(image));
  }

  // A published tile version is immutable. Reuse its compressed file in
  // subsequent autosaves, including when its cel has been evicted.
  // Keep the filename only, so undo history does not pin compressed copies.
  // An empty name records a tile with no remaining mixed pixels.
  final _paintFiles = Expando<String>('paint coverage');
  Future<Map<String, Map<String, String>>> _packLayer(
    SketchDiskLayer layer,
    String Function(Uint8List, String) fileForBytes,
    String? Function(Object) reuse,
  ) async {
    final frames = <String, Map<String, String>>{};
    final pending =
        <({Object key, String frame, int index, _CoverageTile data})>[];
    void add(String frame, int index, String name) {
      if (name.isNotEmpty) (frames[frame] ??= {})[index.toString()] = name;
    }

    Future<void> flush() async {
      final values = await compute(_packCoverage, [
        for (final e in pending) e.data,
      ]);
      for (int i = 0; i < pending.length; i++) {
        final e = pending[i];
        final name = values[i].isEmpty ? '' : fileForBytes(values[i], 'coat');
        _paintFiles[e.key] = name;
        add(e.frame, e.index, name);
      }
      pending.clear();
    }

    for (final frame in layer.paint.entries) {
      final tiles = layer.frameTiles(frame.key);
      for (final entry in frame.value.entries) {
        final key = CelTiles.identityOf(tiles, entry.key)!;
        if (entry.value.packed case final bytes?) {
          add(frame.key, entry.key, fileForBytes(bytes, 'coat'));
          continue;
        }
        final cached = reuse(key);
        if (cached != null) {
          add(frame.key, entry.key, cached);
          continue;
        }
        pending.add((
          key: key,
          frame: frame.key,
          index: entry.key,
          data: (mask: entry.value, pixels: tiles[entry.key]!),
        ));
        if (pending.length == _batchSize) await flush();
      }
    }
    if (pending.isNotEmpty) await flush();
    return frames;
  }

  Future<int> _commit(SketchDiskImage image, {bool countBytes = false}) async {
    var archiveBytes = 0;
    if (await _identity() != _base)
      throw StateError('This sketch was changed by another editor.');
    await _blobs.create(recursive: true);
    final random = Random.secure();
    final revision = List.generate(
      12,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final fresh = <Uint32List, String>{};
    final verbatim = <Uint8List, String>{};
    var serial = 0;
    final layers = <Map<String, dynamic>>[];
    final vectorFiles = <String, String>{};
    final references = <String>{};
    bool known(String? name) =>
        name != null &&
        ((retainVersions && !_prunedArchive) ||
            _currentBlobs.contains(name) ||
            _previousBlobs.contains(name));
    String fileForBytes(Uint8List bytes, String extension) {
      final old = _stored[bytes];
      final name = known(old)
          ? old!
          : verbatim.putIfAbsent(
              bytes,
              () => '$revision-${serial++}.$extension',
            );
      references.add(name);
      return name;
    }

    Map<String, String> tileMap(Map<int, Uint32List> tiles) {
      final names = <String, String>{};
      for (final key in tiles.keys) {
        final encoded = tiles is CelTiles ? tiles.encoded[key] : null;
        if (encoded != null) {
          names[key.toString()] = fileForBytes(encoded.bytes, 'z');
          continue;
        }
        final pixels = tiles[key]!;
        final old = _stored[pixels];
        final name = known(old)
            ? old!
            : fresh.putIfAbsent(pixels, () => '$revision-${serial++}.z');
        names[key.toString()] = name;
        references.add(name);
      }
      return names;
    }

    String? reusePaint(Object key) {
      final name = _paintFiles[key];
      if (name == null || name.isEmpty) return name;
      if (!known(name) && !references.contains(name)) return null;
      references.add(name);
      return name;
    }

    for (final layer in image.layers) {
      final svg = layer.metadata['vectorSource'] as String?;
      if (svg != null) {
        final old = _vectorFiles[svg];
        references.add(vectorFiles.putIfAbsent(svg, () =>
            known(old) ? old! : fileForBytes(utf8.encode(svg), 'svg')));
      }
      final bytes = layer.photoBytes;
      final photo = bytes == null ? null : fileForBytes(bytes, 'photo');
      final paint = layer.paint.isEmpty || countBytes
          ? null
          : await _packLayer(layer, fileForBytes, reusePaint);
      layers.add({
        if (paint != null && paint.isNotEmpty) 'paintCoverage': paint,
        'metadata': svg == null
            ? layer.metadata
            : (Map.of(layer.metadata)..remove('vectorSource')),
        if (svg != null) 'vectorFile': vectorFiles[svg],
        'tiles': tileMap(layer.tiles),
        if (photo != null) 'photoFile': photo,
        if (layer.maskBytes.isNotEmpty)
          'photoMaskFiles': {
            for (final entry in layer.maskBytes.entries)
              entry.key: fileForBytes(entry.value, 'photo'),
          },
        if (layer.cels.isNotEmpty)
          'cels': {for (final e in layer.cels.entries) e.key: tileMap(e.value)},
      });
    }
    final addedTiles = <String>{};
    try {
      for (final blob in verbatim.entries) {
        await File('${_blobs.path}/${blob.value}')
            .writeAsBytes(blob.key, flush: true);
      }
      final pending = fresh.entries.toList();
      final aliases = <String, String>{};
      for (int i = 0; i < pending.length; i += _batchSize) {
        final batch = [
          for (final e in pending.skip(i).take(_batchSize))
            (path: '${_blobs.path}/${e.value}', pixels: e.key),
        ];
        if (!countBytes) {
          await compute(_writeTiles, batch);
          continue;
        }
        final saved = await compute(_writeProgressTiles, batch);
        for (var j = 0; j < saved.length; j++) {
          final tile = saved[j], entry = pending[i + j];
          aliases[entry.value] = tile.name;
          fresh[entry.key] = tile.name;
          references.remove(entry.value);
          references.add(tile.name);
          if (tile.added > 0) addedTiles.add(tile.name);
          archiveBytes += tile.added;
        }
      }
      if (aliases.isNotEmpty) {
        void remap(Map<String, String> tiles) =>
            tiles.updateAll((_, name) => aliases[name] ?? name);
        for (final layer in layers) {
          remap(layer['tiles']);
          if (layer['cels'] case final Map cels) {
            for (final tiles in cels.values) remap(tiles);
          }
        }
      }
      final json = jsonEncode({
        'format': 'tipstroke.tiles',
        'version': vectorFiles.isEmpty ? 1 : 2,
        'revision': revision,
        'width': image.width,
        'height': image.height,
        'active': image.active,
        'layers': layers,
        'timeline': image.timeline,
        if (image.vectorFrames != null) 'vectorFrames': image.vectorFrames,
        'galleryRotationQuarterTurns': image.galleryRotationQuarterTurns,
        'paperSurface': image.paperSurface.name,
        'backgroundColor': image.backgroundColor,
        'backgroundOpacity': image.backgroundOpacity,
      });
      if (countBytes) {
        final data = utf8.encode(json);
        final packed = data.length > 16384
            ? await compute(packProgressManifest, data)
            : packProgressManifest(data);
        await _staging.writeAsBytes(packed, flush: true);
        archiveBytes += packed.length;
        for (final bytes in verbatim.keys) archiveBytes += bytes.length;
      } else {
        await _staging.writeAsString(json, flush: true);
      }
      if (!retainVersions && await file.exists()) {
        final backup = await file.copy('${_previous.path}.tmp');
        await backup.rename(_previous.path);
      }
      await _staging.rename(file.path);
    } catch (_) {
      _needsSweep = true;
      if (retainVersions) {
        for (final name in [
          ...(countBytes ? addedTiles : fresh.values),
          ...verbatim.values,
        ]) {
          final orphan = File('${_blobs.path}/$name');
          if (await orphan.exists()) await orphan.delete();
        }
        if (await _staging.exists()) await _staging.delete();
      }
      rethrow;
    }
    final expired = _previousBlobs;
    _previousBlobs = _currentBlobs;
    _currentBlobs = references;
    _vectorFiles = vectorFiles;
    _base = revision;
    fresh.forEach((pixels, name) => _stored[pixels] = name);
    verbatim.forEach((bytes, name) => _stored[bytes] = name);
    if (retainVersions) return archiveBytes;
    if (_saved.hasListener) _saved.add(file.path);
    // Garbage collection follows the atomic commit and retains the previous generation.
    // A crash before or during cleanup cannot delete a referenced tile.
    try {
      final candidates = _needsSweep
          ? await _blobs
                .list()
                .where((entry) => entry is File)
                .map((entry) => entry.uri.pathSegments.last)
                .toList()
          : expired;
      for (final name in candidates) {
        if (_validName.hasMatch(name) &&
            !references.contains(name) &&
            !_previousBlobs.contains(name)) {
          final orphan = File('${_blobs.path}/$name');
          if (await orphan.exists()) await orphan.delete();
        }
      }
      _needsSweep = false;
    } on FileSystemException {
      _needsSweep = true;
    }
    return archiveBytes;
  }
}
