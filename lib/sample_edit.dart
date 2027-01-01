part of 'gallery_store.dart';

/// An unpublished drawing uses its final, unique directory from the outset.
/// Name publication is the gallery's commit point. Neither the editor, video
/// references, replay store nor page history has to change paths mid-stroke.
class SampleEdit {
  SampleEdit._(this.directory, this.title, this.baseline);

  final Directory directory;
  final String title, baseline;
  bool _published = false;
  final _writes = <Future<void>>{};
  static final _active = <String, SampleEdit>{};
  static const _marker = '.sample-view-v1';
  File get _name => File('${directory.path}/name.txt');
  File get _view => File('${directory.path}/$_marker');

  static bool isViewing(Directory directory) => _active.containsKey(directory.absolute.path);

  static SketchStore storeFor(File file, PageBook? book) {
    final session = _active[(book?.directory ?? file.parent).absolute.path];
    if (session == null) return SketchStore(file);
    return _SampleStore(file, session);
  }

  static String titleFor(SketchStore? store, String title) =>
      store is _SampleStore && store.session._published
      ? store.session.title
      : title;

  static Future<void> afterPageChange(PageBook book) async {
    final session = _active[book.directory.absolute.path];
    if (session != null) await session._check();
  }

  /// A page turn updates selected/current only. Order, layout, palette and
  /// published page revisions are content, including all animation cels.
  static Future<String> _identity(Directory dir) async {
    final pages = File('${dir.path}/pages.json');
    if (!await pages.exists()) {
      final info = await galleryManifest(File('${dir.path}/sketch.bin'));
      if (info.revision.isEmpty)
        throw const FormatException('Missing sample artwork.');
      return info.revision;
    }
    final data = jsonDecode(await pages.readAsString()) as Map
      ..remove('selected')
      ..remove('current');
    final book = await PageBook.open(dir);
    final revisions = <String>[];
    for (var index = 0; index < book.count; index++) {
      final info = await galleryManifest(book.artwork(await book.idAt(index)));
      if (info.revision.isEmpty)
        throw const FormatException('Missing sample page.');
      revisions.add(info.revision);
    }
    return jsonEncode([data, revisions]);
  }

  Future<void> _check() async {
    if (!_published && await _identity(directory) != baseline) await _publish();
  }

  Future<void>? _publication;
  Future<void> _publish() async {
    if (_published) return;
    if (_publication != null) return _publication!;
    final work = _installName();
    _publication = work;
    try {
      await work;
    } finally {
      _publication = null;
    }
  }

  Future<void> _installName() async {
    final staging = File('${directory.path}/.sample-name');
    await staging.writeAsString(title, flush: true);
    await staging.rename(_name.path);
    _published = true;
    try {
      await _view.delete();
    } on FileSystemException {
      // An optional marker can never supersede the published name.
    }
  }

  /// Recovery only applies to our own unpublished sessions. In particular,
  /// an interruption after the atomic sketch save but before the name rename
  /// must not strand the user's work outside the gallery.
  static Future<bool> _recover(Directory dir) async {
    if (_active.containsKey(dir.absolute.path)) return false;
    final marker = File('${dir.path}/$_marker');
    if (!await marker.exists()) return false;
    try {
      final data = jsonDecode(await marker.readAsString());
      if (data case {
        'id': String id,
        'title': String title,
        'baseline': String before,
      }) {
        if (id != dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty) ||
            !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
            title.isEmpty ||
            title.length > 120 ||
            before.isEmpty)
          return false;
        final session = SampleEdit._(dir, title, before);
        await session._check();
        return session._published;
      }
    } on Exception {
      // Leave an unreadable or incomplete session intact for later recovery.
    }
    return false;
  }

  static Future<GalleryProject?> run(
    GalleryStore store,
    String sampleName,
    Future<void> Function(GalleryProject) show, {
    required GalleryProject? cached,
    required Future<void> Function(File) initialize,
  }) async {
    final id = store._id();
    final temp = await store._projects.createTemp('.creating-');
    final directory = Directory('${store._projects.path}/$id');
    final title = store._clean(
      '${sampleName.substring(0, min(115, sampleName.length))} copy',
    );
    final SampleEdit session;
    try {
      if (cached == null) {
        await initialize(File('${temp.path}/sketch.bin'));
      } else if (cached.book case final book?) {
        await book.copyPublishedTo(temp);
      } else {
        await store._copy(cached.directory, temp);
        await File('${temp.path}/name.txt').delete();
      }
      final baseline = await _identity(temp);
      await File('${temp.path}/created').writeAsString('', flush: true);
      await File('${temp.path}/$_marker').writeAsString(
        jsonEncode({'id': id, 'title': title, 'baseline': baseline}),
        flush: true,
      );
      await temp.rename(directory.path);
      session = SampleEdit._(directory, title, baseline);
    } finally {
      if (await temp.exists()) await temp.delete(recursive: true);
    }
    final key = directory.absolute.path;
    _active[key] = session;
    try {
      await show(await store.readProject(directory, previewTitle: sampleName));
    } finally {
      try {
        // The route normally drains its saves. Also handle forced dismissal
        // while a save or a page transaction was finishing.
        await Future.wait(session._writes);
        await session._check();
        if (!session._published && !await session._name.exists()) {
          await directory.delete(recursive: true);
        }
      } finally {
        _active.remove(key);
      }
    }
    return session._published ? await store.readProject(directory) : null;
  }
}

/// The ordinary editor also saves on selection changes. Never publish those
/// as edits. VectorTools generates a fresh cover Sketch on real SVG edits.
final class _SampleStore extends SketchStore {
  _SampleStore(super.file, this.session);

  final SampleEdit session;
  Sketch? _document;
  int? _revision;

  @override
  Future<bool> open(Sketch doc) async {
    final found = await super.open(doc);
    _document = doc;
    _revision = doc.artworkRevision;
    return found;
  }

  @override
  Future<void> save(Sketch doc) {
    if (!session._published &&
        identical(doc, _document) &&
        _revision == doc.artworkRevision) {
      return Future.value();
    }
    final work = super.save(doc).then((_) => session._publish());
    session._writes.add(work);
    return work.whenComplete(() => session._writes.remove(work));
  }
}
