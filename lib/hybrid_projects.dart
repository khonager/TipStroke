import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Only gallery metadata. The Hybrid editor owns every file under [canvas].
class HybridProject {
  const HybridProject._(
    this.id,
    this.title,
    this.canvas,
    this.modified,
    this.cover,
    this.aspectRatio,
    this.coverKey,
  );
  final String id, title;
  final Directory canvas;
  final DateTime modified;
  final File? cover;
  final double aspectRatio;
  final String? coverKey;

  // Older versions enumerate only h- IDs. They must never mount a working
  // pigment grid as a native-density canvas, even before its first stroke.
  bool get adaptive => id.startsWith('ah-');
}

/// Hybrid projects are never enumerated by the drawing, trash or board stores.
/// All paths are constructed here from generated IDs, never from user titles.
class HybridProjects {
  HybridProjects(Directory galleryRoot)
    : _root = Directory('${galleryRoot.path}/hybrid-v1');

  final Directory _root;
  Directory get brushDirectory => _root.parent;
  static final _validId = RegExp(r'^(?:ah|h)-[0-9a-f]{32}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');
  static Future<FileSystemEntityType> _type(FileSystemEntity file) =>
      FileSystemEntity.type(file.path, followLinks: false);

  static String _title(String input) {
    final value = input.trim();
    if (value.isEmpty || value.length > 512 || _control.hasMatch(value)) {
      throw const FormatException('Choose a shorter, single-line name.');
    }
    return value;
  }

  static String nextTitle(
    Iterable<HybridProject> items, {
    bool adaptive = false,
  }) {
    final names = items.map((p) => p.title.toLowerCase()).toSet();
    final base = adaptive ? 'Adaptive Hybrid' : 'Hybrid canvas';
    var result = base;
    for (var i = 2; names.contains(result.toLowerCase()); i++) {
      result = '$base $i';
    }
    return result;
  }

  Future<bool> _checkRoot() async {
    final type = await _type(_root);
    if (type == FileSystemEntityType.notFound) return false;
    if (type != FileSystemEntityType.directory) {
      throw const FileSystemException('Invalid Hybrid project folder.');
    }
    return true;
  }

  Future<HybridProject> open(String id) async {
    const invalid = FormatException(
      'Cannot open this Hybrid project. It may require a newer version.',
    );
    if (!_validId.hasMatch(id) || !await _checkRoot()) throw invalid;
    final folder = Directory('${_root.path}/$id');
    final file = File('${folder.path}/project.json');
    final canvas = Directory('${folder.path}/canvas');
    if (await _type(folder) != FileSystemEntityType.directory ||
        await _type(canvas) != FileSystemEntityType.directory ||
        await _type(file) != FileSystemEntityType.file ||
        await file.length() > 8192)
      throw invalid;
    final data = jsonDecode(await file.readAsString());
    if (data is! Map ||
        data['version'] != 1 ||
        data['id'] != id ||
        data['format'] != (id.startsWith('ah-') ? 'adaptive-1' : null) ||
        data['title'] is! String)
      throw invalid;
    final cover = File('${canvas.path}/cover.png');
    final hasCover = await _type(cover) == FileSystemEntityType.file;
    var modified = await file.lastModified();
    final edited = await (hasCover ? cover.stat() : canvas.stat());
    if (edited.modified.isAfter(modified)) modified = edited.modified;
    // Read just the PNG signature and IHDR, never open the pigment store.
    double aspect = 1;
    String? key;
    if (hasCover) {
      try {
        final file = await cover.open();
        try {
          final bytes = await file.read(24);
          if (bytes.length == 24) {
            final header = ByteData.sublistView(bytes);
            final w = header.getUint32(16), h = header.getUint32(20);
            if (header.getUint32(0) == 0x89504e47 &&
                header.getUint32(12) == 0x49484452 && w > 0 && h > 0) {
              aspect = w / h;
              if (w == 240 && h == 240 && edited.size <= 300000) {
                key = 'fit-v1:${canvas.path}:${edited.modified.microsecondsSinceEpoch}:${edited.size}';
              }
            }
          }
        } finally {
          await file.close();
        }
      } on FileSystemException {
        // A cover refresh must not hide an otherwise valid drawing.
      }
    }
    return HybridProject._(
      id,
      _title(data['title'] as String),
      canvas,
      modified,
      hasCover ? cover : null,
      aspect,
      key,
    );
  }

  Future<List<HybridProject>> list() async {
    final items = <HybridProject>[];
    if (!await _checkRoot()) return items;
    await for (final dir in _root.list(followLinks: false)) {
      if (dir is! Directory) continue;
      final id = dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (!_validId.hasMatch(id)) continue;
      try {
        items.add(await open(id));
      } on FormatException {
        // Never replace, migrate or delete an unrecognized version.
        continue;
      } on FileSystemException {
        // A project can be moved while the directory is being enumerated.
        continue;
      }
    }
    items.sort((a, b) {
      final order = b.modified.compareTo(a.modified);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    return items;
  }

  Future<void> _write(Directory folder, String id, String title) async {
    final payload = jsonEncode({
      'version': 1,
      if (id.startsWith('ah-')) 'format': 'adaptive-1',
      'id': id,
      'title': _title(title),
    });
    final staged = await folder.createTemp('.meta-');
    try {
      final temp = File('${staged.path}/project.json');
      await temp.writeAsString(payload, flush: true);
      await temp.rename('${folder.path}/project.json');
    } finally {
      await staged.delete(recursive: true);
    }
  }

  Future<HybridProject> create(String title, {bool adaptive = false, Future<Directory> Function(Directory, String, String)? publish, Future<void> Function(Directory canvas, String id)? initialize}) async {
    if (!await _checkRoot()) await _root.create(recursive: true);
    if (!await _checkRoot())
      throw const FileSystemException(
        'Cannot create the Hybrid project folder.',
      );
    final name = title.trim().isEmpty
        ? nextTitle(await list(), adaptive: adaptive)
        : _title(title);
    final rng = Random.secure();
    final prefix = adaptive ? 'ah' : 'h';
    final id =
        '$prefix-${List.generate(16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final pending = await _root.createTemp('.new-');
    try {
      final canvas = await Directory('${pending.path}/canvas').create();
      if (initialize != null) await initialize(canvas, id);
      await _write(pending, id, name);
      final path = '${_root.path}/$id';
      await (publish == null ? pending.rename(path) : publish(pending, path, 'gallery-hybrid:$id'));
    } catch (_) {
      await pending.delete(recursive: true);
      rethrow;
    }
    return open(id);
  }

  Future<void> rename(String id, String name) async {
    final item = await open(id);
    await _write(item.canvas.parent, id, name);
  }

  Future<void> delete(String id) async {
    final item = await open(id);
    // A failed recursive removal must never leave a half-erased project
    // available to the editor as a blank or partially readable drawing.
    final retired = await item.canvas.parent.rename(
      '${_root.path}/.removed-$id',
    );
    await retired.delete(recursive: true);
  }
}
