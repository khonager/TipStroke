import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'gallery_store.dart';
import 'page_book.dart';
import 'sketch.dart';
import 'sketch_store.dart';

class PrototypeLink {
  const PrototypeLink(this.id, this.target, this.rect);
  final String id, target;
  final Rect rect;

  Map<String, Object> get _json => {
    'id': id,
    'target': target,
    'rect': [rect.left, rect.top, rect.right, rect.bottom],
  };

  static PrototypeLink _read(dynamic raw) {
    if (raw case {
      'id': String id,
      'target': String target,
      'rect': [num l, num t, num r, num b],
    }) {
      return PrototypeLink(
        id,
        target,
        Rect.fromLTRB(l.toDouble(), t.toDouble(), r.toDouble(), b.toDouble()),
      );
    }
    throw const FormatException('Invalid prototype link.');
  }
}

class PrototypePage {
  PrototypePage(this.id, this.title, this.position, this.links);
  final String id;
  String title;
  Offset position;
  List<PrototypeLink> links;

  Map<String, Object> get _json => {
    'id': id,
    'title': title,
    'position': [position.dx, position.dy],
    'links': links.map((l) => l._json).toList(),
  };

  static PrototypePage _read(dynamic raw) {
    if (raw case {
      'id': String id,
      'title': String title,
      'position': [num x, num y],
      'links': List links,
    }) {
      return PrototypePage(
        id,
        title,
        Offset(x.toDouble(), y.toDouble()),
        links.map(PrototypeLink._read).toList(),
      );
    }
    throw const FormatException('Invalid prototype page.');
  }
}

/// Each prototype owns a private GalleryStore. The board contains references
/// to ordinary editable drawings, never previews or flattened page images.
class PrototypeProject {
  PrototypeProject._(
    this.directory,
    this.title,
    this.width,
    this.height,
    this.start,
    this.pages,
  );

  final Directory directory;
  final int width, height;
  String title, start;
  List<PrototypePage> pages;
  GalleryStore get _store => GalleryStore(directory);
  File get _header => File('${directory.path}/prototype.json');
  String? _published;

  // Bound the UTF-8 index, not the number of screens or interactions.
  static const _maxBytes = 4 * 1024 * 1024;
  static const _tooLarge = FormatException(
    'Prototype metadata exceeds 4 MiB. Split this board into smaller prototypes.',
  );
  static final _validId = RegExp(r'^[a-f0-9]{32}$');
  static final _writing = <String>{};

  static String _name(String input) {
    final name = input.trim();
    if (name.isEmpty || name.length > 120) {
      throw const FormatException('Use a name between 1 and 120 characters.');
    }
    return name;
  }

  static void _size(int width, int height) {
    if (width < 1 ||
        height < 1 ||
        width > Sketch.maxDimension ||
        height > Sketch.maxDimension) {
      throw const FormatException('Invalid prototype page dimensions.');
    }
  }

  void _validate() {
    _size(width, height);
    title = _name(title);
    final ids = pages.map((p) => p.id).toSet();
    final links = <String>{};
    if (ids.length != pages.length ||
        !ids.contains(start) ||
        !ids.every(_validId.hasMatch)) {
      throw const FormatException('Invalid prototype page index.');
    }
    for (final p in pages) {
      p.title = _name(p.title);
      if (!p.position.isFinite ||
          p.position.dx.abs() > 1e7 ||
          p.position.dy.abs() > 1e7) {
        throw const FormatException('Invalid board position.');
      }
      for (final l in p.links) {
        final r = l.rect;
        if (!_validId.hasMatch(l.id) ||
            !links.add(l.id) ||
            !ids.contains(l.target) ||
            !r.isFinite ||
            r.isEmpty ||
            r.left < 0 ||
            r.top < 0 ||
            r.right > 1 ||
            r.bottom > 1) {
          throw const FormatException('Invalid prototype link or destination.');
        }
      }
    }
  }

  static Future<PrototypeProject> create(
    Directory root,
    String title, {
    int width = 1080,
    int height = 1920,
  }) async {
    _size(width, height);
    final name = _name(title);
    await root.create(recursive: true);
    final staging = await root.createTemp('.prototype-');
    try {
      final project = PrototypeProject._(staging, name, width, height, '', []);
      await project._store.initialize();
      await project.add('Page 1', Offset.zero);
      return await open(
        await staging.rename('${root.path}/${PageBook.newId()}'),
      );
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  static Future<String> _readHeader(File header) async {
    if (await header.length() > _maxBytes) throw _tooLarge;
    return header.readAsString();
  }

  static Future<PrototypeProject> open(Directory directory) async {
    final text = await _readHeader(File('${directory.path}/prototype.json'));
    if (jsonDecode(text) case {
      'version': 1,
      'title': String title,
      'width': int w,
      'height': int h,
      'start': String start,
      'pages': List pages,
    }) {
      return PrototypeProject._(
          directory,
          title,
          w,
          h,
          start,
          pages.map(PrototypePage._read).toList(),
        )
        .._published = text
        .._validate();
    }
    throw const FormatException('Unsupported prototype index.');
  }

  static Future<List<PrototypeProject>> list(Directory root) async {
    final items = <(DateTime, PrototypeProject)>[];
    if (!await root.exists()) return [];
    await for (final dir in root.list(followLinks: false)) {
      if (dir is! Directory ||
          !_validId.hasMatch(
            dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
          ))
        continue;
      try {
        final project = await open(dir);
        items.add((await project._header.lastModified(), project));
      } on FormatException {
        // A malformed or newer board must not hide other projects or be rewritten.
      } on PathNotFoundException {
        // Project removed during discovery.
      }
    }
    items.sort((a, b) => b.$1.compareTo(a.$1));
    return items.map((item) => item.$2).toList();
  }

  /// Called on editor return. The shelf only needs each board's index, even
  /// when a single screen was repainted on a board with thousands of pages.
  Future<void> noteArtworkEdit(GalleryProject before) async {
    final modified = await artwork(before.id).lastModified();
    if (modified.isAfter(before.modified) &&
        modified.isAfter(await _header.lastModified())) {
      await _header.setLastModified(modified);
    }
  }

  PrototypePage page(String id) => pages.firstWhere(
    (p) => p.id == id,
    orElse: () => throw StateError('That page is no longer in this prototype.'),
  );

  File _file(String id) {
    if (!_validId.hasMatch(id)) throw const FormatException('Invalid page ID.');
    return File('${directory.path}/projects/$id/sketch.bin');
  }

  File artwork(String id) => _file(page(id).id);

  Future<GalleryProject> drawing(String id) async {
    final file = artwork(id);
    if (!await file.exists() && !await File('${file.path}.previous').exists()) {
      throw const FormatException(
        'The saved drawing for this page is missing.',
      );
    }
    return _store.readProject(file.parent);
  }

  // Work on a draft until the index has been flushed and atomically replaced.
  // Reject overlapping/stale writers before changing any page directories.
  Future<void> _edit(FutureOr<void> Function(PrototypeProject) change) async {
    final path = _header.absolute.path;
    if (!_writing.add(path))
      throw StateError('A prototype edit is still saving.');
    final temp = File('$path.${PageBook.newId()}.tmp');
    final draft = PrototypeProject._(directory, title, width, height, start, [
      for (final p in pages)
        PrototypePage(p.id, p.title, p.position, [...p.links]),
    ]);
    try {
      if ((await _header.exists() ? await _readHeader(_header) : null) !=
          _published) {
        throw StateError('This prototype changed. Reopen it before editing.');
      }
      await change(draft);
      draft._validate();
      final text = jsonEncode({
        'version': 1,
        'title': draft.title,
        'width': width,
        'height': height,
        'start': draft.start,
        'pages': draft.pages.map((p) => p._json).toList(),
      });
      final bytes = utf8.encode(text);
      if (bytes.length > _maxBytes) throw _tooLarge;
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(path);
      _published = text;
      title = draft.title;
      start = draft.start;
      final prior = {for (final p in pages) p.id: p};
      pages = [
        for (final p in draft.pages)
          (prior[p.id] ?? p)
            ..title = p.title
            ..position = p.position
            ..links = p.links,
      ];
    } finally {
      _writing.remove(path);
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<PrototypePage> add(String title, Offset at) async =>
      _insert(_name(title), at);
  Future<PrototypePage> duplicate(String id, Offset at) async =>
      _insert(null, at, source: page(id));

  Future<PrototypePage> _insert(
    String? name,
    Offset at, {
    PrototypePage? source,
  }) async {
    late PrototypePage added;
    GalleryProject? created;
    try {
      await _edit((draft) async {
        final item = source == null
            ? await _store.create(
                name!,
                initializeDrawing: (file) =>
                    SketchStore(file)
                        .save(Sketch(width: width, height: height)),
              )
            : await _store.duplicate(await drawing(source.id));
        created = item;
        added = PrototypePage(item.id, item.name, at, [
          if (source != null)
            for (final link in source.links)
              PrototypeLink(
                PageBook.newId(),
                link.target == source.id ? item.id : link.target,
                link.rect,
              ),
        ]);
        if (draft.pages.isEmpty) draft.start = item.id;
        draft.pages.add(added);
      });
      return added;
    } catch (_) {
      // Only an unpublished copy made by this operation can be discarded.
      final item = created;
      if (item != null && !pages.any((p) => p.id == item.id)) {
        await item.directory.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<void> remove(String id) async {
    if (pages.length == 1) throw StateError('Keep at least one page.');
    final item = await drawing(id);
    await _edit((draft) {
      draft.pages.removeWhere((p) => p.id == id);
      for (final p in draft.pages) {
        p.links.removeWhere((l) => l.target == id);
      }
      if (draft.start == id) draft.start = draft.pages.first.id;
    });
    // The index is authoritative. If a lock or trash collision prevents
    // retirement, leave the unreferenced folder recoverable. Reporting a
    // failed board edit here would keep the UI on an already removed page.
    try {
      await _store.move(item, toTrash: true);
    } on FileSystemException {
      return;
    } on FormatException {
      return;
    }
  }

  Future<void> rename(String id, String title) async {
    final name = _name(title);
    final item = await drawing(id);
    await _edit((draft) {
      draft.page(id).title = name;
    });
    await _store.rename(item, name);
  }

  Future<void> renameProject(String title) => _edit((d) {
    d.title = _name(title);
  });
  Future<void> move(String id, Offset at) => _edit((d) {
    d.page(id).position = at;
  });
  Future<void> reorder(String id, int newIndex) => _edit((d) {
    RangeError.checkValidIndex(newIndex, d.pages);
    final item = d.page(id);
    d.pages.remove(item);
    d.pages.insert(newIndex, item);
  });
  Future<void> setStart(String id) => _edit((d) {
    d.start = d.page(id).id;
  });

  Future<void> putLink(
    String from,
    String target,
    Rect rect, {
    String? linkId,
  }) => _edit((d) {
    final links = d.page(from).links;
    final item = PrototypeLink(
      linkId ?? PageBook.newId(),
      d.page(target).id,
      rect,
    );
    if (linkId == null) {
      links.add(item);
    } else {
      final index = links.indexWhere((l) => l.id == linkId);
      if (index == -1) throw StateError('That link no longer exists.');
      links[index] = item;
    }
  });

  Future<void> removeLink(String from, String linkId) => _edit((d) {
    final links = d.page(from).links;
    links.remove(links.firstWhere((l) => l.id == linkId));
  });

  String? targetAt(String pageId, Offset normalized) {
    for (final link in page(pageId).links.reversed) {
      if (link.rect.contains(normalized)) return link.target;
    }
    return null;
  }
}
