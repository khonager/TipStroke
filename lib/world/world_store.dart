part of 'world_book.dart';

/// An abandoned edit never publishes an incomplete checkpoint.
class WorldCancelled implements Exception {
  const WorldCancelled();
  @override
  String toString() => 'World edit cancelled';
}

String _hash(List<int> bytes) => sha256.convert(bytes).toString();
final _validId = RegExp(r'^[a-f0-9]{64}$');
String _valid(Object? id) {
  if (id is! String || !_validId.hasMatch(id))
    throw const FormatException('Invalid object reference');
  return id;
}

typedef _Doc = Map<String, dynamic>;

/// The resident part of an action is only a spatial stub. Point streams,
/// brush definitions, prior logo versions and tile deltas live on disk.
class _Step {
  _Step(this.hash, _Doc m)
    : kind = m['kind'],
      name = m['name'],
      bounds = Rect.fromLTRB(
        (m['box'][0] as num).toDouble(),
        (m['box'][1] as num).toDouble(),
        (m['box'][2] as num).toDouble(),
        (m['box'][3] as num).toDouble(),
      ) {
    if (!bounds.isFinite ||
        bounds.isEmpty ||
        !const ['line', 'wash', 'logo', 'edit'].contains(kind)) {
      throw const FormatException('Invalid step');
    }
  }
  final String hash, kind;
  final String? name;
  final Rect bounds;
}

class _Disk {
  _Disk(this.root, this.cap, this.onStage, this.adaptive);
  _Adaptive? adaptive;
  final Directory root;
  final int cap;
  final void Function(String)? onStage;
  final records = <_Step>[];
  final logoRefs = <String, String>{};
  final refs = <_Cell, String>{};
  final cache = LinkedHashMap<String, Uint32List>();
  final _ids = <_Cell, int>{};
  final _keys = <int, _Cell>{};
  final index = WorldIndex();
  int _next = 0, peak = 0, generation = 0, cursor = 0;
  String? warning;
  int _slot = 1;
  static final _acquired = <String>{};
  late final String _path;
  RandomAccessFile? _lock;
  final _codec = ZLibCodec(level: 1);
  // Track only objects first created in our active transaction. A rollback
  // never removes an existing file, a valid prior version or shared brush.
  Set<String>? _created;
  bool _publishing = false;

  bool inspecting = false;
  int remaining = 12 << 20;
  static Future<_Disk> open(
    Directory dir,
    int cap,
    void Function(String)? hook,
    bool adaptive,
  ) async {
    if (cap <= 0) throw ArgumentError.value(cap);
    final folder = Directory(
      '${dir.path}/${adaptive ? 'tip-world-adaptive-1' : 'tip-world-lab-1'}',
    );
    final other = Directory(
      '${dir.path}/${adaptive ? 'tip-world-lab-1' : 'tip-world-adaptive-1'}',
    );
    if (await other.exists())
      throw const FormatException(
        'This drawing needs its original Hybrid renderer',
      );
    await folder.create(recursive: true);
    final disk = _Disk(folder, cap, hook, adaptive ? _Adaptive() : null);
    disk._path = await folder.resolveSymbolicLinks();
    if (!_acquired.add(disk._path))
      throw StateError('World document already open');
    try {
      disk._lock = await disk._file('writer.lock').open(mode: FileMode.append);
      await disk._lock!.lock(FileLock.exclusive);
      await disk._recover();
      return disk;
    } catch (_) {
      await disk.release();
      rethrow;
    }
  }

  Future<void> release() async {
    try {
      await _lock?.close();
    } finally {
      if (!inspecting) _acquired.remove(_path);
      _lock = null;
      adaptive?.clear();
      cache.clear();
      _sources.clear();
    }
  }

  File _file(String name) => File('$_path/$name');
  File _object(String hash) => _file('${_valid(hash)}.obj');
  Future<List<int>> _bytes(String id) async {
    if (inspecting && (remaining -= await _object(id).length()) < 0) {
      throw const FormatException('Gallery inspection budget');
    }
    final bytes = await _object(id).readAsBytes();
    if (_hash(bytes) != id) throw FormatException('Damaged object $id');
    return bytes;
  }

  Future<_Doc> _json(String hash) async =>
      jsonDecode(utf8.decode(await _bytes(hash))) as _Doc;
  // Immutable objects are flushed and closed before a root ever points
  // at them. Scratch files have no authority on restart.
  Future<void> _replace(
    File target,
    List<int> bytes, {
    void Function()? beforeRename,
  }) async {
    final tmp = _file('write.part');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      beforeRename?.call();
      await tmp.rename(target.path);
    } catch (_) {
      try {
        await tmp.delete();
      } on FileSystemException {
        /* Unpublished orphan. */
      }
      rethrow;
    }
  }

  Future<String> _put(List<int> data, {bool repair = false}) async {
    final id = _hash(data), f = _object(id);
    if (!await f.exists()) {
      await _replace(f, data);
      _created?.add(id);
    } else if (repair) {
      if (_hash(await f.readAsBytes()) != id) await _replace(f, data);
    } else {
      // Never link to a broken object just because its name was present.
      await _bytes(id);
    }
    return id;
  }

  Future<String> _store(_Doc m) => _put(utf8.encode(jsonEncode(m)));

  Future<void> _publish({
    required String? tip,
    required int depth,
    required int position,
    required void Function() guard,
  }) async {
    final seq = generation + 1, slot = 1 - _slot;
    final body = jsonEncode({
      'format': adaptive == null ? 1 : 2,
      'seq': seq,
      'tip': tip,
      'depth': depth,
      'position': position,
    });
    final bytes = utf8.encode(jsonEncode([body, _hash(utf8.encode(body))]));
    await _replace(
      _file('head-$slot.json'),
      bytes,
      beforeRename: () {
        onStage?.call('headFlushed');
        guard();
        _publishing = true;
      },
    );
    generation = seq;
    _slot = slot;
    cursor = position;
  }

  Future<void> _recover() async {
    final heads = <(int, _Doc)>[];
    bool found = false;
    for (int i = 0; i < 2; i++) {
      final file = _file('head-$i.json');
      if (!await file.exists()) continue;
      found = true;
      try {
        final row = jsonDecode(await file.readAsString());
        if (_hash(utf8.encode(row[0])) != row[1]) throw const FormatException();
        final data = jsonDecode(row[0]) as _Doc;
        if (data['format'] != (adaptive == null ? 1 : 2) ||
            data['seq'] is! int ||
            data['depth'] is! int ||
            data['position'] is! int)
          throw const FormatException();
        heads.add((i, data));
      } on FileSystemException {
        rethrow;
      } catch (_) {
        warning = 'Discarded damaged checkpoint header';
      }
    }
    if (inspecting && (!found || heads.any((h) => h.$2['depth'] > 256))) {
      throw const FormatException('No compact gallery checkpoint');
    }
    if (!found) {
      // Missing both roots in a non-empty world must not silently make an
      // empty replacement for a real drawing.
      if (await root.list().any((f) => f.path.endsWith('.obj')))
        throw const FormatException('Missing world checkpoint');
      await _publish(tip: null, depth: 0, position: 0, guard: () {});
      return;
    }
    heads.sort((a, b) => (b.$2['seq'] as int).compareTo(a.$2['seq'] as int));
    for (final (slot, head) in heads) {
      try {
        final int limit = head['depth'], pos = head['position'];
        if (pos < 0 || pos > limit)
          throw const FormatException('Invalid cursor');
        final chain = <_Step>[];
        String? id = head['tip'];
        for (int i = limit; i > 0; i--) {
          final node = await _json(_valid(id));
          if (node['at'] != i)
            throw const FormatException('Broken history link');
          final step = _Step(id!, node);
          // Check the source, but page in derived pigment only on demand.
          final src = await _json(_valid(node['src']));
          if (step.kind == 'wash') await _bytes(_valid(src['recipe']));
          chain.add(step);
          id = node['parent'];
        }
        if (id != null) throw const FormatException('Truncated history');
        final staged = <_Cell, String>{};
        final logos = <String, String>{};
        final recovered = adaptive == null ? null : _Adaptive();
        for (final step in chain.reversed.take(pos)) {
          final node = await _json(step.hash);
          _reduce(node, true, staged, logos);
          recovered?.install(node, true);
        }
        adaptive = recovered;
        records.addAll(chain.reversed);
        refs.addAll(staged);
        logoRefs.addAll(logos);
        _slot = slot;
        generation = head['seq'];
        cursor = pos;
        return;
      } on FileSystemException catch (e) {
        if (e.osError?.errorCode != 2) rethrow;
        warning = 'Missing command. Reopened the preceding checkpoint';
      } catch (_) {
        warning = 'Damaged command. Reopened the preceding checkpoint';
      }
    }
    throw const FormatException(
      'Cannot recover either world checkpoint. Originals preserved.',
    );
  }

  void mount(WorldBook book) {
    for (final key in refs.keys) {
      _track(key);
    }
    for (int i = 0; i < cursor; i++) {
      final step = records[i];
      if (step.kind == 'line' || step.kind == 'logo')
        book._index.add(i, step.bounds);
    }
    book._position = cursor;
  }

  _Cell cellAt(int id) => _keys[id]!;
  void _track(_Cell key) {
    if (!refs.containsKey(key)) {
      final id = _ids.remove(key);
      if (id != null) {
        _keys.remove(id);
        index.remove(id);
      }
    } else if (!_ids.containsKey(key)) {
      final id = _next++;
      _ids[key] = id;
      _keys[id] = key;
      index.add(
        id,
        Rect.fromLTWH(
          key.$1 * _side.toDouble(),
          key.$2 * _side.toDouble(),
          _side.toDouble(),
          _side.toDouble(),
        ),
      );
    }
  }

  void _reduce(
    _Doc node,
    bool forward,
    Map<_Cell, String> map,
    Map<String, String> logos, {
    bool active = false,
  }) {
    for (final d in node['tiles']) {
      final key = (d[0] as int, d[1] as int);
      final String? ref = d[forward ? 3 : 2];
      if (ref == null) {
        map.remove(key);
      } else {
        map[key] = _valid(ref);
      }
      if (active) _track(key);
    }
    if (node['name'] != null) {
      final name = node['name'] as String;
      final String? ref = node[forward ? 'src' : 'before'];
      if (ref == null) {
        logos.remove(name);
      } else {
        logos[name] = _valid(ref);
      }
    }
  }

  void _install(WorldBook book, int i, _Step step, _Doc node, bool forward) {
    _reduce(node, forward, refs, logoRefs, active: true);
    adaptive?.install(node, forward);
    if (step.name != null) _sources.remove(step.name);
    if (step.kind == 'line' || step.kind == 'logo') {
      if (forward) {
        book._index.add(i, step.bounds);
      } else {
        book._index.remove(i);
      }
    }
    book._position = cursor;
    book._invalidate(step.bounds, wet: step.kind == 'wash');
  }

  Future<Uint32List?> read(_Cell key) => _pixels(refs[key]);
  Future<Uint32List?> _pixels(String? hash) async {
    if (hash == null) return null;
    var tile = cache.remove(hash);
    if (tile == null) {
      final decoded = _codec.decode(await _bytes(hash));
      if (decoded.length != Sketch.tilePixels * 4)
        throw const FormatException('Invalid tile');
      tile = Uint32List.sublistView(
        decoded is Uint8List ? decoded : Uint8List.fromList(decoded),
      );
    }
    _remember(hash, tile);
    return tile;
  }

  void _remember(String hash, Uint32List tile) {
    cache[hash] = tile;
    if (cache.length > cap) cache.remove(cache.keys.first);
    peak = math.max(peak, cache.length);
  }

  Future<String> _source(Object item) async {
    List<List<num>> samples(List<RevealPoint> points) => [
      for (final p in points)
        [
          p.point.dx,
          p.point.dy,
          p.pressure,
          p.tilt,
          p.direction,
          p.speed,
          p.micros,
        ],
    ];
    if (item is WorldStroke) {
      return _store({
        'recipe': await _store(item.brush.package()),
        'samples': samples(item.samples),
        'seed': item.seed,
        'color': item.color,
        'width': item.width,
        'opacity': item.opacity,
      });
    }
    if (item is _Line)
      return _store({
        'samples': samples(item.samples),
        'width': item.width,
        'color': item.color,
      });
    final logo = item is _EditLogo ? item.after : item as _Logo;
    return _store({
      'id': logo.id,
      'svg': logo.source.metadata,
      'x': logo.origin.dx,
      'y': logo.origin.dy,
      'scale': logo.scale,
    });
  }

  List<RevealPoint> _samples(_Doc src) => [
    for (final p in src['samples'])
      (
        point: Offset(p[0], p[1]),
        pressure: p[2] as double,
        tilt: p[3] as double,
        direction: p[4] as double,
        speed: p[5] as double,
        micros: p[6] as int,
      ),
  ];
  // The node tool deliberately guards against stale selections by identity.
  // Reuse the caller's live source, without pinning off-screen geometry.
  final _sources =
      <String, (String, WeakReference<VectorSource>, WeakReference<_Logo>)>{};
  Future<_Logo?> logo(String name) async {
    final id = logoRefs[name];
    if (id == null) return null;
    final previous = _sources[name];
    final retained = previous?.$3.target;
    if (previous?.$1 == id && retained != null) return retained;
    final src = await _json(id);
    final other = _sources[name];
    final keep = other?.$1 == id ? other?.$2.target : null;
    final logo = _Logo(
      name,
      keep ?? VectorSource.read(src['svg'])!,
      Offset(src['x'], src['y']),
      src['scale'],
    );
    if (logoRefs[name] == id)
      _sources[name] = (id, WeakReference(logo.source), WeakReference(logo));
    return logo;
  }

  Future<_Geometry> geometry(int i) async {
    final record = records[i];
    if (record.kind == 'logo') return (await logo(record.name!))!;
    final src = await _json((await _json(record.hash))['src']);
    return _Line(_samples(src), src['color'], src['width']);
  }

  Future<WorldStroke> wet(int i) async {
    final src = await _json((await _json(records[i].hash))['src']);
    final brush = LibraryBrush.fromPackage(await _json(src['recipe']));
    if (gradeOf(brush, adaptive: adaptive != null) != WorldGrade.hybrid)
      throw UnsupportedError('Brush version is not replayable');
    return WorldStroke(
      brush: brush,
      samples: _samples(src),
      seed: src['seed'],
      color: src['color'],
      width: src['width'],
      opacity: src['opacity'],
    );
  }

  Future<Map<_Cell, String>> _bake(
    WorldStroke stroke,
    Map<_Cell, String> base,
    void Function() guard, {
    bool repair = false,
  }) async {
    final staged = <_Cell, String>{};
    await streamWorldStroke(
      stroke,
      readTile: (x, y) => _pixels(base[(x, y)]),
      readStaged: (x, y) => _pixels(staged[(x, y)] ?? base[(x, y)]),
      writeTile: (x, y, pixels) async {
        guard();
        if (pixels.length != Sketch.tilePixels)
          throw const FormatException('Unexpected tile size');
        final bytes = Uint8List.sublistView(pixels);
        final hash = await _put(_codec.encode(bytes), repair: repair);
        staged[(x, y)] = hash;
        onStage?.call('tileStaged');
        guard();
      },
      check: guard,
    );
    staged.removeWhere((key, hash) => base[key] == hash);
    return staged;
  }

  Future<void> _dropOwned(Iterable<String> ids) async {
    for (final id in ids) {
      cache.remove(id);
      try {
        await _object(id).delete();
      } on FileSystemException {
        /* Safe unreachable orphan. */
      }
    }
  }

  Future<void> commit(WorldBook book, Object cmd) async {
    _created = <String>{};
    _publishing = false;
    try {
      await _edit(book, cmd);
    } catch (_) {
      // Once rename has been attempted, an I/O error may have an uncertain
      // outcome. Leave the immutable objects in place and let recovery decide.
      if (!_publishing) await _dropOwned(_created!);
      rethrow;
    } finally {
      _created = null;
    }
  }

  Future<void> _edit(WorldBook book, Object request) async {
    final op = request is _PaintRequest ? request : null;
    final cmd = op?.stroke ?? request;
    final guard = book._guard;
    guard();
    final (kind, name, box) = switch (cmd) {
      _Logo l => ('logo', l.id, l.bounds),
      _EditLogo e => ('edit', e.after.id, e.after.bounds),
      _Line l => ('line', null, l.bounds),
      WorldStroke w => ('wash', null, w.bounds),
      _ => throw UnsupportedError('Unsupported command'),
    };
    final src = await _source(cmd);
    onStage?.call('sourceStaged');
    guard();
    final inputs = _created!.toSet();
    final adaptiveState = op == null
        ? null
        : await adaptive!.stage(this, op, book.revision, guard);
    if (op != null) inputs.addAll(_created!);
    final staged = cmd is WorldStroke && op == null
        ? await _bake(cmd, refs, guard)
        : <_Cell, String>{};
    // Streaming can rewrite a cell many times. Keep just the last version.
    final scratch = _created!.difference(inputs)..removeAll(staged.values);
    await _dropOwned(scratch);
    _created!.removeAll(scratch);
    guard();
    final node = <String, dynamic>{
      'parent': cursor == 0 ? null : records[cursor - 1].hash,
      'at': cursor + 1,
      'kind': kind,
      'name': name,
      'before': logoRefs[name],
      'src': src,
      'box': [box.left, box.top, box.right, box.bottom],
      ...?adaptiveState,
      'tiles': [
        for (final c in staged.keys) [c.$1, c.$2, refs[c], staged[c]],
      ],
    };
    final step = _Step(await _store(node), node);
    final i = cursor;
    guard();
    await _publish(tip: step.hash, depth: i + 1, position: i + 1, guard: guard);
    records.removeRange(i, records.length);
    records.add(step);
    _install(book, i, step, node, true);
    final live = op?.live;
    if (live != null && live._used) live._status.published = true;
  }

  Future<void> seek(WorldBook book, bool forward) async {
    final i = forward ? cursor : cursor - 1;
    final step = records[i], node = await _json(step.hash);
    await _publish(
      tip: records.last.hash,
      depth: records.length,
      position: forward ? i + 1 : i,
      guard: book._guard,
    );
    _install(book, i, step, node, forward);
  }

  /// Rebuild derived storage without advancing the revision or changing sources.
  /// Require original tile hashes, including hidden RGB, for every contact.
  Future<void> repair(void Function() guard) async {
    if (adaptive != null) {
      final scratch = _Adaptive();
      for (int i = 0; i < records.length; i++) {
        guard();
        if (records[i].kind != 'wash') continue;
        final row = await _json(records[i].hash);
        final op = _PaintRequest(
          await wet(i),
          AdaptiveWindow.read(row['window']),
          null,
        );
        final trial = await scratch.stage(this, op, i, guard, repair: true);
        if (jsonEncode(trial['wet']) != jsonEncode(row['wet']))
          throw StateError('Pigment diverged at contact ${i + 1}');
        scratch.install(row, true);
      }
      adaptive!.clear();
      cache.clear();
      return;
    }
    final replay = <_Cell, String>{};
    cache.clear();
    for (int i = 0; i < records.length; i++) {
      guard();
      if (records[i].kind != 'wash') continue;
      final output = await _bake(await wet(i), replay, guard, repair: true);
      final delta = (await _json(records[i].hash))['tiles'] as List;
      if (delta.length != output.length ||
          delta.any((e) => output[(e[0], e[1])] != e[3])) {
        throw StateError(
          'Replay diverged at contact ${i + 1}. Checkpoint unchanged.',
        );
      }
      replay.addAll(output);
    }
  }
}
