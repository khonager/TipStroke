part of 'prototype_project.dart';

/// A presentation frame, never a bound on the ink or the camera.
class _WorldIndex {
  _WorldIndex(
    this.adaptive,
    this.current,
    this.center,
    this.pitch,
    this.direction,
    this.times,
  );
  final bool adaptive;
  String current;
  final Offset center;
  final double pitch;
  PageLayout direction;
  final Map<String, int> times;
  _WorldIndex copy() =>
      _WorldIndex(adaptive, current, center, pitch, direction, {...times});
  Map<String, Object> get json => {
    'adaptive': adaptive,
    'current': current,
    'x': center.dx,
    'y': center.dy,
    'pitch': pitch,
    'direction': direction.name,
    'ms': times,
  };
  factory _WorldIndex.read(Map data) => _WorldIndex(
    data['adaptive'] as bool,
    data['current'] as String,
    Offset((data['x'] as num).toDouble(), (data['y'] as num).toDouble()),
    (data['pitch'] as num).toDouble(),
    PageLayout.values.byName(data['direction']),
    Map<String, int>.from(data['ms']),
  );
  void validate(Set<String> ids) {
    if (!ids.contains(PrototypeProject.anchor) ||
        !ids.contains(current) ||
        !center.isFinite ||
        !pitch.isFinite ||
        pitch <= 0 ||
        !(pitch * 8192).isFinite ||
        times.entries.any(
          (e) => !ids.contains(e.key) || e.value < 1 || e.value > 60000,
        ))
      throw const FormatException('Invalid Hybrid page index.');
  }
}

extension WorldPages on PrototypeProject {
  static Directory index(Directory original) =>
      Directory('${original.path}/views-v1');
  static Future<PrototypeProject?> read(
    Directory original,
    bool adaptive,
  ) async {
    final dir = index(original);
    if (!await dir.exists()) return null;
    final project = await PrototypeProject.open(dir, world: true);
    if (project._world!.adaptive != adaptive)
      throw const FormatException('Hybrid renderer changed.');
    return project;
  }

  static Future<PrototypeProject> startAt(
    Directory original,
    bool adaptive,
    String title,
    Size viewport,
    Offset center,
    double zoom,
  ) async {
    final pending = await original.createTemp('.views-');
    try {
      final board =
          PrototypeProject._(
              pending,
              title,
              viewport.width.round(),
              viewport.height.round(),
              PrototypeProject.anchor,
              [
                PrototypePage(
                  PrototypeProject.anchor,
                  'Page 1',
                  Offset.zero,
                  [],
                ),
              ],
            )
            .._version = 3
            .._world = _WorldIndex(
              adaptive,
              PrototypeProject.anchor,
              center,
              1 / zoom,
              PageLayout.right,
              {},
            );
      await board._edit((_) {});
      final target = index(original);
      if (await target.exists())
        throw StateError('Pages changed. Reopen the canvas.');
      await pending.rename(target.path);
      return (await read(original, adaptive))!;
    } finally {
      if (await pending.exists()) await pending.delete(recursive: true);
    }
  }

  String get selectedWorld => _world!.current;
  PageLayout get direction => _world!.direction;
  Rect get frame => Rect.fromCenter(
    center: _world!.center,
    width: width * _world!.pitch,
    height: height * _world!.pitch,
  );
  int duration(String id) => _world!.times[id] ?? 250;
  Directory worldDirectory(String id) {
    final valid = page(id).id;
    return valid == PrototypeProject.anchor
        ? directory.parent
        : Directory('${directory.path}/$valid');
  }

  Future<void> selectWorld(String id) => _edit((d) {
    d._world!.current = d.page(id).id;
  });
  Future<void> setDirection(PageLayout value) => _edit((d) {
    d._world!.direction = value;
  });
  Future<void> setDuration(String id, int ms) => _edit((d) {
    d._world!.times[d.page(id).id] = ms;
  });
  Future<void> renameWorld(String id, String name) => _edit((d) {
    d.page(id).title = name;
  });
  Future<void> addWorld(Future<void> Function(Directory) initialize) async {
    final id = PageBook.newId();
    final folder = Directory('${directory.path}/$id');
    if (await folder.exists()) throw StateError('Page already exists');
    await folder.create();
    try {
      await initialize(folder);
      await _edit((d) {
        d.pages.add(
          PrototypePage(id, 'Page ${d.pages.length + 1}', d.nextScreen, []),
        );
        d._world!.current = id;
      });
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
  }
}
