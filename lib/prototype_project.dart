import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'gallery_store.dart';
import 'page_book.dart';
import 'sketch.dart';
import 'sketch_store.dart';

part 'world_pages.dart';

class BoardCopyCancelled implements Exception { const BoardCopyCancelled(); }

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

// Both layouts share a logical page and title. Only the alternate needs
// a separate artwork ID. Default artwork keeps the original page ID.
typedef _Alternate = ({String artwork, List<PrototypeLink> links});

class PrototypePage {
  PrototypePage(this.id, this.title, this.position, this.links);
  final String id;
  String title;
  Offset position;
  List<PrototypeLink> links;
  _Alternate? _alternate;

  _Alternate get _requiredAlternate =>
      _alternate ??
      (throw StateError('This page has no alternate layout. Create it first.'));

  PrototypePage _draft() {
    final copy = PrototypePage(id, title, position, [...links]);
    final other = _alternate;
    if (other != null) {
      copy._alternate = (artwork: other.artwork, links: [...other.links]);
    }
    return copy;
  }

  Map<String, Object> get _json => {
    'id': id,
    'title': title,
    'position': [position.dx, position.dy],
    'links': links.map((l) => l._json).toList(),
    if (_alternate case final other?)
      'alternate': {
        'artwork': other.artwork,
        'links': other.links.map((l) => l._json).toList(),
      },
  };

  static PrototypePage _read(dynamic raw) {
    if (raw case {
      'id': String id,
      'title': String title,
      'position': [num x, num y],
      'links': List links,
    }) {
      final page = PrototypePage(
        id,
        title,
        Offset(x.toDouble(), y.toDouble()),
        links.map(PrototypeLink._read).toList(),
      );
      if (raw.containsKey('alternate')) {
        if (raw['alternate'] case {
          'artwork': String artwork,
          'links': List hotspots,
        }) {
          page._alternate = (
            artwork: artwork,
            links: hotspots.map(PrototypeLink._read).toList(),
          );
        } else {
          throw const FormatException('Invalid alternate layout.');
        }
      }
      return page;
    }
    throw const FormatException('Invalid prototype page.');
  }
}

/// The gallery keeps a small summary per board. Page graphs and drawings are
/// not retained by the gallery, and a card only opens the board by directory.
class PrototypeSummary {
  PrototypeSummary._(PrototypeProject book, this.modified)
    : mode = book.mode,
      directory = book.directory,
      title = book.title,
      width = book.width,
      height = book.height,
      count = book.pages.length,
      startFile = book.artwork(book.start);

  final Directory directory;
  final DateTime modified;
  final String title;
  final int width, height, count;
  final ProjectMode? mode;
  final File startFile;
  String get id => directory.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
  String get pageCount => count == 1 ? '1 page' : '$count pages';
  double get ratio => width / height;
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
  int _version = 1;
  // Null preserves the legacy board's original timeline preferences.
  ProjectMode? _mode;
  ProjectMode? get mode => _mode;
  Future<void> activate(ProjectMode? value) => _edit((draft) {
    draft._mode = value;
  });

  Future<PageBook> comic() => _world != null
      ? throw UnsupportedError('Hybrid views share the native page order.')
      : PageBook.forBoard(
    directory, width, height, [for (final p in pages) p.id], canvasAnchor: _canvas ? anchor : null,
  );
  // The anchor is virtual. The original drawing stays in its gallery folder.
  // Only opt-in sidecars may reference it. A normal board cannot address its parent.
  static const anchor = '00000000000000000000000000000000';
  bool _canvas = false;
  _WorldIndex? _world;
  static Directory views(Directory root) => Directory('${root.path}/canvas-views-v1');
  static Future<PrototypeProject> attach(Directory root, String title, int width, int height) async {
    _size(width,height);
    final dir = views(root);
    if (!await File('${root.path}/sketch.bin').exists()) {
      throw StateError('Save the drawing first.');
    }
    if (await File('${dir.path}/prototype.json').exists()) {
      final board = await open(dir, canvas:true);
      if (board.width!=width || board.height!=height) throw StateError('Page dimensions differ from the original canvas.');
      return board;
    }
    if (await dir.exists()) throw StateError('The view index is missing. Original artwork preserved.');
    final pending=await root.createTemp('.new-views-');
    try {
      final board=PrototypeProject._(pending,title,width,height,anchor,
        [PrototypePage(anchor,'Page 1',Offset.zero,[])]).._canvas=true;
      await board._store.initialize();
      await board._edit((_) {});
      await pending.rename(dir.path);
    } finally {
      if(await pending.exists()) await pending.delete(recursive:true);
    }
    return open(dir,canvas:true);
  }
  final _staged = <GalleryProject>[];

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
    final artworkIds = {...ids};
    _world?.validate(ids);
    final links = <String>{};
    if ((_canvas && !ids.contains(anchor)) || ids.length != pages.length ||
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
      final other = p._alternate;
      if (other != null &&
          (_version != 2 ||
              !_validId.hasMatch(other.artwork) ||
              !artworkIds.add(other.artwork))) {
        throw const FormatException('Invalid or shared alternate artwork.');
      }
      for (final l in p.links.followedBy(other?.links ?? const [])) {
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

  /// Explicit fork. Keep the original package, IDs, frame data and all
  /// companion assets intact. Only the new board gets a new gallery ID.
  static Future<PrototypeProject> sharedCopy(
    Directory root, GalleryProject source, ProjectMode mode, {
    Future<Directory> Function(Directory, String, String)? publish,
    bool Function()? cancelled,
  }) async {
    void check() {
      if (cancelled?.call() ?? false) throw const BoardCopyCancelled();
    }
    check();
    final comic = source.book;
    if (comic?.sharedPages == true || source.mode != null) {
      throw const FormatException('This drawing already belongs to a shared project.');
    }
    await root.create(recursive:true);
    final staging = await root.createTemp('.shared-');
    try {
      final library = GalleryStore(staging);
      await library.initialize();
      final pages = <PrototypePage>[];
      final seen = <String>{};
      int? width, height;
      Future<void> copyPage(Directory from, String id) async {
        check();
        if (!_validId.hasMatch(id) || !seen.add(id) ||
            await FileSystemEntity.type(from.path, followLinks:false) != FileSystemEntityType.directory) {
          throw const FormatException('Invalid source page.');
        }
        final dest = Directory('${staging.path}/projects/$id');
        await _copyTree(from, dest, check, top:true);
        final file = File('${dest.path}/sketch.bin');
        final reader = SketchStore(file);
        final doc = Sketch()..videoDirectory = dest;
        if (!await reader.open(doc) || reader.recoveredBackup ||
            doc.vectorFrames != null || doc.videoEdit != null) {
          throw const FormatException('Shared projects need saved drawing or animation pages without video or standalone SVG timelines.');
        }
        width ??= doc.width;
        height ??= doc.height;
        if (doc.width != width || doc.height != height) {
          throw const FormatException('Shared pages must have matching dimensions.');
        }
        comic?.resolveColors(doc);
        final n = pages.length;
        final title = comic == null ? _name(source.name) : 'Page ${n+1}';
        await File('${dest.path}/name.txt').writeAsString(title, flush:true);
        pages.add(PrototypePage(id,title,Offset(280.0 * (n % 6), 460.0 * (n ~/ 6)),[]));
      }
      if (comic == null) {
        await copyPage(source.directory, source.id);
      } else {
        final index = File('${source.directory.path}/pages.json');
        final before = await index.readAsString();
        await Directory('${staging.path}/order').create();
        await for (final entry in comic.activeEntries) {
          check();
          if (entry is Directory) {
            await copyPage(entry, entry.uri.pathSegments.lastWhere((s)=>s.isNotEmpty));
          } else if (entry is File && entry.path != index.path) {
            await entry.copy('${staging.path}/order/${entry.uri.pathSegments.last}');
          }
        }
        if (before != await index.readAsString()) {
          throw const FormatException('The source changed. Reopen it before copying.');
        }
        await File('${staging.path}/comic-index.json').writeAsString(before,flush:true);
        final copied = await PageBook.open(staging,shared:true);
        if (copied.count != pages.length || copied.currentId != comic.currentId ||
            await copied.idAt(copied.selected) != comic.currentId) {
          throw const FormatException('The comic changed while copying.');
        }
        for (var i=0;i<pages.length;i++) {
          if (await copied.idAt(i) != pages[i].id) throw const FormatException('Invalid page order.');
        }
      }
      check();
      final title = String.fromCharCodes(source.name.runes.take(56));
      final board = PrototypeProject._(staging,'$title · Shared',width!,height!,
          comic?.currentId ?? pages.first.id,pages);
      await board.activate(mode);
      if (mode == ProjectMode.comic) await board.comic();
      await open(staging);
      check();
      final id = PageBook.newId();
      final path = '${root.path}/$id';
      return open(await (publish == null ? staging.rename(path) :
          publish(staging,path,'gallery-prototype:$id')));
    } finally {
      if (await staging.exists()) await staging.delete(recursive:true);
    }
  }

  static Future<void> _copyTree(Directory from, Directory dest, void Function() check, {bool top=false}) async {
    await dest.create();
    await for (final entry in from.list(followLinks:false)) {
      check();
      final name = entry.uri.pathSegments.lastWhere((s)=>s.isNotEmpty);
      if (top && (name == 'opened' || name == 'created' || name == 'name.txt' || name == 'android-replay-cache-v1')) continue;
      final path = '${dest.path}/$name';
      if (entry is File) {
        await entry.copy(path);
      } else if (entry is Directory) {
        await _copyTree(entry,Directory(path),check);
      } else {
        throw const FormatException('A linked file cannot be copied safely.');
      }
    }
  }

  static Future<PrototypeProject> create(
    Directory root,
    String title, {
    int width = 1080,
    int height = 1920,
    Future<Directory> Function(Directory, String, String)? publish,
  }) async {
    _size(width, height);
    final name = _name(title);
    await root.create(recursive: true);
    final staging = await root.createTemp('.prototype-');
    try {
      final project = PrototypeProject._(staging, name, width, height, '', []);
      await project._store.initialize();
      await project.add('Page 1', Offset.zero);
      final id = PageBook.newId();
      final path = '${root.path}/$id';
      return await open(await (publish == null ? staging.rename(path) :
          publish(staging, path, 'gallery-prototype:$id')));
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  static Future<String> _readHeader(File header) async {
    if (await header.length() > _maxBytes) throw _tooLarge;
    return header.readAsString();
  }

  static Future<PrototypeProject> open(Directory directory,{bool canvas=false, bool world=false}) async {
    final text = await _readHeader(File('${directory.path}/prototype.json'));
    final data = jsonDecode(text);
    if (canvas != (data is Map && data['canvasViews']==1)) throw const FormatException('Unexpected canvas index.');
    if (data
        case {
          'version': int version,
          'title': String title,
          'width': int w,
          'height': int h,
          'start': String start,
          'pages': List pages,
        }
        when world ? version == 3 && !canvas : (version == 1 || version == 2) && !data.containsKey('world')) {
      return PrototypeProject._(
          directory,
          title,
          w,
          h,
          start,
          pages.map(PrototypePage._read).toList(),
        )
        .._world = world ? _WorldIndex.read(data['world']) : null
        .._canvas = canvas
        .._published = text
        .._mode = data['activeMode'] == null ? null : ProjectMode.values.byName(data['activeMode'])
        .._version = version
        .._validate();
    }
    throw const FormatException('Unsupported prototype index.');
  }

  static Future<List<PrototypeProject>> list(Directory root) =>
      _scan(root, (project, _) => project);

  static Future<List<PrototypeSummary>> catalog(Directory root) =>
      _scan(root, PrototypeSummary._);

  static Future<List<T>> _scan<T>(
    Directory root,
    T Function(PrototypeProject, DateTime) keep,
  ) async {
    final items = <(DateTime, T)>[];
    if (!await root.exists()) return [];
    await for (final dir in root.list(followLinks: false)) {
      if (dir is! Directory ||
          !_validId.hasMatch(
            dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
          ))
        continue;
      try {
        final project = await open(dir);
        final modified = await project._header.lastModified();
        items.add((modified, keep(project, modified)));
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
    final id = before.id;
    if (!pages.any((p) => p.id == id || p._alternate?.artwork == id)) return;
    final modified = await _file(id).lastModified();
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
    if (_world != null) throw UnsupportedError('Hybrid pages require WorldBook.');
    if (!_validId.hasMatch(id)) throw const FormatException('Invalid page ID.');
    if (_canvas && id==anchor) return File('${directory.parent.path}/sketch.bin');
    return File('${directory.path}/projects/$id/sketch.bin');
  }

  bool hasAlternate(String pageId) => page(pageId)._alternate != null;

  File artwork(String id, {bool alternate = false}) {
    final p = page(id);
    return _file(alternate ? p._requiredAlternate.artwork : p.id);
  }

  List<PrototypeLink> linksFor(String id, {bool alternate = false}) {
    final p = page(id);
    return alternate ? p._requiredAlternate.links : p.links;
  }

  Future<GalleryProject> drawing(String id, {bool alternate = false}) async {
    final file = artwork(id, alternate: alternate);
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
      for (final p in pages) p._draft(),
    ]).._version = _version.._mode = _mode.._canvas = _canvas.._world = _world?.copy();
    try {
      if ((await _header.exists() ? await _readHeader(_header) : null) !=
          _published) {
        throw StateError('This prototype changed. Reopen it before editing.');
      }
      await change(draft);
      draft._validate();
      final text = jsonEncode({
        'version': draft._version,
        if (_canvas) 'canvasViews':1,
        if (draft._world case final world?) 'world':world.json,
        if (draft._mode != null) 'activeMode': draft._mode!.name,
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
      draft._staged.clear();
      _published = text;
      _mode = draft._mode;
      _world = draft._world;
      _version = draft._version;
      title = draft.title;
      start = draft.start;
      final prior = {for (final p in pages) p.id: p};
      pages = [
        for (final p in draft.pages)
          (prior[p.id] ?? p)
            ..title = p.title
            ..position = p.position
            ..links = p.links
            .._alternate = p._alternate,
      ];
    } finally {
      _writing.remove(path);
      // A failed second copy or index write cannot publish a half-page.
      // Only clean up artwork created by this unpublished draft.
      for (final item in draft._staged) {
        try {
          await item.directory.delete(recursive: true);
        } on FileSystemException {
          // Keep the original error and any unreferenced files recoverable.
        }
      }
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<PrototypePage> add(String title, Offset at) async =>
      _insert(_name(title), at);
  Future<PrototypePage> duplicate(String id, Offset at) async =>
      _insert(null, at, source: page(id));

  Future<GalleryProject> _stage(Future<GalleryProject> pending) async {
    final item = await pending;
    _staged.add(item);
    return item;
  }

  // New screens inherit the start screen’s layer order and names for that
  // layout. Edits are local: renaming or removing a layer never mutates ink
  // on another page. A duplicate uses its original drawing instead.
  Future<GalleryProject> _blank(
    String name,
    int w,
    int h, {
    bool alternate = false,
  }) async {
    final useTemplate = pages.isNotEmpty && (!alternate || hasAlternate(start));
    final names = useTemplate
        ? await SketchStore(artwork(start, alternate: alternate))
              .savedLayerNames()
        : const <String>[];
    return _stage(
      _store.create(
        name,
        initializeDrawing: (file) async {
          final doc = Sketch(width: w, height: h);
          for (var i = 0; i < names.length; i++) {
            if (i > 0 && !doc.addLayer())
              throw const FormatException('Could not create the page layers.');
            if (doc.layerName(i) != names[i]) doc.renameLayer(i, names[i]);
          }
          await SketchStore(file).save(doc);
        },
      ),
    );
  }

  Future<void> addAlternate(String id) => _edit((draft) async {
    final p = draft.page(id);
    if (p._alternate != null) {
      throw StateError('This page already has an alternate layout.');
    }
    final asset = await draft._blank(p.title, height, width, alternate: true);
    p._alternate = (artwork: asset.id, links: <PrototypeLink>[]);
    draft._version = 2;
  });

  Future<PrototypePage> _insert(
    String? name,
    Offset at, {
    PrototypePage? source,
  }) async {
    if (_canvas && source?.id==anchor) throw StateError('Cannot duplicate the canvas into itself.');
    late PrototypePage added;
    await _edit((draft) async {
      final item = source == null
          ? await draft._blank(name!, width, height)
          : await draft._stage(_store.duplicate(await drawing(source.id)));
      List<PrototypeLink> copyLinks(List<PrototypeLink> links) => [
        for (final link in links)
          PrototypeLink(
            PageBook.newId(),
            link.target == source?.id ? item.id : link.target,
            link.rect,
          ),
      ];
      added = PrototypePage(
        item.id,
        item.name,
        at,
        copyLinks(source?.links ?? const []),
      );
      if (source != null && source._alternate != null) {
        final original = await drawing(source.id, alternate: true);
        final other = await draft._stage(_store.duplicate(original));
        added._alternate = (
          artwork: other.id,
          links: copyLinks(source._requiredAlternate.links),
        );
      }
      if (draft.pages.isEmpty) draft.start = item.id;
      draft.pages.add(added);
    });
    return added;
  }

  Future<List<GalleryProject>> _drawings(String id) async => [
    await drawing(id),
    if (hasAlternate(id)) await drawing(id, alternate: true),
  ];

  Future<void> remove(String id) async {
    if (_canvas && id==anchor) throw StateError('Keep the original drawing.');
    if (pages.length == 1) throw StateError('Keep at least one page.');
    final items = await _drawings(id);
    await _edit((draft) {
      draft.pages.removeWhere((p) => p.id == id);
      for (final p in draft.pages) {
        p.links.removeWhere((l) => l.target == id);
        p._alternate?.links.removeWhere((l) => l.target == id);
      }
      if (draft.start == id) draft.start = draft.pages.first.id;
    });
    // Retire both assets independently. A locked file or trash collision
    // must not leave the UI on an already removed logical page.
    for (final item in items) {
      try {
        await _store.move(item, toTrash: true);
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
  }

  Future<void> rename(String id, String title) async {
    final name = _name(title);
    final items = _canvas && id==anchor ? <GalleryProject>[] : await _drawings(id);
    await _edit((draft) {
      draft.page(id).title = name;
    });
    for (final item in items) {
      await _store.rename(item, name);
    }
  }

  Future<void> renameProject(String title) => _edit((d) {
    d.title = _name(title);
  });

  // Two screens across makes short stories readable on portrait phones.
  static Offset slot(int i) => Offset(252.0 * (i % 2), 288.0 * (i ~/ 2));

  // Older shared Hybrid documents gave all pages the same origin.
  // A deterministic fallback keeps the same cards in place across reorders.
  // Leave the original positions on disk until an explicit board move.
  Map<String, Offset> get resolvedOrigins {
    if (_world == null) return const {};
    final atOrigin = pages.where((p) => p.position == Offset.zero).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (atOrigin.length < 2) return const {};
    final occupied = pages.map((p) => p.position).toSet();
    final result = <String, Offset>{};
    var i = 1;
    for (final p in atOrigin.skip(1)) {
      while (!occupied.add(slot(i))) {
        i++;
      }
      result[p.id] = slot(i++);
    }
    return result;
  }

  Offset get nextScreen {
    final occupied = <int>{};
    // A manually positioned card can overlap at most two grid positions
    // along either axis. Avoid a quadratic scan when the story is long.
    void reserve(Offset at) {
      final row = (at.dy / 288).floor();
      final bounds = (at & const Size(200, 236)).inflate(8);
      for (var i = row * 2; i < row * 2 + 4; i++) {
        if (i >= 0 && bounds.overlaps(slot(i) & const Size(200, 236))) {
          occupied.add(i);
        }
      }
    }

    for (final p in pages) {
      reserve(p.position);
    }
    for (final p in resolvedOrigins.values) {
      reserve(p);
    }
    var i = 0;
    while (occupied.contains(i)) {
      i++;
    }
    return slot(i);
  }

  Future<void> move(
    String id,
    Offset at, {
    Map<String, Offset> resolved = const {},
  }) => _edit((d) {
    for (final p in d.pages) {
      if (resolved.containsKey(p.id)) p.position = resolved[p.id]!;
    }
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
    bool alternate = false,
  }) => _edit((d) {
    final links = d.linksFor(from, alternate: alternate);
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

  Future<void> removeLink(
    String from,
    String linkId, {
    bool alternate = false,
  }) => _edit((d) {
    final links = d.linksFor(from, alternate: alternate);
    links.remove(links.firstWhere((l) => l.id == linkId));
  });

  String? targetAt(String pageId, Offset normalized, {bool alternate = false}) {
    for (final link in linksFor(pageId, alternate: alternate).reversed) {
      if (link.rect.contains(normalized)) return link.target;
    }
    return null;
  }
}
