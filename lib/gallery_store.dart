import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'page_book.dart';
import 'page_orientation.dart';
import 'native_import.dart' show isNativeDrawingId;

class GalleryProject {
  GalleryProject(
    this.directory,
    this.name,
    this.modified, {
    this.aspectRatio = 1,
    this.book,
  });
  final Directory directory;
  final String name;
  final DateTime modified;
  final double aspectRatio;
  final PageBook? book;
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

  Future<GalleryProject> _read(Directory dir) async {
    final name = File('${dir.path}/name.txt');
    final title = await name.readAsString();
    final header = File('${dir.path}/pages.json');
    final book = await header.exists() ? await PageBook.open(dir) : null;
    final manifest = book?.artwork(book.currentId) ?? File('${dir.path}/sketch.bin');
    final timestamp = await manifest.exists()
        ? await manifest.lastModified()
        : await name.lastModified();
    final headerTime = book == null ? timestamp : await header.lastModified();
    return GalleryProject(
      dir,
      title,
      headerTime.isAfter(timestamp) ? headerTime : timestamp,
      book: book,
      aspectRatio: await _aspect(manifest.parent, manifest),
    );
  }

  Future<double> _aspect(Directory dir, File manifest) async {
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
    final source = await manifest.exists() ? manifest : File('${manifest.path}.previous');
    if (!await source.exists()) return 1;
    final input = await source.open();
    try {
      final prefix = String.fromCharCodes(await input.read(512));
      final size = RegExp(r'"width":(\d+),"height":(\d+)').firstMatch(prefix);
      if (size != null) {
        final w = int.tryParse(size[1]!), h = int.tryParse(size[2]!);
        if (w != null && h != null && w > 0 && h > 0) {
          // SketchStore writes orientation after the potentially large layer and timeline arrays.
          var footer = prefix;
          if (prefix.length == 512) {
            final length = await input.length();
            await input.setPosition(max(0, length - 256));
            footer = String.fromCharCodes(await input.read(256));
          }
          final rotated = PageOrientation.fromFooter(footer)?.isOdd ?? false;
          return rotated ? h / w : w / h;
        }
      }
    } finally {
      await input.close();
    }
    return 1;
  }

  Future<List<GalleryProject>> list({bool trash = false}) =>
      _listDirectory(trash ? _trash : _projects);

  Future<List<GalleryProject>> listVault() => _listDirectory(_vault);

  Future<List<GalleryProject>> _listDirectory(Directory directory) async {
    final results = <GalleryProject>[];
    final batch = <Directory>[];
    Future<GalleryProject?> summary(Directory dir) async =>
        await File('${dir.path}/name.txt').exists() ? await _read(dir) : null;
    Future<void> collect() async {
      results.addAll(
        (await Future.wait(batch.map(summary))).whereType<GalleryProject>(),
      );
      batch.clear();
    }

    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! Directory || entry.path.split('/').last.startsWith('.'))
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
  }) => _stage(name, _id(), (dir) async {
    if (initializeDrawing != null)
      await initializeDrawing(File('${dir.path}/sketch.bin'));
  });

  String nativeCopyId(String sourceId) {
    if (!isNativeDrawingId(sourceId)) {
      throw const FormatException('Invalid drawing ID.');
    }
    return 'native-$sourceId';
  }

  Future<GalleryProject?> nativeCopy(
    String sourceId, {
    bool trash = false,
  }) async {
    final id = nativeCopyId(sourceId);
    final folder = Directory('${(trash ? _trash : _projects).path}/$id');
    return await folder.exists() ? _read(folder) : null;
  }

  Future<Set<String>> copiedNativeIds() async {
    final ids = <String>{};
    for (final folder in [_projects, _trash, _vault]) {
      await for (final entry in folder.list(followLinks: false)) {
        if (entry is! Directory) continue;
        final name = entry.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
        if (name.startsWith('native-')) ids.add(name.substring(7));
      }
    }
    if (await _discardedCopies.exists()) {
      await for (final marker in _discardedCopies.list(followLinks: false)) {
        final id = marker.uri.pathSegments.last;
        if (marker is File && id.startsWith('native-')) ids.add(id.substring(7));
      }
    }
    return ids;
  }

  Future<GalleryProject?> reusableNativeCopy(String sourceId) async {
    final id = nativeCopyId(sourceId);
    if (await Directory('${_vault.path}/$id').exists()) {
      throw const FormatException('An editable copy already exists.');
    }
    if (await Directory('${_trash.path}/$id').exists()) {
      throw const FormatException('Restore the editable copy from Trash.');
    }
    return nativeCopy(sourceId);
  }

  Future<GalleryProject> createNativeCopy(
    String sourceId,
    String name,
    Future<void> Function(File) initializeDrawing,
  ) async {
    final id = nativeCopyId(sourceId);
    final existing = await reusableNativeCopy(sourceId);
    if (existing != null) return existing;
    try {
      return await _stage(
        name,
        id,
        (dir) => initializeDrawing(File('${dir.path}/sketch.bin')),
      );
    } on FileSystemException {
      // Another host activity can win the atomic directory rename.
      final existing = await nativeCopy(sourceId);
      if (existing != null) return existing;
      rethrow;
    }
  }

  Future<GalleryProject> _stage(
    String name,
    String id,
    Future<void> Function(Directory) write,
  ) async {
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
      final ready = await temporary.rename('${_projects.path}/$id');
      return await _read(ready);
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
  }

  Future<void> _copy(Directory from, Directory to) async {
    await to.create(recursive: true);
    await for (final entry in from.list(followLinks: false)) {
      final name = entry.uri.pathSegments.where((p) => p.isNotEmpty).last;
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
    return _read(await p.directory.rename(path));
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

  Future<void> purgeExpired() => _purge(all: false);
  Future<void> emptyTrash() => _purge(all: true);

  Future<void> _purge({required bool all}) async {
    final now = _clock().toUtc();
    nextExpiry = null;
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
      if (id == 'original-lab-sketch' || id.startsWith('native-')) {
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
    return _read(moved);
  }
}
