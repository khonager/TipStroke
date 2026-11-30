import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'sketch.dart';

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

Future<Map<String, Uint32List>> _readTiles(Map<String, String> paths) async {
  final result = <String, Uint32List>{};
  for (final entry in paths.entries) {
    final decoded = zlib.decode(await File(entry.value).readAsBytes());
    if (decoded.length != Sketch.tilePixels * 4)
      throw const FormatException('Invalid tile payload');
    final bytes = decoded is Uint8List ? decoded : Uint8List.fromList(decoded);
    result[entry.key] = Uint32List.sublistView(bytes);
  }
  return result;
}

Uint8List _readLegacy(Uint8List packed) =>
    Uint8List.fromList(zlib.decode(packed));

class SketchStore {
  SketchStore(this.file);
  final File file;
  Directory get _blobs => Directory('${file.path}.tiles');
  File get _previous => File('${file.path}.previous');
  File get _staging => File('${file.path}.tmp');
  static final _validName = RegExp(r'^[0-9a-f]{24}-[0-9]+\.z$');
  static final _locks = <String, Future<void>>{};
  static const _batchSize = 32;
  final _stored = Expando<String>('committed tile file');
  Set<String> _currentBlobs = {}, _previousBlobs = {};
  String? _base;
  bool _needsSweep = true;

  // Filesystem locks serialize processes. Dart futures also serialize instances in this isolate.
  Future<T> _exclusive<T>(Future<T> Function() operation) {
    final key = file.absolute.path;
    final result = (_locks[key] ?? Future.value()).then((_) async {
      await file.parent.create(recursive: true);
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
    if (tag == 0x78) return null; // zlib header used by lab format 1 and 2
    if (tag != 0x7b) throw const FormatException('Unknown sketch format');
    final map = jsonDecode(await source.readAsString()) as Map<String, dynamic>;
    if (map['format'] != 'tipstroke.tiles' ||
        map['version'] != 1 ||
        map['revision'] is! String)
      throw const FormatException('Invalid sketch manifest');
    return map;
  }

  Future<String?> _identity() async {
    if (!await file.exists()) return null;
    final index = await _manifest(file);
    if (index != null) return index['revision'] as String;
    final stat = await file.stat();
    return 'legacy-${stat.size}-${stat.modified.microsecondsSinceEpoch}';
  }

  Set<String> _references(Map<String, dynamic>? index) {
    if (index == null) return {};
    final names = <String>{};
    for (final layer in index['layers'] as List) {
      for (final value in (layer['tiles'] as Map).values) {
        if (value is! String || !_validName.hasMatch(value))
          throw const FormatException('Invalid tile filename');
        names.add(value);
      }
    }
    return names;
  }

  Future<void> _load(Sketch doc, File source) async {
    final index = await _manifest(source);
    if (index == null) {
      doc.load(await compute(_readLegacy, await source.readAsBytes()));
      _currentBlobs = {};
      return;
    }
    final references = _references(index);
    final tiles = <String, Uint32List>{};
    final names = references.toList();
    for (int i = 0; i < names.length; i += _batchSize) {
      final paths = {
        for (final name in names.skip(i).take(_batchSize))
          name: '${_blobs.path}/$name',
      };
      tiles.addAll(await compute(_readTiles, paths));
    }
    final layers = <SketchDiskLayer>[];
    for (final layer in index['layers'] as List) {
      layers.add(
        SketchDiskLayer(layer['metadata'] as Map<String, dynamic>, {
          for (final e in (layer['tiles'] as Map<String, dynamic>).entries)
            int.parse(e.key): tiles[e.value]!,
        }),
      );
    }
    doc.restoreFromDisk(
      SketchDiskImage(
        index['width'] as int,
        index['height'] as int,
        index['active'] as int,
        layers,
      ),
    );
    for (final e in tiles.entries) {
      _stored[e.value] = e.key;
    }
    _currentBlobs = references;
  }

  Future<bool> open(Sketch doc) => _exclusive(() async {
    if (!await file.exists() && !await _previous.exists()) return false;
    try {
      await _load(doc, file);
    } on Object {
      if (!await _previous.exists()) rethrow;
      await _load(doc, _previous);
      await _previous.copy(_staging.path);
      await _staging.rename(file.path);
    }
    _base = await _identity();
    _previousBlobs = {};
    if (await _previous.exists()) {
      try {
        _previousBlobs = _references(await _manifest(_previous));
      } on FormatException {
        // A valid primary generation is sufficient to repair the backup on the next write.
      }
    }
    return true;
  });

  Future<void> save(Sketch doc) {
    final image = doc.snapshotForDisk();
    return _exclusive(() => _commit(image));
  }

  Future<void> _commit(SketchDiskImage image) async {
    if (await _identity() != _base)
      throw StateError('This sketch was changed by another editor.');
    await _blobs.create(recursive: true);
    final random = Random.secure();
    final revision = List.generate(
      12,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final fresh = <Uint32List, String>{};
    final layers = <Map<String, dynamic>>[];
    final references = <String>{};
    for (final layer in image.layers) {
      final names = <String, String>{};
      for (final e in layer.tiles.entries) {
        final old = _stored[e.value];
        final name =
            old != null &&
                (_currentBlobs.contains(old) || _previousBlobs.contains(old))
            ? old
            : fresh.putIfAbsent(e.value, () => '$revision-${fresh.length}.z');
        names[e.key.toString()] = name;
        references.add(name);
      }
      layers.add({'metadata': layer.metadata, 'tiles': names});
    }
    try {
      final pending = fresh.entries.toList();
      for (int i = 0; i < pending.length; i += _batchSize) {
        final batch = [
          for (final e in pending.skip(i).take(_batchSize))
            (path: '${_blobs.path}/${e.value}', pixels: e.key),
        ];
        await compute(_writeTiles, batch);
      }
      await _staging.writeAsString(
        jsonEncode({
          'format': 'tipstroke.tiles',
          'version': 1,
          'revision': revision,
          'width': image.width,
          'height': image.height,
          'active': image.active,
          'layers': layers,
        }),
        flush: true,
      );
      if (await file.exists()) {
        final backup = await file.copy('${_previous.path}.tmp');
        await backup.rename(_previous.path);
      }
      await _staging.rename(file.path);
    } catch (_) {
      _needsSweep = true;
      rethrow;
    }
    final expired = _previousBlobs;
    _previousBlobs = _currentBlobs;
    _currentBlobs = references;
    _base = revision;
    fresh.forEach((pixels, name) => _stored[pixels] = name);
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
  }
}
