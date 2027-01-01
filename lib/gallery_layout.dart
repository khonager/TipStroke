import 'gallery_facts.dart';
import 'gallery_sort.dart';
import 'dart:convert';
import 'dart:io';


import 'gallery_store.dart';

class GalleryLayout {
  GalleryLayout(this.root);
  final Directory root;
  final stacks = <String, String>{};
  final membership = <String, String>{};
  final order = <String>[];
  int cardWidth = 156;
  double? previewSize;
  double? trashPreviewSize;
  final stackPreviewSizes = <String, double>{};

  static double? _size(Object? value) =>
      value is num && value.isFinite && value >= 0 && value <= 1
          ? value.toDouble() : null;
  GalleryView view = manualView;
  Set<GalleryField> fields = defaultGalleryFields;

  Future<void> load() async {
    final file = File('${root.path}/organization.json');
    final data = await file.exists()
        ? jsonDecode(await file.readAsString()) as Map
        : null;
    final width = data?['cardWidth'];
    cardWidth = [156, 220, 320].contains(width) ? width as int : 156;
    previewSize = _size(data?['previewSize']);
    stackPreviewSizes.clear();
    trashPreviewSize = _size(data?['trashPreviewSize']);
    final saved = data?['fields'];
    fields = saved is List ? {
      for (final field in GalleryField.values)
        if (saved.contains(field.name) ||
            (field == GalleryField.canvasType && data?['typeOption'] != true &&
                saved.contains('name'))) field,
    } : defaultGalleryFields;
    if (data == null) return;
    view = (
      sort: GallerySort.values.asNameMap()[data['sort']] ?? GallerySort.manual,
      descending: data['descending'] == true,
      grouped: data['grouped'] == true,
    );
    stacks
      ..clear()
      ..addAll(Map<String, String>.from(data['stacks'] as Map));
    // Seed existing folders once from the old shared setting. A missing
    // value in the new format means the folder still uses its default.
    final sizes = data['stackPreviewSizes'];
    if (sizes is Map) {
      for (final id in stacks.keys) {
        if (_size(sizes[id]) case final size?) stackPreviewSizes[id] = size;
      }
    } else if (previewSize case final size?) {
      trashPreviewSize = size;
      for (final id in stacks.keys) stackPreviewSizes[id] = size;
    }
    membership
      ..clear()
      ..addAll(Map<String, String>.from(data['membership'] as Map));
    order
      ..clear()
      ..addAll(List<String>.from(data['order'] as List));
  }

  Future<void>? _writing;
  Future<void> get drained => _writing ?? Future<void>.value();

  Future<void> save() {
    final next = _writing?.then((_) => _save()) ?? _save();
    _writing = next.catchError((Object _) {});
    return next;
  }

  Future<void> _save() async {
    final staging = File('${root.path}/organization.json.tmp');
    await staging.writeAsString(
      jsonEncode({
        'typeOption': true,
        'fields': [for (final field in fields) field.name],
        'sort': view.sort.name,
        'descending': view.descending,
        'grouped': view.grouped,
        'stacks': stacks,
        'membership': membership,
        'order': order,
        'cardWidth': cardWidth,
        if (previewSize != null) 'previewSize': previewSize,
        if (trashPreviewSize != null) 'trashPreviewSize': trashPreviewSize,
        'stackPreviewSizes': stackPreviewSizes,
      }),
      flush: true,
    );
    await staging.rename('${root.path}/organization.json');
  }

  List<String> visibleIds(List<GalleryProject> projects, String? parent) {
    final ids = <String>{
      if (parent == null) ...stacks.keys,
      for (final p in projects)
        if (membership[p.id] == parent) p.id,
    };
    return [...order.where(ids.remove), ...ids];
  }

  // Stage membership before making a new project discoverable. A crash
  // between these writes can only leave an unused ID, never exposed art at root.
  Future<Directory> publishInStack(String? stack, Directory pending, String path, String id) async {
    if (stack == null) return pending.rename(path);
    if (!stacks.containsKey(stack) || membership.containsKey(id)) {
      throw const FormatException('The destination stack is unavailable.');
    }
    membership[id] = stack;
    try {
      await save();
      return await pending.rename(path);
    } catch (_) {
      membership.remove(id);
      await save();
      rethrow;
    }
  }

  void move(String id, String? stack) {
    if (stack == null) {
      membership.remove(id);
    } else {
      membership[id] = stack;
    }
  }

  // Keep the destination cover first, then append the incoming drawings in
  // gallery order. Publish the complete membership and order in one rename.
  Future<void> stackDrawings(
    List<GalleryProject> projects, List<String> incoming, String target,
  ) async {
    final live = projects.map((p) => p.id).toSet();
    final moving = incoming.toSet();
    final existing = stacks.containsKey(target);
    if (moving.isEmpty || !live.containsAll(moving) || moving.contains(target) ||
        moving.any((id) => membership[id] == target) ||
        !existing && (!live.contains(target) || membership.containsKey(target))) {
      throw const FormatException('The drawings or destination have changed.');
    }
    final previous = List.of(order);
    final parents = {for (final id in moving) id: membership[id]};
    final children = existing ? visibleIds(projects, target) : [target];
    final home = existing ? null : visibleIds(projects, null);
    final dest = existing ? target : addStack('Stack');
    if (home != null) {
      order.removeWhere({...home, dest}.contains);
      home[home.indexOf(target)] = dest;
      order.addAll(home.where((id) => !moving.contains(id)));
      move(target, dest);
    }
    for (final id in moving) {
      move(id, dest);
    }
    order.removeWhere({...children, ...moving}.contains);
    order.addAll([...children, ...moving]);
    try {
      await save();
    } catch (_) {
      if (!existing) unstack(dest);
      parents.forEach(move);
      order..clear()..addAll(previous);
      rethrow;
    }
  }

  String addStack(String name) {
    final id = 'stack-${DateTime.now().microsecondsSinceEpoch}';
    stacks[id] = name;
    if (previewSize case final size?) stackPreviewSizes[id] = size;
    order.insert(0, id);
    return id;
  }

  void unstack(String id) {
    membership.removeWhere((_, v) => v == id);
    stacks.remove(id);
    stackPreviewSizes.remove(id);
    order.remove(id);
  }

  void reorder(List<String> displayed, int from, int to) {
    final next = List.of(displayed);
    next.insert(to, next.removeAt(from));
    final keep = displayed.toSet();
    order.removeWhere(keep.contains);
    order.addAll(next);
  }
}
