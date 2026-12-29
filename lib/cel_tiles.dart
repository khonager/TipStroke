import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;

import 'paint_coverage.dart';

List<Uint32List> _expandTiles(List<Uint8List> sources) => [
  for (final bytes in sources) _expandTile(bytes),
];

Uint32List _expandTile(Uint8List bytes) {
  final raw = zlib.decode(bytes);
  return Uint32List.sublistView(
    raw is Uint8List ? raw : Uint8List.fromList(raw),
  ).asUnmodifiableView();
}

Map<int, EncodedCelTile> _packTiles(Map<int, Uint32List> tiles) => {
  for (final entry in tiles.entries)
    entry.key: EncodedCelTile(Uint8List.fromList(
      zlib.encode(Uint8List.sublistView(entry.value)),
    )),
};

/// Limits expanded paint retained while building a sequence of editable cels.
class AnimationCelBudget {
  int _remainingBytes = 16 * 1024 * 1024;

  Future<Map<int, Uint32List>> retain(Map<int, Uint32List> tiles) async {
    if (tiles.isEmpty) return tiles;
    final bytes = tiles.length * tiles.values.first.lengthInBytes;
    if (bytes > _remainingBytes) return CelTiles._packFrame(tiles);
    _remainingBytes -= bytes;
    return tiles;
  }
}

/// A validated tile from a saved generation. The compressed bytes keep undo
/// and snapshots usable even after another writer replaces that generation.
class EncodedCelTile {
  EncodedCelTile(this.bytes);
  final Uint8List bytes;
  static final _decoded = Expando<WeakReference<Uint32List>>(
    'decoded cel paint',
  );

  Uint32List? get cached => _decoded[this]?.target;
  void remember(Uint32List pixels) {
    PaintCoverage.lookup(this)?.attach(pixels);
    _decoded[this] = WeakReference(pixels);
  }

  Uint32List decode() {
    final existing = _decoded[this]?.target;
    if (existing != null) return existing;
    final view = _expandTile(bytes);
    remember(view);
    return view;
  }
}

/// Ordinary map operations stay editable. Snapshots and eviction only touch
/// references. Edited pixels have no encoded equivalent and remain resident.
class CelTiles extends MapBase<int, Uint32List> {
  CelTiles(this.encoded, [Map<int, Uint32List>? edits]) : _edits = edits ?? {};
  final Map<int, EncodedCelTile> encoded;
  final Map<int, Uint32List> _edits;
  final _resident = <int, Uint32List>{};

  CelTiles snapshot({bool copyEditedPixels = false}) => CelTiles(
    Map.of(encoded),
    copyEditedPixels
        ? {for (final e in _edits.entries) e.key: Uint32List.fromList(e.value)}
        : Map.of(_edits),
  );

  static Future<CelTiles> _packFrame(Map<int, Uint32List> tiles) async {
    final encoded = <int, EncodedCelTile>{};
    var batch = <int, Uint32List>{};
    for (final entry in tiles.entries) {
      batch[entry.key] = entry.value;
      if (batch.length == 32) {
        encoded.addAll(await compute(_packTiles, batch));
        batch = {};
      }
    }
    if (batch.isNotEmpty) encoded.addAll(await compute(_packTiles, batch));
    for (final e in tiles.entries) {
      PaintCoverage.lookup(e.value)?.attach(encoded[e.key]!);
    }
    return CelTiles(encoded);
  }

  static Map<int, Uint32List> snapshotOf(Map<int, Uint32List> tiles) =>
      tiles is CelTiles ? tiles.snapshot() : Map.of(tiles);

  static Object? identityOf(Map<int, Uint32List> tiles, int key) =>
      tiles is CelTiles ? tiles.encoded[key] ?? tiles._edits[key] : tiles[key];

  Iterable<TypedData> get retainedData sync* {
    for (final tile in encoded.values) {
      yield tile.bytes;
    }
    yield* residentBuffers;
  }

  Iterable<Uint32List> get residentBuffers sync* {
    yield* _edits.values;
    yield* _resident.values;
  }

  // Previewing a neighboring cel must not pin its decoded tiles in the
  // document. EncodedCelTile can still reuse a recently decoded buffer.
  Uint32List? previewTile(int key) =>
      _edits[key] ?? _resident[key] ?? encoded[key]?.decode();

  bool get needsPreparation => _resident.length < encoded.length;
  void evict() => _resident.clear();

  /// A scrub can leave a frame between decoding two layers. Hold the staged
  /// paint locally until the whole frame is ready and still requested.
  static Future<void> prepareFrame(
    List<CelTiles> layers,
    bool Function() stillNeeded,
  ) async {
    final staged = <(CelTiles, CelTiles)>[];
    for (final layer in layers) {
      if (!stillNeeded()) return;
      final draft = CelTiles(Map.of(layer.encoded));
      await draft.prepare(stillNeeded: stillNeeded);
      staged.add((layer, draft));
    }
    if (!stillNeeded()) return;
    for (final (layer, draft) in staged) {
      for (final tile in draft._resident.entries) {
        if (identical(layer.encoded[tile.key], draft.encoded[tile.key])) {
          layer._resident[tile.key] = tile.value;
        }
      }
    }
  }

  Future<void> prepare({bool Function()? stillNeeded}) async {
    final missing = <EncodedCelTile, List<int>>{};
    for (final e in encoded.entries) {
      if (_resident.containsKey(e.key)) continue;
      if (e.value.cached case final pixels?) {
        _resident[e.key] = pixels;
      } else {
        (missing[e.value] ??= []).add(e.key);
      }
    }
    final sources = missing.keys.toList();
    for (var i = 0; i < sources.length; i += 32) {
      if (stillNeeded?.call() == false) return;
      final batch = sources.skip(i).take(32).toList();
      final pixels = await compute(_expandTiles, [
        for (final source in batch) source.bytes,
      ]);
      if (stillNeeded?.call() == false) return;
      for (var j = 0; j < batch.length; j++) {
        final source = batch[j], buffer = source.cached ?? pixels[j];
        source.remember(buffer);
        for (final key in missing[source]!) {
          if (identical(encoded[key], source)) _resident[key] = buffer;
        }
      }
    }
  }

  @override
  Iterable<int> get keys sync* {
    yield* encoded.keys;
    yield* _edits.keys;
  }

  @override
  int get length => encoded.length + _edits.length;
  @override
  bool containsKey(Object? key) =>
      _edits.containsKey(key) || encoded.containsKey(key);
  @override
  Uint32List? operator [](Object? key) {
    if (key is! int) return null;
    final source = encoded[key];
    return source == null ? _edits[key] : _resident[key] ??= source.decode();
  }

  @override
  void operator []=(int key, Uint32List value) {
    encoded.remove(key);
    _resident.remove(key);
    _edits[key] = value;
  }

  @override
  Uint32List? remove(Object? key) {
    final value = this[key];
    _edits.remove(key);
    encoded.remove(key);
    _resident.remove(key);
    return value;
  }

  @override
  void clear() {
    _edits.clear();
    encoded.clear();
    _resident.clear();
  }
}
