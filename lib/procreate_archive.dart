import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

import 'brush_exchange.dart';

// Only read the three sibling files. Never extract paths or instantiate classes.
class BrushRecord {
  BrushRecord({
    required this.settings,
    required this.shape,
    required this.grain,
    required this.suppliedShape,
    required this.suppliedGrain,
    required this.collection,
    this.secondary,
  });
  final Map settings;
  final Uint8List? shape, grain;
  final bool suppliedShape, suppliedGrain;
  final String? collection;
  final BrushRecord? secondary;
  bool get dual => secondary != null;
  Iterable<BrushRecord> get parts sync* {
    yield this;
    if (secondary != null) yield secondary!;
  }
}

Never _invalid(String reason) => throw FormatException('Procreate: $reason');

class _LimitedSink implements Sink<List<int>> {
  _LimitedSink(int length) : bytes = Uint8List(length);
  final Uint8List bytes;
  int written = 0;
  @override
  void add(List<int> block) {
    if (written + block.length > bytes.length)
      _invalid('Inflated size mismatch.');
    bytes.setAll(written, block);
    written += block.length;
  }

  @override
  void close() {
    if (written != bytes.length) _invalid('Truncated ZIP entry.');
  }
}

bool isBlankGrain(String name) => RegExp(
  r'^(brush-preset-)?blank(\.png)?$',
  caseSensitive: false,
).hasMatch(name);

// A separate, user-selected image library may be larger than a tip pack.
// Inflate only exact matches and retain the existing per-entry and total limits.
const maxSourceLibraryBytes = 256 * 1024 * 1024;

// Validate the index on installation. Decode and check CRC only for requested
// images, with the usual per-import inflation and pixel limits.
void validateSourceIndex(File zip) {
  final file = zip.openSync();
  try {
    final slots = <String>{};
    _Collection().records(
      Uint8List(0),
      wanted: {},
      file: file,
      indexOnly: slots,
    );
    if (slots.isEmpty) _invalid('No source images in this ZIP.');
  } on RangeError {
    _invalid('Truncated source directory.');
  } finally {
    file.closeSync();
  }
}

List<BrushRecord> readProcreateArchive(
  Uint8List bytes, {
  Uint8List? sourceLibrary,
  File? sourceFile,
}) {
  try {
    final records = _Collection().records(bytes);
    if (sourceLibrary == null && sourceFile == null) return records;
    final library = _Collection();
    final wanted = <String, Set<String>>{};
    for (final r in records.expand((r) => r.parts)) {
      for (final role in ['Shape', 'Grain']) {
        if ((role == 'Shape' ? r.shape : r.grain) != null) continue;
        final ref = r.settings['bundled${role}Path'];
        if (ref is! String) continue;
        final name = ref.split('/').last.toLowerCase();
        if (name.isEmpty ||
            name.length > 120 ||
            name == r'$null' ||
            role == 'Grain' && isBlankGrain(name))
          continue;
        final key = '${role.toLowerCase()}s/$name';
        (wanted[name] ??= {}).add(key);
        if (!name.endsWith('.png')) (wanted['$name.png'] ??= {}).add(key);
      }
    }
    final file = sourceFile?.openSync();
    try {
      library.records(
        sourceLibrary ?? Uint8List(0),
        wanted: wanted,
        file: file,
      );
    } finally {
      file?.closeSync();
    }
    final images = library._sources;
    if (images.isEmpty) _invalid('No matching PNG or JPEG sources found.');
    BrushRecord resolve(BrushRecord r) {
      Uint8List? source(String role) {
        final ref = r.settings['bundled${role}Path'];
        if (ref is! String) return null;
        return images['${role.toLowerCase()}s/${ref.split('/').last.toLowerCase()}'];
      }

      final shape = r.shape ?? source('Shape');
      final grain = r.grain ?? source('Grain');
      return BrushRecord(
        settings: r.settings,
        collection: r.collection,
        shape: shape,
        grain: grain,
        suppliedShape: r.suppliedShape || r.shape == null && shape != null,
        suppliedGrain: r.suppliedGrain || r.grain == null && grain != null,
        secondary: r.secondary == null ? null : resolve(r.secondary!),
      );
    }

    return records.map(resolve).toList();
  } on FormatException {
    rethrow;
  } catch (_) {
    _invalid('Corrupt ZIP or binary brush settings.');
  }
}

// Shared limits across the envelope and all nested brushes. A ZIP can wrap
// multiple .brush/.brushset files, but no arbitrary recursive archives.
class _Collection {
  // Only a top-level, role-specific source directory can fill missing
  // references. Resolve by complete basename, never by opening a path.
  final _sources = <String, Uint8List>{};

  Uint8List? _lookup(String role, Object? value) {
    if (value is! String) return null;
    final name = value.split('/').last.toLowerCase();
    if (name.isEmpty || name.length > 120 || name == r'$null') return null;
    final file = name.endsWith('.png') ? name : '$name.png';
    return _sources['sources/$role/$file'];
  }

  int total = 0,
      pixels = 0,
      brushes = 0,
      metadata = 0,
      references = 0,
      entries = 0;

  List<BrushRecord> records(
    Uint8List bytes, {
    Map<String, Set<String>>? wanted,
    RandomAccessFile? file,
    Set<String>? indexOnly,
    bool nested = false,
    String? collection,
  }) {
    final length = file?.lengthSync() ?? bytes.length;
    if (length > (wanted == null ? maxBrushFileBytes : maxSourceLibraryBytes)) {
      _invalid(
        wanted == null ? 'File exceeds 32 MiB.' : 'Source ZIP exceeds 256 MiB.',
      );
    }
    // A picked library can be much larger than its matching images. Read
    // only the end record, central directory and selected ranges off the UI.
    Uint8List range(int offset, int size) {
      if (offset < 0 || size < 0 || offset + size > length)
        _invalid('Invalid ZIP range.');
      if (file == null)
        return Uint8List.sublistView(bytes, offset, offset + size);
      file.setPositionSync(offset);
      final block = file.readSync(size);
      if (block.length != size) _invalid('Truncated ZIP.');
      return block;
    }

    final tailSize = length.clamp(0, 65557);
    final tail = ByteData.sublistView(range(length - tailSize, tailSize));
    int end = tailSize - 22;
    while (end >= 0 &&
        (tail.getUint32(end, Endian.little) != 0x06054b50 ||
            end + 22 + tail.getUint16(end + 20, Endian.little) != tailSize)) {
      end--;
    }
    if (end < 0 ||
        tail.getUint16(end + 4, Endian.little) != 0 ||
        tail.getUint16(end + 8, Endian.little) !=
            tail.getUint16(end + 10, Endian.little))
      _invalid('Expected a single ZIP archive.');
    final count = tail.getUint16(end + 10, Endian.little),
        directory = tail.getUint32(end + 16, Endian.little),
        directorySize = tail.getUint32(end + 12, Endian.little);
    entries += count;
    if (entries > 4096 ||
        directory + directorySize != length - tailSize + end ||
        file != null && directorySize > 8 * 1024 * 1024)
      _invalid('Invalid or oversized ZIP directory.');
    final index = range(directory, directorySize);
    final b = ByteData.sublistView(index);
    int short(int p) => b.getUint16(p, Endian.little);
    int word(int p) => b.getUint32(p, Endian.little);
    final files = <String, Uint8List>{};
    final setNames = <String, String>{};
    final seen = <String>{};
    var pos = 0;
    var selectedPacked = 0;
    for (int i = 0; i < count; i++) {
      final p = pos;
      if (word(p) != 0x02014b50) _invalid('Invalid ZIP entry.');
      final n = short(p + 28);
      pos += 46 + n + short(p + 30) + short(p + 32);
      if (pos > directorySize || n > 512 || n == 0)
        _invalid('Invalid ZIP name.');
      final original = utf8.decoder.convert(index, p + 46, p + 46 + n);
      final name = original.toLowerCase();
      if (name.endsWith('.brushset')) {
        final leaf = original.split('/').last;
        setNames[name] = leaf.substring(0, leaf.length - 9);
      }
      final parts = name.split('/');
      if (RegExp(r'[\\:\x00-\x1f]').hasMatch(name) ||
          name.startsWith('/') ||
          parts.contains('..') ||
          parts.contains('.') ||
          name.contains('//') ||
          !seen.add(name))
        _invalid('Unsafe or duplicate ZIP path.');
      final child = name.endsWith('.brush') || name.endsWith('.brushset');
      if (parts.last.startsWith('._') ||
          parts.contains('reset') ||
          parts.contains('__macosx'))
        continue;
      final matches = <String>[];
      if (wanted != null) {
        final leaf = parts.last;
        if ((indexOnly == null && !wanted.containsKey(leaf)) ||
            !RegExp(r'\.(png|jpe?g)$').hasMatch(leaf))
          continue;
        final parent = parts.length > 1 ? parts[parts.length - 2] : '';
        if (parent != '' &&
            parent != 'images' &&
            parent != 'shapes' &&
            parent != 'grains')
          continue;
        if (indexOnly != null) {
          final alias = leaf.endsWith('.jpg.png') || leaf.endsWith('.jpeg.png')
              ? leaf.substring(0, leaf.length - 4)
              : leaf;
          for (final role in ['shapes', 'grains']) {
            if (parent == 'shapes' || parent == 'grains') {
              if (parent != role) continue;
            }
            if (!indexOnly.add('$role/$alias'))
              _invalid('Ambiguous source name: $leaf');
          }
        }
        for (final key in wanted[leaf] ?? const <String>{}) {
          if ((parent == 'shapes' || parent == 'grains') &&
              !key.startsWith('$parent/'))
            continue;
          if (_sources.containsKey(key))
            _invalid('Ambiguous source name: $leaf');
          matches.add(key);
        }
        if (indexOnly == null && matches.isEmpty) continue;
      }
      final supplied =
          !nested &&
          parts.length == 3 &&
          parts.first == 'sources' &&
          (parts[1] == 'shapes' || parts[1] == 'grains') &&
          parts.last.endsWith('.png');
      final isSource =
          supplied ||
          (parts.last.endsWith('.png') &&
              !parts.contains('quicklook') &&
              !parts.contains('preview') &&
              parts.last != 'thumbnail.png');
      if (wanted == null &&
          !child &&
          !isSource &&
          parts.last != 'brush.archive')
        continue;
      if (child && nested)
        _invalid('Too many nested archives. Open the brush set separately.');
      final settings = parts.last == 'brush.archive';
      if (settings && ++brushes > maxBrushPackMembers)
        _invalid(
          'More than 200 brushes. Split the set in Procreate and import each file separately.',
        );
      final local = word(p + 42),
          method = short(p + 10),
          packed = word(p + 20),
          size = word(p + 24);
      total += size;
      if (settings) metadata += size;
      if (metadata > 8 * 1024 * 1024)
        _invalid('Too much brush metadata. Export a smaller set.');
      if (size >
              (child
                  ? maxBrushFileBytes
                  : settings
                  ? 1024 * 1024
                  : 16 * 1024 * 1024) ||
          indexOnly == null && total > 64 * 1024 * 1024) {
        _invalid('Brush data too large. Export a smaller set.');
      }
      selectedPacked += packed;
      if (indexOnly == null &&
          wanted != null &&
          selectedPacked > 68 * 1024 * 1024)
        _invalid('Too much compressed source data.');
      final header = range(local, 30 + n);
      final h = ByteData.sublistView(header);
      final start = local + 30 + n + h.getUint16(28, Endian.little);
      if (h.getUint32(0, Endian.little) != 0x04034b50 ||
          h.getUint16(26, Endian.little) != n ||
          start + packed > directory ||
          h.getUint16(8, Endian.little) != method ||
          h.getUint16(6, Endian.little) != short(p + 8) ||
          short(p + 8) & 1 != 0 ||
          (method != 0 && method != 8) ||
          utf8.decoder.convert(header, 30).toLowerCase() != name) {
        _invalid('Unsupported or inconsistent ZIP entry.');
      }
      if (indexOnly != null) {
        if (packed == 0 || size < 8) _invalid('Invalid source size.');
        continue;
      }
      final data = range(start, packed);
      final sink = _LimitedSink(size);
      if (method == 0) {
        sink
          ..add(data)
          ..close();
      } else {
        final decoder = ZLibDecoder(raw: true).startChunkedConversion(sink);
        for (int j = 0; j < data.length; j += 4096) {
          decoder.addSlice(data, j, (j + 4096).clamp(0, data.length), false);
        }
        decoder.close();
      }
      if (sink.written != size || getCrc32(sink.bytes) != word(p + 16))
        _invalid('Damaged brush data.');
      if (wanted != null) {
        // The image descriptor checks dimensions before decoding. ZIP images
        // never become settings or recursively opened archives.
        final data = sink.bytes;
        if (data.length < 8 ||
            !(data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff ||
                ByteData.sublistView(data).getUint64(0) ==
                    0x89504e470d0a1a0a)) {
          _invalid('Expected a PNG or JPEG image.');
        }
        for (final key in matches) {
          _sources[key] = data;
        }
        continue;
      }
      if (!settings && !child) {
        final png = ByteData.sublistView(sink.bytes);
        if (size < 33 ||
            png.getUint32(0) != 0x89504e47 ||
            png.getUint32(4) != 0x0d0a1a0a ||
            png.getUint32(8) != 13 ||
            png.getUint32(12) != 0x49484452)
          _invalid('Invalid PNG source.');
        final w = png.getUint32(16), h = png.getUint32(20);
        pixels += w * h;
        if (w < 1 ||
            h < 1 ||
            w > 4096 ||
            h > 4096 ||
            pixels > 128 * 1024 * 1024)
          _invalid('Texture dimensions too large. Export a smaller set.');
      }
      if (supplied) {
        _sources[name] = sink.bytes;
      } else {
        files[name] = sink.bytes;
      }
    }
    if (pos != directorySize) _invalid('Invalid ZIP directory size.');
    if (wanted != null) return [];
    final result = <BrushRecord>[];

    final subfolders = <String, String>{};
    final component = RegExp(r'(^|/)sub[0-9]+/');
    for (final path in files.keys.where((k) => k.endsWith('brush.archive'))) {
      final match = component.firstMatch(path);
      if (match == null) continue;
      final root = path.substring(0, path.lastIndexOf('/', match.end - 2) + 1);
      if (path.substring(match.end) != 'brush.archive' ||
          !files.containsKey('${root}brush.archive') ||
          subfolders.containsKey(root)) {
        _invalid('Expected one secondary component per brush.');
      }
      subfolders[root] = path.substring(0, match.end);
    }
    for (final entry in files.entries) {
      if (entry.key.endsWith('.brush') || entry.key.endsWith('.brushset')) {
        result.addAll(
          records(entry.value, nested: true, collection: setNames[entry.key]),
        );
        continue;
      }
      if (!entry.key.endsWith('brush.archive')) continue;
      final prefix = entry.key.substring(0, entry.key.lastIndexOf('/') + 1);
      if (component.hasMatch(prefix)) continue;
      BrushRecord parsePart(String prefix) {
        final reader = _Plist(files['${prefix}brush.archive']!);
        final settings = reader.root();
        references += 65536 - reader.remaining;
        if (references > 524288)
          _invalid('Too many settings. Export a smaller set.');
        // Some exports point both source keys at the grain. Prefer explicit,
        // role-labelled sibling PNGs and never follow paths out of the folder.
        Uint8List? source(String role) {
          final standard = files['$prefix$role.png'];
          if (standard != null) return standard;
          final matches = files.keys.where(
            (key) =>
                key.substring(0, key.lastIndexOf('/') + 1) == prefix &&
                (key.endsWith('-$role.png') || key.endsWith('_$role.png')),
          );
          if (matches.length == 1) return files[matches.single];
          final value =
              settings[role == 'shape'
                  ? 'bundledShapePath'
                  : 'bundledGrainPath'];
          if (value is! String || !value.toLowerCase().endsWith('.png'))
            return null;
          final leaf = value.split('/').last.toLowerCase();
          return files['$prefix$leaf'];
        }

        final shape = source('shape'), grain = source('grain');
        final extraShape = shape == null
            ? _lookup('shapes', settings['bundledShapePath'])
            : null;
        final extraGrain = grain == null
            ? _lookup('grains', settings['bundledGrainPath'])
            : null;
        return BrushRecord(
          suppliedShape: extraShape != null,
          suppliedGrain: extraGrain != null,
          collection: collection,
          secondary: subfolders[prefix] == null
              ? null
              : parsePart(subfolders[prefix]!),
          settings: settings,
          shape: shape ?? extraShape,
          grain: grain ?? extraGrain,
        );
      }

      result.add(parsePart(prefix));
    }
    if (result.isEmpty) _invalid('No readable Brush.archive found.');
    return result;
  }
}

// Read only binary plist primitives and references. Bound object visits,
// container sizes and string data even for aliased or cyclic references.
class _Plist {
  _Plist(Uint8List bytes) : b = ByteData.sublistView(bytes);
  final ByteData b;
  late int table, count, offsetWidth, refWidth;
  final cache = <int, Object?>{};
  int remaining = 65536, stringBudget = 262144;

  int uint(int p, int width) => switch (width) {
    1 => b.getUint8(p),
    2 => b.getUint16(p),
    4 => b.getUint32(p),
    8 => b.getUint64(p),
    _ => _invalid('Invalid plist integer.'),
  };

  Object? read(int id, [int depth = 0]) {
    if (id < 0 || id >= count || depth > 24 || --remaining < 0)
      _invalid('Excessive plist nesting or references.');
    if (cache.containsKey(id)) return cache[id];
    int p = uint(table + id * offsetWidth, offsetWidth);
    if (p < 8 || p >= table) _invalid('Invalid plist offset.');
    final tag = b.getUint8(p++), type = tag >> 4;
    int n = tag & 15;
    Object? child(int i) => read(uint(p + i * refWidth, refWidth), depth + 1);
    Object? value;
    if (type == 0) {
      value = tag == 9
          ? true
          : tag == 8
          ? false
          : null;
    } else if (type == 1) {
      value = n == 3 ? b.getInt64(p) : uint(p, 1 << n);
    } else if (type == 2) {
      value = n == 2
          ? b.getFloat32(p)
          : n == 3
          ? b.getFloat64(p)
          : null;
    } else if (type == 8) {
      value = (uid: uint(p, n + 1));
    } else if (type == 5 || type == 6 || type == 10 || type == 13) {
      if (n == 15) {
        final length = b.getUint8(p++);
        if (length >> 4 != 1) _invalid('Invalid plist length.');
        final width = 1 << (length & 15);
        n = uint(p, width);
        p += width;
      }
      if (n < 0 || n > 16384) _invalid('Excessive plist length.');
      if (type == 5 || type == 6) {
        stringBudget -= n;
        if (stringBudget < 0 || p + n * (type == 5 ? 1 : 2) > table)
          _invalid('Invalid plist string.');
        value = String.fromCharCodes([
          for (int i = 0; i < n; i++)
            type == 5 ? b.getUint8(p + i) : b.getUint16(p + i * 2),
        ]);
      } else if (type == 10) {
        value = [for (int i = 0; i < n; i++) child(i)];
      } else {
        final map = <String, Object?>{};
        for (int i = 0; i < n; i++) {
          final key = child(i);
          if (key is! String || key.length > 256 || map.containsKey(key))
            _invalid('Invalid plist key.');
          map[key] = child(n + i);
        }
        value = map;
      }
    }
    return cache[id] = value;
  }

  Map root() {
    final t = b.lengthInBytes - 32;
    if (t < 8 || b.getUint64(0) != 0x62706c6973743030)
      _invalid('Expected binary Brush.archive.');
    offsetWidth = b.getUint8(t + 6);
    refWidth = b.getUint8(t + 7);
    count = b.getUint64(t + 8);
    table = b.getUint64(t + 24);
    if (count < 1 ||
        count > 16384 ||
        table < 8 ||
        table + count * offsetWidth != t)
      _invalid('Invalid plist table.');
    final archive = read(b.getUint64(t + 16)) as Map;
    if (archive[r'$archiver'] != 'NSKeyedArchiver')
      _invalid('Unsupported brush archive.');
    final objects = archive[r'$objects'] as List;
    Object? resolve(Object? v) =>
        v is ({int uid}) ? (v.uid == 0 ? null : objects[v.uid]) : v;
    final root = resolve(archive[r'$top']['root']) as Map;
    final fields = {for (final e in root.entries) e.key: resolve(e.value)};
    for (final field in [
      'dynamicsPressureOverall',
      'dynamicsPressureSizeCurve',
      'dynamicsPressureOpacityCurve',
      'dynamicsPressureTransferModulationCurve',
    ]) {
      final curve = fields[field];
      if (curve is Map) {
        final points = resolve(curve['points']);
        if (points is Map && points['NS.objects'] is List) {
          fields[field] = (points['NS.objects'] as List)
              .take(6)
              .map(resolve)
              .toList();
        }
      }
    }
    return fields;
  }
}
