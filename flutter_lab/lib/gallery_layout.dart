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

  Future<void> load() async {
    final file = File('${root.path}/organization.json');
    if (!await file.exists()) return;
    final data = jsonDecode(await file.readAsString()) as Map;
    final width = data['cardWidth'];
    cardWidth = [156, 220, 320].contains(width) ? width as int : 156;
    stacks
      ..clear()
      ..addAll(Map<String, String>.from(data['stacks'] as Map));
    membership
      ..clear()
      ..addAll(Map<String, String>.from(data['membership'] as Map));
    order
      ..clear()
      ..addAll(List<String>.from(data['order'] as List));
  }

  Future<void> save() async {
    final staging = File('${root.path}/organization.json.tmp');
    await staging.writeAsString(
      jsonEncode({
        'stacks': stacks,
        'membership': membership,
        'order': order,
        'cardWidth': cardWidth,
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

  void move(String id, String? stack) {
    if (stack == null) {
      membership.remove(id);
    } else {
      membership[id] = stack;
    }
  }

  String addStack(String name) {
    final id = 'stack-${DateTime.now().microsecondsSinceEpoch}';
    stacks[id] = name;
    order.insert(0, id);
    return id;
  }

  void unstack(String id) {
    membership.removeWhere((_, v) => v == id);
    stacks.remove(id);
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
