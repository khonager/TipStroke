import 'drawing_time.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'page_book.dart';
import 'gallery_manifest.dart';
import 'sketch.dart' show Sketch;
import 'sketch_store.dart';

part 'sample_edit.dart';

enum ProjectMode { animation, prototype, comic }

Future<void> recordGalleryOpen(Directory directory) async {
  final file = File('${directory.path}/opened');
  try {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      await file.create(exclusive: true);
    } else if (type == FileSystemEntityType.file) {
      await file.setLastModified(DateTime.now());
    }
  } on FileSystemException {
    // Optional on read-only storage. Never touch the artwork as a fallback.
  }
}

class GalleryProject {
  GalleryProject(
    this.directory,
    this.name,
    this.modified, {
    this.aspectRatio = 1,
    this.artworkRevision = '',
    this.book,
    this.preferencesRoot,
    this.mode,
  });
  final Directory directory;
  final String name;
  final DateTime modified;
  final double aspectRatio;
  final String artworkRevision;
  final PageBook? book;
  final ProjectMode? mode;
  // Nested prototype drawings use the same installed tips as ordinary drawings.
  final Directory? preferencesRoot;
  File get sketchFile => book?.artwork(book!.currentId) ?? File('${directory.path}/sketch.bin');
  String get id => directory.uri.pathSegments.where((s) => s.isNotEmpty).last;
}

class GalleryStore {
  GalleryStore(this.root, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  static const retention = Duration(days: 30);
  DateTime? nextExpiry;
  final removedIds = <String>{};
  final Directory root;
  Directory get _projects => Directory('${root.path}/projects');
  Directory get _trash => Directory('${root.path}/trash');
  Directory get _vault => Directory('${root.path}/vault');
  final _random = Random.secure();

  Future<void> initialize() async {
    await _projects.create(recursive: true);
    await _trash.create(recursive: true);
    await _vault.create(recursive: true);
    await purgeExpired();
    final old = File('${root.path}/sketch.bin');
    final backup = File('${old.path}.previous');
    const id = 'original-lab-sketch';
    if (await _discarded(id).exists() ||
        await Directory('${_projects.path}/$id').exists() ||
        await Directory('${_trash.path}/$id').exists() ||
        await Directory('${_vault.path}/$id').exists() ||
        (!await old.exists() && !await backup.exists()))
      return;
    await _stage('Lab sketch', id, (dir) async {
      for (final name in ['sketch.bin.tiles', 'sketch.bin.progress', 'media']) {
        final source = Directory('${root.path}/$name');
        if (await source.exists()) await _copy(source, Directory('${dir.path}/$name'));
      }
      if (await backup.exists()) await backup.copy('${dir.path}/sketch.bin.previous');
      if (await old.exists()) await old.copy('${dir.path}/sketch.bin');
    });
  }

  String _id() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  String _clean(String name) {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 120)
      throw const FormatException('Use a name between 1 and 120 characters.');
    return clean;
  }

  Future<GalleryProject> refresh(GalleryProject project) => readProject(project.directory);

  Future<GalleryProject> readProject(Directory dir, {String? previewTitle}) async {
    final name = File('${dir.path}/name.txt');
    final title = previewTitle ?? await name.readAsString();
    final header = File('${dir.path}/pages.json');
    final book = await header.exists() ? await PageBook.open(dir) : null;
    final manifest = book?.artwork(book.currentId) ?? File('${dir.path}/sketch.bin');
    final timestamp = await manifest.exists()
        ? await manifest.lastModified()
        : await name.lastModified();
    final info = await galleryManifest(manifest);
    final headerTime = book == null ? timestamp : await header.lastModified();
    return GalleryProject(
      dir,
      title,
      headerTime.isAfter(timestamp) ? headerTime : timestamp,
      book: book,
      artworkRevision: info.revision,
      aspectRatio: info.ratio ?? await _legacyAspect(manifest.parent),
    );
  }

  Future<double> _legacyAspect(Directory dir) async {
    // The preview already incorporates the orientation chosen in the editor.
    final png = File('${dir.path}/thumbnail.png');
    if (await png.exists()) {
      final input = await png.open();
      try {
        final bytes = await input.read(24);
        if (bytes.length == 24) {
          final header = ByteData.sublistView(bytes);
          if (header.getUint32(0) == 0x89504e47 &&
              header.getUint32(12) == 0x49484452) {
            final width = header.getUint32(16), height = header.getUint32(20);
            if (width > 0 && height > 0) return width / height;
          }
        }
      } finally {
        await input.close();
      }
    }
    return 1;
  }

  Future<List<GalleryProject>> list({bool trash = false}) =>
      _listDirectory(trash ? _trash : _projects);

  Future<List<GalleryProject>> listVault() => _listDirectory(_vault);

  Future<List<GalleryProject>> _listDirectory(Directory directory) async {
    final results = <GalleryProject>[];
    final batch = <Directory>[];
    Future<GalleryProject?> summary(Directory dir) async {
      if (await File('${dir.path}/name.txt').exists()) return readProject(dir);
      if (directory.path == _projects.path && await SampleEdit._recover(dir)) {
        return readProject(dir);
      }
      return null;
    }
    Future<void> collect() async {
      results.addAll(
        (await Future.wait(batch.map(summary))).whereType<GalleryProject>(),
      );
      batch.clear();
    }

    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! Directory || entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty).startsWith('.'))
        continue;
      batch.add(entry);
      if (batch.length == 16) await collect();
    }
    await collect();
    return results..sort((a, b) {
      final byDate = b.modified.compareTo(a.modified);
      return byDate == 0 ? a.name.compareTo(b.name) : byDate;
    });
  }

  Future<GalleryProject> create(
    String name, {
    Future<void> Function(File)? initializeDrawing,
    Future<Directory> Function(Directory, String, String)? publish,
  }) => _stage(name, _id(), (dir) async {
    if (initializeDrawing != null)
      await initializeDrawing(File('${dir.path}/sketch.bin'));
  }, publish: publish);

  Future<GalleryProject> _stage(
    String name,
    String id,
    Future<void> Function(Directory) write, {
    Future<Directory> Function(Directory, String, String)? publish,
  }) async {
    final title = _clean(name);
    final temporary = await _projects.createTemp('.creating-');
    try {
      await write(temporary);
      await File(
        '${temporary.path}/name.txt',
      ).writeAsString(title, flush: true);
      // Kotlin recorded only modification time. Use that earliest known
      // timestamp until a drawing has independent creation history.
      final created = await File('${temporary.path}/created').writeAsString('');
      final drawing = File('${temporary.path}/sketch.bin');
      if (await drawing.exists()) await created.setLastModified(await drawing.lastModified());
      final path = '${_projects.path}/$id';
      final ready = await (publish == null ? temporary.rename(path) : publish(temporary, path, id));
      return await readProject(ready);
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
  }

  Future<void> _copy(Directory from, Directory to) async {
    await to.create(recursive: true);
    await for (final entry in from.list(followLinks: false)) {
      final name = entry.uri.pathSegments.where((p) => p.isNotEmpty).last;
      // A gallery thumbnail may finish rendering and rename its staging file
      // between this directory listing and the copy.
      if (name.startsWith('thumbnail.png.') && name.endsWith('.tmp')) continue;
      if (name == DrawingTime.filename || name == '${DrawingTime.filename}.tmp') continue;
      if (name == 'opened' || name == 'created' || name == 'android-replay-cache-v1' || name.startsWith('.replay-') ||
          name == 'sketch.bin.timeline-visible' ||
          name == 'sketch.bin.timeline-visible.tmp')
        continue;
      final path = '${to.path}/$name';
      if (entry is File) await entry.copy(path);
      if (entry is Directory) await _copy(entry, Directory(path));
    }
  }

  Future<GalleryProject> duplicate(GalleryProject p) => _stage(
    '${p.name.substring(0, min(p.name.length, 115))} copy',
    _id(),
    (dir) => p.book?.copyPublishedTo(dir) ?? _copy(p.directory, dir),
  );

  Future<void> rename(GalleryProject p, String name) async {
    final title = _clean(name);
    final staging = File('${p.directory.path}/.name-${_id()}');
    try {
      await staging.writeAsString(title, flush: true);
      await staging.rename('${p.directory.path}/name.txt');
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  Future<GalleryProject> moveVault(
    GalleryProject p, {
    required bool intoVault,
  }) async {
    final source = intoVault ? _projects : _vault;
    final destination = intoVault ? _vault : _projects;
    if (p.directory.parent.path != source.path) {
      throw const FormatException('This drawing has moved.');
    }
    final path = '${destination.path}/${p.id}';
    if (await Directory(path).exists()) {
      throw const FormatException('A drawing with this ID already exists.');
    }
    return readProject(await p.directory.rename(path));
  }

  Directory get _discardedCopies => Directory('${root.path}/discarded-copies');
  File _discarded(String id) => File('${_discardedCopies.path}/$id');
  File _timestamp(Directory dir) => File('${dir.path}/trashed-at');

  Future<void> _stamp(Directory dir, DateTime now) async {
    final staging = File('${dir.path}/.trash-${_id()}');
    await staging.writeAsString(now.toUtc().toIso8601String(), flush: true);
    await staging.rename(_timestamp(dir).path);
  }

  void _track(DateTime deadline) {
    if (nextExpiry == null || deadline.isBefore(nextExpiry!)) nextExpiry = deadline;
  }

  // Only the top-level gallery supplies a reader for multi-file formats.
  // Other stores (including prototype pages) never enumerate them.
  Directory get linkedTrash => Directory('${root.path}/.project-trash-v1');
  Future<List<GalleryProject>> Function(Directory)? linkedCatalog;
  Future<List<GalleryProject>> linkedDiscarded() async {
    final read = linkedCatalog;
    if (read == null || await FileSystemEntity.type(linkedTrash.path, followLinks: false) != FileSystemEntityType.directory) return [];
    return read(linkedTrash);
  }

  Future<void> markLinkedTrash(Directory dir) async {
    final now = _clock().toUtc();
    await _stamp(dir, now);
    _track(now.add(retention));
  }

  Future<void> clearLinkedStamp(Directory dir) async {
    final file = _timestamp(dir);
    if (await file.exists()) await file.delete();
  }

  Future<void> purgeExpired() => _purge(all: false);
  Future<void> emptyTrash() => _purge(all: true);

  Future<void> _purge({required bool all}) async {
    final now = _clock().toUtc();
    nextExpiry = null;
    for (final item in await linkedDiscarded()) {
      final dir = item.directory;
      if (dir.parent.parent.path != linkedTrash.path ||
          await FileSystemEntity.type(dir.parent.path, followLinks: false) != FileSystemEntityType.directory) continue;
      final stamp = _timestamp(dir);
      if (await FileSystemEntity.type(stamp.path, followLinks: false) != FileSystemEntityType.file) continue;
      final deleted = DateTime.tryParse(await stamp.readAsString())?.toUtc();
      if (deleted == null) continue;
      final deadline = deleted.add(retention);
      if (!all && now.isBefore(deadline)) {
        _track(deadline);
        continue;
      }
      await dir.delete(recursive: true);
      removedIds.add(item.id);
    }
    await for (final dir in _trash.list(followLinks: false)) {
      if (dir is! Directory) continue;
      final id = dir.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
      if (id.startsWith('.') || !await File('${dir.path}/name.txt').exists()) continue;
      if (!all) {
        final marker = _timestamp(dir);
        final recorded = await marker.exists()
            ? DateTime.tryParse(await marker.readAsString())?.toUtc() : null;
        // A drawing's last edit may be years older than its deletion.
        // Undated trash gets a full recovery window on upgrade.
        if (recorded == null) await _stamp(dir, now);
        final deadline = (recorded ?? now).add(retention);
        if (now.isBefore(deadline)) {
          _track(deadline);
          continue;
        }
      }
      // Never delete migration sources or automatically re-import their
      // discarded editable copies on a subsequent cold start.
      if (id == 'original-lab-sketch') {
        await _discardedCopies.create(recursive: true);
        await _discarded(id).create();
      }
      await dir.delete(recursive: true);
      removedIds.add(id);
    }
  }

  Future<GalleryProject> move(GalleryProject p, {required bool toTrash}) async {
    final source = toTrash ? _projects : _trash;
    final dest = toTrash ? _trash : _projects;
    if (p.directory.parent.path != source.path) {
      throw const FormatException('This drawing has moved.');
    }
    final path = '${dest.path}/${p.id}';
    if (await Directory(path).exists()) {
      throw const FormatException('A drawing with this ID already exists.');
    }
    if (toTrash) {
      final now = _clock().toUtc();
      await _stamp(p.directory, now);
      _track(now.add(retention));
    }
    final moved = await p.directory.rename(path);
    if (!toTrash && await _timestamp(moved).exists()) await _timestamp(moved).delete();
    return readProject(moved);
  }
}
