part of 'sketch.dart';

/// The synchronous path never allocates an unbounded merge. The Layers
/// panel can prepare a compact, cancelable transaction on this signal.
class MergeNeedsStorage extends FormatException {
  const MergeNeedsStorage() : super('Merge needs compact undo storage.');
}

typedef _MergePlan = ({
  List<_Layer> sources,
  List<_Layer> original,
  List<_Layer> remaining,
  _Layer flattened,
  bool local,
  Set<String> removed,
  Map<String, Set<int>> keysByFrame,
  int weight,
});

typedef _MergePlane = ({
  Map<int, Uint32List> live,
  Map<int, EncodedCelTile> packed,
});

/// The inactive side holds compressed data. Keep the map objects themselves:
/// earlier canvas resizes and later edits can hold their precise identities.
/// No temporary file is required by a future synchronous Undo or branch swap.
class _MergeStorage {
  final before = <_MergePlane>[];
  final after = <_MergePlane>[];
  int bytes = 0;

  void switchTo(bool original) {
    for (final plane in original ? after : before) {
      plane.live.clear();
    }
    for (final plane in original ? before : after) {
      final live = plane.live;
      if (live is CelTiles) {
        live.encoded.addAll(plane.packed);
      } else {
        for (final tile in plane.packed.entries) {
          live[tile.key] = tile.value.decode();
        }
      }
    }
  }
}

extension MergeStorage on Sketch {
  /// Only commit after every source, output and undo reference fits.
  /// The stage yields between tiles, never in the history swap itself.
  Future<bool> mergeWithStorage({
    int? index,
    required bool Function() canceled,
    void Function(int completed, int total)? progress,
  }) async {
    if (index == null ? !canMergeSelectedLayers : !canMergeLayerDown(index)) {
      return false;
    }
    final selected = _selectedLayers;
    final sources = index == null
        ? selected
        : [_layers[index - 1], _layers[index]];
    final active = _layers[_active], revision = artworkRevision;
    final geometry = generation, frame = _selectedFrame;
    final selectionBefore = region;
    bool interrupted() =>
        canceled() ||
        revision != artworkRevision ||
        generation != geometry ||
        frame != _selectedFrame ||
        !identical(_layers[_active], active) ||
        !identical(region, selectionBefore) ||
        !listEquals(selected, _selectedLayers) ||
        _before != null ||
        _live != null ||
        hasFloatingMove ||
        _previewOwner != null;
    if (interrupted()) return false;
    final plan = _planMerge(sources, compact: true);
    final staged = _MergeStorage();
    const size = Sketch.tilePixels * 4;
    const tooBig = FormatException(
      'These layers and previous undo steps still need more memory after '
      'lossless compression. Nothing was merged. Save a copy, reopen it '
      'to start a fresh undo history, then try again.',
    );
    final budget = (undoBudgetTiles - historyWeight) * size;
    void charge(int bytes) {
      staged.bytes += bytes;
      if (staged.bytes > budget) throw tooBig;
    }

    // Inactive photo originals and retouch patches stay editable and must
    // still count against this transaction. Poses often share the same bytes.
    final buffers = Set<Uint8List>.identity();
    final originals = Set<Map<int, Uint32List>>.identity();
    for (final layer in sources) {
      originals.addAll(layer.paintStores.where((m) => m.isNotEmpty));
      for (final photo in [
        if (layer.photo != null) layer.photo!,
        ...layer.photoPoses.values,
      ]) {
        buffers.add(photo.original);
        buffers.addAll(photo.retouch.values);
      }
    }
    for (final image in buffers) {
      charge(image.lengthInBytes);
    }
    final total =
        originals.fold<int>(0, (n, m) => n + m.length) +
        plan.keysByFrame.values.fold<int>(0, (n, m) => n + m.length);
    var done = 0;
    final timer = Stopwatch()..start();
    Future<void> pause() async {
      progress?.call(done, total);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      timer.reset();
    }

    // A small compression workspace is enough for a 64 KiB paint tile.
    // Use the existing dormant-cel format directly. Expanding every new
    // tile here would double the transient pixel traffic on a low-RAM device.
    final encoder = ZLibEncoder(level: 1, windowBits: 12, memLevel: 5);
    EncodedCelTile pack(Uint32List pixels) {
      final raw = Uint8List.sublistView(pixels);
      final compressed = encoder.convert(raw);
      charge(compressed.length + 128);
      return EncodedCelTile(
        compressed is Uint8List ? compressed : Uint8List.fromList(compressed),
      );
    }

    final seen = Map<Object, EncodedCelTile>.identity();
    for (final live in originals) {
      final packed = <int, EncodedCelTile>{};
      for (final key in live.keys) {
        charge(128);
        final value = CelTiles.identityOf(live, key)!;
        packed[key] = seen.putIfAbsent(value, () {
          if (value is EncodedCelTile) {
            charge(value.bytes.lengthInBytes + 128);
            final coverage = PaintCoverage.lookup(value);
            if (coverage != null) {
              charge(coverage.packed?.lengthInBytes ?? PaintCoverage.byteLimit);
            }
            return value;
          }
          final pixels = value as Uint32List;
          final tile = pack(pixels);
          final coverage = PaintCoverage.lookup(pixels);
          if (coverage != null) {
            final bytes = coverage.packed ?? coverage.encode(pixels);
            if (bytes.isNotEmpty) {
              charge(bytes.lengthInBytes + 128);
              PaintCoverage.read(bytes).attach(tile);
            }
          }
          return tile;
        });
        done++;
        if (timer.elapsedMicroseconds >= 4000 || done % 16 == 0) {
          await pause();
          if (interrupted()) return false;
        }
      }
      staged.before.add((live: live, packed: packed));
    }
    seen.clear();
    final dest = plan.flattened;
    final workspace = Uint32List(Sketch.tilePixels);
    for (final entry in plan.keysByFrame.entries) {
      final packed = <int, EncodedCelTile>{};
      for (final key in entry.value) {
        final pixels = _mergedTile(plan, entry.key, key, workspace);
        if (pixels != null) {
          charge(128);
          packed[key] = pack(pixels);
        }
        done++;
        if (timer.elapsedMicroseconds >= 4000 || done % 16 == 0) {
          await pause();
          if (interrupted()) return false;
        }
      }
      if (packed.isEmpty) continue;
      final output = CelTiles({});
      if (dest.backgroundTiles != null) {
        dest.backgroundTiles = output;
      } else {
        dest.cels[entry.key] = output;
      }
      staged.after.add((live: output, packed: packed));
    }
    progress?.call(done, total);
    if (interrupted()) return false;
    final weight = math.max(1, (staged.bytes + size - 1) ~/ size);
    if (weight + historyWeight > undoBudgetTiles || historyLength >= 256) {
      throw tooBig;
    }
    return _installMerge(plan, weight, compact: staged);
  }
}
