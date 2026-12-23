import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show FontLoader;

class ArtistFont {
  const ArtistFont(this.name, this.family, {this.bytes, this.filename});
  final String name, family;
  final String? filename;
  final Uint8List? bytes;
  bool get imported => bytes != null;
  static const builtIns = [
    ArtistFont('Fraunces', 'Fraunces'),
    ArtistFont('Nunito', 'Nunito'),
    ArtistFont('Caveat', 'Caveat'),
    ArtistFont('Bebas Neue', 'BebasNeue'),
    ArtistFont('Space Mono', 'SpaceMono'),
  ];
}

const maxFontBytes = 20 * 1024 * 1024;
// Check the sfnt container before handing the data to the platform shaper.
String inspectTypeface(Uint8List bytes, String filename) {
  const invalid = FormatException('Choose a valid TTF or OTF font.');
  if (bytes.length < 12 || bytes.length > maxFontBytes) throw invalid;
  final data = ByteData.sublistView(bytes);
  int word(int offset) => data.getUint16(offset);
  final signature = data.getUint32(0);
  if (signature != 0x10000 && signature != 0x4f54544f) throw invalid;
  final count = word(4);
  if (count > 256 || 12 + 16 * count > bytes.length) throw invalid;
  final tables = <String, (int, int)>{};
  for (int i = 12; i < 12 + 16 * count; i += 16) {
    final tag = String.fromCharCodes(bytes, i, i + 4);
    final start = data.getUint32(i + 8), length = data.getUint32(i + 12);
    if (start < 12 + 16 * count ||
        start + length > bytes.length ||
        tables.containsKey(tag))
      throw invalid;
    tables[tag] = (start, length);
  }
  if (![
        'head',
        'hhea',
        'maxp',
        'hmtx',
        'cmap',
        'name',
      ].every(tables.containsKey) ||
      !['glyf', 'CFF ', 'CFF2'].any(tables.containsKey) ||
      tables['head']!.$2 < 54 ||
      data.getUint32(tables['head']!.$1 + 12) != 0x5f0f3cf5)
    throw invalid;
  final (base, length) = tables['name']!;
  if (length < 6 || 6 + word(base + 2) * 12 > length) throw invalid;
  for (final wanted in [4, 1]) {
    for (int i = base + 6; i < base + 6 + word(base + 2) * 12; i += 12) {
      if (word(i + 6) != wanted || ![0, 3].contains(word(i))) continue;
      final offset = base + word(base + 4) + word(i + 10), len = word(i + 8);
      if (len > 192 || len.isOdd || offset + len > base + length) continue;
      final name = String.fromCharCodes([
        for (int j = offset; j < offset + len; j += 2) word(j),
      ]).trim();
      if (name.isNotEmpty) return name;
    }
  }
  return filename.split('.').first;
}

/// Preview fonts are registered in memory only. Import persists their bytes
/// in application storage. Content IDs also distinguish revisions of a family.
class FontLibrary {
  FontLibrary(Directory support) : root = Directory('${support.path}/fonts');
  final Directory root;
  final fonts = [...ArtistFont.builtIns];
  final favorites = <String>{};
  static final _loaded = <String, Future<void>>{};
  File get _stars => File('${root.path}/favorites.json');
  Directory get drafts => Directory('${root.path}/drafts');
  Future<ArtistFont> preview(String filename, Uint8List bytes) async {
    final name = inspectTypeface(bytes, filename);
    final id = 'TS${sha256.convert(bytes)}';
    final load = _loaded.putIfAbsent(
      id,
      () => (FontLoader(
        id,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load(),
    );
    try {
      await load;
    } catch (_) {
      _loaded.remove(id);
      rethrow;
    }
    return ArtistFont(name, id, filename: filename, bytes: bytes);
  }

  Future<void> load() async {
    if (!await root.exists()) return;
    if (await _stars.exists()) {
      try {
        favorites.addAll(
          (jsonDecode(await _stars.readAsString()) as List).whereType<String>(),
        );
      } on FormatException {
        /* A damaged favorite list does not affect fonts. */
      }
    }
    await for (final file in root.list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.font')) continue;
      try {
        if (await file.length() > maxFontBytes) continue;
        final font = await preview(
          file.uri.pathSegments.last,
          await file.readAsBytes(),
        );
        if (!fonts.any((f) => f.family == font.family)) fonts.add(font);
      } on Exception {
        continue;
      }
    }
  }

  Future<void> save(ArtistFont font) async {
    if (!font.imported || fonts.any((e) => e.family == font.family)) return;
    await root.create(recursive: true);
    final path = '${root.path}/${font.family}.font';
    final tmp = await File('$path.tmp').writeAsBytes(font.bytes!, flush: true);
    await tmp.rename(path);
    fonts.insert(0, font);
  }

  Future<void> favorite(String id) async {
    if (!favorites.remove(id)) favorites.add(id);
    await root.create(recursive: true);
    await _stars.writeAsString(jsonEncode(favorites.toList()), flush: true);
  }
}

Future<List<PlatformFile>> pickTypefaces() => FilePicker.pickFiles(
  dialogTitle: 'Choose fonts',
  type: FileType.custom,
  allowedExtensions: ['ttf', 'otf'],
);

Future<Uint8List> readTypeface(PlatformFile file) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (bytes.length + chunk.length > maxFontBytes)
      throw const FormatException('Choose a font under 20 MiB.');
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}
