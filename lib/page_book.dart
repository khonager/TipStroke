import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'sketch.dart';
import 'sketch_store.dart';

enum PageLayout {
  right('Left to right'),
  left('Right to left'),
  down('Top to bottom');

  const PageLayout(this.label);
  final String label;
}

typedef BookColor = ({String name, int rgb});
typedef _Block = ({String id, int count});

/// Page order is split into immutable blocks. Opening the desk or jumping to
/// a page reads at most one block of IDs in addition to the compact header.
class PageBook {
  PageBook._(this.directory);
  final Directory directory;
  late PageLayout layout;
  late int width, height, selected;
  late String currentId;
  late List<_Block> _blocks;
  final colors = <String, BookColor>{};
  String paletteRevision = 'initial';
  String _published = '';
  String _savedPalette = 'initial';
  bool get paletteDirty => paletteRevision != _savedPalette;
  final _cache = <String, List<String>>{};
  static final _random = Random.secure();
  static String newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  static final _valid = RegExp(r'^[a-f0-9]{32}$');
  static String _id(dynamic id) {
    if (id is! String || !_valid.hasMatch(id))
      throw const FormatException('Invalid page ID.');
    return id;
  }

  bool _shared = false;
  String? _canvasAnchor;
  Iterable<File> get publishedOrder => _blocks.map((b) => _blockFile(b.id));
  bool get sharedPages => _shared;
  File get _header => File('${directory.path}/${sharedPages ? 'comic-index' : 'pages'}.json');
  File _blockFile(String id) => File('${directory.path}/order/${_id(id)}');
  Directory folder(String id) => id == _canvasAnchor ? directory.parent :
      Directory('${directory.path}/${sharedPages ? 'projects' : 'pages'}/${_id(id)}');
  File artwork(String id) => File('${folder(id).path}/sketch.bin');
  int get count => _blocks.fold(0, (n, b) => n + b.count);

  static Future<PageBook> create(
    Directory root,
    int w,
    int h,
    PageLayout direction,
  ) async {
    final book = PageBook._(root)
      ..layout = direction
      ..width = w
      ..height = h
      ..selected = 0
      ..currentId = newId();
    await Directory('${root.path}/order').create(recursive: true);
    await book._blank(book.currentId);
    book._blocks = [
      await book._writeBlock([book.currentId]),
    ];
    await book.save();
    return book;
  }

  Future<void> _blank(String id) async {
    await folder(id).create(recursive: true);
    await SketchStore(artwork(id)).save(Sketch(width: width, height: height));
  }

  // A board owns page lifetime. Comic mode owns its reading order, layout
  // and shared palette only. Alternate layouts never enter this list.
  static Future<PageBook> forBoard(Directory root, int width, int height, List<String> pages, {String? canvasAnchor}) async {
    final live = pages.map(_id).toSet();
    if (live.isEmpty || live.length != pages.length) throw const FormatException('Invalid board pages.');
    final fresh = PageBook._(root).._shared = true;
    final existing = await fresh._header.exists();
    final book = existing ? await open(root, shared: true) : (fresh
      ..width = width ..height = height ..layout = PageLayout.right
      ..currentId = pages.first ..selected = 0 .._blocks = []);
    book._canvasAnchor = canvasAnchor;
    if (book.width != width || book.height != height) {
      throw const FormatException('Comic page dimensions changed.');
    }
    final old = <String>[];
    for (final block in book._blocks) {
      old.addAll(await book._readBlock(block));
    }
    if (existing && (old[book.selected] != book.currentId || old.toSet().length != old.length)) {
      throw const FormatException('Invalid comic page order.');
    }
    final wanted = [for (final id in old) if (live.remove(id)) id, ...live];
    if (existing && wanted.length == old.length && wanted.indexed.every((e) => e.$2 == old[e.$1])) return book;
    await Directory('${root.path}/order').create(recursive: true);
    book._blocks = [
      for (int i = 0; i < wanted.length; i += 128)
        await book._writeBlock(wanted.sublist(i, min(i + 128, wanted.length))),
    ];
    book.selected = max(0, wanted.indexOf(book.currentId));
    book.currentId = wanted[book.selected];
    await book.save();
    return book;
  }

  static Future<PageBook> open(Directory root, {bool shared = false}) async {
    final b = PageBook._(root).._shared = shared;
    b._published = await b._header.readAsString();
    final data = jsonDecode(b._published);
    if (data['version'] != 1)
      throw const FormatException('Unsupported multi-page project.');
    b.layout = PageLayout.values.byName(data['layout']);
    b.width = data['width'];
    b.height = data['height'];
    b.selected = data['selected'];
    b.currentId = _id(data['current']);
    b._blocks = [
      for (final item in data['order'])
        (id: _id(item[0]), count: item[1] as int),
    ];
    if (b._blocks.any((v) => v.count < 1 || v.count > 128) ||
        b.selected < 0 ||
        b.selected >= b.count ||
        b.width < 1 ||
        b.width > 8192 ||
        b.height < 1 ||
        b.height > 8192) {
      throw const FormatException('Invalid page index.');
    }
    b.paletteRevision = data['paletteRevision'] == 'initial'
        ? 'initial'
        : _id(data['paletteRevision']);
    b._savedPalette = b.paletteRevision;
    for (final entry in (data['colors'] as Map).entries) {
      final rgb = entry.value[1] as int;
      if (rgb < 0xff000000 || rgb > 0xffffffff)
        throw const FormatException('Invalid project color.');
      b.colors[_id(entry.key)] = (name: entry.value[0] as String, rgb: rgb);
    }
    return b;
  }

  ({int block, int offset}) _locate(int index) {
    RangeError.checkValidIndex(index, this, 'page', count);
    for (var i = 0; i < _blocks.length; i++) {
      if (index < _blocks[i].count) return (block: i, offset: index);
      index -= _blocks[i].count;
    }
    throw StateError('Missing page.');
  }

  Future<List<String>> _readBlock(_Block block) async {
    final cached = _cache[block.id];
    if (cached != null) return cached;
    final data = (jsonDecode(await _blockFile(block.id).readAsString()) as List)
        .map(_id)
        .toList();
    if (data.length != block.count)
      throw const FormatException('Damaged page index.');
    if (_cache.length >= 8) _cache.remove(_cache.keys.first);
    return _cache[block.id] = data;
  }

  Future<String> idAt(int index) async {
    final p = _locate(index);
    return (await _readBlock(_blocks[p.block]))[p.offset];
  }

  Future<int> indexOf(String id) async {
    int index = 0;
    for (final block in _blocks) {
      final offset = (await _readBlock(block)).indexOf(id);
      if (offset >= 0) return index + offset;
      index += block.count;
    }
    throw StateError('The page is no longer in the project.');
  }

  Future<_Block> _writeBlock(List<String> ids) async {
    final id = newId();
    await _blockFile(id).writeAsString(jsonEncode(ids), flush: true);
    return (id: id, count: ids.length);
  }

  // Serialize publication across editor instances and reject stale writers.
  static final _writes = <String, Future<void>>{};
  Future<void> save() async {
    final path = _header.path;
    final palette = paletteRevision;
    final next = jsonEncode({
      'version': 1,
      'layout': layout.name,
      'width': width,
      'height': height,
      'selected': selected,
      'current': currentId,
      'order': [
        for (final b in _blocks) [b.id, b.count],
      ],
      'paletteRevision': paletteRevision,
      'colors': {
        for (final e in colors.entries) e.key: [e.value.name, e.value.rgb],
      },
    });
    final prior = _writes[path];
    final write = () async {
      if (prior != null) await prior.catchError((Object _) {});
      if (next == _published) return;
      if ((await _header.exists() ? await _header.readAsString() : '') !=
          _published) {
        throw StateError('This multi-page project changed in another editor.');
      }
      final tmp = File('$path.${newId()}.tmp');
      try {
        await tmp.writeAsString(next, flush: true);
        await tmp.rename(path);
        _published = next;
        _savedPalette = palette;
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    }();
    _writes[path] = write;
    try {
      await write;
    } finally {
      if (identical(_writes[path], write)) _writes.remove(path);
    }
  }

  void resolveColors(Sketch doc) {
    for (var i = 0; i < doc.layerCount; i++) {
      final id = doc.pageColorId(i);
      if (id != null && !colors.containsKey(id))
        throw const FormatException('Missing project color.');
    }
    doc.resolvePageColors({for (final e in colors.entries) e.key: e.value.rgb});
  }

  void setColor(String id, BookColor color) {
    colors[id] = color;
    paletteRevision = newId();
  }

  Future<void> select(int index) async {
    final id = await idAt(index);
    final old = (selected, currentId);
    selected = index;
    currentId = id;
    try {
      await save();
    } catch (_) {
      selected = old.$1;
      currentId = old.$2;
      rethrow;
    }
  }

  Future<void> _splice(int index, String? insert) async {
    final p = _locate(min(index, count - 1));
    final ids = [...await _readBlock(_blocks[p.block])];
    if (insert == null) {
      ids.removeAt(p.offset);
    } else {
      ids.insert(index == count ? ids.length : p.offset, insert);
    }
    final replacement = <_Block>[];
    if (ids.length > 128)
      replacement.add(await _writeBlock(ids.sublist(0, 64)));
    if (ids.isNotEmpty)
      replacement.add(
        await _writeBlock(ids.length > 128 ? ids.sublist(64) : ids),
      );
    _blocks.replaceRange(p.block, p.block + 1, replacement);
  }

  final _history =
      <
        ({
          List<_Block> blocks,
          int page,
          String id,
          String action,
          String? inserted,
        })
      >[];
  final _retiredBlocks = <String>{};
  final _retiredPages = <String>{};

  Future<void> _releaseRetired() async {
    final live = {
      for (final b in _blocks) b.id,
      for (final state in _history)
        for (final b in state.blocks) b.id,
    };
    final blocks = _retiredBlocks.difference(live);
    for (final id in blocks) {
      final file = _blockFile(id);
      if (await file.exists()) await file.delete();
      _retiredBlocks.remove(id);
      _cache.remove(id);
    }
    for (final id in [..._retiredPages]) {
      final dir = folder(id);
      if (await dir.exists()) await dir.delete(recursive: true);
      _retiredPages.remove(id);
    }
  }

  Future<void> finishSession() async {
    for (final state in _history) {
      if (state.action == 'delete') _retiredPages.add(state.id);
    }
    _history.clear();
    await _releaseRetired();
  }

  bool get canUndoOrder => _history.isNotEmpty;
  String? lastRemoved;
  Future<void> edit(String action, {int? destination, List<int>? order}) async {
    if (sharedPages && !const {'arrange','move','undo'}.contains(action)) {
      throw StateError('Manage shared pages in the storyboard.');
    }
    lastRemoved=null;
    String? newPage;
    String? removed;
    final before = (blocks: [..._blocks], page: selected, id: currentId);
    try {
      if (action == 'undo') {
        final prev = _history.last;
        removed=prev.inserted;
        _blocks = [...prev.blocks];
        selected = prev.page;
        currentId = prev.id;
      } else if (action == 'add' || action == 'duplicate') {
        final id = newPage = newId();
        if (action == 'duplicate') {
          await copyPageDirectory(folder(currentId), folder(id));
        } else {
          await _blank(id);
        }
        await _splice(selected + 1, id);
        selected++;
        currentId = id;
      } else if (action == 'delete' && count > 1) {
        removed=currentId;
        await _splice(selected, null);
        selected = min(selected, count - 1);
        currentId = await idAt(selected);
      } else if (action == 'arrange' && order != null) {
        final length = count;
        if (order.length != length || order.toSet().length != length ||
            order.any((index) => index < 0 || index >= length)) {
          throw ArgumentError('Invalid page order');
        }
        // Only rewrite changed index blocks. Artwork and page IDs stay put.
        var start = 0;
        for (final (i, block) in before.blocks.indexed) {
          final end = start + block.count;
          final indexes = order.sublist(start, end);
          if (indexes.indexed.any((pair) => pair.$2 != start + pair.$1)) {
            final ids = <String>[];
            for (final index in indexes) {
              final pos = _locate(index);
              ids.add((await _readBlock(before.blocks[pos.block]))[pos.offset]);
            }
            _blocks[i] = await _writeBlock(ids);
          }
          start = end;
        }
        selected = order.indexOf(selected);
      } else if (action == 'move' &&
          destination != null &&
          destination != selected) {
        RangeError.checkValidIndex(destination, this, 'destination', count);
        await _splice(selected, null);
        await _splice(destination, currentId);
        selected = destination;
      } else {
        return;
      }
      await save();
      lastRemoved=removed;
      final live={for(final b in _blocks)b.id};
      _retiredBlocks.addAll(before.blocks.map((b)=>b.id).where((id)=>!live.contains(id)));
      if (action == 'undo') {
        final state = _history.removeLast();
        if (state.inserted case final id?) _retiredPages.add(id);
      } else {
        _history.add((
          blocks: before.blocks,
          id: before.id,
          page: before.page,
          action: action,
          inserted: action == 'add' || action == 'duplicate' ? currentId : null,
        ));
        if (_history.length > 20) {
          final expired = _history.removeAt(0);
          if (expired.action == 'delete') _retiredPages.add(expired.id);
        }
      }
    } catch (_) {
      if (newPage!=null) _retiredPages.add(newPage);
      if(action!='undo'){
        final old={for(final b in before.blocks)b.id};
        _retiredBlocks.addAll(_blocks.map((b)=>b.id).where((id)=>!old.contains(id)));
      }
      _blocks = before.blocks;
      selected = before.page;
      currentId = before.id;
      try {await _releaseRetired();} on FileSystemException {}
      rethrow;
    }
    // Publication has succeeded. Reclaiming unused files can be retried on exit.
    try {
      await _releaseRetired();
    } on FileSystemException {}
  }

  Future<void> copyPublishedTo(
    Directory destination, {
    bool validate = false,
  }) async {
    if (await idAt(selected) != currentId)
      throw const FormatException('Invalid selected page.');
    final seen = <String>{};
    await for (final entry in activeEntries) {
      final path =
          '${destination.path}/${entry.path.substring(directory.path.length + 1)}';
      if (entry is File) {
        await File(path).parent.create(recursive: true);
        await entry.copy(path);
      } else if (entry is Directory) {
        if (!seen.add(entry.path))
          throw const FormatException('Repeated page in index.');
        if (validate) {
          final page = Sketch();
          if (!await SketchStore(File('${entry.path}/sketch.bin')).open(page)) {
            throw const FormatException('Missing page artwork.');
          }
          resolveColors(page);
        }
        await copyPageDirectory(entry, Directory(path));
      }
    }
  }

  /// Enumerate authoritative data only. Unpublished blocks and deleted pages
  /// are excluded from portable copies.
  Stream<FileSystemEntity> get activeEntries async* {
    if (sharedPages) throw StateError('Export a shared page as artwork.');
    yield _header;
    for (final block in _blocks) {
      yield _blockFile(block.id);
      for (final id in await _readBlock(block)) {
        yield folder(id);
      }
    }
  }
}

Future<void> copyPageDirectory(Directory from, Directory to) async {
  await to.create(recursive: true);
  await for (final e in from.list(followLinks: false)) {
    final name = e.uri.pathSegments.lastWhere((p) => p.isNotEmpty);
    final path = '${to.path}/$name';
    if (e is Directory) await copyPageDirectory(e, Directory(path));
    if (e is File) await e.copy(path);
  }
}
